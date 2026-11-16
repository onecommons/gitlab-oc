package duoworkflow

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"sync"
	"time"

	redis "github.com/redis/go-redis/v9"

	"gitlab.com/gitlab-org/gitlab/workhorse/internal/api"
	"gitlab.com/gitlab-org/gitlab/workhorse/internal/helper/fail"
	"gitlab.com/gitlab-org/gitlab/workhorse/internal/helper/shutdown"
	"gitlab.com/gitlab-org/gitlab/workhorse/internal/log"

	"github.com/gorilla/websocket"
)

// Handler manages Duo Workflow WebSocket connections and provides graceful shutdown
// for active workflow runners. It tracks all active runners to ensure they can be
// properly terminated during server shutdown.
type Handler struct {
	rails               *api.API
	rdb                 *redis.Client
	backend             http.Handler
	relativeURLRoot     string
	upgrader            websocket.Upgrader
	runners             sync.Map // map[shutdown.GracefulCloser]bool: runners and connections waiting to start
	stopWorkflowTimeout time.Duration
}

// NewHandler creates a new Handler for managing Duo Workflow WebSocket connections.
// The handler maintains a registry of active runners to support graceful shutdown
// of WebSocket connections during server termination.
//
// relativeURLRoot is GitLab's URL prefix (e.g. "/gitlab/"), empty at the domain
// root. It is forwarded to the action handler so DWS action paths resolve
// against the correct prefix when re-entering the upstream router.
func NewHandler(rails *api.API, rdb *redis.Client, backend http.Handler, relativeURLRoot string) *Handler {
	return &Handler{
		rails:           rails,
		backend:         backend,
		relativeURLRoot: relativeURLRoot,
		rdb:             rdb,
		upgrader:        websocket.Upgrader{},
	}
}

// Shutdown gracefully terminates all active workflow runners within the provided context timeout.
// It collects all active runners and initiates shutdown concurrently for all of them.
func (h *Handler) Shutdown(ctx context.Context) error {
	var runners []shutdown.GracefulCloser

	h.runners.Range(func(key, _ interface{}) bool {
		if r, ok := key.(shutdown.GracefulCloser); ok {
			runners = append(runners, r)
		}
		return true
	})

	return shutdown.All(ctx, runners...)
}

const (
	errorTypeQuotaExceeded = "quota_exceeded"
	errorTypeLocked        = "locked"
	errorTypeOther         = "other"
)

// Build returns an HTTP handler that processes Duo Workflow WebSocket connections.
// The handler performs pre-authorization checks, upgrades the connection to WebSocket,
// and manages the lifecycle of the workflow runner including registration and cleanup.
func (h *Handler) Build() http.Handler {
	return h.rails.PreAuthorizeHandler(func(w http.ResponseWriter, r *http.Request, a *api.Response) {
		connectionsTotal.Inc()

		conn, err := h.upgrader.Upgrade(w, r, nil)
		if err != nil {
			connectionErrorsTotal.WithLabelValues(errorTypeOther).Inc()
			fail.Request(w, r, fmt.Errorf("failed to upgrade: %v", err))
			return
		}

		h.handleWebSocketConnection(w, r, conn, a.DuoWorkflow)
	}, "")
}

func (h *Handler) handleWebSocketConnection(w http.ResponseWriter, r *http.Request, conn *websocket.Conn, duoWorkflowConfig *api.DuoWorkflow) {
	ws := newWsManager(conn)

	// Track the connection while it waits for its StartRequest so a server
	// shutdown still tells the client to reconnect.
	waiter := &waitingConnection{ws: ws, req: r}
	h.runners.Store(waiter, true)
	client, duoWorkflowConfig, err := h.bindToStartRequest(r, conn, ws, duoWorkflowConfig)
	h.runners.Delete(waiter)

	switch {
	case errors.Is(err, errClientGoneBeforeStart):
		log.WithRequest(r).Info("duo workflow client disconnected before starting")
		_ = ws.Close()
		return
	case errors.Is(err, errFirstEventUnreadable):
		connectionErrorsTotal.WithLabelValues(errorTypeOther).Inc()
		log.WithRequest(r).WithError(err).Error("failed to read the first duo workflow event")
		_ = ws.Close()
		return
	case errors.Is(err, errWorkflowBindingRefused):
		log.WithRequest(r).WithError(err).Info("duo workflow connection refused for the requested workflow")
		_ = ws.SendInvalidRequest("workflow not found")
		_ = ws.Close()
		return
	case errors.Is(err, errWorkflowBindingUnavailable):
		connectionErrorsTotal.WithLabelValues(errorTypeOther).Inc()
		log.WithRequest(r).WithError(err).Error("failed to authorize the duo workflow connection")
		_ = ws.SendGoingAway()
		_ = ws.Close()
		return
	case err != nil:
		connectionErrorsTotal.WithLabelValues(errorTypeOther).Inc()
		h.handleInitializationError(w, r, conn, err)
		return
	case ws.closed.Load():
		// A shutdown already told the client to reconnect while it was binding.
		_ = ws.Close()
		return
	}

	runner, err := h.createRunner(client, duoWorkflowConfig, r)
	if err != nil {
		connectionErrorsTotal.WithLabelValues(errorTypeOther).Inc()
		h.handleInitializationError(w, r, conn, err)
		return
	}

	h.registerAndExecuteRunner(r, conn, runner)
}

func (h *Handler) createRunner(conn websocketConn, duoWorkflowConfig *api.DuoWorkflow, r *http.Request) (*runner, error) {
	runner, err := newRunner(conn, h.rails, h.backend, h.relativeURLRoot, r, duoWorkflowConfig, h.rdb)
	if err != nil {
		return nil, err
	}
	runner.stopWorkflowTimeout = h.stopWorkflowTimeout
	return runner, nil
}

func (h *Handler) handleInitializationError(w http.ResponseWriter, r *http.Request, conn *websocket.Conn, err error) {
	fail.Request(w, r, fmt.Errorf("failed to initialize agent platform client: %v", err))
	if closeErr := conn.Close(); closeErr != nil {
		log.WithRequest(r).WithError(closeErr).Error("failed to close connection")
	}
}

func (h *Handler) registerAndExecuteRunner(r *http.Request, conn *websocket.Conn, runner *runner) {
	h.runners.Store(runner, true)
	defer func() {
		h.runners.Delete(runner)
		_ = runner.Close()
	}()

	h.executeRunner(r, conn, runner)
}

func (h *Handler) executeRunner(r *http.Request, conn *websocket.Conn, runner *runner) {
	start := time.Now()
	if err := runner.Execute(r.Context()); err != nil {
		log.WithRequest(r).WithError(err).WithFields(log.Fields{
			"duration_ms": time.Since(start).Milliseconds(),
		}).Error("error executing workflow")

		h.handleExecutionError(r, conn, err)
	}
}

func (h *Handler) handleExecutionError(r *http.Request, conn *websocket.Conn, err error) {
	switch {
	case errors.Is(err, errFailedToAcquireLockError):
		// We provide the client with specific error details
		// for this case so it can tell the user about the
		// conflicting flow
		connectionErrorsTotal.WithLabelValues(errorTypeLocked).Inc()
		h.sendCloseMessage(r, conn, websocket.CloseTryAgainLater, "Failed to acquire lock on workflow")
	case errors.Is(err, errUsageQuotaExceededError):
		// We close the connection with the specific error
		// so client can process and inform user about the lack
		// of credits
		connectionErrorsTotal.WithLabelValues(errorTypeQuotaExceeded).Inc()
		h.sendCloseMessage(r, conn, websocket.ClosePolicyViolation, "Insufficient credits: quota exceeded")
	default:
		connectionErrorsTotal.WithLabelValues(errorTypeOther).Inc()
	}
}

func (h *Handler) sendCloseMessage(r *http.Request, conn *websocket.Conn, code int, reason string) {
	closeMessage := websocket.FormatCloseMessage(code, reason)
	if err := conn.WriteMessage(websocket.CloseMessage, closeMessage); err != nil {
		log.WithRequest(r).WithError(err).Error()
	}
}
