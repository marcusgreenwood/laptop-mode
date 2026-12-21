#!/bin/bash
# Build a private distribution candidate without copying the developer's credentials.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
: "${DEVELOPER_ID_APPLICATION:?Set the Developer ID Application signing identity}"
mkdir -p dist laptop-host/.build
output=$(mktemp -d "$PWD/dist/mac-companion-XXXXXXXX")
name="Laptop Mode Host"
export MACOSX_DEPLOYMENT_TARGET=14.0
HOST_APP_NAME="$name" bash laptop-host/build-host.sh -D CUSTOMER_HOST -target arm64-apple-macosx14.0
app="$output/$name.app"
ditto "laptop-host/.build/$name.app" "$app"
iconset="$output/Laptop.iconset"
mkdir -p "$iconset"
for pixels in 16 32 128 256 512; do
  for scale in 1 2; do
    suffix=""
    if [[ "$scale" = 2 ]]; then suffix="@2x"; fi
    sips -z "$((pixels*scale))" "$((pixels*scale))" ios/Duo/Assets.xcassets/AppIcon.appiconset/Icon.png --out "$iconset/icon_${pixels}x${pixels}${suffix}.png" >/dev/null
  done
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/Laptop.icns"
plutil -insert CFBundleIconFile -string Laptop.icns "$app/Contents/Info.plist"
plutil -insert LSMinimumSystemVersion -string "$MACOSX_DEPLOYMENT_TARGET" "$app/Contents/Info.plist"
plutil -insert CFBundleSupportedPlatforms -json '["MacOSX"]' "$app/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string dev.ubio.LaptopMode.Host "$app/Contents/Info.plist"
plutil -replace CFBundleName -string "$name" "$app/Contents/Info.plist"
plutil -insert CFBundleShortVersionString -string 1.0 "$app/Contents/Info.plist"
if find "$app" \( -name 'pair.key' -o -name '*.json' -o -name '*.mobileprovision' -o -name '*.p8' \) | grep -q .; then
  echo "Unexpected private or configuration files in app" >&2
  exit 1
fi
for component in "$app/Contents/Frameworks/WebRTC.framework" "$app"; do
  codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID_APPLICATION" "$component"
done
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent "$app" "$output/$name.zip"
archive="$output/$name.xcarchive"
mkdir -p "$archive/Products/Applications"
ditto "$app" "$archive/Products/Applications/$name.app"
python3 - "$archive" "$name" <<'PYTHON'
import sys, datetime, plistlib, pathlib
archive, name = sys.argv[1:]
info = dict(ArchiveVersion=2, CreationDate=datetime.datetime.utcnow(), Name=name, SchemeName=name,
    ApplicationProperties=dict(ApplicationPath="Applications/"+name+".app",
      CFBundleIdentifier="dev.ubio.LaptopMode.Host", CFBundleShortVersionString="1.0",
      CFBundleVersion="1", Team="44NUWUDGMC", Architectures=["arm64"],
      SigningIdentity="Developer ID Application: UBIO Limited (44NUWUDGMC)"))
pathlib.Path(archive,"Info.plist").write_bytes(plistlib.dumps(info))
PYTHON
echo "Private candidate in $output. Notarise, staple and repackage before publishing."
