#!/bin/zsh
# Headless QA screenshot matrix: every ScreenState in light and dark on iPhone 16 Pro, and the main flows on the
# smallest iPhone, an iPad and three Dynamic Type sizes. Each device is a throwaway simulator (English, fixed status
# bar) that is deleted afterwards; Simulator.app is never opened. Screens come from the debug launch arguments
# (-livescopeScenario state=..., -livescopeFault ...) on the real models and the bundled sample photos.
#
# Usage: scripts/qa-capture.sh <built LiveScope.app with SamplePhotos/> <output folder> [all|states|flows|types|se]
#   types: only the Dynamic Type flows on iPhone 16 Pro; se: only the iPhone SE flows (re-checks after a fix).
set -u
APP=$1; OUT=$2; PART=${3:-all}
BUNDLE=me.byeolki.livescope.ios
RUNTIME=com.apple.CoreSimulator.SimRuntime.iOS-26-5
pgrep -x Simulator >/dev/null && { echo "Simulator.app is open; stopping"; exit 1; }
mkdir -p "$OUT"

make_device() { # <name> <device type> -> UDID
  local udid
  udid=$(xcrun simctl create "LiveScope QA $1" "com.apple.CoreSimulator.SimDeviceType.$2" $RUNTIME) || return 1
  # English system UI (alerts, status bar date): set on the booted device, then boot it again.
  xcrun simctl boot $udid || return 1
  xcrun simctl spawn $udid defaults write "Apple Global Domain" AppleLanguages -array en
  xcrun simctl spawn $udid defaults write "Apple Global Domain" AppleLocale en_US
  xcrun simctl shutdown $udid && xcrun simctl boot $udid || return 1
  xcrun simctl status_bar $udid override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
  xcrun simctl install $udid "$APP" || return 1
  # Warm the model cache once: the first load compiles the models for this device.
  xcrun simctl launch $udid $BUNDLE -livescopeScenario "sample=0" >/dev/null; sleep 45; xcrun simctl terminate $udid $BUNDLE
  echo $udid
}

remove_device() {
  xcrun simctl shutdown $1 >/dev/null 2>&1; xcrun simctl delete $1 && echo "deleted $1"
}

shot() { # <udid> <file> <scenario> [fault]
  xcrun simctl terminate $1 $BUNDLE >/dev/null 2>&1
  if [ -n "${4:-}" ]; then
    xcrun simctl launch $1 $BUNDLE -livescopeFault "$4" -livescopeScenario "$3" >/dev/null
  else
    xcrun simctl launch $1 $BUNDLE -livescopeScenario "$3" >/dev/null
  fi
  sleep ${WAIT:-14}
  xcrun simctl io $1 screenshot "$OUT/$2" >/dev/null 2>&1 && echo "ok $2"
}

# file stem | scenario | fault
STATES=(
  "S0-default|sample=0;state=S0-default|"
  "S1-loadingModel|sample=0;state=S1-loadingModel|"
  "S1-live|sample=0;state=S1-live|"
  "S1-frozen|sample=0;state=S1-frozen|"
  "S1-noFeatures|sample=0;state=S1-noFeatures|"
  "S1-cameraDenied|sample=0;state=S1-cameraDenied|"
  "S1-cameraUnavailable|sample=0;state=S1-cameraUnavailable|"
  "S1-thermalReduced|sample=0;state=S1-thermalReduced|"
  "S1-thermalPaused|sample=0;state=S1-thermalPaused|"
  "S1-modelError|sample=0|modelMissing"
  "S1-sampleMode|sample=0|"
  "S2-default|sample=0;state=S2-default|"
  "S2-empty|sample=0;level=mid;state=S2-empty|"
  "S2-frozenSample|sample=0;state=S2-frozenSample|"
  "S3-default|sample=0;state=S3-default|"
  "S3-noResults|sample=0;state=S3-noResults;query=zebra crossing|"
  "S3-catalogMissing|sample=0;state=S3-catalogMissing|catalogMissing"
  "S4-default|sample=0;state=S4-default|"
  "S4-unlabelled|sample=0;state=S4-unlabelled|"
  "S4-dense|sample=0;state=S4-dense|"
  "S5-frozen|sample=0;state=S5-frozen;feature=dog nose|"
  "S5-live|sample=0;state=S5-live;feature=dog nose|"
  "S5-inactive|sample=0;state=S5-inactive|"
  "S5-computing|sample=0;state=S5-computing;feature=dog nose|"
  "S5-tailError|sample=0;state=S5-tailError;feature=dog nose|decoderMissing"
  "S6-default|sample=0;state=S6-default|"
)
FLOWS=(
  "F01-S0|sample=0;state=S0-default|"
  "F02-S1-coarse|sample=0;level=coarse|"
  "F03-S1-mid|sample=0;level=mid|"
  "F04-S1-fine|sample=0;level=fine|"
  "F05-S2|sample=0;state=S2-frozenSample|"
  "F06-S3-search|sample=0;state=S3-default;query=dog|"
  "F07-S4|sample=0;state=S4-default|"
  "F08-S5-frozen|sample=0;state=S5-frozen;feature=dog nose|"
  "F09-S5-live|sample=0;state=S5-live;feature=dog nose|"
  "F10-S6|sample=0;state=S6-default|"
)

run_list() { # <udid> <prefix> <suffix> <entries...>
  local udid=$1 prefix=$2 suffix=$3; shift 3
  for entry in "$@"; do
    local stem=${entry%%|*} rest=${entry#*|}
    shot $udid "$prefix$stem$suffix.png" "${rest%%|*}" "${rest#*|}"
  done
}

if [[ $PART == all || $PART == states || $PART == types ]]; then
  UDID=$(make_device "16 Pro" iPhone-16-Pro | tail -1)
  [[ $PART == types ]] || for appearance in light dark; do
    xcrun simctl ui $UDID appearance $appearance
    run_list $UDID "iphone16pro-" "-$appearance" "${STATES[@]}"
  done
  xcrun simctl ui $UDID appearance light
  for size in extra-small large accessibility-extra-extra-extra-large; do
    xcrun simctl ui $UDID content_size $size
    run_list $UDID "iphone16pro-type-$size-" "" "${FLOWS[@]}"
  done
  remove_device $UDID
fi

if [[ $PART == all || $PART == flows || $PART == se ]]; then
  DEVICES=("SE3|iPhone-SE-3rd-generation|iphoneSE3" "iPad|iPad-A16|ipadA16")
  [[ $PART == se ]] && DEVICES=("SE3|iPhone-SE-3rd-generation|iphoneSE3")
  for device in "${DEVICES[@]}"; do
    UDID=$(make_device "${device%%|*}" "$(echo $device | cut -d'|' -f2)" | tail -1)
    xcrun simctl ui $UDID appearance light
    run_list $UDID "${device##*|}-" "" "${FLOWS[@]}"
    remove_device $UDID
  done
fi
pgrep -x Simulator >/dev/null && echo "Simulator.app open" || echo "Simulator.app closed"
