#!/usr/bin/env bash
# Verify a file, or an image digest, against LOCAL_CA provenance from GitLab.
# usage: verify_provenance.sh <gitlab-url> <project-path> <file|sha256:digest> [commit]
# The trust anchor is the project's CA, fetched over the GitLab URL given here.
# Public projects only: requests are anonymous. Needs cosign 3 and jq.
set -euo pipefail

[ $# -ge 3 ] || { sed -n '3p' "$0" >&2; exit 2; }
server=${1%/} project=$2 subject=$3 commit=${4:-}
api="$server/api/v4/projects/$(jq -rn --arg p "$project" '$p | @uri')/attestations"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAILED: $*" >&2; exit 1; }

case $subject in
  sha256:*) digest=${subject#sha256:} ;;
  *) digest=$(openssl dgst -sha256 -r "$subject" | cut -d' ' -f1) ;;
esac

iid=$(curl -fsS "$api/$digest" | jq -r '[.[] | select(.status == "success" and .signing_method == "local_ca")][0].iid // empty') ||
  fail "cannot look up attestations for $digest"
[ -n "$iid" ] || fail "no LOCAL_CA attestation for $digest in $project"
curl -fsSL "$api/$iid/download" -o "$tmp/bundle.json"

# Inactive CAs signed older attestations, so all of them are trusted.
curl -fsS "$api/signing_certificates?per_page=100" > "$tmp/cas.json"
fulcio=()
for i in $(jq -r 'keys[]' "$tmp/cas.json"); do
  jq -r ".[$i].certificate" "$tmp/cas.json" > "$tmp/ca$i.pem"
  fulcio+=(--fulcio "url=$server,certificate-chain=$tmp/ca$i.pem")
done
[ ${#fulcio[@]} -gt 0 ] || fail "$project has no signing certificates"
cosign trusted-root create "${fulcio[@]}" --no-default-fulcio --no-default-rekor \
  --no-default-ctfe --no-default-tsa --out "$tmp/root.json" 2> "$tmp/err" || fail "$(cat "$tmp/err")"

# LOCAL_CA uses no transparency log, certificate log or timestamp authority.
escaped=$(printf '%s' "$server/$project" | sed 's/[][\.*^$+?(){}|]/\\&/g')
cosign verify-blob-attestation --bundle "$tmp/bundle.json" --trusted-root "$tmp/root.json" \
  --type slsaprovenance1 --digest "$digest" --digestAlg sha256 \
  --certificate-oidc-issuer "$server" --certificate-identity-regexp "^$escaped//" \
  --insecure-ignore-sct --rekor-threshold 0 --timestamp-threshold 0 > "$tmp/err" 2>&1 ||
  fail "$(cat "$tmp/err")"

jq -r .dsseEnvelope.payload "$tmp/bundle.json" | openssl base64 -d -A > "$tmp/statement.json"
source=$(jq -r .predicate.buildDefinition.externalParameters.source "$tmp/statement.json")
built=$(jq -r '.predicate.buildDefinition.resolvedDependencies[] | .digest.gitCommit // empty' "$tmp/statement.json")
[ "$source" = "$server/$project" ] || fail "built from $source, not $server/$project"
[ -z "$commit" ] || [ "$built" = "$commit" ] || fail "built from commit $built, not $commit"

echo "VERIFIED sha256:$digest"
jq -r '"  project  \(.predicate.buildDefinition.externalParameters.source)
  commit   '"$built"'
  job      \(.predicate.buildDefinition.externalParameters.variables.CI_JOB_URL)
  finished \(.predicate.runDetails.metadata.finishedOn)"' "$tmp/statement.json"
