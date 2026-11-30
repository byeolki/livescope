#!/bin/zsh
# Simulator memory and CPU soak under an iPhone-like memory cap (docs/research/perf-proxy.md, measurements A and C).
#
# The iOS Simulator runs the app as a macOS process and has no jetsam limit, so the cap is enforced from outside: a
# watchdog samples the app's phys_footprint (`footprint <pid>`) every 2 s and kills it with SIGKILL above the cap,
# which is what jetsam does on a device. Meanwhile: app CPU % (`ps`), the app's PERF and MEMORY log lines, memory
# warnings at 60 s and 120 s (`notifyutil -p com.apple.system.lowmemory`, which the app also listens to), and `leaks`
# on the process after 190 s. Headless: a throwaway simulator, never Simulator.app.
#
# Usage: scripts/perf-soak.sh <xctestrun> <cap MB> <out dir> [soak|live] [seconds]
#   soak: the MemorySoakTests UI test drives every screen; live: the replay loop alone (measurement C).
set -u
XCTESTRUN=$1; CAP_MB=$2; OUT=$3; MODE=${4:-soak}; SECONDS_TOTAL=${5:-200}
BUNDLE=me.byeolki.livescope.ios
APP=$(dirname "$XCTESTRUN")/Release-iphonesimulator/LiveScope.app
pgrep -x Simulator >/dev/null && { echo "Simulator.app is open; stopping"; exit 1; }
mkdir -p "$OUT"

UDID=$(xcrun simctl create "LiveScope Perf" com.apple.CoreSimulator.SimDeviceType.iPhone-16-Pro com.apple.CoreSimulator.SimRuntime.iOS-26-5) || exit 1
xcrun simctl boot $UDID && xcrun simctl bootstatus $UDID -b >/dev/null 2>&1
xcrun simctl spawn $UDID defaults write "Apple Global Domain" AppleLanguages -array en
xcrun simctl shutdown $UDID && xcrun simctl boot $UDID && xcrun simctl bootstatus $UDID -b >/dev/null 2>&1
xcrun simctl install $UDID "$APP"
# Warm the model cache so the measured run starts from a normal launch, not the first-ever compile.
xcrun simctl launch $UDID $BUNDLE -livescopeDemo -livescopeReplay 30 >/dev/null; sleep 40; xcrun simctl terminate $UDID $BUNDLE

xcrun simctl spawn $UDID log stream --style compact --predicate 'subsystem == "me.byeolki.livescope" AND category == "perf"' > "$OUT/perf.log" 2>&1 &
LOG_PID=$!
if [[ $MODE == soak ]]; then
  ( cd /tmp && TEST_RUNNER_LIVESCOPE_SOAK_SECONDS=$SECONDS_TOTAL nice -n 10 xcodebuild test-without-building -xctestrun "$XCTESTRUN" \
      -destination "id=$UDID" -only-testing:LiveScopeUITests/MemorySoakTests > "$OUT/xcodebuild.log" 2>&1 ) &
  DRIVER=$!
else
  xcrun simctl launch $UDID $BUNDLE -livescopeDemo -livescopeReplay 30 >/dev/null
fi

pid_of_app() { pgrep -f "/LiveScope\.app/LiveScope( |$)" | head -1 }
to_mb() { # "123 MB" / "1.2 GB" / "980 KB" -> MB
  awk '{ v=$1; u=$2; if (u=="KB") v/=1024; else if (u=="GB") v*=1024; printf "%.1f", v }'
}

echo "t_s,pid,footprint_mb,cpu_percent,event" > "$OUT/samples.csv"
START=$(date +%s); PEAK=0; KILLED=""; WARNED60=""; WARNED120=""; LEAKED=""
while true; do
  NOW=$(( $(date +%s) - START ))
  (( NOW > SECONDS_TOTAL + 60 )) && break
  [[ $MODE == soak ]] && ! kill -0 $DRIVER 2>/dev/null && break
  [[ $MODE == live ]] && (( NOW > SECONDS_TOTAL )) && break
  PID=$(pid_of_app)
  EVENT=""
  if [[ -n "$PID" ]]; then
    FP=$(footprint $PID 2>/dev/null | sed -n 's/.*Footprint: \([0-9.]* [KMG]B\).*/\1/p' | head -1 | to_mb)
    CPU=$(ps -o %cpu= -p $PID 2>/dev/null | tr -d ' ')
    [[ -n "$FP" ]] && (( ${FP%.*} > ${PEAK%.*} )) && PEAK=$FP
    if [[ -n "$FP" ]] && (( ${FP%.*} > CAP_MB )); then
      kill -9 $PID; KILLED="t=${NOW}s footprint=${FP} MB"; EVENT="killed above ${CAP_MB} MB"
    fi
    if (( NOW >= 60 )) && [[ -z "$WARNED60" ]]; then
      xcrun simctl spawn $UDID notifyutil -p com.apple.system.lowmemory; WARNED60=1; EVENT="memory warning"
    elif (( NOW >= 120 )) && [[ -z "$WARNED120" ]]; then
      xcrun simctl spawn $UDID notifyutil -p com.apple.system.lowmemory; WARNED120=1; EVENT="memory warning"
    elif (( NOW >= 190 )) && [[ -z "$LEAKED" ]]; then
      # leaks suspends the app; if that lands mid-allocation it cannot enumerate a zone, so retry a few times.
      for attempt in 1 2 3 4 5; do
        leaks $PID > "$OUT/leaks.txt" 2>&1
        grep -q "leaks for" "$OUT/leaks.txt" && break
        sleep 3
      done
      LEAKED=1; EVENT="leaks"
    fi
    echo "$NOW,$PID,${FP:-},${CPU:-},$EVENT" >> "$OUT/samples.csv"
    [[ -n "$KILLED" ]] && break
  fi
  sleep 2
done

if [[ $MODE == soak ]]; then
  # xcodebuild can linger after the suite reports; stop it once the result is in the log.
  for _ in {1..30}; do grep -qE "Test Suite '(Selected tests|All tests)' (passed|failed)" "$OUT/xcodebuild.log" && break; sleep 2; done
  kill $DRIVER 2>/dev/null; pkill -f "xcodebuild test-without-building -xctestrun $XCTESTRUN"
  grep -E "SOAK\||error:|Test Case .*(passed|failed)" "$OUT/xcodebuild.log" > "$OUT/soak-steps.txt"
fi
kill $LOG_PID 2>/dev/null
echo "cap_mb=$CAP_MB peak_mb=$PEAK killed=${KILLED:-no}" > "$OUT/summary.txt"
cat "$OUT/summary.txt"
xcrun simctl shutdown $UDID; xcrun simctl delete $UDID && echo "deleted simulator"
pgrep -x Simulator >/dev/null && echo "Simulator.app open" || echo "Simulator.app closed"
