---
title: Working in the Unfurl Cloud fork of GitLab
---

This is a fork of GitLab 19.7 running as the **`oc` (OneCommons) edition**:
`Gitlab.oc?` is true and EE code never loads. Fork-local code lives under
`oc/` — read [Where code goes](#where-code-goes) before adding any.

Branches, upstream upgrades and release tags are covered in
[`oc/doc/development/upgrading_gitlab.md`](../oc/doc/development/upgrading_gitlab.md).

`GitlabEdition.oc?` is true when `oc/` exists and `GITLAB_ONLY` is unset, and
`ee?` is then always false. `config/helpers/is_oc_env.js` mirrors it for the
build tools, which expose it as `IS_OC`. Set `GITLAB_ONLY=1` to boot stock
GitLab from the same checkout — to compare behavior, or to regenerate a file
that upstream generates in EE mode.

## Toolchain

The GDK in the parent directory uses mise (`gdk.yml` sets `asdf: opt_out:
true`), so `mise activate` or `mise exec` provide the tools. Versions come
from this repository's `.tool-versions` and `.ruby-version` (Ruby 3.4.13, Node
22.23.1) and the GDK's own `.tool-versions` (Postgres 17). `mise.toml` needs
mise 2026.11.6 or later; an older mise refuses every command in this tree. If
another version manager is also installed and its shims win, put mise's Ruby
first explicitly:

```shell
export PATH="$HOME/.local/share/mise/installs/ruby/3.4.13/bin:$PATH"
```

Run `bundle install` once. Lefthook's pre-commit hook runs RuboCop through
the bundle, so `git commit` fails without it.

Gitaly's `go.mod` requires Go 1.25 or later; the GDK pins 1.26 in its
`.tool-versions`. A Homebrew Go 1.24 earlier on `PATH` makes the RSpec
suite's Gitaly build fail — see `oc/spec/README.md`. The same applies to
`pg_dump`, which `db:migrate` runs and which must match the server's major
version (mise's `postgres` install has one).

### Yarn and the oc-pages package

Most of the fork's Vue code is the `oc-pages` package in the
[unfurl-gui](https://github.com/onecommons/unfurl-gui) monorepo, pulled in as
a Git dependency: `"oc-pages": "https://github.com/onecommons/unfurl-gui#head=main&workspace=oc-pages"`
in `package.json`, with `yarn.lock` pinning the commit. Upstream runs Yarn 4
through corepack (`packageManager` in `package.json`); the fork vendors the
same release, `.yarn/releases/yarn-4.18.1.cjs`, through `yarnPath` in
`.yarnrc.yml`, so a Yarn 1 on `PATH` (runners, CNG) hands over to it and
`yarn --version` prints 4.18.1 in this tree. Yarn 4 refuses a Git dependency
whose repository `.yarnrc.yml` does not list under `approvedGitRepositories`.

- **The lockfile is regenerated, not merged, at each upstream upgrade**: take
  upstream's `yarn.lock` and run `yarn install`, which adds oc-pages and its
  dependencies.
- If the GDK's `make gitlab-yarn` still passes `--pure-lockfile`, a Yarn 1 flag
  Yarn 4 rejects, run `yarn install` by hand after `gdk update`.

Re-pin to the branch head with `oc/scripts/update-oc-pages.sh`, which commits
the result. The package's directories are reached through tracked symlinks
(`oc/app/assets/javascripts/{dashboard,project_overview,public_cloud,vue_shared}`
→ `node_modules/oc-pages/…`). `config/rspack.config.mjs` sets
`resolve.symlinks: false`, so rspack sees those files at the symlinked `oc/`
path rather than their resolved one under `node_modules` — one identity per
file, which is what the `oc_pages`/`oc_vue_shared` aliases are written
against. `config/rspack/loader_rules.js` carves
the path out of the swc and graphql-tag exclusions (`OC_PAGES_SOURCE`, which
matches both spellings so a rule keyed to one does not quietly stop applying),
and `config/rspack/oc_pages.js` loads its bare `.svg` imports as markup.
GitLab configures ESLint and Prettier to ignore the four directories; the package lints
itself.

### Developing against a local unfurl-gui checkout

Point the four oc-pages source directories at your checkout:

```shell
sh oc/scripts/link-oc-pages.sh ~/_dev/unfurl-gui
gdk restart rspack
```

The script prints the undo command: a `git restore` of those four symlinks and
another restart. Nothing else changes --
`package.json` and `yarn.lock` are untouched and no `yarn install` runs, so
there is no lockfile churn to keep out of a commit.

It works because those directories are already symlinks into
`node_modules/oc-pages`, and `resolve.symlinks: false` means rspack keeps
calling the files `oc/app/assets/javascripts/...` whatever they point at, so the
aliases and the `OC_PAGES_SOURCE` loader rules keep matching. **Dependencies still come from the pinned package**, because
dependency resolution is separate from where the source file sits. If your
working copy adds a dependency the pin lacks, re-pin instead.

`watchOptions.followSymlinks` is on for this: rspack otherwise watches the
symlink rather than its target, and edits never reach the build. If a change
still does not appear, `gdk restart rspack` picks it up.

**Do not use a `link:` resolution in `package.json`.** Yarn's `link:` protocol
maps the path but installs none of the linked package's dependencies -- unlike
`portal:` and the git pin -- so oc-pages' `@formily/*` and `vue-json-pretty` go
unresolved. `config/rspack/oc_pages.js` compensates by appending the checkout's
`node_modules` roots to `resolve.modules` after the GitLab ones, but the route
still dirties `package.json` and `yarn.lock`, still needs a `yarn install`
(which crashes a running rspack: stop it, install, start it again), and buys
nothing the symlinks do not. Berry's `yarn link` is worse: it writes a
`portal:`, which the node-modules linker rejects here because the checkout's
`d3`, `marked` and `dompurify` conflict with the versions GitLab uses.

The packages that must stay single copies are pinned to the GitLab copies
either way: `vue`, `vuex`, `vue-router`, `vue-apollo` and `vue-demi` by
upstream's `config/vue3migration/aliases.js`, and `@gitlab/ui`,
`@apollo/client`, `graphql-tag`, `lodash`, `jquery`, `mitt` and `js-cookie` by
absolute aliases in `config/helpers/aliases.js`. That file also maps oc-pages'
`vuex/dist/logger`, which only vuex 3 had, to a shim over vuex 4.

### Stylesheets

Rspack compiles the stylesheets (`config/rspack/stylesheets.mjs`), taking its
entry points and load paths from `scripts/frontend/lib/compile_css.mjs`, which
still builds the mailer CSS into `app/assets/builds/`. It gives `oc/` the same
hooks as `ee/`: `oc/app/assets/stylesheets` is first on the load path, and
`_application_base.scss` and `application_dark.scss` import `application_oc`
and `application_dark_oc`, which resolve to the no-op files under
`app/assets/stylesheets/_oc/` in a GitLab-only build and to
`oc/app/assets/stylesheets/_oc/` in the oc edition. Fork rules go in the
`onecommons*.scss` files those two entry points import; a new page bundle goes
under `oc/app/assets/stylesheets/page_bundles/`.

Since 19.3 the color mode class is on `<html>`, so dark-mode rules are scoped to
`:root.gl-dark`, never `body.gl-dark`. The fork's look is carried mostly by
token overrides: the brand tint of the default navigation theme sits on
`:root.ui-neutral` (15.11 restyled `ui-indigo` the same way), dark mode forces
the near-black ground on `html, body` and colours every `h2`–`h6` (and `h1`
inside `.content`) Unfurl blue, exactly as 15.11 did. Prefer overriding a design token
(`--gl-button-confirm-primary-*`, `--gl-tab-selected-indicator-color-default`,
`--default-regular-font`) to restyling `.gl-*` classes; where a `.gl-*` rule is
unavoidable, `.stylelintrc` exempts `oc/app/assets/stylesheets` from
`gitlab/no-gl-class`, as it does upstream's own dark overrides.

The Noto Sans faces and the welcome-banner images live under
`public/-/oc/assets/`, and the SCSS names them by root-relative URL. Rspack
resolves those against `public/` (`roots` in `urlResolve`), so the build emits
hashed copies beside the CSS. The
15.11 styles for views this port does not have yet (login, help, explore,
dashboard, error pages, mailer) travel with those views when they are ported.

### Unfurl server integration

The blueprint pages call the Unfurl server at `/services/unfurl-server`, which
production proxies (the chart's Ingress) and which a GDK without NGINX does
not have. Instead the GDK runs the server with CORS for the GitLab origin, and
`gon.unfurl_server_url` tells the frontend where it is. That comes from
`OC::Repositories::UnfurlServer.browser_url`: `UNFURL_SERVER_URL`, then
`extra.unfurl_server_url` in `gitlab.yml`, then, in development only,
`http://localhost:8081`. `oc/config/initializers/unfurl_server.rb` appends its
origin to the CSP's `connect-src`, so a GDK needs no `gitlab.yml` edits.

Two GDK services run the server as production does
(`docker/aux/server-entrypoint.sh` in unfurl): `unfurl`, the Rust
`unfurl-server` on 8081, in front of `unfurl-backend`, the Python app under
gunicorn on 8082. Not `unfurl serve`: it sets `UNFURL_SERVE_PATH`, which puts
`unfurl-server` in dev mode, and dev mode never pushes the cloudmap. Install
them once:

```shell
sh oc/scripts/install_gdk_unfurl.sh   # --skip-cloudmap for the server alone
gdk start unfurl unfurl-backend
gdk tail unfurl unfurl-backend   # or $GDK_ROOT/log/unfurl*/current
```

The script copies `oc/scripts/unfurl.rb` and `unfurl_backend.rb` into
`$GDK_ROOT/lib/gdk/services/`, puts unfurl's Python and its `unfurl-server`
build in `$GDK_ROOT/tmp/unfurl_bin/` (a wrapper script and a link, so a rebuild
needs only a restart), creates the `unfurl_cloudmap` database and writes a
grant key to `$GDK_ROOT/tmp/unfurl_grant_key`; re-running it is safe, and each step is skipped
when it is already done. The definition lives in this repo because the GDK
checkout is upstream's, where the file would be untracked and a `gdk update`
would eventually lose it. GDK finds services by reflection over
`GDK::Services`, so the copy is the whole registration, and `gdk start` renders
the run script itself, so none of this needs `gdk reconfigure`.

The cloudmap half is optional. `--skip-cloudmap` leaves it out, and without the
grant key the service sets neither `UNFURL_CLOUDMAP_DB_URL` nor
`UNFURL_GRANT_KEY_FILE`, so `/cloudmap` is proxied to Python. With them, and no
`UNFURL_CLOUDMAP_REPO`, the server clones `onecommons/cloudmap`'s `main` from
the GDK under `tmp/repos/public/` at startup, pulls it, and pushes its commits
there with the credentials `OC::Projects::CloudmapRefreshWorker` sends (the
cloudmap's project bot). A commit request with nothing new to commit pushes
nothing, so commits left unpushed wait for the next one that commits. The grant key encrypts the credentials it keeps for
pushes retried later; replacing it makes those unreadable.

`unfurl-git-sync` migrates its own tables on first start but never issues
`CREATE DATABASE`, which is what the `createdb` step is for, and `createdb`
fails outright on a database that already exists. To point the index somewhere
else, set `UNFURL_CLOUDMAP_DB_URL` in `$GDK_ROOT/env.runit` — the run script
sources it after the service's own exports, so it wins — and give `createdb`
the matching name, because the wrong database is not an error, just an empty
index.

What the services set, and why:

- **`UNFURL_HOME=<gdk>/tmp/unfurl_home`** — a home of the GDK's own,
  written by the install script, rather than `~/.unfurl_home`: a repository
  redirect in a personal home's `local/unfurl.yaml`
  (`unfurl.cloud/onecommons/std` pointing somewhere else, say) makes every
  environment that imports `std` fail to export with `Path not allowed outside
  of repository or document root`, and one unexportable environment disables
  environment creation for the whole dashboard. Its `cloudmaps.hosts.gdk`
  entry lets `POST /cloudmap/analyze` read this GDK's projects, and its
  `canonical_url` keys their records as `git://unfurl.cloud/...`.
- **`UNFURL_PACKAGE_RULES`** — whitespace-separated pairs, resolving both
  `gitlab.com/onecommons/*` and `unfurl.cloud/onecommons/*` to `main` on this
  GDK. Without `#main` a package resolves to its newest version tag, so a
  change pushed to the GDK's `onecommons/std` would wait for a release.
- **`CACHE_REDIS_URL`** — GDK's redis on its socket, since the redis component
  (`components/redis/GDK.rb`) exposes no port, at db 6 because GitLab uses 0-5
  in development. Both processes need the same one.
- **`UNFURL_PACKAGE_DIGEST`** — computed at each start of `unfurl`; it is part
  of the ETags both processes compute, and the backend computes its own.
- **No `UNFURL_LOCAL_CLOUDMAP_URL`** — as in production with only a clone
  root: Python reads the cloudmap from the same checkouts under it.

unfurl-gui's own harness runs the server directly — see its README's
`UNFURL_DEFAULT_ENV`.

Two more things a *deployment* needs on a development instance, both found by
running the dashboard's cypress suite against a GDK:

- **`registry.enabled: true` in `config/gitlab.yml`.** `Gitlab::Auth.registry_scopes`
  returns `[]` when the registry is off, so `read_registry`/`write_registry`
  drop out of `resource_bot_scopes` and the dashboard's
  `POST /api/v4/projects/:id/access_tokens` is a 400 — which surfaces in the
  browser only as "Unable to create access token". The scopes are not gone
  from 19.3; they are conditional.
- **`onecommons/ci`**, which the seed imports. A dashboard's whole
  `.gitlab-ci.yml` is an `include:` of it.

### Instance settings

Two `rails runner` scripts configure an instance:

- `oc/support/instance_settings.rb` sets the application settings every
  Unfurl Cloud instance gets. The production blueprint (`ConfigureGitlab` in
  the unfurl_cloud template) runs it from the image after each deploy, as
  `gitlab-rails runner /srv/gitlab/oc/support/instance_settings.rb`, and sets
  what differs per deployment itself: the instance CI variables,
  `ci_job_live_trace_enabled` and the root password.
- `oc/support/ci/instance_settings.rb` runs the first, then sets the instance
  CI variables a GDK and the CI image need. The CI image runs it when it is
  built (`oc/support/ci/Dockerfile`). On your own GDK, run
  `bin/rails runner oc/support/ci/instance_settings.rb`.

Change a setting in these files rather than in the blueprint, so every
instance is configured the same way. The exception is `home_page_url`, which the
first script sets by host: signed-out visitors to `unfurl.cloud` go to
`www.unfurl.cloud`, and those to any other instance to its sign-in page.

A GDK needs four instance CI variables. Production sets the first two
from its own blueprint. Mark those **protected**: every reader here goes through
`all_cached`, which ignores the flag, so protecting them costs nothing and keeps
them out of every tenant's pipeline. `OC_COUNT_DRY_RUN_DEPLOYMENTS` is protected
for the same reason, and is for development and CI only: the e2e suite deploys
with `--dryrun`, which a blueprint's deploy count otherwise ignores. Never set it
on unfurl.cloud, where it would make dry runs count on the public badges.

The last, `UNFURL_PACKAGE_RULES`, is for deploy jobs, so leave it
**unprotected**: in this fork a protected instance variable reaches no CI job at
all (`Gitlab::Ci::Variables::Builder::Instance#secret_variables` returns only
`Ci::InstanceVariable.unprotected_cached`). It holds the rules the GDK's Unfurl
server gets from `oc/scripts/unfurl.rb`, which resolve `gitlab.com/onecommons/*`
and `unfurl.cloud/onecommons/*` to `main` on this instance. Without it, deploy
jobs fetch `std` from unfurl.cloud while the server uses the GDK's copy, so
changes pushed to the GDK's `onecommons/std` never reach a deployment.

`UNFURL_VALID_INVITE_CODES` on its own looks sufficient and is not. Signup
succeeds with it and the dashboard project is created, but the user is left
active with `confirmed_at` NULL, and an unconfirmed user cannot authenticate
over git HTTP — so anything driving that account fails later, somewhere else.
`UNFURL_APPROVE_MATCHING_CODES` is what makes `skip_confirmation?` true. It is
a `Regexp.new` source string, so anchor it: unanchored, any code *containing*
the pattern is approved.

Things the 15.11 version of this script got away with and 19.3 does not:

- **`default_branch_protection` is now half-vestigial.** The integer column
  survives and `Namespace#default_branch_protection` still falls back to it,
  but a new project's default branch is protected from
  `default_branch_protection_defaults` (jsonb), by
  `Projects::ProtectDefaultBranchService`. The two drift apart:
  `ApplicationSettings::UpdateService` translates an integer into the jsonb,
  but `update!` writes only the integer. The old script set `0` through the
  service, upstream's no-protection preset (new projects got no protected
  branch at all), then `PROTECTION_FULL` with `update!`, which changed only
  the integer. So the `0` was the one in effect, production included. The
  script now sets the jsonb itself and leaves the integer alone.
- **`sign_in_text` and `onboarding_enabled` are gone too.** The sign-in text's
  successor is the Appearance record's `description`.
- **Do not set an Appearance without reading `OC::AppearancesHelper` first.**
  The fork's sign-in brand column renders through `custom_sign_in_description`,
  which defers to `current_appearance.description` when one exists, and its
  logo through `brand_image_path`/`brand_header_logo`, which defer to the
  appearance's `logo`/`header_logo`. Creating an Appearance row to brand the
  instance therefore *replaces* the fork's own branding rather than adding to
  it. There is no Appearance row on a fresh GDK, which is why the fork's
  branding shows.
- **Turning service ping off takes two columns, not one.**
  `GitlabServicePingWorker` guards on `usage_ping_generation_enabled?`, whose
  reader is `usage_ping_enabled? || super` — an OR over a *second* column that
  also defaults to true. Setting only `usage_ping_enabled: false` leaves the
  worker generating and submitting, because the `return if Gitlab.com?` above
  `SubmitService` does not fire on a self-managed instance. With both false the
  worker returns immediately (verified: `perform` returns nil in 4ms and writes
  no `RawUsageData` row). `include_optional_metrics_in_service_ping` is inert
  in this edition — `usage_ping_features_enabled` only consults it under
  `if Gitlab.ee?` — and is set only so the row is right if EE ever loads.
  `gitlab_product_usage_data_enabled` is the separate Snowplow gate, read by
  `Gitlab::Tracking::EventEligibilityChecker`.
- **`version_check_enabled: false` does not stop the version check.**
  `Gitlab::Version::VersionCheckCronWorker#perform` has no settings guard at
  all: it GETs `version.gitlab.com` on its cron schedule regardless and caches
  the result. The setting is read only by `VersionCheckHelper.show_version_check?`,
  which decides whether the badge renders. Stopping the request needs the cron
  entry gone or the worker overridden — `apply_user_overrides` in
  `Gitlab::SidekiqConfig::CronJobs` skips nil values, so a `cron: ~` in
  `gitlab.yml` will not do it.

### A runner for deployment jobs

Deployments only *run* with a CI runner attached, which a GDK has none of by
default. What that took, since none of it is obvious from a failure:

- **Docker executor, not shell.** The pipeline declares `image: $DEPLOY_IMAGE`
  and its script runs `unfurl`, terraform and ansible from that image; a shell
  executor ignores `image:` and runs against the developer's own home.
- **`extra_hosts = ["gdk.test:host-gateway"]` in the runner's `config.toml`.**
  Without it a job container cannot resolve `gdk.test`, so the clone and every
  callback fail. Docker on macOS proxies to the host's loopback, so the GDK
  does not need rebinding off 127.0.0.1 — check before changing
  `--ip` on `gitlab-http-router`, which would expose the instance to the
  network for no reason.
- **Register with a runner created server-side.** 19.x removed the legacy
  registration-token flow, so a runner binary older than 15.10 cannot register
  at all (a stale `gitlab-runner` on `PATH` is the trap; match the server's
  version). Create the runner with `Ci::Runners::CreateRunnerService`
  (`runner_type: 'instance_type'`, `run_untagged: true`) and register with its
  token. **Instance-level**, because the cypress harness mints a fresh
  dashboard project per run and a project runner would not cover it.
- **`DEPLOY_IMAGE` belongs in an instance CI variable.** `onecommons/ci`
  hardcodes `onecommons/unfurl:latest`, which is not the image to deploy with.
  An instance variable overrides it without editing the seeded copy:
  `Builder#scoped_variables` concatenates `job.yaml_variables` *before*
  `user_defined_variables`, which leads with instance variables, and last wins.
  `Gitlab::Ci::Build::Image` stores the name verbatim, so `$DEPLOY_IMAGE`
  reaches the runner unexpanded and is expanded there from the job's variables.
  Verified with a job whose YAML set the variable and whose trace reported the
  instance value.

  The variable must be **unprotected**: in this fork a protected instance
  variable reaches no CI job at all (see "Instance settings", which also
  covers `UNFURL_PACKAGE_RULES`, the other variable deploy jobs need). Set it
  by hand from the rails console on a GDK. The e2e workflow's "Start a runner"
  step (`.github/workflows/e2e.yml`) sets it the same way, to the image under
  test (the workflow's `unfurl_image` default):

  ```ruby
  Ci::InstanceVariable.find_or_initialize_by(key: 'DEPLOY_IMAGE')
    .update!(value: '<image>', protected: false, masked: false)
  ```

  It is deliberately absent from `oc/support/ci/instance_settings.rb`: its
  value is the image being tested, which that script (run when the CI image
  is built) cannot know, and `e2e.yml` would overwrite it anyway.
- **Do not run two runners against one `config.toml`.** A `gitlab-runner`
  launchd agent with no `--config` defaults to `~/.gitlab-runner/config.toml`
  and reloads it on change, so an old service silently starts competing for
  jobs under the same token. `brew services list` is where to look.

`UNFURL_SERVICES_URL` is a red herring for this: the pipeline sets it to
`${CI_SERVER_URL}/services`, and its only consumers are the `project-dns`
service and an `api_root` baked into deployed API-gateway resources. Neither is
the Unfurl server, and neither is reachable on a GDK. It does not need fixing
for a deployment to run.

Deploying also needs the user's dashboard project. `OC::User#create_dashboard_project!`
builds it from the `unfurl_dashboard` template, but only
`OC::RegistrationsController` enqueues the worker that calls it, so a user made
by an admin, the API or a seed has none — deliberately, per the comment there.
Give an existing user one with
`OC::Onboarding::CreateDashboardProjectWorker.new.perform(user.id)`, or push a
repository containing `unfurl.yaml`, which `computed_unfurl_type` classifies on
its own. `bundle exec rake db:seed_fu FILTER=unfurl_blueprints` imports a
blueprint project to look at (`oc/db/fixtures/development/`).

## Development

### Where code goes

- OneCommons code lives under `oc/`, mirroring the upstream tree
  (`oc/app/services/oc/...`, `oc/lib/oc/...`, `oc/app/workers/oc/...`).
  `config/application.rb` registers `oc/` the way it registers `ee/` and
  `jh/`: autoload paths, `oc/config/initializers`, `oc/config/routes`,
  `oc/spec/factories` and `oc/app/assets/{images,javascripts}`. Sprockets 4
  precompiles only what a manifest links, so `oc/app/assets/config/oc_manifest.js`
  links every image under `oc/app/assets/images`.
- Extend upstream classes with a prepended `OC::` module rather than editing
  them. Most upstream classes already end with `prepend_mod_with '...'`, which
  picks up the matching module under `oc/` automatically.
- A *new* class in a namespace upstream owns takes the upstream constant and
  the plain path, exactly as `ee/` does: a fork Grape endpoint is
  `oc/lib/api/<name>.rb` defining `API::<Name>`, not `oc/lib/oc/api/`, which is
  the extension-module tree. The same split runs through `oc/app`:
  `oc/app/controllers/projects/unfurl_deployments_controller.rb` defines
  `Projects::UnfurlDeploymentsController`, while `oc/app/controllers/oc/**`
  holds the modules that prepend onto upstream controllers. The generated cop exclusions follow that split, so
  a Grape class in the wrong tree fails lint on cops upstream exempts for
  `lib/api`. Mount it from a `prepended` block in `oc/lib/oc/api/api.rb` —
  `lib/api/api.rb` ends in `API::API.prepend_mod`, so no in-place edit is
  needed even when the class you meant to extend lost its own hook.
- A new API route needs `route_setting :authorization` (a `permissions:` /
  `boundary_type:` pair, or a `skip_granular_token_authorization:` reason from
  `lib/tasks/gitlab/permissions/routes/skip_reasons.rb`). CI runs
  `bundle exec rake gitlab:permissions:validate`, which walks every mounted
  route; the fork's spec tree is not in its coverage scanner, so reuse a
  permission an upstream endpoint already declares.
- Routes: `oc/config/routes` is first in `config.paths["config/routes"]`. A
  name upstream draws with `draw_all` (`project`, `group`, `api`,
  `dashboard`, ...) is drawn from every path, so `oc/config/routes/<name>.rb`
  extends CE's file with no upstream edit. A name drawn with plain `draw` is
  first match only — an oc file of that name would *replace* CE's, silently.
  For those, use a new name and add its `draw` call under `# OC Change`.
- Frontend code resolves through the aliases in `config/helpers/aliases.js`
  (`oc`, `oc_component`, `oc_else_ce`, `oc_images`, `oc_icons`,
  `oc_empty_states`, `oc_pages`, `oc_dashboard`, `oc_vue_shared`, `oc_jest`),
  which webpack, Vite, Rspack, Jest and ESLint all share. `oc_else_ce/x`
  resolves to `oc/` in the oc edition and to CE otherwise, so the file must
  exist in both. A page entry under `oc/app/assets/javascripts/pages/`
  replaces the CE entry at the same path.
- When an in-place upstream edit is unavoidable, mark it with an `# OC Change`
  comment (in HAML, `-# OC Change`). Keep it to as few lines as possible —
  ideally a single `render` or `prepend_mod` call. These markers are how the
  fork is upgraded to new GitLab releases — grep for them to find every
  divergence from upstream.
- **AVOID VERBOSE COMMENTS THAT EXPLAIN THE OBVIOUS.** The code says what it
  does; comment only what it cannot — a non-obvious constraint, a reason a
  guard exists. `# OC Change` on its own is the whole comment unless something
  is genuinely surprising. Above a method, upstream's comment cops accept only
  YARD tags, so the marker is a note there: `# @note OC Change`, or
  `# @note OC Change: <why>` with continuation lines indented two spaces. This applies to commit messages too: say what
  changed and why it was needed, once.
- Commit subjects take an `oc:` prefix and
  [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/) form —
  `oc: <type>(<optional scope>): <Description>` — where type is one of `feat`,
  `fix`, `docs`, `refactor`, `build`, `ci`, `test`, `chore`. Upstream's rules
  still apply (`doc/development/contributing/merge_request_workflow.md`, and
  the post-commit hook lints them); they permit one lowercase `prefix:` before
  a capitalised description, so `scripts/lint/commit_linter.rb` drops `oc: `
  first and the type counts as that prefix. Upstream's `.ai/git.md` forbids
  `Co-Authored-By:` trailers; this fork keeps them.

### Marketing built into GitLab

Promotions are removed **in place**, in the upstream file, with an `OC Change`
marker — not by an `oc/` override and not by CSS. The difference is how each
fails when upstream moves: an in-place edit conflicts at the upstream merge and says so, an
`oc/` copy keeps rendering a stale duplicate after upstream changes the
original, and a CSS rule silently stops matching when a class is renamed, which
GitLab does every release.

Most promotional surfaces in GitLab never render here, so check before
touching one: `Gitlab.ee?` is false, which removes every EE upsell and trial
surface, `Gitlab.com?` is false, which removes anything gated that way (the
third-party offers on the new project form are `|| !Gitlab.com?`), and the
instance script sets `hide_third_party_offers`. What is left is the residue —
CE promotions gated on neither. Removed so far: the Jira promotion on the empty
issue list, the console hello message (call site only, in `main.js`), and the
subscription upsell in alert settings, which was reworded rather than deleted
because it was also the only explanation for a disabled control.

An upstream jest spec that asserts a removed promotion renders is edited in
place with a `// OC Change` comment, like any other upstream spec the fork
invalidates. Invert it to assert the promotion is *absent* rather than deleting
the examples: that way an upstream merge which reinstates the promotion fails in CI.

That is also the limit of what is mechanical. The markers catch upstream
*changing or removing* something already dealt with; nothing catches upstream
*adding* a new promotion, and no test can, since there is no predicate for "is
this marketing" — a text match on a vendor name hits that vendor's real
integration UI. Finding new ones is an audit step at each upstream merge.

### Help pages

The fork's pages live under `oc/doc`, served by `OC::HelpController`, whose
`path_to_doc` override prefers `oc/doc` and falls back to upstream's `doc/`.
Upstream's image branch resolves through that same method, so fork screenshots
belong at `oc/doc/img/...` and need no code to be served.

- **Every page needs YAML front matter carrying `title:`, and no `#` heading of
  its own.** `HelpController` finds the title with an unanchored
  `/^title: (?<title>.+)$/` over the whole document and prepends `# <title>`.
  With no front matter it matches the first `title:` anywhere: the work items
  guide opened with the title of the example issue inside a fenced YAML block
  on line 125. Upstream's pages are written this way too — the front matter
  supplies the heading and the body has no H1 at all.
- **That title cannot contain a colon.** The regex takes the rest of the line
  verbatim rather than parsing YAML, so a quoted scalar renders its quotes and
  an unquoted YAML scalar cannot hold `: `.
- **Call out what only the fork has on an upstream page with
  `> [!note] Unfurl Cloud`**, under an `<!-- OC Change -->` comment. `/help` adds
  the fork's icon to any alert with that title.
- **A page shows breadcrumbs only if its front matter names a `parent:`** with
  a `text:` and a `path:`; the help sidebar covers the rest.
- **The `gitlab-docs-change` and `gitlab-docs-review` skills** (from
  gitlab-org/ai/skills) fit this tree with these differences: the target is
  `oc/doc`, and an `oc/doc` page at a `doc/` path replaces upstream's there;
  `/help` renders the pages itself, so there is no docs-gitlab-com navigation
  or redirect stub to update and no Hugo preview. Write for Unfurl Cloud users, name the
  product Unfurl Cloud, and don't send them to docs.gitlab.com for something
  the fork changes or hides. Diagrams can be SVG: `OC::HelpController` serves
  them with a script-blocking CSP.
- **Quantise screenshots before the first commit.** `pngquant --quality=70-95
  --speed 1` then `oxipng -o 4 --strip safe` took the getting started set from
  3.6 MB to 820 KB at full resolution with no visible loss on UI text.
  Optimizing in a later commit leaves the originals in history for good.

### Gotchas

- **A file the fork *added* to an upstream directory is invisible to both ways
  the fork tracks its divergence.** It has no `oc/` path, and a binary cannot
  carry an `# OC Change` marker, so no ordinary sweep finds it. The getting
  started screenshots sat in `doc/img/getting_started` and the port missed
  them; the guides kept working in 15.11 only because a browser resolves their
  `../img` paths against the `/help` URL rather than against the file. The
  inventory is one command:

  ```shell
  git diff --diff-filter=A --name-only v15.11.13-ee..cloudmap \
    -- ':(exclude)oc/*' ':(exclude)ee/*'
  ```

  227 files on the last run. Most are present under another path or belong to
  something 19.3 dropped; the screenshots were the only real miss.
- **A gem the fork calls *directly* can change under an unchanged call.** The
  port bumps every dependency, and a gem that keeps a method's signature while
  changing what it returns fails silently: nothing raises, the diff shows
  nothing, and no spec covers the difference. `gitlab-markup` 1.9 carried a
  markdown handler and 2.1 dropped it, so the dashboard's
  `GitHub::Markup.render` began returning a `.md` readme unchanged and the page
  rendered its own source — into `v-html`, so unrendered meant unsanitised too.
  Calls routed through the wrappers GitLab provides are covered by upstream's specs;
  it is the direct ones to audit on a version bump. There are two:
  `GitHub::Markup`, now replaced by `Markup::RenderingService`, and Octokit in
  `OC::Repositories::PullMirrors::Webhook::GithubService`, which survived
  4.25 → 9.2 only because its QA spec runs against live GitHub.
- **Inside `module OC`, write `::Gitlab::...`.** A bare `Gitlab::` resolves to
  `OC::Gitlab`, which exists because of `oc/lib/oc/gitlab/sidekiq_config.rb`.
  The failure looks like `uninitialized constant OC::Gitlab::Json`.
- **A bare `Environment` inside `module OC` is `OC::Environment`,** the
  extension module, not the upstream class. Same trap as `Gitlab::` above, and
  it arrived with `oc/app/models/oc/environment.rb`. Write `::Environment`.
- **The `oc/` path determines the constant, so extensions need an `oc/`
  segment.** Zeitwerk treats `oc/app/<layer>` as an autoload root, so
  `oc/app/helpers/oc/nav_helper.rb` defines `OC::NavHelper` (which
  `NavHelper.prepend_mod_with` then prepends), while
  `oc/app/helpers/nav/top_nav_helper.rb` defines plain `Nav::TopNavHelper` —
  the *same* constant as upstream. CE paths are registered first, so a file
  like that is silently shadowed: never loaded, no error, no effect. If an
  override seems to do nothing, check the path before debugging the code.
- **A fork-owned class must not be named after an upstream class that ends in
  `prepend_mod_with`.** That is the same collision from the other side, and it
  is noisier but harder to place. `app/models/event.rb` ends with
  `Event.prepend_mod_with('Event')`, so `OC::Event` is upstream's extension
  slot: define a *class* there and `Module#prepend` is handed a Class, which
  raises `TypeError: wrong argument type Class (expected Module)` from
  `config/initializers/0_inject_enterprise_edition_module.rb:45` — reported
  against whichever file first loads the constant, which was `lib/api/events.rb`
  and had nothing to do with it. Grep for `prepend_mod_with('<Name>')` before
  taking a name, and beware that a fork table named after an upstream table
  makes the colliding name the obvious one: `oc_events` is what made
  `OC::Event` tempting, so the table became `oc_cloudmap_events` and the model
  `OC::Projects::CloudmapEvent`.
- **The first namespace after `OC::` must be a bounded context.** The
  `Gitlab/BoundedContexts` cop strips a leading `OC::` and requires the next
  module to be listed in `config/bounded_contexts.yml`, an upstream file. Put
  new code under an existing context where one fits (`Gitlab` is the
  platform context, so a pre-receive check goes under `OC::Gitlab::Checks`
  like upstream's); a fork-only namespace needs an entry there, and that
  entry is a merge conflict every release. Extension modules named after an
  upstream class (`OC::Project`, `OC::Notes::UpdateService`) cannot comply;
  every new one needs a line in `oc/rubocop/extension_modules.yml`.
- **New or renamed Sidekiq workers** require regenerating
  `oc/app/workers/all_queues.yml`, or CI fails:

  ```shell
  RAILS_ENV=test bin/rake gitlab:sidekiq:all_queues_yml:generate
  ```

  Do not regenerate `config/sidekiq_queues.yml`: upstream generates it in EE
  mode and checks it only there (`EEOnlyTask` in `scripts/static-analysis`),
  and regenerating it as `oc` strips every EE queue. Add the new worker's
  queue by hand under its `# OC Change` marker instead, since
  `spec/workers/every_sidekiq_worker_spec.rb` wants every queue listed. A
  worker's `feature_category` must be one of the values in
  `config/feature_categories.yml`; a non-default `sidekiq_options retry:`
  goes in `OC::EverySidekiqWorkerTestHelper#extra_retry_exceptions`
  (`oc/spec/support/helpers/oc/`); `urgency :low` needs
  `defer_on_database_health_signal`; `data_consistency :always` is refused,
  use `:sticky`. Cron schedules go in `oc/config/schedule.yml`, loaded beside
  `config/schedule.yml`.
- **`oc/rubocop/rubocop-oc.yml` is generated.** It gives every `ee/` and `jh/`
  Include/Exclude entry in `.rubocop.yml` and `rubocop/*.yml` an `oc/` twin
  (`ee/lib/ee/api/**` becomes `oc/lib/oc/api/**`). Rerun `ruby oc/scripts/generate_rubocop_config.rb` after an upstream bump;
  never edit the file by hand. The root RuboCop config inherits every YAML file under
  `oc/rubocop/`, so hand-written oc-only config belongs in a separate file
  there.
- **RSpec `feature_category` metadata** is required on every top-level
  `describe`. Specs of the fork's own plumbing can use `tooling`,
  `test_platform` or `rails_platform` (`rubocop/feature_categories.rb`); any
  other spec needs a value from `config/feature_categories.yml`.
- **Long command output gets truncated** by the `rtk` CLI wrapper, which
  swallows most RSpec and `grep` stdout. Redirect to a file in the scratchpad
  directory and read the file instead of relying on the terminal output.

### Migrations and new tables

Fork-owned tables take an `oc_` prefix, which cannot collide with anything
upstream adds later. What is not obvious about them:

- **The migration class name uses the `OC` acronym inflection**
  (`config/initializers_before_autoloader/000_inflections.rb`), so
  `oc_replicated_work_items` camelizes to `CreateOCReplicatedWorkItems`. Rails
  will not find `...Oc...`.
- **Migrations are `Gitlab::Database::Migration[2.3]`** and declare
  `milestone '<major>.<minor>'` matching `VERSION`, like the newest files in
  `db/migrate/`.
- **Pick a version upstream cannot also use.** Fork and upstream versions
  share one `schema_migrations` table, and upstream authors round times too:
  the fork's `20260828120000_create_oc_replicated_work_items` has the same
  version as upstream 19.4's `add_filters_to_vulnerability_exports`. A
  database that ran either treats the other as applied, and a tree holding
  both raises `DuplicateMigrationVersionError`. Use the current time to the
  second, not `…120000`.
- **`db/docs/oc_*.yml` needs `table_name`, `feature_categories`,
  `gitlab_schema` and `milestone`** (`spec/db/docs_spec.rb`). Leave
  `introduced_by_url` blank: upstream's semantic is "the GitLab.com merge
  request that added this table", which does not exist for us, and it is not
  a required field.
- **`gitlab_schema` is `gitlab_main_org`** for anything that belongs to a
  project, group or organization (`gitlab_main` is deprecated), and that
  schema requires a `sharding_key` — a foreign-keyed column pointing at
  `projects`, `namespaces` or `organizations`, written as
  `sharding_key: { project_id: projects }`. The schemas and what may
  reference what are defined in `db/gitlab_schemas/*.yaml` and explained in
  `doc/development/cells/_index.md`.
- **Use `jsonb` for a structured value**, not JSON in a `text` column.
  `spec/db/schema_spec.rb`'s jsonb example wants a `JsonSchemaValidator` on
  the model, which is satisfied either by one line in its
  `ignored_jsonb_columns_map` or by a validator of our own —
  `validates :col, json_schema: { filename: '...' }` with the schema under
  `app/validators/json_schemas/`, a new file that conflicts with nothing.
  Prefer the ignore-map line: that example already fails in this edition for
  reasons of its own (see the guard-specs bullet below), so writing a
  validator buys no green build. `encrypts` attributes have no choice
  either way — `Gitlab/Rails/AttrEncrypted` forbids new `attr_encrypted` and
  `doc/development/migration_style_guide.md` requires the replacement to be
  `jsonb`; upstream's own such columns carry no validator.
- **Prefer real foreign keys over a polymorphic pair: every column ending in
  `_id` needs one** or an entry in `ignored_fk_columns_map` in that same
  upstream spec. Where neither is possible — the target is in a schema this one
  may not reference, or is not a local record at all — **name the column so it
  does not end in `_id`**, which is a fork-local decision rather than an
  upstream edit. `oc_environment_providers` has both cases:
  `role_external_ref` (the AWS ExternalId, denormalised from `aws_roles`, which
  is `gitlab_main_user`) and `gcp_project` (a Google project, not a row here).
- **Run migrations with a matching `pg_dump` on `PATH`.**
  `RAILS_ENV=test bin/rake db:migrate` applies the migration to the `main`,
  `ci` and `sec` test databases, writes `db/schema_migrations/<version>`, then
  dumps `db/structure.sql`; a `pg_dump` of another major version (Homebrew's,
  say) aborts that last step after the migration has run. Reverting is per
  database: `db:migrate:down:main VERSION=<version>`, then `ci` and `sec`.
- **Dump to find out what the migration produces, then check whether the
  diff is a pure move.** `db:schema:dump` dumps a *database*, not your
  migrations, so it must read the **test** databases — they are built by
  loading `structure.sql`, so they hold the committed schema plus your
  migration. The *development* database is the wrong input: this GDK's was
  created on `master` before the branch was cut and carries migrations that
  do not exist here.

  With mise's `postgres` bin on `PATH` for a matching `pg_dump`:

  ```shell
  RAILS_ENV=test bin/rake db:migrate db:schema:dump
  git --no-pager diff --stat db/structure.sql
  ```

  If that is only your table, commit it. If it is hundreds of lines, **do not
  assume the test databases have drifted** — an earlier revision of this
  bullet said to rebuild them with `db:drop db:create db:schema:load`, and
  measured on 2026-09-25 that changes nothing. Postgres 17's `pg_dump` orders
  partitioned tables differently from the committed file, which is a pure
  block move: the same lines leave one place and arrive in another. Changing
  two columns of `oc_replicated_work_items` produced 878 changed lines, of
  which 6 were the change.

  Tell the two apart by the line sets rather than by reading the diff:

  ```shell
  git --no-pager diff -U0 db/structure.sql > /tmp/s.diff
  grep '^-' /tmp/s.diff | grep -v '^---' | sed 's/^-//' | sort > /tmp/removed
  grep '^+' /tmp/s.diff | grep -v '^+++' | sed 's/^+//' | sort > /tmp/added
  comm -3 /tmp/removed /tmp/added   # what actually changed, both directions
  ```

  If the only differences are yours, copy the dump aside, `git checkout --
  db/structure.sql`, apply those lines by hand, and confirm with
  `diff <(sort dump-copy.sql) <(sort db/structure.sql)` that both files hold
  the same lines. That keeps the reordering out of a file which conflicts on
  every upstream merge, and the sorted comparison is what makes the hand edit safe.

- **Two upstream guard specs cannot pass in this edition, and neither is
  about your table.** `spec/db/schema_spec.rb`'s jsonb-validator example fails
  for ~30 `ApplicationSetting` columns whose `JsonSchemaValidator` is declared
  in `ee/app/models/ee/application_setting.rb`, and `rake
  gitlab:permissions:validate` aborts on EE permission definition files. Both
  are EE code that never loads here. Check a failure names *your* table before
  chasing it.
- **The fork's schema stays out of upstream's tables, which lets upstream's
  own images migrate it.** Fork migrations create `oc_*` tables and move data;
  none adds a column to an upstream table. Keep it that way. Upstream
  migrations ignore the `oc_*` tables and Rails ignores the fork's extra
  `schema_migrations` rows, so upstream's CE images can carry a fork database
  through a required upgrade stop (`config/upgrade_path.yml`) before the fork
  image takes over. The 15.11 to 19.3 cutover went through upstream's stops
  that way. Two things couple them.

  The first is a shared migration version (see the bullet above). An upstream
  migration whose version the fork already used is skipped without a word.
  List the fork's versions that the target tag also has:

  ```shell
  git diff --name-only --diff-filter=A BASE_TAG HEAD -- db/migrate db/post_migrate |
    sed -E 's|.*/([0-9]{14})_.*|\1|' | while read -r v; do
      git ls-tree --name-only TO_TAG db/migrate/ db/post_migrate/ | grep "/${v}_"
    done
  ```

  On 2026-12-14 that found one, `20260828120000` (upstream 19.4 adds
  `vulnerability_exports.filters`), in 19.5.11, 19.6.4 and master. The fork's
  migration is now `20260828115947`, and where the table already exists it
  deletes the old row so upstream's runs. Releases before that know only the
  old version, so rolling back to one needs the row back first:
  `INSERT INTO schema_migrations (version) VALUES ('20260828120000')`.

  The second is the `oc_*` foreign keys, which reference the
  `id` of `users`, `organizations`, `projects`, `merge_requests`, `issues` and
  `environments`: an upstream migration that drops, renames or swaps one of
  those primary keys fails on them. Before using upstream images for a stop,
  list the upstream migrations in that range that rewrite a table and name a
  referenced one, then read them:

  ```shell
  tables=$(grep -A1 -E '^ALTER TABLE ONLY oc_[a-z_]+$' db/structure.sql |
    grep -oE 'REFERENCES [a-z_]+' | awk '{print $2}' | sort -u | paste -sd'|' -)
  for f in $(git diff --name-only --diff-filter=A FROM_TAG TO_TAG -- db/migrate db/post_migrate); do
    git show "TO_TAG:$f" | grep -qE 'swap|primary_key|drop_table|rename_table|partition' &&
      git show "TO_TAG:$f" | grep -qE "[:'\"]($tables)\b" && echo "$f"
  done
  ```

  On 2026-12-14, 19.3.10 to 19.5.11 (393 migrations) gave 12 files and none
  touched a referenced primary key: the `issues` ones swap six other columns to
  bigint, not `id`. While an upstream image runs, its Sidekiq has to
  finish the stop's batched background migrations, the fork's queued jobs and
  cron entries have no class to run (let them drain first), and the fork's
  event recording (blueprint deployments, cloudmap events) does not happen, so
  keep the site closed.

### Project templates

`OC::Gitlab::ProjectTemplate` replaces upstream's table rather than appending
to it, and `OC::Gitlab::SampleDataTemplate` empties the sample one, so the five
Unfurl templates are the whole picker. Upstream examples that name `rails` or
`sample` therefore carry an `# OC Change`.

`unfurl_dashboard` and `unfurl_testbed` are vendored archives, rebuilt from
`main` of their projects on unfurl.cloud by

```shell
bundle exec rake 'gitlab:oc:update_project_templates[unfurl_dashboard]'
```

which replaces the manual export in cloud-dev-ensemble's
`project-templates/README.md` and applies that README's two invariants
(visibility, `forward_deployment_enabled: false`) in code. The three blueprint
entries are links to their projects; their archives are carried over from the
15.11 fork and are not maintained by the task.

Template logos go under `oc/app/assets/images/illustrations/`, which
`oc/app/assets/config/oc_manifest.js` links for precompilation.

### Linting

Run RuboCop on every file you add or change before considering work done —
`oc/` is linted like the rest of the tree, and CI enforces it:

```shell
bundle exec rubocop path/to/file.rb path/to/other.rb
```

Existing files may already have offenses. Check against `git stash` before
assuming an offense is yours.

### Tests

**Consult `oc/spec/README.md`** for prerequisites and commands — notably that
`oc/spec` builds its own Gitaly and needs Go 1.25 or later on `PATH`.

**When porting a feature from 15.11, look for its existing specs before writing
new ones** — in the fork's `oc/spec` *and* `oc/spec/frontend`. RSpec files are
named after the class under test, so a new one collides with the old and you
notice; Jest files are named after behavior, so a fresh spec sits happily
beside the one you failed to bring across. Three were lost that way, all for
code that had been ported, including one for a file that had just been
rewritten. Jest specs reaching oc-pages need `oc-pages` in
`transformIgnoreNodeModules` (`jest.config.base.js`): the `oc/` tree gets there
through symlinks Jest resolves back into `node_modules`, and the failure reads
as `Cannot use import statement outside a module`.

**When a spec needs data that upstream GitLab creates, build it through
upstream's own service or builder, not by inserting model rows.** A row only
shows how upstream stored the data when the spec was written; when upstream
changes storage, the spec keeps passing against data production no longer
produces. Since GitLab 18.9, `Ci::CreatePipelineService` stores a pipeline's
variables as a pipeline artifact file, written by
`Gitlab::Ci::Pipeline::Build::PipelineVariablesArtifactBuilder`.
`Ci::Pipeline#variables` returns an Array of `Ci::PipelineVariableItem` read
from that file, and falls back to `Ci::PipelineVariable` rows
(`p_ci_pipeline_variables`) only for pipelines created before 18.9. The
blueprint deploy count (`OC::Environments::BlueprintDeployment.record_from`,
run by `Ci::RecordBlueprintDeploymentWorker`) called `find_by` on
`pipeline.variables`, and its specs inserted `Ci::PipelineVariable` rows. They
exercised the fallback and passed, while every real deployment raised
`NoMethodError` and nothing was counted. It went unnoticed for two months: the
error stayed inside Sidekiq, a count of zero looked plausible, and no e2e test
checked the count. Specs now build variables with
`PipelineVariablesArtifactBuilder.new(pipeline, attributes).run` followed by
`pipeline.save!`. Where possible, also check the result on the GDK after an e2e
run. The GDK's CI tables are in a separate database, `gitlabhq_development_ci`
(`gdk psql -d gitlabhq_development_ci`), so a query against the main database
finds no pipelines.

Where tests belong:

- `oc/spec/support/**` — helpers and shared examples, loaded by
  `oc/spec/spec_helper.rb` before upstream's own, so an
  `OC::SomeHelper` module is in place when upstream's `SomeHelper.prepend_mod`
  runs.
- `oc/spec/**` — RSpec for `oc/` code, mirroring the source layout. Runs in
  the `oc` stage of `.github/workflows/spec.yml` (see [CI](#ci)).
- `oc/spec/frontend/**` — Jest, discovered automatically
  (`jest.config.base.js`). Runs in the `jest` job of `.github/workflows/ci.yml`.
- Root `spec/**` — only when OneCommons behavior needs coverage beside the
  upstream implementation. Tag those examples `:onecommons`. The job that ran
  them in the 15.11 fork (`rspec-oc upstream specs`, an explicit file list in
  `.gitlab/ci/rails.gitlab-ci.yml` mirrored in `oc/spec/README.md`) has not
  been re-created in this port; add it with the first such file. Edits to an
  *untagged* upstream example (for instance adding an `# OC Change` entry to
  an existing expectation) need no list entry — the `upstream` stage runs the
  file if it covers code the fork edits (see [CI](#ci)).
- `qa/qa/specs/features/oc/**` — end-to-end, separate `qa/` bundle. Written
  with the `create(:project)` factories (`QA/FabricateUsage`) and a
  `feature_category`, not `product_group`. Run by `spec.yml`'s `qa` job, which
  runs the whole directory; ones that import from GitHub need the `:github` tag.
- **User docs live in `oc/doc/`**, mirroring `doc/`. `OC::HelpController`
  serves a page from there before `doc/`, so `help_page_path('user/x.md')`
  resolves; the `Gitlab/DocumentationLinks/Link` cop looks there too
  (`# OC Change` in `rubocop/cop/gitlab/documentation_links/link.rb`).
  markdownlint applies as to `doc/`: labeled fences, `Git` not `git`,
  headings one level at a time.

**`spec.yml` runs the upstream examples the fork affects.**
`oc/scripts/upstream_specs.rb` derives the list of upstream spec files from the
`# OC Change` markers, so the list follows the fork's edits. The `upstream`
stage runs them per push, and four slow files (`--heavy`) run nightly.
`oc/scripts/upstream_jest_specs.rb` does the same for Jest, for `ci.yml`'s
`jest` job; specs that import generated fixtures (`test_fixtures/`) need
`bin/rake frontend:fixtures` and are listed by `--unmapped` instead. A fork
change that breaks an upstream example therefore fails CI; fix the example with
an `# OC Change` comment explaining the fork's behavior, as was done for the
reserved `gitlab` group path and the zero project-limit message in
`spec/models/project_spec.rb`.

A survey on 2026-09-21 found fifteen, all of them upstream examples nothing had
run since the fork diverged. Fourteen are fixed; what is left is
`spec/views/notify/pipeline_fixed_email.html.haml_spec.rb`, which deadlocks on
`merge_request_commits_metadata` beside other suites and passes alone --
concurrency, not a fault.

Two causes, both worth recognising again:

- Six asserted copy that `OC::EmailsHelper` had already changed -- an override
  lands, the example covering it never runs, nobody hears about it. That is
  what this section is about.
- Nine failed with `have_link ... but there were no matches`, in
  `devise_mailer_spec` and `spec/mailers/members/`. Not the links: Sprockets
  appends a ~5 KB base64 source map to the compiled mailer stylesheet, the
  layout inlines it, and one line over RFC 5322's 998 characters makes Mail
  encode the whole HTML part quoted-printable -- so `href="..."` is assembled
  as `href=3D"..."`. `OC::ApplicationHelper#asset_to_string` strips the map.
  Worth remembering the shape: a body that provably contains what the example
  wants, while the assembled message does not.

### CI

CI is GitHub Actions on [`onecommons/gitlab-oc`](https://github.com/onecommons/gitlab-oc), in
`.github/workflows/`. `.gitlab/ci` is upstream's and unused.

- **Branches.** `main` is the default branch; work lands on `oc-patches` and
  `main` is fast-forwarded to it. `ci` runs on every push and pull request.
  `spec` runs on pushes to `main` and on pull requests, so push only
  `oc-patches`, start it by hand with `gh workflow run spec.yml --ref
  oc-patches`, and fast-forward and push `main` once green. `git push -o ci.skip` is GitLab-only
  and GitHub ignores it.
- **`ci.yml`** runs RuboCop on the Ruby files the push or PR changed, matching
  lefthook's rule that an offense is yours if you touched the file. Its
  `jest` job runs `oc/spec/frontend` and the upstream Jest specs for files
  the fork edits, on a plain runner with no GDK. A
  `yarn.lock changed?` job handles the frontend: when `yarn.lock` changed, it
  reads the `unfurl-gui` commit pinned for `oc-pages` and calls `e2e.yml` with
  that commit and the commit under test. Other pushes skip e2e.
- **`spec.yml`** runs one job per stage, in parallel, each in its own GDK
  container from the image:
  - `static`: `rake lint:static_verification`, which catches an `override`
    whose upstream method has gone — the first thing an upgrade breaks.
  - `fast`: the fast_spec_helper specs.
  - `oc`: `oc/spec`.
  - `upstream`: upstream specs covering files the fork edits.
  - `heavy`: four slow upstream files.
  - `qa`: a separate job, not a matrix entry, running the QA specs under
    `qa/qa/specs/features/oc` from the runner against a fully started GDK
    container. The GitHub import ones (`:github`) need a
    `QA_GITHUB_ACCESS_TOKEN` repo secret and are skipped with a notice
    without it; the job deletes the webhooks they leave on the fixture
    repository.

  A push or PR runs all but `heavy` (~30 min). The nightly schedule (03:41 UTC,
  on `main`) and manual runs add `heavy`. A manual run takes `-f only=heavy` or
  `only=oc,upstream` (comma-separated, no spaces) to run just those stages.
  Quarantined examples are skipped with `--tag ~quarantine`, as in upstream CI.
  The nightly skips itself when `main`'s commit and the image digest match the
  last passing nightly. The weekly image rebuild changes the digest, so it
  still runs at least weekly, and a failed nightly never counts as a match.
- **`spec.yml` starts only `postgresql redis rspack gitlab-topology-service`.**
  rspack because request specs read the asset manifest; the topology service
  because the GDK enables cells, and a spec that builds records while loading
  (`spec/policies/project_policy_spec.rb`) reaches it before spec_helper's
  stubs apply.
- **`gdk-image.yml`** builds `ghcr.io/onecommons/gitlab-oc/gdk` weekly
  (Sundays) and on demand, from the branch it runs on (or `-f ref=`).
  `-f rebuild_base=false` reuses `gdk:base`; the weekly build always does.
  `-f tag=X` pushes `gdk:X` on its own `gdk:base-X`, leaving `latest` and
  `base` to the default branch. The base is GDK's own
  GDK-in-a-Box recipe with its install script swapped for
  `oc/support/ci/install-config-gdk.sh`, so no layer holds GitLab EE code (the
  repo is public). `oc/support/ci/Dockerfile` then layers on:
  - hostname `gdk.test`, what a developer's GDK uses and unfurl-gui's cypress
    README assumes, with `gdk reconfigure` so nothing keeps the base's
    `gdk.local`. Never `localhost`, which flips the harness into standalone
    mode.
  - the container registry: GitLab offers registry token scopes only with it
    enabled, and the dashboard requests them for its deploy token.
  - the test Gitaly and Workhorse, prebuilt with `scripts/setup-test-env`,
    which saves ~7 min per spec job.

  Image layers keep anything a later layer deletes, so build leftovers (Go
  module and build caches, Gitaly's build cache and Git build trees,
  `tmp/run/gitaly-*`) are removed in the same `RUN` step that creates them. The
  image is ~6.9 GB compressed.
- **`e2e.yml`** runs unfurl-gui's cypress suite against the GDK image. Pushes
  do not trigger it on their own: run it by hand
  (`gh workflow run e2e --ref oc-patches -f unfurl_gui_ref=<sha>`) or call it
  (from `ci.yml`, or from unfurl-gui). The optional `ref` input is empty to
  test the image as built; when set, the GDK is first moved to that fork commit
  (checkout, `bundle install`, `yarn install`, `gettext:compile`, migrations;
  the GDK's rspack service compiles the frontend on start). Default specs:
  `aws__minecraft__minecraft` first, because each run signs up a new user whose
  dashboard is empty until something deploys and `route_smoke`/`light_mode`
  need its rows; then `route_smoke`, `light_mode`, `visit_cloudchart`,
  `smorgasbord`. Gotchas, each learned the hard way:
  - **Host networking** for the GDK, unfurl server and job containers, with
    `--add-host gdk.test:127.0.0.1`: the HTTP router binds `gdk.test`
    (loopback), which a published port cannot reach, and the GDK must reach the
    unfurl server on the runner's 8081.
  - **A runner per run.** Deploy specs wait for their pipeline's job to pass.
    The workflow creates an instance runner with
    `Ci::Runners::CreateRunnerService` inside the GDK, registers
    `gitlab/gitlab-runner` (version matching the server) with the Docker
    executor, and sets `DEPLOY_IMAGE` to the unfurl image under test — the same
    recipe as "A runner for deployment jobs" above. The token is minted per run
    so none lands in the public image.
  - **Placeholder cloud credentials** (unfurl-gui CI's own fake `AWS_*`, DNS
    zones and `testing-shared/fixtures/service-account.json`): the environment
    forms require them and `DRYRUN` never sends them anywhere.
  - Cypress prints a spec's results only when the spec ends, so a long spec
    looks like a hang in the Actions console. Logs (GDK, Rails, unfurl server,
    runner) upload as the `logs` artifact on failure or with
    `-f save_logs=true`; screenshots always.
