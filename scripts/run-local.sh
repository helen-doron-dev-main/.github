#!/usr/bin/env bash
# Run the shared SAST and DAST checks locally through Docker.
#
#   run-local.sh sast <path-to-repo> <out-dir>
#   run-local.sh zap-baseline <url> <out-dir>
#   run-local.sh zap-api <openapi-json-url-or-file> <out-dir>
#
# Exit codes match the reusable workflows: sast exits 1 on findings at or above
# FAIL_ON_SEVERITY (unset = report only) and 2 on a Semgrep or config error.
# zap-* exit 1 when a FAIL rule fires and ZAP_FAIL_ACTION=true, and nonzero on
# ZAP errors.
# localhost and 127.0.0.1 in URLs are rewritten to host.docker.internal.
# Env: EXTRA_CONFIGS, INCLUDE, EXCLUDE, FAIL_ON_SEVERITY, BASELINE_COMMIT (sast,
# which then runs on a writable mount, so pass a throwaway clone);
# ZAP_RULES_FILE (caller rules merged with the shared ones), ZAP_MAX_SCAN_MINUTES
# (active scan cap, default 30), ZAP_API_HOST (zap-api with a spec file: the URL
# the spec is pointed at, required).
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/.." && pwd)"

SEMGREP_IMAGE="semgrep/semgrep:$(tr -d '[:space:]' < "$root/SEMGREP_VERSION")"
ZAP_IMAGE="ghcr.io/zaproxy/zaproxy:stable"

usage() {
  sed -n '2,18p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2
  exit 64
}

[ "$#" -eq 3 ] || usage
mode="$1"; input="$2"
mkdir -p "$3"
out="$(cd "$3" && pwd)"
chmod a+rwx "$out"

rewrite_host() {
  echo "$1" | sed -E 's#(://)(localhost|127\.0\.0\.1)([:/]|$)#\1host.docker.internal\3#'
}

zap_summary() {
  local json="$1" label="$2"
  python3 - "$json" "$label" <<'PY'
import json, sys
path, label = sys.argv[1:3]
names = {"3": "High", "2": "Medium", "1": "Low", "0": "Info"}
counts = dict.fromkeys(names.values(), 0)
for site in json.load(open(path)).get("site", []):
    for alert in site.get("alerts", []):
        counts[names.get(str(alert.get("riskcode")), "Info")] += 1
print(f"{label}: total={sum(counts.values())} " + " ".join(f"{k}={v}" for k, v in counts.items()))
PY
}

# zap-*.py exit 1 (FAIL rule) and 2 (WARN) mean findings; anything else is a tool error.
run_zap() {
  local rc=0
  "$here/zap-rules.sh" "$root/.zap/rules.tsv" "${ZAP_RULES_FILE:-}" "$out/rules.tsv"
  rm -f "$out/report.json"
  docker run --rm --add-host=host.docker.internal:host-gateway \
    -v "$out:/zap/wrk:rw" "$@" -c rules.tsv -I -r report.html -J report.json || rc=$?
  if [ "$rc" -gt 2 ] || [ ! -s "$out/report.json" ]; then
    echo "ZAP TOOL ERROR: exit code $rc, report.json $( [ -s "$out/report.json" ] && echo present || echo missing)" >&2
    exit 3
  fi
  zap_rc="$rc"
}

zap_gate() {
  if [ "${ZAP_FAIL_ACTION:-}" = "true" ] && [ "$zap_rc" -eq 1 ]; then
    echo "ZAP: a rule set to FAIL fired" >&2
    exit 1
  fi
}

active_cap=(-z "-config scanner.maxScanDurationInMins=${ZAP_MAX_SCAN_MINUTES:-30}")

case "$mode" in
  sast)
    [ -d "$input" ] || { echo "not a directory: $input" >&2; exit 64; }
    repo="$(cd "$input" && pwd)"
    # Baselining checks the old commit out in place, so the mount must be writable.
    repo_mode=ro
    [ -n "${BASELINE_COMMIT:-}" ] && repo_mode=rw
    docker run --rm \
      -e EXTRA_CONFIGS="${EXTRA_CONFIGS:-}" -e INCLUDE="${INCLUDE:-}" -e EXCLUDE="${EXCLUDE:-}" \
      -e BASELINE_COMMIT="${BASELINE_COMMIT:-}" -e FAIL_ON_SEVERITY="${FAIL_ON_SEVERITY:-}" \
      -v "$repo:/src:$repo_mode" -v "$out:/out" \
      -v "$here/semgrep-scan.sh:/shared/scripts/semgrep-scan.sh:ro" \
      -v "$root/semgrep-configs.txt:/shared/semgrep-configs.txt:ro" \
      --entrypoint bash "$SEMGREP_IMAGE" /shared/scripts/semgrep-scan.sh /src /out
    ;;
  zap-baseline)
    run_zap "$ZAP_IMAGE" zap-baseline.py -t "$(rewrite_host "$input")"
    zap_summary "$out/report.json" "zap-baseline"
    zap_gate
    ;;
  zap-api)
    if [ -f "$input" ]; then
      [ -n "${ZAP_API_HOST:-}" ] || { echo "ZAP_API_HOST is required with a spec file" >&2; exit 64; }
      cp "$input" "$out/openapi.raw.json"
      api_host="$ZAP_API_HOST"
    else
      curl -fsSL -o "$out/openapi.raw.json" "$input"
      api_host="${ZAP_API_HOST:-$input}"
    fi
    api_host="$(rewrite_host "$api_host")"
    python3 "$here/zap-normalize-openapi.py" "$out/openapi.raw.json" "$out/openapi.json" "$api_host"
    origin="$(echo "$api_host" | sed -E 's#^([a-z]+://[^/]+).*#\1#')"
    run_zap "$ZAP_IMAGE" zap-api-scan.py -t /zap/wrk/openapi.json -f openapi -O "$origin" \
      "${active_cap[@]}"
    zap_summary "$out/report.json" "zap-api"
    zap_gate
    ;;
  *)
    usage
    ;;
esac
