#!/bin/zsh
# Runs the in-app performance benchmark (Nanobeasts/App/PerfBenchmark.swift) on a
# connected iPhone with a Debug build installed. Each run relaunches the app.
#   launch   launch milestones and frame pacing, then exits
#   full     also opens every tab, scrolls each screen and the workout log
#   profile  `full` plus a main-thread sampling profile per step
#   snap     saves screenshots of the touched screens to the app's tmp/perf-snaps
# usage: Scripts/perf_benchmark.sh <label> [mode=full] [runs=3] [device=first connected iPhone]
# PERF_ENV='"KEY":"value"' adds launch environment; PERF_ARGS adds launch arguments
# (e.g. PERF_ARGS="-nanobeasts.homeBackdrop.preview grid" overrides a UserDefaults key).
# Results: outputs/perf/<label>/<mode>-<n>.log; compare builds with Scripts/perf_summary.py.
set -u
LABEL=${1:?label}; MODE=${2:-full}; RUNS=${3:-3}
DEVICE=${4:-}
for attempt in 1 2 3; do
  [[ -n "$DEVICE" ]] && break
  JSON=$(mktemp)
  xcrun devicectl list devices --json-output "$JSON" >/dev/null 2>&1
  DEVICE=$(python3 -I -c 'import json, sys
devices = json.load(open(sys.argv[1]))["result"]["devices"]
print(next((d["identifier"] for d in devices if d["hardwareProperties"].get("platform") == "iOS"
            and d["hardwareProperties"].get("deviceType") == "iPhone"), ""))' "$JSON" 2>/dev/null)
  rm -f "$JSON"
  [[ -n "$DEVICE" ]] || sleep 2
done
[[ -n "$DEVICE" ]] || { echo "No paired iPhone found"; exit 1; }
OUT="${0:A:h}/../outputs/perf/$LABEL"
mkdir -p "$OUT"
for i in $(seq 1 $RUNS); do
  LOG="$OUT/$MODE-$i.log"
  xcrun devicectl device process launch --device "$DEVICE" --console --terminate-existing \
    -e "{\"NANOBEASTS_PERF\":\"$MODE\"${PERF_ENV:+,$PERF_ENV}}" com.twosyntaxerrors.nanobeasts.native ${PERF_ARGS:+--} ${=PERF_ARGS:-} > "$LOG" 2>&1 &
  PID=$!
  ( sleep ${PERF_TIMEOUT:-180}; kill $PID 2>/dev/null ) &
  WATCHDOG=$!
  wait $PID
  kill $WATCHDOG 2>/dev/null
  echo "$MODE run $i: $(grep -c '\[PERF\]' "$LOG") results"
  sleep 3
done
