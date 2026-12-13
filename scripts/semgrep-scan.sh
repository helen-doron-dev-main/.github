#!/usr/bin/env bash
# Run Semgrep with the shared rule set (semgrep-configs.txt).
#
# Usage: semgrep-scan.sh <target-dir> <out-dir>
# Env:
#   EXTRA_CONFIGS      extra --config values, space separated (e.g. "p/nodejs p/typescript")
#   INCLUDE, EXCLUDE   glob patterns, comma or newline separated
#   BASELINE_COMMIT    report only findings new since this commit (must exist in the clone)
#   FAIL_ON_SEVERITY   ERROR | WARNING | INFO; exit 1 if findings at or above it exist
#
# Writes semgrep.json and semgrep.sarif to <out-dir> and prints one summary line.
# Exits nonzero on tool errors, and on findings only when FAIL_ON_SEVERITY is set.
set -euo pipefail

if [ "$#" -ne 2 ]; then
  echo "usage: $0 <target-dir> <out-dir>" >&2
  exit 64
fi

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
configs_file="$here/../semgrep-configs.txt"
target="$(cd "$1" && pwd)"
mkdir -p "$2"
out="$(cd "$2" && pwd)"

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

cd "$target"
semgrep scan "${args[@]}" \
  --json-output "$out/semgrep.json" \
  --sarif-output "$out/semgrep.sarif"

SEMGREP_JSON="$out/semgrep.json" python3 - <<'PY'
import json, os, sys

order = {"INFO": 0, "WARNING": 1, "ERROR": 2}
results = json.load(open(os.environ["SEMGREP_JSON"])).get("results", [])
counts = {s: 0 for s in order}
for r in results:
    sev = r.get("extra", {}).get("severity", "INFO")
    counts[sev] = counts.get(sev, 0) + 1

print(f"semgrep: total={len(results)} ERROR={counts['ERROR']} "
      f"WARNING={counts['WARNING']} INFO={counts['INFO']}")

summary = os.environ.get("GITHUB_STEP_SUMMARY")
if summary:
    with open(summary, "a") as f:
        f.write("| Severity | Count |\n|---|---|\n")
        for label, sev in (("High (ERROR)", "ERROR"), ("Medium (WARNING)", "WARNING"), ("Low (INFO)", "INFO")):
            f.write(f"| {label} | {counts[sev]} |\n")
        f.write(f"| Total | {len(results)} |\n")

gate = os.environ.get("FAIL_ON_SEVERITY", "")
if gate:
    if gate not in order:
        sys.exit(f"FAIL_ON_SEVERITY must be ERROR, WARNING or INFO, got {gate}")
    blocking = [r for r in results
                if order.get(r.get("extra", {}).get("severity", "INFO"), 0) >= order[gate]]
    if blocking:
        lines = [f"- {r['extra'].get('severity')} {r['check_id']} {r['path']}:{r['start']['line']}"
                 for r in blocking]
        print(f"semgrep: {len(blocking)} finding(s) at or above {gate} block this run:", file=sys.stderr)
        print("\n".join(lines), file=sys.stderr)
        if summary:
            with open(summary, "a") as f:
                f.write(f"\n### Blocking findings (>= {gate})\n\n" + "\n".join(lines) + "\n")
        sys.exit(1)
PY
