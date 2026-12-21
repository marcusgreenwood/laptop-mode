#!/bin/bash
# Source from the laptop-host directory. The host links only upstream WebRTC.
set -euo pipefail
mkdir -p .build
if [[ ! -d .build/WebRTC.xcframework ]]; then
    cache="${RTC_FRAMEWORK:-}"
    if [[ -d "$cache" ]]; then
        ditto "$cache" .build/WebRTC.xcframework
    else
        archive=.build/WebRTC-M158.xcframework.zip
        curl --fail --location --proto '=https' --proto-redir '=https' \
            https://github.com/stasel/WebRTC/releases/download/158.0.0/WebRTC-M158.xcframework.zip -o "$archive"
        echo "dd26ba28fb9c8dbc82f4be3085e8d112a4e2a4e654e1786a9977a748c24c4912  $archive" | shasum -a 256 -c -
        ditto -x -k "$archive" .build
    fi
fi
test -f .build/WebRTC.xcframework/Info.plist
