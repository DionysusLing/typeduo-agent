#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
: "${SIGN_ID:?Set SIGN_ID to a local signing identity SHA-1}"
out=${1:-out}
build=${BUILD_NUMBER:-108}
[[ "$build" =~ ^[1-9][0-9]{0,8}$ ]]
app="$out/TypeDuo Agent Beta.app"
test ! -e "$app"
mkdir -p "$app/Contents/MacOS"
mkdir -p "$app/Contents/Resources"
cp Assets/TypeDuoBeta.icns "$app/Contents/Resources/"
xcrun swiftc -parse-as-library -swift-version 5 -O -target "$(uname -m)-apple-macosx14.0" Sources/*.swift -o "$app/Contents/MacOS/TypeDuoBeta"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>TypeDuoBeta</string>
<key>CFBundleIdentifier</key><string>app.typeduo.agent.beta</string>
<key>CFBundleName</key><string>TypeDuo Agent Beta</string>
<key>CFBundleIconFile</key><string>TypeDuoBeta.icns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>$build</string>
<key>CFBundleShortVersionString</key><string>1.0.0</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSScreenCaptureUsageDescription</key><string>仅远程输入时核对指定屏幕共享窗口的一次性画面码，不保存画面。</string>
<key>NSLocalNetworkUsageDescription</key><string>仅在明确配对后与指定局域网设备核验输入请求。</string>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --sign "$SIGN_ID" --timestamp=none --options runtime "$app"
codesign --verify --deep --strict "$app"
