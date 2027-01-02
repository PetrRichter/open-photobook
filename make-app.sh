#!/bin/bash
# Builds "Open Photobook.app" next to this script. With "check" it builds the self-check instead, into .build: optimised like the
# real app, but it only starts with demo photos and never sees real books. "store" builds the App Store version, also into .build: it runs in
# Apple's sandbox under an id of its own, so its books lie in a place of their own, and it sells the extras (Shell/Shop.swift). SANDBOX=1 puts the self-check into the same sandbox.
set -e
cd "$(dirname "$0")"
if [ "$1" = check ]; then
  BUILD=(-c release --scratch-path .build/check -Xswiftc -DCHECKS); APP=".build/Open Photobook Check.app"; ID=local.photobook.check
  [ -z "$SANDBOX" ] || ID=$ID.sandbox
elif [ "$1" = store ]; then
  BUILD=(-c release --scratch-path .build/store/build -Xswiftc -DSTORE); APP=".build/store/Open Photobook.app"; ID=com.open-photobook.app
else
  BUILD=(-c release); APP="Open Photobook.app"; ID=local.photobook.app # the old id: macOS ties the Photos permission to it
fi
swift build "${BUILD[@]}"
# Put together and signed elsewhere: in a folder that iCloud looks after, such as Documents, macOS marks every app, and codesign refuses marked ones.
DONE=$APP; APP="$(mktemp -d)/$(basename "$DONE")"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $ID" "$APP/Contents/Info.plist"
cp "$(swift build "${BUILD[@]}" --show-bin-path)/PhotoBook" "$APP/Contents/MacOS/"
cp -R Brand/AppIcon.icns Places/places.bin Languages/*.lproj "$APP/Contents/Resources/"
# Whoever passes the app on passes on its licence with it. The App Store version comes under the store's own terms.
[ "$1" = store ] || cp LICENSE "$APP/Contents/Resources/"
# American English differs only in spelling. macOS takes all texts of a language from one folder, so what counts something lies there too.
cp Languages/en.lproj/Localizable.stringsdict "$APP/Contents/Resources/en-US.lproj/"
RIGHTS=()
if [ "$1" = store ] || { [ "$1" = check ] && [ -n "$SANDBOX" ]; }; then
  cp Store.entitlements .build/rights.plist; RIGHTS=(--entitlements .build/rights.plist)
  # the check reads its demo photos and leaves its books and pictures next to this folder; nothing else is opened up
  if [ "$1" = check ]; then
    KEY="com.apple.security.temporary-exception.files.absolute-path.read-write"
    /usr/libexec/PlistBuddy -c "Add :$KEY array" -c "Add :$KEY:0 string $(cd .. && pwd -P)/" .build/rights.plist
  fi
fi
if [ -n "$SIGN" ]; then
  # For a download: SIGN names a Developer ID certificate in the keychain. Apple only notarizes apps with the hardened runtime,
  # and under it reading Photos has to be asked for by name.
  [ ${#RIGHTS[@]} -gt 0 ] || { cp Brand/Download.entitlements .build/rights.plist; RIGHTS=(--entitlements .build/rights.plist); }
  codesign -f -s "$SIGN" --options runtime --timestamp "${RIGHTS[@]}" "$APP"
else
  # The fixed requirement lets macOS remember the Photos permission across rebuilds.
  codesign -f -s - ${RIGHTS[@]+"${RIGHTS[@]}"} -r="designated => identifier \"$ID\"" "$APP"
fi
rm -rf "$DONE"; mkdir -p "$(dirname "$DONE")"; mv "$APP" "$DONE"; rmdir "$(dirname "$APP")"
echo "Built $DONE"
