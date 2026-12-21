#!/bin/bash
# Local App Store build and export. Never uploads, registers devices or revokes credentials.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
mkdir -p dist
out=$(mktemp -d "$PWD/dist/UBIO-XXXXXXXX")
team=$(plutil -extract teamID raw release/store-config.json)
identifier=$(plutil -extract bundleID raw release/store-config.json)
test "$team" = "$(plutil -extract teamID raw release/ExportOptions.plist)"
echo "Output folder $out"
xcodebuild -project ios/Duo.xcodeproj -scheme Duo -configuration Release -xcconfig release/StoreArchive.xcconfig \
    -destination 'generic/platform=iOS' -derivedDataPath /tmp/LMUBIORelease -archivePath "$out/Laptop Mode.xcarchive" \
    DEVELOPMENT_TEAM="$team" LAPTOP_BUNDLE_ID="$identifier" \
    -allowProvisioningUpdates archive
xcodebuild -exportArchive -archivePath "$out/Laptop Mode.xcarchive" \
    -exportOptionsPlist release/ExportOptions.plist -exportPath "$out/export" -allowProvisioningUpdates
python3 release/check.py --store-archive "$out/Laptop Mode.xcarchive"
