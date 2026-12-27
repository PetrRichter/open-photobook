# Open Photobook

Mac app that turns photos from Apple Photos into print-ready photo books: years with their months, trips, albums, any span of days.
Swift + SwiftUI, built with SwiftPM from the command line. There is no Xcode project, and Xcode is not installed.

## Commands

- `./test.sh` runs all tests; plain `swift test` cannot find Apple's Testing framework here.
- `./make-app.sh` builds `Open Photobook.app`.
- `./make-app.sh store` builds the App Store version into `.build/store`: in Apple's sandbox, with an id and books of its own. `SANDBOX=1 ./check.sh <Name>` runs a
  check in the same sandbox.
- `./check.sh <Stage|Hands|Canvas|Flow|Live|Book|Tools|Print|Trips|Intro>` checks the real window without a person: demo photos from
  `../demo-12` (or `PB_DEMO`), books in `.build/check-books/<Name>`, pictures and frame times in `.build/shots/<Name>`.
  It opens a window for at most 90 s. `KEEP=1` keeps the books of the last run, which skips the filling.
  Tools and Trips open several windows in turn; `PART=Canvas|Flow|Cover` or `PART=Albums|Dates|Year|Others` picks one.
  Intro plays someone's first time; run it with few photos, a full year and an empty folder as `PB_DEMO`. Every other check starts with the intro seen.
  Add a check in `Checks/<Name>Check.swift`; `CheckRun` has the hands (click, drag, keys, scroll), `frames` and `shot`.
- `./show.command` (or a double-click) plays the best moments for someone watching, then leaves the window to them; `Checks/Showcase.swift`
  holds the moments, `PB_PICTURES=1` saves pictures to `.build/show`. Something new worth seeing gets its moment there.
- `PB_DEMO=<sample year> ./check.sh Pictures` fills a year and takes the pictures of all views, light and dark, for the README.
  `PB_COVER` (part of a file name) picks the cover photo, `PB_SPREAD` the open double page of July.
- `Brand/` holds the icon and the word. `bloom.js` draws the icon, `Brand/make-icon.sh` turns it into `AppIcon.icns`; only needed after a change there.
- **Never start a program built here by hand.** Only the check build (`-DCHECKS`, `make-app.sh check`) knows demo photos and
  refuses to start without `PB_DEMO` and `PB_BOOKS`; the release app always opens the real books.

## Conventions that bite if ignored

- The Apple Photos library is read only. Nothing may change it.
- A photo is on one page or in the tray (`aside`), never in two places. Every edit in `YearBook.swift` and `Model.swift` keeps that true.
- `BookModel.opened` holds only the *other* years and books. The open one lives in `year`; an old copy of it must never win, and a
  deleted or replaced book must leave `opened`, or the next save writes its files again.
- A trip or any other book is a `YearBook` with `own`: its number (10,000 and up) stands where a year has its year, its chapters 1...n where
  a year has months. Ask `year.numbers`, `name(_:)` and `title`; never write `1...12` or a month's name in a view.
- `TreeLayouter` works out automatic pages and is our own work. Never read or copy the code of other layout programs for it (the AGPL
  one used before was removed; ours is Apache-2.0 with the Commons Clause, see `LICENSE`). Its weights were tuned on some 500 pages: change one only
  after looking at many pages of 1 to 12 photos.
- A page is either automatic (`TreeLayouter`, photos whole) or uses a `LayoutTemplate` (photos cropped to its cells).
  Positions go stale when photos, text, border or template change; `Page.needsLayout` decides that in one place.
- Fonts for measuring and PDFs go through `Fonts`: asking macOS for them from many threads at once froze the app.
- `Printers.swift` holds what the printers publish, as plain data; sources in `docs/research.md`. Never estimate a size or a spine: a product without
  published sizes has `side: nil`, and the app asks for `TemplateSizes`. Another paper or book needs its own table.
- In the app every page is `PageSize.trim` wide and `CoverSheet` counts in the same mm, whatever is printed. Only `PrintPDF` makes files of the real
  size (`PrintFormat.scale`); compare points, dpi and real mm with it. A book without a `product` is Saal's 28x28.
- `Cover.items(on:)` decides where everything on the cover goes; the screen and the PDF both draw that list.
- Near-identical limits in `Draft.swift` were measured on real photos; the July 2025 car case is a test.
- `Stage` shows the year, `Placement` (one per view, `Views/`) says where everything lies, `StageView` moves layers there.
  `Stage/Scene.swift` is the contract. Views never touch layers; the book changes only through `BookModel.edit` and `drop`.
- `Placement.scene` runs for every frame the camera moves: pure, and cached for whatever does not depend on the camera.
  Name photos with `PhotoNames`, pages first, then loose, or they jump instead of flying when the view changes.
- In Live a photo on a page is there twice: the page has its real name, the grid `PhotoID.inGrid`. Look photos up by id, not by
  `photo.id`, and move only the real one. What stays in the window while the grid scrolls has `Place.isInWindow`.
- A placement with a state of its own calls `stage.changed()` (things spring there) or `stage.again()` (straight, next frame too).
- What a view plays by itself (`Placement.play`, `staged`: a month filling itself, a carried spread) is laid over the finished scene.
  The book is changed first and never waits for it.
- The Canvas wall (`WallShape`) gives a month without pages the room its pages will need, so filling moves no other month.
- Flow's `camera.morph` is -1 for the wall, 0 for the rows, 1 for the pages, and 1 to 2 for the straight way from pages to the wall (2 is
  the same picture as -1). `camera.rows` moves rows or wall only on the way and is 0 at rest; go through `FlowPlacement.moved`,
  `setMorph` or `morph(to:)`, never set `morph` alone.
- The opening (`Stage/Opening.swift`): photos stand as grey paper and get their colour in a wave from the middle; any click, key or scroll ends it.
  The intro (`Shell/Intro.swift`) shows by itself only to someone without books and without the settings `year` and `introSeen`. Its grey photos
  (`Stage/Scatter.swift`, drawn by `GreyPhoto`; never put a real photo into the app) lie on the stage, and `StageView.open` lets photos of the book take over from them.
- To dim much at once use `StageScene.veil`, not a thousand opacities.
- Everything on the stage moves by `StageView.step(dt)`, never by its own clock or a Core Animation animation, so that it can
  be stepped evenly for videos. Only the cross-fade for reduced motion is an exception.
- What is tried on, cropped or typed first lies over the scene (`Tools.laid`); the book gets it in one `BookModel.edit`. The page
  itself draws typed text, `Hands` only adds the cursor: do not lay a text field over it, it would never stand exactly the same.
- A layer over the stage must take the size it is offered. One that asks for the stage's size makes the window grow.
- SwiftUI glass that changes size costs 5 to 10 ms a frame. Do not animate it while the camera flies.
- `.glassProminent` in an active window wipes out in `CheckRun.shot` whatever is drawn around it. On a plain ground use `PanelButton`.
- System colours (`.red`, `.green`) on glass come out as plain ink in `CheckRun.shot`; `Sign` in `PrintCheckView.swift` has its own.
- Do not move the keyboard focus right in `onDisappear`: without animation the whole SwiftUI window then stops updating. Use a `Task`.
- `PrintCheck` measures with the code that draws. A new way for a page or the cover to go wrong in print gets its `Kind` there.
- Pictures of the window: `CheckRun.shot` draws the stage with `CARenderer` (`cacheDisplay` ignores `zPosition` and takes
  seconds) and imitates the glass, which macOS leaves out. Judge the real glass only in the running app.
- `BookTurner` (`PageTurnerMetal.swift`), used by Book and Live, draws the book in one Metal layer that always holds the whole picture. At rest it lies under
  the stage's pages, while something bends or leans it lies over them; the hand-over is only `zPosition`. That works because its page
  textures are put together from the very pictures `StageView` shows. Change how a page looks there (fold, text, crop) and in
  `PageTextures` and the page shader together; `./check.sh Book` compares the pixels.
- The Metal layer appears in `CheckRun.shot` because `StageView.picture` hands the turners' layers to `CARenderer` beside `world`; it
  shows what was presented last. To step the stage by itself, for a video, set `BookTurner.waits`, or frames may be left out: the
  turner asks macOS for pictures in the background and never lets the window wait for one.
- `LeavesTests` and `PageTurnerLeaves.swift` hold the whole logic of turning, in page sides, without Metal.
- Shell scripts use bash: a folder hook in zsh can end `set -e` scripts silently.

## Where to read what

- **Printers, file rules, sources** → [`docs/research.md`](docs/research.md)
