---
name: see-it-run
description: See Open Photobook work, or prove that a change works in its real window. Use after any visible change, when someone asks to try or show the app, and when a ./check.sh run fails.
---

# See it run

The app can play itself: `check.sh` builds a version that only knows a folder of photos and throwaway books, clicks and drags in the real window, prints `what: true|false`
lines and saves pictures. Apple Photos and the person's real books are never opened.

1. **Photos.** The repo holds none. Paint a year of pictures beside it, where `check.sh` looks for one:
   `mkdir -p .build && swiftc -O .github/demo-photos.swift -o .build/demo-photos && .build/demo-photos ../demo-12`. Painted pictures have no faces and no favourites. For those, and for the
   show, ask the person for a folder of their own, outside the repo, and pass it as `PB_DEMO`: `<year>/<number>-<Month>/<Album>/<photo>.jpeg`, about 40 a month and in July about 100, in three albums and
   a "Camera Roll"; with fewer, checks that want six double pages in July stop early. Files must end in `.jpeg` and carry the date they were taken. Without a Mac let the checks run at GitHub, see below.
2. **Tests first:** `./test.sh`. Done when it says that all tests passed and all texts are there.
3. **Choose the checks** your change can break:

   | Changed | Run |
   |---|---|
   | a view | `Canvas`, `Flow`, `Live` or `Book` |
   | dragging, the camera, layers | `Stage`, `Hands` |
   | side bar, crop, layouts, text | `Tools` (`PART=Replace`, `Layouts`, `Across`, `Texts`, `Numbers`, `Canvas`, `Flow`, `Words`, `Cover` for one of them) |
   | notes, suggestions, guide, intro | `Notes`, `Suggest`, `Guide`, `Intro` |
   | page shapes, printing | `Shapes`, `Print` |
   | the automatic layout | `Gallery`, before and after; look at its sheets and `diff` its `gallery.txt` |
   | trips and albums | `Trips` |
   | extras, the purchase | `Shop` |
   | any visible word | `PB_LANG=de ./check.sh Languages`, then `cs`, `fr`, `it` and `es` |

   One window runs at a time, 90 s at most each. Tell the person a window will open. `KEEP=1` keeps the last books and skips filling them.
4. **Look at the pictures** in `.build/shots/<Name>`, light and dark. Done when every line says `true` and you have looked at each picture your change shows up in.
   The glass in them is imitated; [`docs/agents/checks.md`](../../../docs/agents/checks.md) lists what else differs from the real window.

A new feature gets lines in the check of its area, or its own `Sources/PhotoBook/Checks/<Name>Check.swift` with an entry in `CheckRun.checks`.

**Without a Mac or photos,** GitHub runs the checks with painted pictures: push a commit whose message holds `[checks]`, or start the Window checks workflow by hand; `[baseline]`
also runs them on `main`. The job summary lists each `false` line and each crash, and every line is meant to be true there. Download the artifact `shots-<group>` and look at the pictures.
They show no faces, no favourites and nothing of Apple Photos, and times are not judged (`PB_SLOW`), so what depends on those still needs a real Mac.
[`docs/agents/checks.md`](../../../docs/agents/checks.md) has the rest, also `PB_LIMIT`.

**When a check fails:** first see whether the screen was locked or the window covered (the run says so): then frame times and the picture comparisons of `Book` and `Shapes`
mean nothing; run it again uncovered. A frame time alone, while something else was compiling, is no finding either. With few photos a check may miss a photo it
wants; compare with the same check before your change.

**To show the app to someone:** `PB_DEMO=<folder> ./show.command` plays its best moments for a minute or two and then leaves the window to them.
