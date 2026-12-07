#!/usr/bin/env bash
# Measures jank from Android's own frame accounting over a reproducible
# scenario, the way measure_memory.sh measures PSS.
#
#   scripts/measure_frames.sh <label> [duration_seconds] [package]
#
# The script resets the counters, tells you to play the scenario on the device,
# waits <duration_seconds>, then prints the gfxinfo summary and keeps the raw
# dump under build/frames/. Run the same scenario before and after a change;
# compare the janky-frame percentage, not the average frame time.
#
# Unlike the in-app FrameStats collector, this covers the whole app surface,
# including the MapLibre platform view that Flutter's own frame timings do not
# account for.
set -uo pipefail

LABEL=${1:?usage: measure_frames.sh <label> [duration_seconds] [package]}
DURATION=${2:-30}
PKG=${3:-com.example.trabcdefg}

ADB=${ADB:-adb}
if ! command -v "$ADB" >/dev/null 2>&1; then
  ADB="$HOME/Library/Android/sdk/platform-tools/adb"
fi
if ! "$ADB" get-state >/dev/null 2>&1; then
  echo "no device: $ADB get-state failed" >&2
  exit 1
fi

OUT_DIR=build/frames
mkdir -p "$OUT_DIR"
STAMP=$(date +%Y%m%d-%H%M%S)
RAW="$OUT_DIR/$LABEL-$STAMP.txt"

"$ADB" shell dumpsys gfxinfo "$PKG" reset >/dev/null 2>&1
echo "frame counters reset for $PKG; play the scenario now (${DURATION}s)..."
sleep "$DURATION"
"$ADB" shell dumpsys gfxinfo "$PKG" > "$RAW" 2>/dev/null

# gfxinfo prints "Janky frames: 42 (13.45%)" and percentile lines like
# "95th percentile: 18ms". Parse by label, not by position, because Android
# versions vary in which counters they include.
awk -v label="$LABEL" '
  /^Total frames rendered:/ { total = $NF }
  /^Janky frames/ {
    # "Janky frames: 42 (13.45%)" -> 13.45
    split($0, byPercent, "%")
    if (byPercent[1] != "") {
      split(byPercent[1], byParen, "(")
      janky = byParen[2]
    }
  }
  /^50th percentile:/ { p50 = $NF }
  /^90th percentile:/ { p90 = $NF }
  /^95th percentile:/ { p95 = $NF }
  /^99th percentile:/ { p99 = $NF }
  /^Number Missed Vsync:/ { vsync = $NF }
  /^Number Slow UI thread:/ { slowui = $NF }
  /^Number Slow issue draw commands:/ { slowdraw = $NF }
  END {
    printf "label      %s\n", label
    printf "frames     %s\n", (total == "" ? "?" : total)
    printf "janky      %s%%\n", (janky == "" ? "?" : janky)
    printf "p50/p90/p95/p99 %s / %s / %s / %s\n", (p50 == "" ? "?" : p50), (p90 == "" ? "?" : p90), (p95 == "" ? "?" : p95), (p99 == "" ? "?" : p99)
    printf "missed vsync %s  slow ui %s  slow draw %s\n", (vsync == "" ? "?" : vsync), (slowui == "" ? "?" : slowui), (slowdraw == "" ? "?" : slowdraw)
  }
' "$RAW"

echo "raw: $RAW"
