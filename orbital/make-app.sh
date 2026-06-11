#!/bin/bash
# Assembles an Orbital app bundle.
#
#   orbital/make-app.sh <app-dir> <output.app>
#
# Convention: <app-dir>/Info.plist becomes Contents/Info.plist; everything
# else in <app-dir> is copied into Contents/Resources with symlinks resolved
# (so a shared server binary can be a symlink in the app dir).
set -euo pipefail

if [ $# -ne 2 ]; then
    echo "usage: $0 <app-dir> <output.app>" >&2
    exit 64
fi

APPDIR=$1
OUT=$2
ORBITAL_DIR="$(cd "$(dirname "$0")" && pwd)"

if [ ! -f "$APPDIR/Info.plist" ]; then
    echo "error: $APPDIR/Info.plist not found" >&2
    exit 66
fi

swift build -c release --package-path "$ORBITAL_DIR"

rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"

cp "$ORBITAL_DIR/.build/release/Orbital" "$OUT/Contents/MacOS/Orbital"
cp "$ORBITAL_DIR/.build/release/OrbitalWatchdog" "$OUT/Contents/MacOS/OrbitalWatchdog"
cp "$APPDIR/Info.plist" "$OUT/Contents/Info.plist"
for entry in "$APPDIR"/*; do
    [ "$(basename "$entry")" = "Info.plist" ] && continue
    cp -RL "$entry" "$OUT/Contents/Resources/"
done

# Ad-hoc signature: required for arm64, sufficient for local use.
codesign --force --deep --sign - "$OUT"

echo "Built $OUT"
