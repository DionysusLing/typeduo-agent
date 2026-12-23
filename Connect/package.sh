#!/bin/bash
# Build into a new directory. Only release mode can generate a public artifact.
set -euo pipefail
: "${SIGN_ID:?Set the SHA-1 of the signing identity}"
[[ "$SIGN_ID" =~ ^[A-Fa-f0-9]{40}$ ]]
build=${BUILD_NUMBER:-113}
[[ "$build" =~ ^[1-9][0-9]{0,7}$ ]]
mode=$1
case "$mode" in
 lab) name="TypeDuo Connect Lab"; bid=app.typeduo.connect.lab; variant=(-D LAB); stamp=--timestamp=none; authority="Apple Development";;
 release) name="TypeDuo Connect"; bid=app.typeduo.connect; variant=(-D DISTRIBUTION); stamp=--timestamp; authority="Developer ID Application";;
 *) exit 2;;
esac
security find-identity -v -p codesigning | grep -Fi "$SIGN_ID" | grep -Fq "\"$authority:" || { echo "Missing $authority"; exit 2; }
mkdir "$2"
out=$(cd "$2" && pwd)
cd "$(dirname "$0")/.."
app="$out/volume/$name.app"
res="$app/Contents/Resources"
mkdir -p "$app/Contents/MacOS" "$res"
cp Assets/TypeDuoBeta.icns "$res/"
cp LICENSE "$res/"
sed 's/name: verified-input/name: fill-and-verify-mac-text/;s/dedicated Beta TextEdit/dedicated TextEdit/' plugins/typeduo/skills/verified-input/SKILL.md >"$res/SKILL.md"
for arch in arm64 x86_64; do
  xcrun swiftc -swift-version 5 -parse-as-library -D CONNECT "${variant[@]}" -O -target "$arch-apple-macosx14.0" Sources/*.swift Connect/*.swift -o "$out/$arch"
done
exe="$app/Contents/MacOS/TypeDuoConnect"
lipo -create "$out/arm64" "$out/x86_64" -output "$exe"
case "$(lipo -archs "$exe")" in "x86_64 arm64"|"arm64 x86_64") ;; *) exit 1;; esac
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>TypeDuoConnect</string>
<key>CFBundleIdentifier</key><string>$bid</string>
<key>CFBundleName</key><string>$name</string>
<key>CFBundleIconFile</key><string>TypeDuoBeta.icns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>$build</string>
<key>CFBundleShortVersionString</key><string>1.1.$build</string>
<key>AgentVersion</key><string>1.1.$build</string>
<key>PluginVersion</key><string>1.1.109</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSScreenCaptureUsageDescription</key><string>仅在远程输入时核对指定屏幕共享窗口，不保存画面。</string>
<key>NSLocalNetworkUsageDescription</key><string>仅在明确配对后与指定局域网设备核验输入请求。</string>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --sign "$SIGN_ID" "$stamp" --options runtime "$app"
codesign --verify --deep --strict --all-architectures "$app"
dmg="$out/$name-$build.dmg"
hdiutil create -fs HFS+ -volname "$name" -srcfolder "$out/volume" -format UDZO "$dmg"
codesign --sign "$SIGN_ID" "$stamp" --identifier "$bid.disk" "$dmg"
codesign --verify --strict "$dmg"
hdiutil verify "$dmg" >/dev/null
if [[ "$mode" == release ]]; then
  (cd "$out" && shasum -a 256 "$name-$build.dmg" > SIGNED-SHA256)
  exec bash Connect/notarize.sh "$dmg"
fi
(cd "$out" && shasum -a 256 "$name-$build.dmg" > SHA256SUMS)
