#!/bin/bash
# Draws icon.html into AppIcon.icns, icon.png and icon-dark.png. Only needed after a change to the icon.
set -eo pipefail
cd "$(dirname "$0")"
T=$(mktemp -d); trap 'rm -r "$T"' EXIT
swiftc -O snap.swift -o "$T/snap"; mkdir "$T/a.iconset"
"$T/snap" "$PWD/icon.html" "$T/1024.png" 1024; "$T/snap" "$PWD/icon.html#dark" "$T/dark.png" 1024
for s in 16 32 128 256 512; do
  sips -z $s $s "$T/1024.png" --out "$T/a.iconset/icon_${s}x$s.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$T/1024.png" --out "$T/a.iconset/icon_${s}x$s@2x.png" >/dev/null
done
iconutil -c icns "$T/a.iconset" -o AppIcon.icns
sips -Z 512 "$T/1024.png" --out icon.png >/dev/null; sips -Z 512 "$T/dark.png" --out icon-dark.png >/dev/null
