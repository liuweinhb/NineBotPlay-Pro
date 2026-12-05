#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
command -v xcodegen >/dev/null || { echo 'Install XcodeGen: brew install xcodegen'; exit 1; }
xcodegen generate
xcodebuild -project NineRide.xcodeproj -scheme NineRide -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
mkdir -p dist/Payload
cp -R build/Build/Products/Release-iphoneos/NineRide.app dist/Payload/
(cd dist && zip -qry NineRide-preview-unsigned.ipa Payload)
echo 'Unsigned preview IPA: dist/NineRide-preview-unsigned.ipa'
