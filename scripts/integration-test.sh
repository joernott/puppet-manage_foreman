#!/bin/sh
# Integration test: applies the manifests in spec/integration/manifests with a
# real OpenVox agent against Foreman in containers (PostgreSQL, Foreman with
# the plugins of spec/integration/foreman/Dockerfile, and a fake smart proxy).
#
# Each manifest is applied twice: the first run must change something
# (exit code 2), the second must change nothing (exit code 0). After each
# manifest, spec/integration/checks/<manifest>.sh runs (if present) to verify
# the Foreman state through the API.
#
# Usage: scripts/integration-test.sh [foreman-version] [openvox-major]
# Defaults: 3.19.1 and 8. Requires Docker; uses host port 13000.
#   KEEP=1   keep the containers running afterwards (to inspect them)
#   REUSE=1  reuse running containers instead of starting a fresh Foreman
#   ONLY=x   only apply the manifests whose names start with x
set -eu

FOREMAN_VERSION=${1:-3.19.1}
OPENVOX=${2:-8}
cd "$(dirname "$0")/.."
MODULE_DIR=$PWD

NETWORK=mf-it
DB=mf-db
FOREMAN=mf-foreman
PROXY=mf-proxy
PORT=13000
FOREMAN_IMAGE=manage-foreman-it:$FOREMAN_VERSION
AGENT_IMAGE=manage-foreman-agent:$OPENVOX
ADMIN_PASSWORD=changeme
export ADMIN_PASSWORD

# Plugin versions that match the Foreman version (name:version, with the
# dependencies the image does not have).
case "$FOREMAN_VERSION" in
  3.19.*) PLUGINS="foreman_puppet:10.1.3 foreman_discovery:26.2.0 rchardet:1.10.2 process_executer:1.1.2 git:1.19.1 diffy:3.4.3 foreman_templates:11.0.4 foreman_webhooks:5.1.0" ;;
  5.0.*) PLUGINS="foreman_puppet:11.3.0 foreman_discovery:26.2.0 rchardet:1.10.2 process_executer:1.1.2 git:1.19.1 diffy:3.4.3 foreman_templates:11.0.4 foreman_webhooks:6.0.1" ;;
  *) echo "no plugin versions known for Foreman $FOREMAN_VERSION" >&2; exit 1 ;;
esac

log() { printf '\n=== %s\n' "$*"; }

cleanup() {
  docker rm -f "$PROXY" "$FOREMAN" "$DB" >/dev/null 2>&1 || true
  docker network rm "$NETWORK" >/dev/null 2>&1 || true
}

running() {
  [ "$(docker inspect -f '{{.State.Running}}' "$1" 2>/dev/null)" = true ]
}

if [ "${KEEP:-}" != 1 ]; then
  trap cleanup EXIT INT TERM
fi

log "Building images (Foreman $FOREMAN_VERSION, OpenVox $OPENVOX)"
docker build -q --build-arg "FOREMAN_VERSION=$FOREMAN_VERSION" --build-arg "PLUGINS=$PLUGINS" \
  -t "$FOREMAN_IMAGE" spec/integration/foreman >/dev/null
docker build -q --build-arg "OPENVOX=$OPENVOX" -t "$AGENT_IMAGE" spec/integration/agent >/dev/null

if [ "${REUSE:-}" = 1 ] && running "$FOREMAN" && running "$DB"; then
  log "Reusing the running Foreman"
  docker rm -f "$PROXY" >/dev/null 2>&1 || true
else
  log "Starting PostgreSQL and Foreman"
  cleanup
  docker network create "$NETWORK" >/dev/null
  docker run -d --name "$DB" --network "$NETWORK" \
    -e POSTGRES_USER=foreman -e POSTGRES_PASSWORD=foreman -e POSTGRES_DB=foreman \
    postgres:17-alpine >/dev/null
  docker run -d --name "$FOREMAN" --network "$NETWORK" -p "127.0.0.1:$PORT:3000" \
    -e DATABASE_URL=postgres://foreman:foreman@$DB/foreman \
    "$FOREMAN_IMAGE" >/dev/null
fi

docker run -d --name "$PROXY" --network "$NETWORK" -v "$MODULE_DIR/spec/integration:/it:ro" \
  ruby:3.2 ruby /it/fake_proxy.rb 8000 >/dev/null

printf 'waiting for Foreman'
i=0
until [ "$(curl -s -o /dev/null -w '%{http_code}' -u "admin:$ADMIN_PASSWORD" "http://127.0.0.1:$PORT/api/status")" = 200 ]; do
  i=$((i + 1))
  if [ "$i" -gt 150 ]; then
    docker logs --tail 80 "$FOREMAN"
    echo "Foreman did not become ready" >&2
    exit 1
  fi
  printf '.'
  sleep 4
done
echo " ready"

log "Running manifests"
set +e
docker run --rm --network host \
  -e ADMIN_PASSWORD -e "FOREMAN_PORT=$PORT" -e "ONLY=${ONLY:-}" \
  -e "FACTER_foreman_major=${FOREMAN_VERSION%%.*}" \
  -v "$MODULE_DIR:/etc/puppetlabs/code/environments/production/modules/manage_foreman:ro" \
  "$AGENT_IMAGE" sh /etc/puppetlabs/code/environments/production/modules/manage_foreman/spec/integration/run.sh
code=$?
set -e
if [ "$code" -ne 0 ]; then
  log "Fake smart proxy log"
  docker logs --tail 40 "$PROXY" 2>&1
  exit "$code"
fi

log "Integration test passed (Foreman $FOREMAN_VERSION, OpenVox $OPENVOX)"
