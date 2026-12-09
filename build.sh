#!/bin/zsh
# Genera el proyecto con XcodeGen, compila Tether.app en Release, la instala en ~/Applications
# y crea build/Tether-<versión>.dmg. Necesita Xcode, XcodeGen y Secrets.xcconfig (Team ID).
set -euo pipefail
cd "$(dirname "$0")"

if [[ ! -f Secrets.xcconfig ]]; then
  echo "Falta Secrets.xcconfig: cp Secrets.example.xcconfig Secrets.xcconfig y pon tu Team ID." >&2
  exit 1
fi

xcodegen generate --quiet
xcodebuild -project Tether.xcodeproj -scheme Tether -configuration Release \
  -derivedDataPath build/DerivedData -allowProvisioningUpdates -quiet build

APP="build/DerivedData/Build/Products/Release/Tether.app"
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")

# Instalación local. No la cierra ni la abre: usa  pkill -x Tether; ./build.sh && open ~/Applications/Tether.app
mkdir -p ~/Applications
rm -rf ~/Applications/Tether.app
cp -R "$APP" ~/Applications/
echo "Instalada en ~/Applications/Tether.app"

# DMG con acceso directo a /Applications para arrastrar e instalar.
STAGE="build/dmg"
rm -rf "$STAGE" build/Tether-*.dmg
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Tether" -srcfolder "$STAGE" -ov -format UDZO "build/Tether-${VERSION}.dmg" >/dev/null
rm -rf "$STAGE"
echo "DMG: $(pwd)/build/Tether-${VERSION}.dmg"
