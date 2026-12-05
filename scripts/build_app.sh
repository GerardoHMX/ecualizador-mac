#!/bin/zsh
# Compila y empaqueta Ecualizador.app (firma ad-hoc).
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG="${1:-release}"
swift build -c "$CONFIG"
APP="build/Ecualizador.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp ".build/$CONFIG/Ecualizador" "$APP/Contents/MacOS/Ecualizador"
cp Resources/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$APP"
echo "Listo: $APP"
