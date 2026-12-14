#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Tests for scripts/smoke-test.sh, run in CI and locally (needs bash, curl,
# jq and python3; no Azure).
#
# Starts fake_site.py in each mode and checks that the smoke test passes on
# the good site and fails on every broken one. A smoke test that never fails
# is worse than none, so the failing cases matter most.
#
# Run from the repository root: scripts/tests/test-smoke-test.sh
# -----------------------------------------------------------------------------
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
port="${TEST_PORT:-8765}"
failures=0

# One fast round per case: the fake site is either right or wrong at once.
export SMOKE_ATTEMPTS=1 SMOKE_WAIT=0
unset GITHUB_STEP_SUMMARY

server_pid=""
stop_server() {
  if [ -n "$server_pid" ]; then
    kill "$server_pid" 2>/dev/null || true
    wait "$server_pid" 2>/dev/null || true
    server_pid=""
  fi
}
trap stop_server EXIT

# expect <pass|fail> <mode>
expect() {
  local want="$1" mode="$2" got
  python3 "$here/fake_site.py" "$port" "$mode" "$root/app" &
  server_pid=$!
  # Wait up to 5 seconds for the server to listen.
  for _ in $(seq 1 50); do
    curl --silent --output /dev/null "http://127.0.0.1:$port/" && break
    sleep 0.1
  done

  if "$root/scripts/smoke-test.sh" "http://127.0.0.1:$port" "$root/app/staticwebapp.config.json" >"$here/.last-output" 2>&1; then
    got=pass
  else
    got=fail
  fi
  stop_server

  if [ "$got" = "$want" ]; then
    echo "ok   $mode: smoke test ${got}ed as expected"
  else
    echo "FAIL $mode: expected the smoke test to $want, it ${got}ed. Output:"
    sed 's/^/     /' "$here/.last-output"
    failures=$((failures + 1))
  fi
  rm -f "$here/.last-output"
}

expect pass good
expect pass duplicate
expect fail missing-header
expect fail wrong-value
expect fail default-404

# Nothing listening at all (site down): must fail, not hang or pass.
if "$root/scripts/smoke-test.sh" "http://127.0.0.1:$port" "$root/app/staticwebapp.config.json" >/dev/null 2>&1; then
  echo "FAIL site down: smoke test passed with nothing listening"
  failures=$((failures + 1))
else
  echo "ok   site down: smoke test failed as expected"
fi

# Usage errors exit 2.
set +e
"$root/scripts/smoke-test.sh" >/dev/null 2>&1
code=$?
set -e
if [ "$code" -eq 2 ]; then
  echo "ok   no URL: exit code 2"
else
  echo "FAIL no URL: expected exit code 2, got $code"
  failures=$((failures + 1))
fi

if [ "$failures" -gt 0 ]; then
  echo "$failures smoke test case(s) failed" >&2
  exit 1
fi
echo "All smoke test cases passed."
