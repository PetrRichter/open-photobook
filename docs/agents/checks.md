# Seeing the app work without touching it

- `./check.sh <Stage|Hands|Canvas|Flow|Live|Book|Tools|Print|Trips|Intro|Shop|Notes|Shapes|Suggest|Guide|Languages|Gallery>` checks the real window without a person: a folder of real photos in
  `PB_DEMO` (else `../demo-12`), books in `.build/check-books/<Name>`, pictures and frame times in `.build/shots/<Name>`.
  It opens a window for at most 90 s, or `PB_LIMIT=<seconds>`. `KEEP=1` keeps the books of the last run, which skips the filling.
  Tools, Trips, Shapes and Guide open several windows in turn; `PART=Replace|Layouts|Across|Texts|Numbers|Canvas|Flow|Words|Cover`, `PART=Albums|Dates|Year|Others`,
  `PART=Landscape|Portrait|New|Sizes` or `PART=Tour|Others|Familiar` picks one.
  `PB_LANG=de|cs|fr|it|es ./check.sh Languages` (`PART=Views|Panels|Guide|Shop`, up to 240 s each) shows every place with words, normal and in the smallest window; look at the pictures in
  `.build/shots/Languages-<language>`. At GitHub a commit with `[languages]` in its message runs it in all five and keeps `shots-languages-<language>`.
  Intro plays someone's first time; run it with few photos, a full year and an empty folder as `PB_DEMO`. Every other check starts with the intro seen.
  Gallery is for whoever touches `TreeLayouter`: 840 automatic pages (1 to 12 photos, three shapes of paper, mixes of photo shapes, with words, with a favourite) as
  tinted rectangles on sheets, `gallery-square-07.png` with 7 photos each, from 13 on with the shapes of the photos in `PB_DEMO`, and every place in `gallery.txt`. Run it before,
  copy `.build/shots/Gallery` away, run it after and `diff` the two `gallery.txt`: the numbers of the lines are the numbers on the sheets. The pages come from
  `BookCore/LayoutGallery.swift`, which the tests use too and the app is built without. A favourite is never smaller than without the mark, but now and then the smallest photo, where a
  larger place would make a worse page: the run counts them.
  Add a check in `Checks/<Name>Check.swift`; `CheckRun` has the hands (click, drag, keys, scroll), `frames` and `shot`.
- `./show.command` (or a double-click) plays the best moments for someone watching, then leaves the window to them; `Checks/Showcase.swift`
  holds the moments, `PB_PICTURES=1` saves pictures to `.build/show`. Something new worth seeing gets its moment there.
- `PB_DEMO=<sample year> ./check.sh Pictures` fills a year and takes the pictures of all views, light and dark, for the README and the website.
  `PB_COVER` (part of a file name) picks the cover photo, `PB_SPREAD` the open double page of July,
  `PB_PAGES` the photos on it (`a.jpeg,b.jpeg/c.jpeg`).
- `./make-app.sh store` builds the App Store version into `.build/store`: in Apple's sandbox, with an id and books of its own. `SANDBOX=1 ./check.sh <Name>` runs a
  check in the same sandbox.

## At GitHub, without a Mac

The same checks run on a virtual Mac there (`.github/workflows/checks.yml`): for a push whose last commit message holds `[checks]`, or by hand (Actions, Window checks,
Run workflow). `[baseline]` in the message also runs them on `main`, to tell what a change broke from what was broken before.

- **Reading a run.** The job summary lists for each check how many lines are true, every `false` line, and `the app crashed` or `stopped after`: whatever came after those two was
  never looked at. Every line is meant to be true there, so a `false` is a finding. The pictures and the whole logs are in the artifact `shots-<group>`, kept for 14 days.
- **Painted pictures.** `.github/demo-photos.swift` paints a year; its comments say what the checks need from it: a July of some 100 photos and 17 pages, three trips, 14 days with
  photos up to the 24th. Change it together with a check that needs something else. Painted pictures have no faces, no favourites and no places of their own, nothing of Apple Photos
  is there, and how the app chooses among them (twins, the opening photo) says nothing about real photos.
- **`PB_SLOW=1`** is set there: frame times and other times are printed as `not judged here`, and `until` waits four times as long. Judge times on a real Mac. `PB_LIMIT=600` gives each
  window ten minutes.
- The screen there has 1024 x 768 points at one pixel each. The checks still get their 1440 x 900: `CheckRun.freeWindow` keeps macOS from making the window as low as the screen, and
  the lower part lies outside. The first line of every check says the sizes.
- The app is not in front there, so clicks and drags in SwiftUI lists are left out; the log says so.

Writing a check that holds on any Mac and with any photos: take positions from the scene (`stage.rect(of:)`, `stage.view.frame(ofPin:)`, `control`), wait for a state with `until` or
`expectSoon`, give a time to `quick` and not to `expect`, and ask `run.july(atLeast:)` before `july[4]`: an index too far ends the app without a word.
Let every step start at a place of its own (`from` in `BookCheck`), or one that goes wrong makes all after it wrong as well.
What only shows for a while is held until it was looked at, as `SuggestCheck` holds the model's answer; a picture alone can take a second at GitHub.
Compare a remembered book with `model.year.isLike(before)`, never with `==`: what a photo shows is found out in the background and written into the book.
A photo held within 64 points of the window's edge keeps the window moving along (`Drag.push`), and the page goes on under a hand that holds still: a drop 3 points inside a
page there fell on the page beside it, now and then. Let go only where `Drag.push` is nil, after `until` the camera stands and `stage.hit` finds the page under the hand, and
print what was there, as `CanvasCheck` does for the photo that goes into another month.

## What the pictures do not show

- Pictures of the window: `CheckRun.shot` draws the stage with `CARenderer` (`cacheDisplay` ignores `zPosition` and takes
  seconds) and imitates the glass, which macOS leaves out. Judge the real glass only in the running app.
- `.glassProminent` in an active window wipes out in `CheckRun.shot` whatever is drawn around it. On a plain ground use `PanelButton`.
- System colours (`.red`, `.green`) on glass come out as plain ink in `CheckRun.shot`; `Sign` in `PrintCheckView.swift` has its own.
- `CheckRun.real(name)` takes the picture macOS itself shows, with the true glass (`ScreenCaptureKit`, the app's own window only, no permission needed). Use it for
  panels full of photos or covers, whose greys `shot` repaints as ink, and for the bookshelf and everything in it: its light ground comes out there as a dark slab. In `shot` the
  buttons that stand on the stage ("Make pages") also lie over every panel, which they do not in the window. It takes a moment: `shot` stays the one for things that move.
- Going back in a check: `while model.year != before, model.canUndo`, never only `canUndo`, or the pages made at the start are gone too.
