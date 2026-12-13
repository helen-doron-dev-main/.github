#!/usr/bin/env bash
# Run the shared SAST and DAST checks locally through Docker.
#
#   run-local.sh sast <path-to-repo> <out-dir>
#   run-local.sh zap-baseline <url> <out-dir>
#   run-local.sh zap-api <openapi-url-or-file> <out-dir>
#
# Report mode: exits nonzero on tool errors only, never on findings.
# With FAIL_ON_SEVERITY (sast) or ZAP_FAIL_ACTION=true (zap-*) it also exits 1
# on findings, as the reusable workflows do.
# localhost and 127.0.0.1 in URLs are rewritten to host.docker.internal.
# Env: EXTRA_CONFIGS, INCLUDE, EXCLUDE, FAIL_ON_SEVERITY, BASELINE_COMMIT (sast,
# which then runs on a writable mount, so pass a throwaway clone);
# ZAP_API_HOST (zap-api with a spec file, overrides the host written in the spec).
set -euo pipefail

SEMGREP_IMAGE="semgrep/semgrep"
ZAP_IMAGE="ghcr.io/zaproxy/zaproxy:stable"

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/.." && pwd)"

usage() {
  sed -n '2,15p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//' >&2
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

# zap-*.py exit 1 (fail) and 2 (warn) mean findings; anything else is a tool error.
run_zap() {
  local rc=0
  docker run --rm --add-host=host.docker.internal:host-gateway \
    -v "$out:/zap/wrk:rw" -v "$root/.zap/rules.tsv:/zap/rules.tsv:ro" "$@" || rc=$?
  if [ "$rc" -gt 2 ]; then
    echo "ZAP failed with exit code $rc" >&2
    exit "$rc"
  fi
  zap_rc="$rc"
}

zap_gate() {
  if [ "${ZAP_FAIL_ACTION:-}" = "true" ] && [ "$zap_rc" -eq 1 ]; then
    echo "ZAP: a rule set to FAIL fired" >&2
    exit 1
  fi
}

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
    target="$(rewrite_host "$input")"
    run_zap "$ZAP_IMAGE" zap-baseline.py -t "$target" -c /zap/rules.tsv -I \
      -r report.html -J report.json
    zap_summary "$out/report.json" "zap-baseline"
    zap_gate
    ;;
  zap-api)
    extra=()
    mounts=()
    if [ -f "$input" ]; then
      spec_dir="$(cd "$(dirname "$input")" && pwd)"
      mounts=(-v "$spec_dir:/zap/spec:ro")
      target="/zap/spec/$(basename "$input")"
      [ -n "${ZAP_API_HOST:-}" ] && extra=(-O "$(rewrite_host "$ZAP_API_HOST")")
    else
      target="$(rewrite_host "$input")"
    fi
    run_zap "${mounts[@]+"${mounts[@]}"}" "$ZAP_IMAGE" zap-api-scan.py -t "$target" -f openapi \
      -c /zap/rules.tsv -I -r report.html -J report.json "${extra[@]+"${extra[@]}"}"
    zap_summary "$out/report.json" "zap-api"
    zap_gate
    ;;
  *)
    usage
    ;;
esac
