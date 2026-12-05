#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
xcodegen generate
UDID=$(xcrun simctl list devices available -j | python3 -c 'import sys,json; d=json.load(sys.stdin); print(next(x["udid"] for v in d["devices"].values() for x in v if x["name"].startswith("iPhone")))')
xcodebuild test -project NineRide.xcodeproj -scheme NineRide -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath build-simulator -resultBundlePath dist/Tests.xcresult CODE_SIGNING_ALLOWED=NO
xcrun simctl launch "$UDID" local.nineride.app
xcrun simctl io "$UDID" screenshot dist/simulator-home.png
