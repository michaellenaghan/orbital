#!/bin/bash
# Converts a 1024x1024 PNG into a .icns using only stock macOS tools.
#
#   orbital/make-icns.sh <icon-1024.png> <output.icns>
set -euo pipefail

if [ $# -ne 2 ]; then
    echo "usage: $0 <icon-1024.png> <output.icns>" >&2
    exit 64
fi

SRC=$1
OUT=$2
ICONSET=$(mktemp -d)/icon.iconset
mkdir -p "$ICONSET"

for size in 16 32 128 256 512; do
    sips -z $size $size "$SRC" --out "$ICONSET/icon_${size}x${size}.png" > /dev/null
    double=$((size * 2))
    sips -z $double $double "$SRC" --out "$ICONSET/icon_${size}x${size}@2x.png" > /dev/null
done

iconutil -c icns "$ICONSET" -o "$OUT"
rm -rf "$(dirname "$ICONSET")"
echo "Built $OUT"
