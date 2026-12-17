#!/usr/bin/env bash
# Samples an app's CPU time from /proc so a work-per-second change can be
# compared before/after on the same device and the same scenario.
#
#   scripts/measure_cpu.sh <label> [interval_seconds] [package] [duration_seconds]
#
# Reads the process-wide utime+stime from /proc/<pid>/stat once per interval and
# reports the mean share of ONE core over the run, plus the threads that spent
# it. That per-thread split is the point: Dart UI work lands on `1.ui`, Flutter
# raster on `1.raster`, and MapLibre's own style parsing and symbol work on the
# main thread named after the package.
#
# USER_HZ is 100 on Android, so one jiffy is 10 ms.
set -uo pipefail

LABEL=${1:?usage: measure_cpu.sh <label> [interval_seconds] [package] [duration_seconds]}
INTERVAL=${2:-5}
PKG=${3:-com.example.trabcdefg}
DURATION=${4:-60}

ADB=${ADB:-adb}
if ! command -v "$ADB" >/dev/null 2>&1; then
  ADB="$HOME/Library/Android/sdk/platform-tools/adb"
fi
if ! "$ADB" get-state >/dev/null 2>&1; then
  echo "no device: $ADB get-state failed" >&2
  exit 1
fi

OUT_DIR=build/cpu
mkdir -p "$OUT_DIR"
OUT="$OUT_DIR/$LABEL-$(date +%Y%m%d-%H%M%S).csv"
printf 'elapsed_s,utime_jiffies,stime_jiffies,total_jiffies\n' > "$OUT"

# One line per thread: "<tid> <comm> <utime> <stime>". comm is read as the text
# between the parentheses of /proc/<tid>/stat, spaces turned into underscores.
threads() {
  "$ADB" shell "for f in /proc/$1/task/*/stat; do
    t=\${f%/stat}; t=\${t##*/}
    awk -v t=\$t '{n=split(\$0,a,\"(\"); c=a[n]; sub(/\\).*\$/, \"\", c); gsub(/ /, \"_\", c); print t, c, \$14, \$15}' \$f 2>/dev/null
  done"
}

read_proc() {
  "$ADB" shell "awk '{print \$14, \$15}' /proc/$1/stat 2>/dev/null"
}

PID=$("$ADB" shell pidof "$PKG" 2>/dev/null | tr -d '\r')
if [ -z "$PID" ]; then
  echo "no running process for $PKG: launch it first" >&2
  exit 1
fi

echo "sampling $PKG (pid $PID) every ${INTERVAL}s for ${DURATION}s -> $OUT"
BEFORE="$OUT_DIR/.threads-before-$$.txt"
AFTER="$OUT_DIR/.threads-after-$$.txt"
threads "$PID" > "$BEFORE"

START=$(date +%s)
while true; do
  NOW=$(date +%s)
  if [ "$((NOW - START))" -ge "$DURATION" ]; then
    break
  fi
  UP=$(read_proc "$PID")
  [ -n "$UP" ] || { echo "process $PID went away"; break; }
  printf '%s,%s,%s,%s\n' "$((NOW - START))" $(echo "$UP" | tr ' ' ',') "$(echo "$UP" | awk '{print $1 + $2}')" >> "$OUT"
  echo "  $((NOW - START))s  total_jiffies=$(echo "$UP" | awk '{print $1 + $2}')"
  sleep "$INTERVAL"
done
threads "$PID" > "$AFTER"

SPAN=$(awk -F, 'NR == 2 { first = $4; fs = $1 } NR > 1 { last = $4; ls = $1; n++ } END { if (n < 2) exit; printf "%d %d", ls - fs, (last - first) / 100 }' "$OUT")
SPAN_SECS=$(echo "$SPAN" | cut -d' ' -f1)
SPAN_CPU=$(echo "$SPAN" | cut -d' ' -f2)

awk -F, '
  NR == 2 { first = $4; fs = $1 }
  NR > 1  { last = $4; ls = $1; n++ }
  END {
    if (n < 2) { print "not enough samples"; exit }
    span = ls - fs
    if (span <= 0) { print "samples share a timestamp"; exit }
    printf "label      %s\n", label
    printf "samples    %d over %ds\n", n, span
    printf "cpu        %.3f cores (mean over the run)\n", (last - first) / 100 / span
  }' label="$LABEL" "$OUT"

# Per thread, in CPU seconds spent inside the snapshots' window, and the share
# of one core that is. The thread snapshots bracket the whole run, so this is
# the same window as the total above.
awk -v span="$SPAN_SECS" '
  NR == FNR { before[$1] = $3 + $4; name[$1] = $2; next }
  { after[$1] = $3 + $4; name[$1] = $2 }
  END {
    for (t in after) {
      delta = after[t] - (t in before ? before[t] : 0)
      if (delta > 0) printf "%8.3f s  %.3f cores  %s\n", delta / 100, (span > 0 ? delta / 100 / span : 0), name[t]
    }
  }' "$BEFORE" "$AFTER" | sort -rn | head -6 | sed 's/^/  /'
rm -f "$BEFORE" "$AFTER"
echo "csv: $OUT"
