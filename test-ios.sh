#!/bin/bash
# iOS on-simulator XCTest runner.
# 為何不用 `swift test`：那只在 macOS host 跑（平台膠水被 #if canImport(UIKit) 排除）。
# 為何不直接 `xcodebuild test -scheme`（bare SwiftPM）：Xcode 16.3 對 SPM 套件自動產生 scheme
#   會 crash（__SwiftDeferredNSArray intersectsSet:）。改用 XcodeGen 產生真實 .xcodeproj 繞過。
# 需求：xcodegen（brew install xcodegen）+ Xcode + 一個 iOS 模擬器。
set -euo pipefail
cd "$(dirname "$0")"
command -v xcodegen >/dev/null || { echo "需要 xcodegen：brew install xcodegen"; exit 1; }
xcodegen generate
DEST="${1:-platform=iOS Simulator,name=iPhone 15}"
exec xcodebuild test -project TopadroiSDK.xcodeproj -scheme TopadroiSDK -destination "$DEST"
