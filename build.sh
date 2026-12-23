#!/bin/bash
# Compile and assemble build/DetroitRing.app. The command-line tools are enough; Xcode is not needed.
#   ./build.sh              for this Mac
#   ./build.sh universal    for Apple silicon and Intel, plus build/DetroitRing.zip, as released
#   ./build.sh install      for this Mac, then put it in Applications and start it
#   SIGN_ID="…"             sign with a certificate from your keychain instead of ad hoc
set -euo pipefail
cd "$(dirname "$0")"

min=13.0
version=$(sed -n 's/.*static let version = "\(.*\)".*/\1/p' src/CommandLineTool.swift)
app=build/DetroitRing.app
archs=$(uname -m)
[ "${1:-}" = universal ] && archs="arm64 x86_64"

rm -rf build
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" build/obj
echo "Detroit Ring $version for $archs"
jobs=()
for a in $archs; do
  # without -target the program would only start on the macOS it was built on
  swiftc -O ${SWIFT_FLAGS:-} -target "$a-apple-macos$min" src/*.swift -o "build/obj/$a" & jobs+=($!)
done
for j in "${jobs[@]}"; do wait "$j"; done
lipo -create build/obj/* -output "$app/Contents/MacOS/DetroitRing"
[ -n "${SYMBOLS:-}" ] || strip -x "$app/Contents/MacOS/DetroitRing"
rm -rf build/obj

cp assets/AppIcon.icns "$app/Contents/Resources/"
printf 'APPL????' > "$app/Contents/PkgInfo"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Detroit Ring</string>
  <key>CFBundleDisplayName</key><string>Detroit Ring</string>
  <key>CFBundleIdentifier</key><string>com.detroitring.app</string>
  <key>CFBundleExecutable</key><string>DetroitRing</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>zh-Hans</string></array>
  <key>LSMinimumSystemVersion</key><string>$min</string>
  <key>LSUIElement</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key>
  <string>To bring one session's window to the front, Detroit Ring asks your terminal which tab is which. It does not read what is in them and types nothing.</string>
</dict>
</plist>
PLIST
mkdir -p "$app/Contents/Resources/zh-Hans.lproj"
cat > "$app/Contents/Resources/zh-Hans.lproj/InfoPlist.strings" <<'STRINGS'
"NSAppleEventsUsageDescription" = "要把某一个会话的窗口叫到最前面，得问终端哪个标签页是哪个。Detroit Ring 不读里面的内容，也不替你输入。";
STRINGS

xattr -cr "$app"
codesign --force --sign "${SIGN_ID:--}" "$app"
codesign --verify --strict "$app"
"$app/Contents/MacOS/DetroitRing" version

case "${1:-}" in
  universal)
    ditto -c -k --norsrc --keepParent "$app" build/DetroitRing.zip
    (cd build && shasum -a 256 DetroitRing.zip | tee DetroitRing.zip.sha256) ;;
  install) ./install.sh "$app" ;;
  *) echo "$app" ;;
esac
