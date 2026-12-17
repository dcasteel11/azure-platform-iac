#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Smoke test for the Static Web App after a deploy.
#
# Usage: scripts/smoke-test.sh <site-url> [path-to-staticwebapp.config.json]
#
# Checks, against the live site:
#   1. The home page answers 200.
#   2. Every header in "globalHeaders" of staticwebapp.config.json is present
#      with exactly the configured value. The config file is the single source
#      of truth, so a header added there is tested with no change here.
#   3. A page that does not exist answers 404 with our custom 404 page
#      (the "responseOverrides" rewrite), not the platform default.
#   4. Plain http:// redirects to https:// (only for https:// URLs; skipped
#      for a local http:// test server).
#
# A fresh upload can take a short while to reach every edge node, so a failed
# round is retried. Tune with SMOKE_ATTEMPTS (default 8) and SMOKE_WAIT
# (seconds between rounds, default 15).
#
# Exit code 0 = all checks passed, 1 = a check failed, 2 = usage error.
# When GITHUB_STEP_SUMMARY is set (in GitHub Actions), a result table is
# written to the run page.
# -----------------------------------------------------------------------------
set -euo pipefail

url="${1:-}"
config="${2:-app/staticwebapp.config.json}"
attempts="${SMOKE_ATTEMPTS:-8}"
wait_seconds="${SMOKE_WAIT:-15}"

if [ -z "$url" ]; then
  echo "usage: $0 <site-url> [staticwebapp.config.json]" >&2
  exit 2
fi
if [ ! -f "$config" ]; then
  echo "config file not found: $config" >&2
  exit 2
fi
if ! jq -e 'has("globalHeaders")' "$config" >/dev/null 2>&1; then
  echo "$config is not valid JSON or has no globalHeaders" >&2
  exit 2
fi
url="${url%/}" # drop a trailing slash so "$url/path" has exactly one

# A text marker that only our 404.html contains. If the platform default 404
# page is served instead, this text is missing.
not_found_marker="<title>Not found</title>"

workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT

# Results of the current round, one "PASS|FAIL<tab>check<tab>detail" per line.
results="$workdir/results.tsv"

record() {
  printf '%s\t%s\t%s\n' "$1" "$2" "$3" >>"$results"
  printf '%-4s %s: %s\n' "$1" "$2" "$3"
}

# Prints every value of header $1 in the saved response headers, one per line,
# without the trailing carriage return. Header names are case-insensitive in
# HTTP, so the match is too. With redirects followed, only the last response
# counts. A header can be sent more than once, so all values are printed.
header_values() {
  awk -v name="$1" '
    BEGIN { name = tolower(name) }
    /^HTTP\// { n = 0 }
    {
      sub(/\r$/, "")
      i = index($0, ":")
      if (i > 0 && tolower(substr($0, 1, i - 1)) == name) {
        v = substr($0, i + 1)
        sub(/^[ \t]+/, "", v)
        sub(/[ \t]+$/, "", v)
        values[++n] = v
      }
    }
    END { for (j = 1; j <= n; j++) print values[j] }
  ' "$workdir/home.headers"
}

run_checks() {
  : >"$results"
  : >"$workdir/home.headers"
  : >"$workdir/http.headers"
  : >"$workdir/missing.body"

  # 1. Home page. --max-time keeps a hung edge node from stalling the job.
  # On a connection error curl still prints 000 as the status, and "|| true"
  # keeps set -e from ending the script so the round is recorded and retried.
  local status
  status="$(curl --silent --show-error --max-time 20 --location \
    --dump-header "$workdir/home.headers" --output /dev/null \
    --write-out '%{http_code}' "$url/")" || true
  if [ "$status" = "200" ]; then
    record PASS "home page" "HTTP $status"
  else
    record FAIL "home page" "expected HTTP 200, got $status"
  fi

  # 2. Security headers, read from the config. jq -r prints name<TAB>value.
  local name expected actual
  while IFS=$'\t' read -r name expected; do
    actual="$(header_values "$name")"
    if [ -z "$actual" ]; then
      record FAIL "header $name" "missing"
    elif printf '%s\n' "$actual" | grep -qxF -- "$expected"; then
      record PASS "header $name" "matches config"
    else
      record FAIL "header $name" "expected '$expected', got '$(printf '%s' "$actual" | paste -sd ';' -)'"
    fi
  done < <(jq -r '.globalHeaders // {} | to_entries[] | "\(.key)\t\(.value)"' "$config")

  # 3. Custom 404. A random path so no cache can answer with an old page.
  local missing_path="/smoke-test-missing-$RANDOM$RANDOM"
  status="$(curl --silent --show-error --max-time 20 \
    --output "$workdir/missing.body" --write-out '%{http_code}' \
    "$url$missing_path")" || true
  if [ "$status" != "404" ]; then
    record FAIL "custom 404" "expected HTTP 404, got $status"
  elif grep -qF "$not_found_marker" "$workdir/missing.body"; then
    record PASS "custom 404" "HTTP 404 with app/404.html"
  else
    record FAIL "custom 404" "HTTP 404 but not app/404.html (responseOverrides not applied)"
  fi

  # 4. HTTP to HTTPS redirect. No --location here: we want the redirect itself.
  case "$url" in
    https://*)
      local http_url="http://${url#https://}/" location
      status="$(curl --silent --show-error --max-time 20 \
        --dump-header "$workdir/http.headers" --output /dev/null \
        --write-out '%{http_code}' "$http_url")" || true
      location="$(awk 'tolower($1) == "location:" { sub(/\r$/, "", $2); print $2 }' "$workdir/http.headers")"
      case "$status:$location" in
        30[1278]:https://*) record PASS "https redirect" "HTTP $status to $location" ;;
        *) record FAIL "https redirect" "expected 301/302/307/308 to https://, got HTTP $status '${location}'" ;;
      esac
      ;;
    *)
      record PASS "https redirect" "skipped (site URL is not https)"
      ;;
  esac

  ! grep -q '^FAIL' "$results"
}

write_summary() {
  [ -n "${GITHUB_STEP_SUMMARY:-}" ] || return 0
  {
    echo "## Smoke test: $url"
    echo
    echo "| Result | Check | Detail |"
    echo "| --- | --- | --- |"
    # Escape | so a header value cannot break the table.
    sed 's/|/\\|/g; s/\t/ | /g; s/^/| /; s/$/ |/' "$results"
  } >>"$GITHUB_STEP_SUMMARY"
}

for round in $(seq 1 "$attempts"); do
  echo "--- round $round of $attempts: $url"
  if run_checks; then
    write_summary
    echo "All smoke checks passed."
    exit 0
  fi
  if [ "$round" -lt "$attempts" ]; then
    echo "Some checks failed, retrying in ${wait_seconds}s (a new upload can take a moment to reach every edge)."
    sleep "$wait_seconds"
  fi
done

write_summary
echo "Smoke test failed after $attempts rounds." >&2
exit 1
