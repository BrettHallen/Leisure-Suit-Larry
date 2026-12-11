#!/usr/bin/env bash
# Packs a build of the remake for players: the program, README.txt,
# NOTICE.txt and the licences (LICENSES/), into
# OUT/lsl1-sdl3-<os>.(zip|tar.gz).
#   dist/package.sh BUILD_DIR OUT_DIR macos|windows|linux
# Nothing from the game goes in: there is none in the build.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
build=$(cd "$1" && pwd)
mkdir -p "$2"
out=$(cd "$2" && pwd)
os=$3
stage=$(mktemp -d)/LSL1
mkdir -p "$stage/LICENSES"
cp "$here/README.txt" "$here/NOTICE.txt" "$stage/"
for l in "$root/LICENSE" "$root/../../LICENSE"; do
    [ -f "$l" ] && { cp "$l" "$stage/LICENSE.txt"; break; }
done
sdl=$(find "$build" -path '*sdl3-src/LICENSE.txt' | head -1)
[ -n "$sdl" ] || sdl=${SDL_LICENSE:-}
[ -f "$sdl" ] || { echo "no SDL licence found (SDL_LICENSE=...)"; exit 1; }
cp "$sdl" "$stage/LICENSES/SDL3-zlib.txt"
font="$root/../Original_IBM/ibm-ega__8x8.bin"     # (the IBM EGA 8x8 ROM font the game's text used)
[ -f "$font" ] || { echo "no ROM font at $font"; exit 1; }
case $os in
macos)
    cp -R "$build/lsl1.app" "$stage/Leisure Suit Larry.app"
    cp "$font" "$stage/Leisure Suit Larry.app/Contents/Resources/"
    codesign --force --deep -s - "$stage/Leisure Suit Larry.app"
    (cd "$stage/.." && ditto -c -k --keepParent LSL1 "$out/lsl1-sdl3-macos.zip") ;;
windows)
    exe=$(find "$build" -name lsl1.exe | head -1)
    cp "$exe" "$font" "$stage/"
    (cd "$stage/.." && 7z a -tzip "$out/lsl1-sdl3-windows.zip" LSL1 > /dev/null) ;;
linux)
    cp "$build/lsl1" "$font" "$stage/"
    strip "$stage/lsl1"
    (cd "$stage/.." && tar -czf "$out/lsl1-sdl3-linux.tar.gz" LSL1) ;;
*)  echo "macos, windows or linux"; exit 2 ;;
esac
rm -rf "$(dirname "$stage")"
ls -l "$out"
