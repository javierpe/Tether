#!/bin/zsh
# Compila Tether.app (universal: Apple Silicon + Intel), la instala en
# ~/Applications y genera build/Tether.dmg para distribuirla.
set -euo pipefail
cd "$(dirname "$0")"

VERSION="2.2"
APP="build/Tether.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# Binario universal.
swiftc -O -target arm64-apple-macos13 -o build/Tether-arm64 Tether.swift
swiftc -O -target x86_64-apple-macos13 -o build/Tether-x86_64 Tether.swift
lipo -create build/Tether-arm64 build/Tether-x86_64 -output "$APP/Contents/MacOS/Tether"
rm build/Tether-arm64 build/Tether-x86_64

# Ícono.
swift make_icon.swift build
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf build/AppIcon.iconset

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>Tether</string>
  <key>CFBundleIdentifier</key><string>local.tether</string>
  <key>CFBundleName</key><string>Tether</string>
  <key>CFBundleDisplayName</key><string>Tether</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${VERSION}</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSLocalNetworkUsageDescription</key><string>Tether busca tu teléfono Android en la red Wi‑Fi para la Depuración inalámbrica.</string>
  <key>NSBonjourServices</key>
  <array>
    <string>_adb-tls-connect._tcp</string>
    <string>_adb-tls-pairing._tcp</string>
  </array>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP" >/dev/null

# Instalación local.
mkdir -p ~/Applications
rm -rf ~/Applications/Tether.app
cp -R "$APP" ~/Applications/
echo "Instalada en ~/Applications/Tether.app"

# DMG con acceso directo a /Applications para arrastrar e instalar.
STAGE="build/dmg"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Tether" -srcfolder "$STAGE" -ov -format UDZO "build/Tether-${VERSION}.dmg" >/dev/null
rm -rf "$STAGE"
echo "DMG: $(pwd)/build/Tether-${VERSION}.dmg"
