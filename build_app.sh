#!/bin/zsh
# Bouwt "G29 Stuur.app" naast dit script.
set -e
cd "$(dirname "$0")"
PROJ="$PWD"
# Release-build (voor een dmg): geen pad van deze machine in de app.
[ "$1" = "release" ] && PROJ="/nonexistent"
APP="G29 Stuur.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
sed "s|__PROJECT__|$PROJ|" appsrc/main.swift > /tmp/g29_main.swift
swiftc -O -o "$APP/Contents/MacOS/G29Stuur" /tmp/g29_main.swift
cp server.py index.html "$APP/Contents/Resources/"
# Icoon: getekend stuur (appsrc/wheel.svg)
swiftc -O -o /tmp/g29_icon appsrc/render_icon.swift 2>/dev/null && /tmp/g29_icon appsrc/wheel.svg /tmp/g29_icon.png && {
  IS=/tmp/g29.iconset; rm -rf $IS; mkdir $IS
  for s in 16 32 64 128 256 512; do
    sips -z $s $s /tmp/g29_icon.png --out $IS/icon_${s}x${s}.png >/dev/null
    sips -z $((s*2)) $((s*2)) /tmp/g29_icon.png --out $IS/icon_${s}x${s}@2x.png >/dev/null
  done
  iconutil -c icns $IS -o "$APP/Contents/Resources/AppIcon.icns"
} || echo "icoon overgeslagen"
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>G29 Stuur</string>
<key>CFBundleDisplayName</key><string>G29 Stuur</string>
<key>CFBundleIdentifier</key><string>nl.trackmania.g29stuur</string>
<key>CFBundleExecutable</key><string>G29Stuur</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSMinimumSystemVersion</key><string>12.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
PL
codesign --force --deep -s - "$APP" >/dev/null 2>&1 || true
echo "klaar: $PWD/$APP"
