#!/bin/bash
# Builds "Open Photobook.app" next to this script. With "check" it builds the self-check instead, into .build: optimised like the
# real app, but it only starts with demo photos and never sees real books.
set -e
cd "$(dirname "$0")"
if [ "$1" = check ]; then
  BUILD=(-c release --scratch-path .build/check -Xswiftc -DCHECKS); APP=".build/Open Photobook Check.app"; ID=local.photobook.check
else
  BUILD=(-c release); APP="Open Photobook.app"; ID=local.photobook.app # the old id: macOS ties the Photos permission to it
fi
swift build "${BUILD[@]}"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $ID" "$APP/Contents/Info.plist"
cp "$(swift build "${BUILD[@]}" --show-bin-path)/PhotoBook" "$APP/Contents/MacOS/"
cp Brand/AppIcon.icns "$APP/Contents/Resources/"
# The fixed requirement lets macOS remember the Photos permission across rebuilds.
codesign -f -s - -r="designated => identifier \"$ID\"" "$APP"
echo "Built $APP"
