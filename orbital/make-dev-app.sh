#!/bin/bash
# Builds a debug bundle for development iteration and launches it directly.
# Replaces `swift run --package-path orbital Orbital`.
#
#   orbital/make-dev-app.sh <app-dir>
#
# Every run mode assembles a real .app bundle — there is no unbundled dev
# path. The bundle identifier/name are always stamped to a fixed dev value
# (regardless of what <app-dir>/Info.plist says), so dev data never collides
# with a real packaged app's Application Support/Logs.
set -euo pipefail

if [ $# -ne 1 ]; then
    echo "usage: $0 <app-dir>" >&2
    exit 64
fi

APPDIR=$1
ORBITAL_DIR="$(cd "$(dirname "$0")" && pwd)"
OUT="$ORBITAL_DIR/.build/dev-app/Orbital.app"

if [ ! -f "$APPDIR/Info.plist" ]; then
    echo "error: $APPDIR/Info.plist not found" >&2
    exit 66
fi

swift build --package-path "$ORBITAL_DIR"

rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"

cp "$ORBITAL_DIR/.build/debug/Orbital" "$OUT/Contents/MacOS/Orbital"
cp "$ORBITAL_DIR/.build/debug/OrbitalWatchdog" "$OUT/Contents/MacOS/OrbitalWatchdog"
cp "$APPDIR/Info.plist" "$OUT/Contents/Info.plist"
for entry in "$APPDIR"/*; do
    [ "$(basename "$entry")" = "Info.plist" ] && continue
    cp -RL "$entry" "$OUT/Contents/Resources/"
done

plutil -replace CFBundleIdentifier -string local.orbital.dev "$OUT/Contents/Info.plist"
plutil -replace CFBundleName -string "Orbital Dev" "$OUT/Contents/Info.plist"

# Ad-hoc signature: required for arm64, sufficient for local use.
codesign --force --deep --sign - "$OUT"

exec "$OUT/Contents/MacOS/Orbital"
