#!/bin/bash
# iOS on-simulator XCTest runner.
# 為何不用 `swift test`：那只在 macOS host 跑（平台膠水被 #if canImport(UIKit) 排除）。
# 為何不直接 `xcodebuild test -scheme`（bare SwiftPM）：Xcode 16.3 對 SPM 套件自動產生 scheme
#   會 crash（__SwiftDeferredNSArray intersectsSet:）。改用 XcodeGen 產生真實 .xcodeproj 繞過。
# 需求：xcodegen（brew install xcodegen）+ Xcode + 一個 iOS 模擬器。
# 用法：./test-ios.sh                      # 自動挑第一台可用 iPhone 模擬器
#       ./test-ios.sh 'platform=iOS Simulator,name=iPhone 15 Pro'   # 指定 destination
set -euo pipefail
cd "$(dirname "$0")"
command -v xcodegen >/dev/null || { echo "需要 xcodegen：brew install xcodegen"; exit 1; }
xcodegen generate
if [ -n "${1:-}" ]; then
  DEST="$1"
else
  # 自動挑第一台「可用的 iPhone 模擬器」UDID（避免 name 比對誤中實體裝置）。
  UDID=$(xcrun simctl list devices available | grep -i 'iPhone' | grep -oE '[0-9A-F-]{36}' | head -1)
  [ -n "$UDID" ] || { echo "找不到可用 iOS 模擬器（xcrun simctl list devices available）"; exit 1; }
  DEST="platform=iOS Simulator,id=$UDID"
fi
echo "destination = $DEST"
exec xcodebuild test -project TopadroiSDK.xcodeproj -scheme TopadroiSDK -destination "$DEST"
