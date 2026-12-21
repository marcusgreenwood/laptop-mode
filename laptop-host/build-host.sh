#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
umask 077
source ./framework.sh
framework=.build/WebRTC.xcframework/macos-x86_64_arm64
dest=".build/${HOST_APP_NAME:-Laptop Lab Host}.app"
mkdir -p "$dest/Contents/MacOS" "$dest/Contents/Frameworks"
mkdir -p "$dest/Contents/Resources"
cp ../LICENSE ../THIRD_PARTY_LICENSES.md WebRTC-LICENSE.txt "$dest/Contents/Resources/"
ditto "$framework/WebRTC.framework" "$dest/Contents/Frameworks/WebRTC.framework"
clang -fobjc-arc -O2 -c Host/PhoneScreen.m -o .build/PhoneScreen.o
swiftc -import-objc-header Host/PhoneScreen.h .build/PhoneScreen.o -O "$@" -module-cache-path .build/cache -F "$framework" -framework WebRTC -Xlinker -rpath -Xlinker @executable_path/../Frameworks Core/*.swift Host/*.swift -o "$dest/Contents/MacOS/LaptopLabHost"
cat > "$dest/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>LaptopLabHost</string>
<key>CFBundleIdentifier</key><string>dev.ubio.laptop.labhost</string>
<key>CFBundleName</key><string>Laptop Lab Host</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSUIElement</key><true/>
<key>NSLocalNetworkUsageDescription</key><string>Connect to your paired iPhone for screen sharing and remote control.</string>
</dict></plist>
PLIST
codesign -fs "${SIGN_IDENTITY:--}" "$dest/Contents/Frameworks/WebRTC.framework"
codesign -fs "${SIGN_IDENTITY:--}" "$dest"
codesign --verify --deep --strict "$dest"
if [[ ! -e .build/pair.key ]]; then
    python3 -c 'import secrets,sys;sys.stdout.write(secrets.token_hex(32))' >.build/pair.key
fi
