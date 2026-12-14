#!/bin/zsh
# Запись экрана для демо-ролика PadPilot.
#   Scripts/record.sh [секунд]   — по умолчанию 180; остановить раньше: Ctrl+C
set -e
cd "$(dirname "$0")/.."
mkdir -p Demo
OUT="Demo/raw-$(date +%H%M%S).mov"
SECS="${1:-180}"
echo "Запись начнётся через 3 секунды (до ${SECS} с, Ctrl+C — остановить)."
echo "Не забудьте: меню PadPilot → «Демо-режим для записи видео»."
for i in 3 2 1; do echo "  $i…"; sleep 1; done
echo "● Запись → $OUT"
# -v видео, -V лимит секунд, -C курсор, -k показывать клики
trap 'echo; echo "■ Остановлено"' INT
screencapture -v -C -k -V "$SECS" "$OUT" || true
ls -lh "$OUT" 2>/dev/null && echo "Готово: $OUT"
