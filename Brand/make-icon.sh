#!/bin/bash
# Draws icon.html into AppIcon.icns, icon.png and icon-dark.png. Only needed after a change to the icon.
set -eo pipefail
cd "$(dirname "$0")"
T=$(mktemp -d); trap 'rm -r "$T"' EXIT
swiftc -O snap.swift -o "$T/snap"; mkdir "$T/a.iconset"
for h in 1024 dark 32 16; do "$T/snap" "$PWD/icon.html#$h" "$T/$h.png" 1024 & done; wait
for s in 16 32 128 256 512; do
  for x in 1 2; do
    p=$((s*x)); from=1024; [ $p -gt 32 ] || from=32; [ $p -gt 16 ] || from=16
    name=icon_${s}x$s; [ $x = 1 ] || name=$name@2x
    sips -z $p $p "$T/$from.png" --out "$T/a.iconset/$name.png" >/dev/null
  done
done
iconutil -c icns "$T/a.iconset" -o AppIcon.icns
sips -Z 512 "$T/1024.png" --out icon.png >/dev/null; sips -Z 512 "$T/dark.png" --out icon-dark.png >/dev/null
