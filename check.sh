#!/bin/bash
# Checks the real window without a person: ./check.sh <Stage|Hands|Canvas|Flow|Live|Book|Tools|Print|Trips|Intro|Shop|Notes|Shapes|Suggest|Guide|Languages|Gallery>
# Opens a window with demo photos for at most 90 s (Languages: 240 s). Pictures land in .build/shots/<Name>, with PB_LANG in <Name>-<language>, with PB_LARGE=1 (larger text and buttons) in <Name>-large. KEEP=1 keeps the books of the last run.
# The checks find controls by their English names, so the app runs in English whatever the Mac is set to; PB_LANG=de, cs, fr, it, es or en-US starts it in that language,
# with the dates and numbers of the country it is named after.
set -eo pipefail
cd "$(dirname "$0")"
NAME=${1:?which check?}
# The app only asks whether these are there, and a workflow can only leave them empty.
for V in PB_LANG PB_LARGE SANDBOX; do [ -n "${!V}" ] || unset $V; done
REGION=()
case "$PB_LANG" in de) REGION=(-AppleLocale de_DE);; cs) REGION=(-AppleLocale cs_CZ);; fr) REGION=(-AppleLocale fr_FR);; it) REGION=(-AppleLocale it_IT);; es) REGION=(-AppleLocale es_ES);; en-US) REGION=(-AppleLocale en_US);; esac
DEMO=${PB_DEMO:-$(cd .. && pwd)/demo-12}
BOOKS="$PWD/.build/check-books/$NAME" SHOTS="$PWD/.build/shots/$NAME${PB_LANG:+-$PB_LANG}${PB_LARGE:+-large}"
[ -d "$DEMO" ] || { echo "No demo photos at $DEMO. How to get some: README.md, \"By hand\"."; exit 1; }
if [ -z "$BUILT" ]; then
  LOG=$(./make-app.sh check 2>&1) || { echo "$LOG" | grep -A3 "error:"; exit 1; }
  # One window at a time, also when several worktrees check at once: they would slow each other down.
  BUILT=1 exec lockf -k ../.photobook-check.lock "$PWD/check.sh" "$NAME"
fi
[ -n "$KEEP" ] || rm -rf "$BOOKS"
rm -rf "$SHOTS"; mkdir -p "$BOOKS" "$SHOTS"
# The tools, the trips, the shapes and the guide have too much to show for one window, so they open several, one after the other.
PARTS=all; [ "$NAME" != Tools ] || PARTS=${PART:-Replace Layouts Across Texts Numbers Canvas Flow Words Cover}
[ "$NAME" != Trips ] || PARTS=${PART:-Albums Dates Year Others}
[ "$NAME" != Shapes ] || PARTS=${PART:-Landscape Portrait New Sizes}
[ "$NAME" != Guide ] || PARTS=${PART:-Tour Others Familiar}
[ "$NAME" != Languages ] || PARTS=${PART:-Views Panels Guide Shop}
# A slow Mac, like the virtual ones at GitHub, needs longer: PB_LIMIT=<seconds>.
# PB_SLOW=1 goes on to the app: there it waits longer and tells times without judging them.
CODE=0 LIMIT=${PB_LIMIT:-90}; [ "$NAME" != Languages ] || LIMIT=${PB_LIMIT:-240}
for P in $PARTS; do
  [ "$PARTS" = all ] || echo "part: $P"
  # After a crash macOS asks at the next start whether to reopen the windows, and every check would wait for that answer.
  PB_DEMO="$DEMO" PB_BOOKS="$BOOKS" PB_SHOTS="$SHOTS" PB_ONLY="$NAME" PB_PART="$P" ".build/Open Photobook Check.app/Contents/MacOS/PhotoBook" -ApplePersistenceIgnoreState YES -AppleLanguages "(${PB_LANG:-en})" "${REGION[@]}" 2>&1 &
  APP=$!
  ( sleep $LIMIT; kill $APP ) >/dev/null 2>&1 &
  TIMER=$!
  STATUS=0; wait $APP || STATUS=$?
  kill $TIMER 2>/dev/null || true; wait $TIMER 2>/dev/null || true
  [ $STATUS = 0 ] || CODE=$STATUS
  # Whatever came after that was never looked at.
  if [ $STATUS = 143 ]; then echo "stopped after $LIMIT s"; elif [ $STATUS -gt 128 ]; then echo "the app crashed (signal $((STATUS - 128))) after the last line above"; fi
done
# macOS stops updating Metal layers then, so the turner's picture stays old and the comparisons of Book fail.
if ioreg -n Root -d1 | grep '"CGSSessionScreenIsLocked"=Yes' >/dev/null; then echo "The screen is locked: do not trust the pictures and times of this run."; fi
echo "Pictures: $SHOTS"
exit $CODE
