#!/bin/sh
# Runs inside the agent container, see scripts/integration-test.sh.
set -eu

MODULE=/etc/puppetlabs/code/environments/production/modules/manage_foreman
DIR=$MODULE/spec/integration
RUBY=/opt/puppetlabs/puppet/bin/ruby
BASE=http://127.0.0.1:${FOREMAN_PORT:-13000}
export MODULE

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

# api PATH [SEARCH]: GET /api/PATH as admin, optionally with a search
api() {
  if [ $# -gt 1 ]; then
    curl -sfG -u "admin:$ADMIN_PASSWORD" -H 'Accept: application/json' --data-urlencode "search=$2" \
      --data-urlencode per_page=1000 "$BASE/api/$1"
  else
    curl -sf -u "admin:$ADMIN_PASSWORD" -H 'Accept: application/json' "$BASE/api/$1"
  fi
}

# check PATH SEARCH EXPR: a Ruby expression on the response `d` must be true;
# `r` is the first result of an index.
check() {
  api "$1" "$2" | "$RUBY" -rjson -e '
    d = JSON.parse(STDIN.read)
    r = d.is_a?(Hash) && d["results"].is_a?(Array) ? d["results"].first : nil
    ok = eval(ARGV[0])
    warn "  #{ok ? "ok" : "NOT OK"}: #{ARGV[1]} #{ARGV[2]}: #{ARGV[0]}"
    exit(ok ? 0 : 1)
  ' "$3" "$1" "$2" || fail "$1 ($2): $3"
}

# show RESOURCE SEARCH EXPR: like check, on the full object (show) of the
# first search result; the object is `d`.
show() {
  id=$(api "$1" "$2" | "$RUBY" -rjson -e 'r = JSON.parse(STDIN.read)["results"].first; puts r ? r["id"] : ""')
  [ -n "$id" ] || fail "$1 ($2) not found"
  api "$1/$id" | "$RUBY" -rjson -e '
    d = JSON.parse(STDIN.read)
    ok = eval(ARGV[0])
    warn "  #{ok ? "ok" : "NOT OK"}: #{ARGV[1]} #{ARGV[2]}: #{ARGV[0]}"
    exit(ok ? 0 : 1)
  ' "$3" "$1" "$2" || fail "$1 ($2): $3"
}

for source in "$DIR"/manifests/*.pp; do
  name=$(basename "$source" .pp)
  case "$name" in "${ONLY:-}"*) ;; *) continue ;; esac
  # Every manifest declares the class with the same parameters (common.pp).
  manifest=/tmp/$name.pp
  cat "$DIR/common.pp" "$source" > "$manifest"
  echo
  echo "--- $name: first run (expect changes)"
  set +e
  puppet apply --detailed-exitcodes --color=false "$manifest"
  code=$?
  set -e
  [ "$code" -eq 2 ] || fail "$name: first run exited with $code, expected 2"

  echo "--- $name: second run (expect no changes)"
  set +e
  puppet apply --detailed-exitcodes --color=false "$manifest"
  code=$?
  set -e
  [ "$code" -eq 0 ] || fail "$name: second run exited with $code, expected 0 (not idempotent)"

  if [ -f "$DIR/checks/$name.sh" ]; then
    echo "--- $name: checks"
    . "$DIR/checks/$name.sh"
  fi

  # puppet resource must list what 40_update left behind (90_remove deletes it)
  if [ "$name" = 40_update ]; then
    echo "--- puppet resource lists objects"
    puppet resource foremanapi_hostgroup --color=false > /tmp/hostgroups.txt || fail "puppet resource foremanapi_hostgroup failed"
    grep -q "foremanapi_hostgroup { '\[default\] Base':" /tmp/hostgroups.txt || fail "puppet resource does not list the host group Base"
  fi
done

echo
echo "All manifests converged and are idempotent."
