# Seeing the app work without touching it

- `./check.sh <Stage|Hands|Canvas|Flow|Live|Book|Tools|Print|Trips|Intro|Shop|Notes|Shapes|Suggest|Guide|Languages|Gallery>` checks the real window without a person: a folder of real photos in
  `PB_DEMO` (else `../demo-12`), books in `.build/check-books/<Name>`, pictures and frame times in `.build/shots/<Name>`.
  It opens a window for at most 90 s. `KEEP=1` keeps the books of the last run, which skips the filling.
  Tools, Trips, Shapes and Guide open several windows in turn; `PART=Replace|Layouts|Across|Texts|Numbers|Canvas|Flow|Words|Cover`, `PART=Albums|Dates|Year|Others`,
  `PART=Landscape|Portrait|New|Sizes` or `PART=Tour|Others|Familiar` picks one.
  `PB_LANG=de|cs ./check.sh Languages` (`PART=Views|Panels|Guide|Shop`, up to 240 s each) shows every place with words, normal and in the smallest window; look at the pictures.
  Intro plays someone's first time; run it with few photos, a full year and an empty folder as `PB_DEMO`. Every other check starts with the intro seen.
  Gallery is for whoever touches `TreeLayouter`: 840 automatic pages (1 to 12 photos, three shapes of paper, mixes of photo shapes, with words, with a favourite) as
  tinted rectangles on sheets, `gallery-square-07.png` with 7 photos each, from 13 on with the shapes of the photos in `PB_DEMO`, and every place in `gallery.txt`. Run it before,
  copy `.build/shots/Gallery` away, run it after and `diff` the two `gallery.txt`: the numbers of the lines are the numbers on the sheets. The pages come from
  `BookCore/LayoutGallery.swift`, which the tests use too and the app is built without. A favourite is never smaller than without the mark; the smallest it can still be beside one other
  photo, or seldom among photos of very different shapes: the run counts them.
  Add a check in `Checks/<Name>Check.swift`; `CheckRun` has the hands (click, drag, keys, scroll), `frames` and `shot`.
- `./show.command` (or a double-click) plays the best moments for someone watching, then leaves the window to them; `Checks/Showcase.swift`
  holds the moments, `PB_PICTURES=1` saves pictures to `.build/show`. Something new worth seeing gets its moment there.
- `PB_DEMO=<sample year> ./check.sh Pictures` fills a year and takes the pictures of all views, light and dark, for the README and the website.
  `PB_COVER` (part of a file name) picks the cover photo, `PB_SPREAD` the open double page of July,
  `PB_PAGES` the photos on it (`a.jpeg,b.jpeg/c.jpeg`).
- `./make-app.sh store` builds the App Store version into `.build/store`: in Apple's sandbox, with an id and books of its own. `SANDBOX=1 ./check.sh <Name>` runs a
  check in the same sandbox.

## What the pictures do not show

- Pictures of the window: `CheckRun.shot` draws the stage with `CARenderer` (`cacheDisplay` ignores `zPosition` and takes
  seconds) and imitates the glass, which macOS leaves out. Judge the real glass only in the running app.
- `.glassProminent` in an active window wipes out in `CheckRun.shot` whatever is drawn around it. On a plain ground use `PanelButton`.
- System colours (`.red`, `.green`) on glass come out as plain ink in `CheckRun.shot`; `Sign` in `PrintCheckView.swift` has its own.
- `CheckRun.real(name)` takes the picture macOS itself shows, with the true glass (`ScreenCaptureKit`, the app's own window only, no permission needed). Use it for
  panels full of photos or covers, whose greys `shot` repaints as ink. It takes a moment: `shot` stays the one for things that move.
- Going back in a check: `while model.year != before, model.canUndo`, never only `canUndo`, or the pages made at the start are gone too.
