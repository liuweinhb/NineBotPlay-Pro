#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
xcodegen generate
UDID=$(xcrun simctl list devices available -j | python3 -c 'import sys,json; d=json.load(sys.stdin); print(next(x["udid"] for v in d["devices"].values() for x in v if x["name"].startswith("iPhone")))')
TEST_OPTIONS=(-parallel-testing-enabled YES)
if [[ "${CAPTURE_DOCK_VIDEO:-false}" == true ]]; then
  xcrun simctl bootstatus "$UDID" -b
  xcrun simctl io "$UDID" recordVideo --codec=h264 --force dist/dock-interactions.mp4 > dist/dock-recording.txt 2>&1 &
  recording_pid=$!
  stop_recording() {
    kill -INT "$recording_pid" 2>/dev/null || true
    wait "$recording_pid" 2>/dev/null || true
  }
  trap stop_recording EXIT
  TEST_OPTIONS=(-parallel-testing-enabled NO)
fi
xcodebuild test -project NineRide.xcodeproj -scheme NineRide -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath build-simulator -resultBundlePath dist/Tests.xcresult CODE_SIGNING_ALLOWED=NO "${TEST_OPTIONS[@]}"
if [[ "${CAPTURE_DOCK_VIDEO:-false}" == true ]]; then
  stop_recording
  trap - EXIT
fi
xcrun simctl bootstatus "$UDID" -b
xcrun simctl install "$UDID" build-simulator/Build/Products/Debug-iphonesimulator/NineRide.app
xcrun simctl launch "$UDID" local.nineride.app --export-themes --verify-white-controls
sleep 3
xcrun simctl io "$UDID" screenshot dist/simulator-home.png

DATA=$(xcrun simctl get_app_container "$UDID" local.nineride.app data)
mkdir -p dist/themes
cp "$DATA"/Documents/ThemePreviews/*.png dist/themes/
