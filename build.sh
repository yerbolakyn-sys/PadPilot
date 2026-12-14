#!/bin/bash
# Сборка PadPilot.app.
#   ./build.sh            — собрать в build/PadPilot.app
#   ./build.sh --install  — собрать и установить в /Applications
set -euo pipefail
cd "$(dirname "$0")"

APP="build/PadPilot.app"
echo "▸ Компиляция…"
swift build -c release

echo "▸ Сборка $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/PadPilot" "$APP/Contents/MacOS/PadPilot"
cp Resources/Info.plist "$APP/Contents/Info.plist"

if [ ! -f build/AppIcon.icns ]; then
  echo "▸ Иконка"
  ICONSET="build/AppIcon.iconset"
  rm -rf "$ICONSET"; mkdir -p "$ICONSET"
  swift Scripts/make_icon.swift build/icon_1024.png >/dev/null
  for s in 16 32 128 256 512; do
    sips -z $s $s build/icon_1024.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) build/icon_1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Постоянная подпись нужна, чтобы разрешение «Универсальный доступ» не сбрасывалось после пересборки.
SIGN_ID="${SIGN_ID:-$(security find-identity -v -p codesigning 2>/dev/null | awk '/Apple Development/ {print $2; exit}')}"
SIGN_ID="${SIGN_ID:--}"
echo "▸ Подпись (${SIGN_ID:0:8}…)"
codesign --force --sign "$SIGN_ID" "$APP" 2>/dev/null || codesign --force --sign - "$APP"

if [[ "${1:-}" == "--install" ]]; then
  echo "▸ Установка в /Applications"
  pkill -x PadPilot 2>/dev/null || true
  rm -rf /Applications/PadPilot.app
  cp -R "$APP" /Applications/
  open /Applications/PadPilot.app
  echo "✓ Установлено: /Applications/PadPilot.app"
else
  echo "✓ Готово: $APP"
fi
