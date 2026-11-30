#!/bin/zsh
# Device-like run of the native LiveScopeMac app on the replayed feed (docs/research/perf-proxy.md, measurement D).
# This is a Mac standing in for a phone, not the iPhone 16 Pro.
#
# - Refuses to launch unless `codesign --verify --deep --strict` passes, and never retries a failed launch.
# - Launches hidden and in the background (`open -g -j`), so it takes no focus and shows no window.
# - Memory: macOS has no per-app jetsam limit, so a watchdog samples phys_footprint (`footprint`) every 2 s and kills
#   the app with SIGKILL above the cap, as jetsam would on a phone.
# - Memory warnings every 120 s: `notifyutil -p me.byeolki.livescope.qa.memorywarning`, which the app handles like
#   UIKit's memory warning. (macOS drops com.apple.system.lowmemory unless root posts it.) Only this app listens.
# - CPU: `efficiency` moves the running app to the background band (`taskpolicy -b -p`): efficiency cores, low I/O.
# - Logs the app's PERF/MEMORY/TOUR lines, app CPU % (`ps`) and the thermal limit (`pmset -g therm`) every 60 s.
#
# Usage: scripts/perf-mac.sh <LiveScopeMac.app> <cap MB> <out dir> <normal|efficiency> <seconds> [app arguments...]
set -u
APP=$1; CAP_MB=$2; OUT=$3; POLICY=$4; SECONDS_TOTAL=$5; shift 5
APP_ARGS=("$@")
(( ${#APP_ARGS[@]} )) || APP_ARGS=(-livescopeReplay 30)
mkdir -p "$OUT"

pid_of_app() { pgrep -f "/LiveScopeMac\.app/Contents/MacOS/LiveScopeMac( |$)" | head -1 }
to_mb() { awk '{ v=$1; u=$2; if (u=="KB") v/=1024; else if (u=="GB") v*=1024; printf "%.1f", v }' }

[[ -n "$(pid_of_app)" ]] && { echo "LiveScopeMac is already running; stopping"; exit 1; }
codesign --verify --deep --strict "$APP" || { echo "signature check failed; not launching"; exit 1; }

/usr/bin/log stream --style compact --predicate 'subsystem == "me.byeolki.livescope" AND category == "perf"' > "$OUT/perf.log" 2>&1 &
LOG_PID=$!
sleep 2
open -g -j -n "$APP" --args "${APP_ARGS[@]}" 2> "$OUT/open.txt"
OPEN_STATUS=$?
PID=""
for _ in {1..20}; do PID=$(pid_of_app); [[ -n "$PID" ]] && break; sleep 1; done
if (( OPEN_STATUS != 0 )) || [[ -z "$PID" ]]; then
  echo "launch failed (open exit $OPEN_STATUS): $(cat "$OUT/open.txt")"
  /usr/bin/log show --last 1m --style compact --predicate 'process == "LiveScopeMac" OR eventMessage CONTAINS "LiveScopeMac"' \
    > "$OUT/launch-failure.log" 2>&1
  kill $LOG_PID 2>/dev/null
  exit 1
fi
[[ $POLICY == efficiency ]] && taskpolicy -b -p $PID

echo "t_s,pid,footprint_mb,cpu_percent,event" > "$OUT/samples.csv"
START=$(date +%s); PEAK=0; KILLED=""; NEXT_WARNING=120; NEXT_THERMAL=0
while true; do
  NOW=$(( $(date +%s) - START ))
  (( NOW >= SECONDS_TOTAL )) && break
  kill -0 $PID 2>/dev/null || { KILLED="exited on its own at t=${NOW}s"; break; }
  FP=$(footprint $PID 2>/dev/null | sed -n 's/.*Footprint: \([0-9.]* [KMG]B\).*/\1/p' | head -1 | to_mb)
  CPU=$(ps -o %cpu= -p $PID 2>/dev/null | tr -d ' ')
  EVENT=""
  [[ -n "$FP" ]] && (( ${FP%.*} > ${PEAK%.*} )) && PEAK=$FP
  if [[ -n "$FP" ]] && (( ${FP%.*} > CAP_MB )); then
    kill -9 $PID; KILLED="t=${NOW}s footprint=${FP} MB"; EVENT="killed above ${CAP_MB} MB"
  elif (( NOW >= NEXT_WARNING )); then
    notifyutil -p me.byeolki.livescope.qa.memorywarning; EVENT="memory warning"; NEXT_WARNING=$(( NEXT_WARNING + 120 ))
  fi
  if (( NOW >= NEXT_THERMAL )); then
    echo "t=${NOW}s $(pmset -g therm | grep -E 'Limit|level' | tr -s ' \n' ' ')" >> "$OUT/thermal.txt"
    NEXT_THERMAL=$(( NEXT_THERMAL + 60 ))
  fi
  echo "$NOW,$PID,${FP:-},${CPU:-},$EVENT" >> "$OUT/samples.csv"
  [[ -n "$KILLED" ]] && break
  sleep 2
done

kill -0 $PID 2>/dev/null && kill $PID
for _ in {1..10}; do kill -0 $PID 2>/dev/null || break; sleep 1; done
kill -0 $PID 2>/dev/null && kill -9 $PID
sleep 1; kill $LOG_PID 2>/dev/null
echo "policy=$POLICY cap_mb=$CAP_MB peak_mb=$PEAK killed=${KILLED:-no} args=${APP_ARGS[*]}" | tee "$OUT/summary.txt"
