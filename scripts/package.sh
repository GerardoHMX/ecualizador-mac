#!/bin/zsh
# Genera build/Ecualizador.dmg universal (Apple Silicon + Intel) para compartir.
#
# Sin variables: firma local (ad-hoc). macOS mostrará «No se ha abierto Ecualizador.app».
# Con certificado de Apple: firma Developer ID + notarización, y la app abre sin advertencias.
#   DEVELOPER_ID="Developer ID Application: Nombre (TEAMID)" \
#   NOTARY_PROFILE=ecualizador ./scripts/package.sh
# El perfil de notarización se guarda una sola vez con:
#   xcrun notarytool store-credentials ecualizador --apple-id TU_APPLE_ID --team-id TEAMID
set -euo pipefail
cd "$(dirname "$0")/.."
SIGN_ID="${DEVELOPER_ID:-}"
NOTARY="${NOTARY_PROFILE:-}"

swift build -c release --triple arm64-apple-macosx14.2
swift build -c release --triple x86_64-apple-macosx14.2
mkdir -p build
BIN=build/Ecualizador-universal
lipo -create -output "$BIN" \
  .build/arm64-apple-macosx/release/Ecualizador \
  .build/x86_64-apple-macosx/release/Ecualizador
APP="build/Ecualizador.app"
DMG="build/Ecualizador.dmg"
rm -rf "$APP" build/dmg "$DMG"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Ecualizador"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

if [[ -n "$SIGN_ID" ]]; then
  # Runtime endurecido + sello de tiempo: requisitos de la notarización.
  codesign --force --options runtime --timestamp \
    --entitlements Resources/Ecualizador.entitlements --sign "$SIGN_ID" "$APP"
  codesign --verify --strict --verbose=2 "$APP"
else
  echo "Aviso: sin DEVELOPER_ID, firma ad-hoc (macOS mostrará la advertencia al abrir)."
  codesign --force --sign - --timestamp=none "$APP"
fi

mkdir -p build/dmg
cp -R "$APP" build/dmg/
ln -s /Applications build/dmg/Aplicaciones
hdiutil create -volname "Ecualizador" -srcfolder build/dmg -ov -format UDZO "$DMG" >/dev/null
rm -rf build/dmg "$BIN"

if [[ -n "$SIGN_ID" ]]; then
  codesign --force --timestamp --sign "$SIGN_ID" "$DMG"
  if [[ -n "$NOTARY" ]]; then
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY" --wait
    xcrun stapler staple "$DMG"
    spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
  else
    echo "Aviso: sin NOTARY_PROFILE no se notarizó; macOS seguirá advirtiendo."
  fi
fi
echo "Listo: $DMG"
