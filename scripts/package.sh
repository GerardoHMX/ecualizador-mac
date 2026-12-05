#!/bin/zsh
# Genera build/Ecualizador.dmg universal (Apple Silicon + Intel) para compartir.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --triple arm64-apple-macosx14.2
swift build -c release --triple x86_64-apple-macosx14.2
mkdir -p build
BIN=build/Ecualizador-universal
lipo -create -output "$BIN" \
  .build/arm64-apple-macosx/release/Ecualizador \
  .build/x86_64-apple-macosx/release/Ecualizador
APP="build/Ecualizador.app"
rm -rf "$APP" build/dmg build/Ecualizador.dmg
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Ecualizador"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - --timestamp=none "$APP"
mkdir -p build/dmg
cp -R "$APP" build/dmg/
ln -s /Applications build/dmg/Aplicaciones
hdiutil create -volname "Ecualizador" -srcfolder build/dmg -ov -format UDZO build/Ecualizador.dmg >/dev/null
rm -rf build/dmg "$BIN"
echo "Listo: build/Ecualizador.dmg"
