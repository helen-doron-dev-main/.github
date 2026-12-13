#!/usr/bin/env bash
# Run Semgrep with the shared rule set (semgrep-configs.txt).
#
# Usage: semgrep-scan.sh <target-dir> <out-dir>
# Env:
#   EXTRA_CONFIGS      extra --config values, space separated (e.g. "p/nodejs p/typescript")
#   INCLUDE, EXCLUDE   glob patterns, comma or newline separated
#   BASELINE_COMMIT    report only findings new since this commit (must exist in the clone)
#   FAIL_ON_SEVERITY   ERROR | WARNING | INFO; findings at or above it block. Empty = report only.
#
# Writes semgrep.json and semgrep.sarif to <out-dir>, prints one summary line,
# and appends status, blocking_count, total_count and summary to $GITHUB_OUTPUT
# when it is set.
# Exit codes: 0 no blocking findings, 1 blocking findings, 2 Semgrep or config error.
set -euo pipefail

if [ "$#" -ne 2 ]; then
  echo "usage: $0 <target-dir> <out-dir>" >&2
  exit 2
fi

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
configs_file="$here/../semgrep-configs.txt"
target="$(cd "$1" && pwd)"
mkdir -p "$2"
out="$(cd "$2" && pwd)"

tool_error() {
  echo "semgrep: TOOL ERROR: $1" >&2
  if [ -n "${GITHUB_OUTPUT:-}" ]; then
    {
      echo "status=tool_error"
      echo "blocking_count="
      echo "total_count="
      echo "summary=TOOL_ERROR"
    } >> "$GITHUB_OUTPUT"
  fi
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    printf '\n### Semgrep tool error\n\nThe scan did not complete, so findings are unknown and the gate fails closed.\n\nError: %s\n' "$1" >> "$GITHUB_STEP_SUMMARY"
  fi
  exit 2
}

case "${FAIL_ON_SEVERITY:-}" in
  ''|ERROR|WARNING|INFO) ;;
  *) tool_error "FAIL_ON_SEVERITY must be empty, ERROR, WARNING or INFO, got '${FAIL_ON_SEVERITY}'" ;;
esac

args=()
while IFS= read -r line; do
  line="${line%%#*}"
  line="$(echo "$line" | xargs)"
  [ -n "$line" ] && args+=(--config "$line")
done < "$configs_file"

for c in ${EXTRA_CONFIGS:-}; do
  args+=(--config "$c")
done

add_patterns() {
  local flag="$1" list="$2" p
  local IFS=$'\n,'
  for p in $list; do
    p="$(echo "$p" | xargs)"
    [ -n "$p" ] && args+=("$flag" "$p")
  done
  return 0
}
add_patterns --include "${INCLUDE:-}"
add_patterns --exclude "${EXCLUDE:-}"

if [ -n "${BASELINE_COMMIT:-}" ]; then
  git config --global --add safe.directory "$target" 2>/dev/null || true
  args+=(--baseline-commit "$BASELINE_COMMIT")
fi

rm -f "$out/semgrep.json" "$out/semgrep.sarif"
cd "$target"
rc=0
semgrep scan --metrics=off --disable-version-check "${args[@]}" \
  --json-output "$out/semgrep.json" \
  --sarif-output "$out/semgrep.sarif" || rc=$?
[ "$rc" -eq 0 ] || tool_error "semgrep exited with code $rc"
[ -s "$out/semgrep.json" ] || tool_error "semgrep wrote no JSON report"

rc=0
SEMGREP_JSON="$out/semgrep.json" python3 - <<'PY' || rc=$?
import json, os, sys

# Semgrep 1.18x reports CRITICAL/HIGH/MEDIUM/LOW for some rules besides the
# legacy ERROR/WARNING/INFO. Anything unrecognised counts as ERROR.
SEVERITY = {"CRITICAL": "ERROR", "HIGH": "ERROR", "ERROR": "ERROR",
            "MEDIUM": "WARNING", "WARNING": "WARNING",
            "LOW": "INFO", "INFO": "INFO"}
RANK = {"INFO": 0, "WARNING": 1, "ERROR": 2}

try:
    results = json.load(open(os.environ["SEMGREP_JSON"]))["results"]
except (OSError, ValueError, KeyError) as e:
    print(f"semgrep: TOOL ERROR: unreadable JSON report: {e}", file=sys.stderr)
    sys.exit(2)

def level(r):
    return SEVERITY.get(str(r.get("extra", {}).get("severity", "")).upper(), "ERROR")

counts = dict.fromkeys(RANK, 0)
for r in results:
    counts[level(r)] += 1

gate = os.environ.get("FAIL_ON_SEVERITY", "")
blocking = [r for r in results if gate and RANK[level(r)] >= RANK[gate]]
summary_line = " ".join(f"{s}={counts[s]}" for s in ("ERROR", "WARNING", "INFO"))
status = "findings" if blocking else "pass"
print(f"semgrep: total={len(results)} {summary_line} blocking={len(blocking)}"
      f" gate={gate or 'report-only'}")

if os.environ.get("GITHUB_OUTPUT"):
    with open(os.environ["GITHUB_OUTPUT"], "a") as f:
        f.write(f"status={status}\nblocking_count={len(blocking)}\n"
                f"total_count={len(results)}\nsummary={summary_line}\n")

lines = [f"- {level(r)} ({r['extra'].get('severity')}) {r['check_id']} "
         f"{r['path']}:{r['start']['line']}" for r in blocking]
if blocking:
    print(f"semgrep: {len(blocking)} finding(s) at or above {gate} block this run:",
          file=sys.stderr)
    print("\n".join(lines), file=sys.stderr)

step_summary = os.environ.get("GITHUB_STEP_SUMMARY")
if step_summary:
    with open(step_summary, "a") as f:
        f.write("| Severity | Count |\n|---|---|\n")
        for label, sev in (("High (ERROR)", "ERROR"), ("Medium (WARNING)", "WARNING"),
                           ("Low (INFO)", "INFO")):
            f.write(f"| {label} | {counts[sev]} |\n")
        f.write(f"| Total | {len(results)} |\n")
        if blocking:
            f.write(f"\n### Blocking findings (>= {gate})\n\n" + "\n".join(lines) + "\n")
        elif gate:
            f.write(f"\nNo findings at or above {gate}.\n")
        else:
            f.write("\nReport only: fail_on_severity is not set.\n")

# 3, not 1, so an uncaught exception (exit 1) is not mistaken for findings.
sys.exit(3 if blocking else 0)
PY
case "$rc" in
  0) exit 0 ;;
  3) exit 1 ;;
  *) tool_error "could not summarise the Semgrep report (exit $rc)" ;;
esac
