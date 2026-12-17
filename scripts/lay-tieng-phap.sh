#!/usr/bin/env bash
# Chép lại app học french-a1 vào FrenchA1/ (mục 8. Tiếng Pháp).
# Dùng: bash scripts/lay-tieng-phap.sh /đường/dẫn/tới/french-a1
# Chỉ đọc kho french-a1, không sửa gì bên đó.
set -euo pipefail
SRC="${1:?Cho đường dẫn tới bản sao kho french-a1}"
[ -f "$SRC/app/index.html" ] || { echo "Không thấy $SRC/app/index.html"; exit 1; }
DEST="$(cd "$(dirname "$0")/.." && pwd)/FrenchA1"
rm -rf "$DEST.moi"; mkdir -p "$DEST.moi"
cp -R "$SRC/app/." "$DEST.moi/"
# App iOS tự phục vụ tệp, không cần service worker.
rm -f "$DEST.moi/sw.js" "$DEST.moi/sw-audio.js"
REV=$(git -C "$SRC" rev-parse --short HEAD 2>/dev/null || echo "?")
BR=$(git -C "$SRC" rev-parse --abbrev-ref HEAD 2>/dev/null || echo "?")
echo "nguon: khoinguyen131099-debug/french-a1, nhanh $BR, commit $REV" > "$DEST.moi/NGUON.txt"
rm -rf "$DEST"; mv "$DEST.moi" "$DEST"
du -sh "$DEST"
