#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source ./framework.sh
framework="$PWD/.build/WebRTC.xcframework/macos-x86_64_arm64"
swiftc -module-cache-path .build/cache Host/CaptureSize.swift Bench/CaptureSizeTests.swift -o .build/size-tests
.build/size-tests
swiftc -module-cache-path .build/cache Host/AdaptiveVideo.swift Bench/AdaptiveTests.swift -o .build/adaptive-tests
.build/adaptive-tests
swiftc -module-cache-path .build/cache -F "$framework" -framework WebRTC \
    -Xlinker -rpath -Xlinker "$framework" Core/Peer.swift Core/DesktopEncoder.swift Bench/HDTests.swift -o .build/checkHD
.build/checkHD
