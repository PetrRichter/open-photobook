#!/bin/bash
# Double-click to show Open Photobook to someone: it plays its best moments by itself for a minute or two, then you can try it.
# Uses the demo photos in ../demo-12 (or PB_DEMO) and a throwaway book; real books and Apple Photos are never touched.
set -eo pipefail
cd "$(dirname "$0")"
DEMO=${PB_DEMO:-$(cd .. && pwd)/demo-12}
PROGRAM=".build/Open Photobook Check.app/Contents/MacOS/PhotoBook" SHOW="$PWD/.build/show"
[ -d "$DEMO" ] || { echo "No demo photos at $DEMO. How to get some: README.md, \"By hand\"."; exit 1; }
READY="$PWD/.build/show-ready-$(printf %s "$DEMO" | cksum | cut -d" " -f1)"  # other photos, other book
rm -rf "$SHOW"; mkdir -p "$SHOW/books"
echo "Getting ready..."
# If the newest version does not build, the show goes on with the last one that did.
./make-app.sh check > "$SHOW/build.log" 2>&1 || [ -x "$PROGRAM" ] || { grep -A3 "error" "$SHOW/build.log"; exit 1; }
# Window checks wait while the show plays, and it waits for a running one, but not for long: someone is watching.
exec 9>../.photobook-check.lock
lockf -s -t 0 9 || { echo "A test window is still open. The show starts when it closes, in a minute at most."; lockf -s -t 60 9 || true; }
# The book the show opens with is made once and copied each time. shortcut: remove .build/show-ready after a change to how books are saved or filled.
if [ ! -d "$READY" ]; then
  echo "First time: preparing a book, about half a minute. Its window closes by itself."
  rm -rf "$READY.new"; mkdir "$READY.new"
  PB_DEMO="$DEMO" PB_BOOKS="$READY.new" PB_SHOTS="$SHOW" PB_ONLY=ShowPrepare "$PROGRAM" -ApplePersistenceIgnoreState YES -AppleLanguages "(en)" > "$SHOW/prepare.log" 2>&1 9>&- && mv "$READY.new" "$READY" || { echo "That did not work:"; tail -3 "$SHOW/prepare.log"; exit 1; }
fi
cp -R "$READY/." "$SHOW/books/"
echo "Showtime. To stop, press Command-Q in the window."
PB_DEMO="$DEMO" PB_BOOKS="$SHOW/books" PB_SHOTS="$SHOW" PB_ONLY=Showcase "$PROGRAM" -ApplePersistenceIgnoreState YES -AppleLanguages "(en)" > "$SHOW/show.log" 2>&1 9>&- &
APP=$!
trap 'kill $APP 2>/dev/null || true' EXIT
until [ -e "$SHOW/over" ] || ! kill -0 $APP 2>/dev/null; do sleep 1; done
exec 9>&-
wait $APP || true
echo "Done. Double-click show.command to see it again."
