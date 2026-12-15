#!/bin/bash
# Builds the app and takes demo-mode screenshots on a simulator.
# Usage: scripts/screenshots.sh <simulator-udid> <out-dir>
set -euo pipefail
SIM="$1"; OUT="$2"
cd "$(dirname "$0")/.."
mkdir -p "$OUT"
xcodebuild -project OpenHealthExport.xcodeproj -scheme OpenHealthExport -destination "id=$SIM" \
  -derivedDataPath build/dd build -quiet
xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl bootstatus "$SIM" -b >/dev/null
xcrun simctl status_bar "$SIM" override --time "9:41" --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
xcrun simctl install "$SIM" build/dd/Build/Products/Debug-iphonesimulator/OpenHealthExport.app
BID=com.elijahmurray.openhealthexport
shot() {
  local name=$1; shift
  xcrun simctl terminate "$SIM" $BID 2>/dev/null || true
  xcrun simctl launch "$SIM" $BID "$@" >/dev/null
  sleep 3
  xcrun simctl io "$SIM" screenshot "$OUT/$name.png" >/dev/null 2>&1
  echo "$OUT/$name.png"
}
shot 1-onboarding -demo -onboarding
shot 2-onboarding-types -demo -onboarding -picker
shot 3-destinations -demo -tab 1
shot 4-sync-log -demo -tab 0 -scrollToLog
shot 5-sync-status -demo -tab 0
shot 6-tip-jar -demo -tab 3
shot 7-export -demo -tab 2
