#!/bin/bash
# Checks the real window without a person: ./check.sh <Stage|Hands|Canvas|Flow|Live|Book|Tools|Print|Trips|Intro>
# Opens a window with demo photos for at most 90 s. Pictures land in .build/shots/<Name>. KEEP=1 keeps the books of the last run.
set -eo pipefail
cd "$(dirname "$0")"
NAME=${1:?which check?}
DEMO=${PB_DEMO:-$(cd .. && pwd)/demo-12}
BOOKS="$PWD/.build/check-books/$NAME" SHOTS="$PWD/.build/shots/$NAME"
[ -d "$DEMO" ] || { echo "No demo photos at $DEMO"; exit 1; }
if [ -z "$BUILT" ]; then
  LOG=$(./make-app.sh check 2>&1) || { echo "$LOG" | grep -A3 "error:"; exit 1; }
  # One window at a time, also when several worktrees check at once: they would slow each other down.
  BUILT=1 exec lockf -k ../.photobook-check.lock "$PWD/check.sh" "$NAME"
fi
[ -n "$KEEP" ] || rm -rf "$BOOKS"
rm -rf "$SHOTS"; mkdir -p "$BOOKS" "$SHOTS"
# The tools and the trips have too much to show for one window, so they open several, one after the other.
PARTS=all; [ "$NAME" != Tools ] || PARTS=${PART:-Canvas Flow Cover}
[ "$NAME" != Trips ] || PARTS=${PART:-Albums Dates Year Others}
CODE=0
for P in $PARTS; do
  PB_DEMO="$DEMO" PB_BOOKS="$BOOKS" PB_SHOTS="$SHOTS" PB_ONLY="$NAME" PB_PART="$P" ".build/Open Photobook Check.app/Contents/MacOS/PhotoBook" 2>&1 &
  APP=$!
  ( sleep 90; kill $APP ) >/dev/null 2>&1 &
  TIMER=$!
  wait $APP || CODE=$?
  kill $TIMER 2>/dev/null || true; wait $TIMER 2>/dev/null || true
  [ $CODE != 143 ] || echo "stopped after 90 s"
done
# macOS stops updating Metal layers then, so the turner's picture stays old and the comparisons of Book fail.
if ioreg -n Root -d1 | grep '"CGSSessionScreenIsLocked"=Yes' >/dev/null; then echo "The screen is locked: do not trust the pictures and times of this run."; fi
echo "Pictures: $SHOTS"
exit $CODE
