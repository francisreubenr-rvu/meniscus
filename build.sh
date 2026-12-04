#!/bin/zsh
# Builds Meniscus.app (arm64) and dist/Meniscus.dmg.
set -euo pipefail
cd "$(dirname "$0")"

APP=build/Meniscus.app
VERSION=1.1.0

swift build -c release --arch arm64
BIN=$(swift build -c release --arch arm64 --show-bin-path)/Meniscus

rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" dist
cp "$BIN" "$APP/Contents/MacOS/Meniscus"

# App icon
ICONSET=build/AppIcon.iconset
mkdir -p "$ICONSET"
swift scripts/icon.swift assets/icon-source.png build/icon-1024.png
for s in 16 32 128 256 512; do
  sips -z $s $s build/icon-1024.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) build/icon-1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Meniscus</string>
  <key>CFBundleDisplayName</key><string>Meniscus</string>
  <key>CFBundleIdentifier</key><string>app.meniscus.switcher</string>
  <key>CFBundleExecutable</key><string>Meniscus</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

codesign --force --deep --sign - --identifier app.meniscus.switcher "$APP"

# DMG with drag-to-Applications layout
STAGE=build/dmg
rm -rf "$STAGE" && mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f dist/Meniscus.dmg
hdiutil create -volname Meniscus -srcfolder "$STAGE" -ov -format UDZO dist/Meniscus.dmg >/dev/null
echo "Built $APP and dist/Meniscus.dmg"
