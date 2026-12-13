#!/usr/bin/env bash
# Build the ZAP rules file for a scan.
#
# Usage: zap-rules.sh <shared-rules.tsv> <caller-rules.tsv or ''> <out.tsv>
#
# With no caller file the shared file is used as is. With one, the caller's
# rows are kept and the shared rows for the alerts in REQUIRED_IGNORE replace
# any caller row for the same id: 40026 (DOM XSS) launches a browser and
# crashes API scans, 90022 (Application Error Disclosure) fires on every
# JSON error body.
set -euo pipefail

REQUIRED_IGNORE="40026 90022"

if [ "$#" -ne 3 ]; then
  echo "usage: $0 <shared-rules.tsv> <caller-rules.tsv or ''> <out.tsv>" >&2
  exit 2
fi
shared="$1" caller="$2" out="$3"

if [ -z "$caller" ]; then
  cp "$shared" "$out"
  exit 0
fi
[ -f "$caller" ] || { echo "rules file not found: $caller" >&2; exit 2; }

awk -F '\t' -v ids="$REQUIRED_IGNORE" '
  BEGIN { n = split(ids, a, " "); for (i = 1; i <= n; i++) req[a[i]] = 1 }
  FNR == NR { if (($1 in req) && $2 == "IGNORE") shared[$1] = $0; next }
  !($1 in req) { print }
  END {
    for (id in req) {
      if (!(id in shared)) { print "shared rules file has no IGNORE row for " id > "/dev/stderr"; exit 2 }
      print shared[id]
    }
  }
' "$shared" "$caller" > "$out"
