#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source ./framework.sh
framework="$PWD/.build/WebRTC.xcframework/macos-x86_64_arm64"
swiftc -module-cache-path .build/cache -F "$framework" -framework WebRTC \
  -Xlinker -rpath -Xlinker "$framework" Core/Peer.swift Core/DesktopEncoder.swift \
  ../ios/Duo/VoicePackets.swift Bench/VoiceTests.swift -o .build/checkVoice
.build/checkVoice
