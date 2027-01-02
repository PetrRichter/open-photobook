# Seeing the app work without touching it

- `./check.sh <Stage|Hands|Canvas|Flow|Live|Book|Tools|Print|Trips|Intro|Shop|Notes|Shapes|Suggest|Guide|Languages|Gallery|Overlaps>` checks the real window without a person: a folder of photos in
  `PB_DEMO` (else `../demo-12`; `README.md`, "By hand", has the two commands that paint one), books in `.build/check-books/<Name>`, pictures and frame times in `.build/shots/<Name>`.
  It opens a window for at most 90 s, or `PB_LIMIT=<seconds>`. `PB_WATCH=1` keeps it in front, to look on. `KEEP=1` keeps the books of the last run, which skips the filling.
  Tools, Trips, Shapes and Guide open several windows in turn; `PART=Replace|Layouts|Across|Texts|Numbers|Canvas|Flow|Words|Cover|Designs`, `PART=Albums|Dates|Year|Others`,
  `PART=Landscape|Portrait|New|Sizes` or `PART=Tour|Others|Familiar` picks one.
  `PB_LANG=de|cs|fr|it|es|en-US ./check.sh Languages` (`PART=Views|Panels|Guide|Shop`, up to 240 s each) shows every place with words, normal and in the smallest window; look at the pictures in
  `.build/shots/Languages-<language>`. The app then also has the country's dates, numbers and order of printers (`-AppleLocale`); without `PB_LANG` those of the Mac. `PB_LARGE=1` adds
  "Larger Text and Buttons" and `-large` to the folder. At GitHub a commit with `[languages]` in its message runs it in all six, German and French also large, and keeps `shots-languages-<language>`.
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
  `PB_PAGES` the photos on it (`a.jpeg,b.jpeg/c.jpeg`), `PB_LAYOUTS` the ready-made layouts of its two pages.
- `./make-app.sh store` builds the App Store version into `.build/store`: in Apple's sandbox, with an id and books of its own. `SANDBOX=1 ./check.sh <Name>` runs a
  check in the same sandbox; its photos have to lie beside this folder. At GitHub every test run builds the store version, and `[checks]` runs Print in the sandbox.
- What no check can try, because it needs a person, their photos or a dialog: before an upload to the App Store choose a folder in the store build, quit, start again, and the photos
  are still there; and once with Apple Photos (`ApplePhotos`), whose library no test may touch.

## At GitHub, without a Mac

The same checks run on a virtual Mac there (`.github/workflows/checks.yml`): for a push whose last commit message holds `[checks]`, or by hand (Actions, Window checks,
Run workflow; the field there takes the names of only some checks, and a tick adds every language). `[baseline]` in the message also runs them on `main`, to tell what a change broke from what was broken before.

- **Questions.** A check closes an alert by clicking one of its buttons (`run.answer`), never by taking its `isPresented` back: AppKit crashed in three of ten runs of Trips when a sheet was
  closed in code in the middle of a layout. The app itself never takes a question back in code, and should not begin to.
- **Reading a run.** A group is red when one of its checks has a `false` line, crashed or was stopped (`check.sh` ends with an error), but never for the code of `main`.
  The job summary lists for each check how many lines are true, every `false` line, and `the app crashed` or `stopped after`: whatever came after those two was never looked at. After a crash the check build prints the functions the crashed thread was in (`CrashWords`), and `check.sh` adds what macOS wrote down about it, where it wrote anything: GitHub's Macs do not. Every
  line is meant to be true there, so a `false` is a finding: mend the app or the check, never leave a line that is false now and then. The pictures and the whole logs are in the
  artifact `shots-<group>`, kept for 14 days.
- **Painted pictures.** `.github/demo-photos.swift` paints a year; its comments say what the checks need from it: a July of some 100 photos and some 14 pages, three trips, 14 days with
  photos up to the 24th. Change it together with a check that needs something else. Painted pictures have no faces, no favourites and no places of their own, nothing of Apple Photos
  is there, and how the app chooses among them (twins, the opening photo) says nothing about real photos.
  A check that needs a face tells the book of one with `see`.
- **`PB_SLOW=1`** is set there: frame times and other times are printed as `not judged here`, and `until` waits four times as long. Judge times on a real Mac. `PB_LIMIT=600` gives each
  window ten minutes.
- The screen there has 1024 x 768 points at one pixel each. The checks still get their 1440 x 900: `CheckRun.freeWindow` keeps macOS from making the window as low as the screen, and
  the lower part lies outside. The first line of every check says the sizes.
- `./test.sh` starts all tests at once, and most want the main actor: there a test that takes a moment by itself can take 90 s. So count turns on the main actor in place of seconds
  (`YearChangeTests.isAsked`), and give a `timeLimit` of five minutes, not one.
  What the app itself leaves out when something was slow is left out there too: `BookModel.refresh` after a slow answer, unless the test sets `slowAnswer`.
- The app is not in front there, so clicks and drags in SwiftUI lists are left out; the log says so.

Writing a check that holds on any Mac and with any photos: take positions from the scene (`stage.rect(of:)`, `stage.view.frame(ofPin:)`, `control`), wait for a state with `until` or `expectSoon`,
keep whatever is dragged 64 points clear of the window's edges (there Canvas moves along under it, `Drag.push`), give a time to `quick` and not to `expect`, and ask `run.july(atLeast:)` before `july[4]`: an index too far ends the app without a word.
Let every step start at a place of its own (`from` in `BookCheck`), or one that goes wrong makes all after it wrong as well.
A flight takes up to 1.35 s, longer on a slow Mac: wait until `stage.isFlying` is false before taking a place to point at or to click, or the grid moves on under the pointer.
What only shows for a while is held until it was looked at, as `SuggestCheck` holds the model's answer; a picture alone can take a second at GitHub.
The pointer stays where a step left it, also in the next view, where a photo may lie under it: `stage.view.point(to: nil)` before a picture of something at rest.
In Book `settle` waits until the controls have left. For a picture of them move the pointer to their line first, as `LanguagesCheck` does; `settle` does not wait for the small pictures
in the side bar either (`tools.hasAllThumbs`).
Compare a remembered book with `model.year.isLike(before)`, never with `==`: what a photo shows is found out in the background and written into the book.
A photo held within 64 points of the window's edge keeps the window moving along (`Drag.push`), and the page goes on under a hand that holds still: a drop 3 points inside a
page there fell on the page beside it, now and then. Let go only where `Drag.push` is nil, after `until` the camera stands and `stage.hit` finds the page under the hand, and
print what was there, as `CanvasCheck` does for the photo that goes into another month.

## What the pictures do not show

- No photo counts as a receipt in a check (`model.isUseful` in `CheckRun.start`): what Apple says of painted pictures is chance. Trips names three of its own, and an album by dates (`FolderLibrary.trips`).
- Pictures of the window: `CheckRun.shot` draws the stage with `CARenderer` (`cacheDisplay` ignores `zPosition` and takes
  seconds) and imitates the glass, which macOS leaves out. Judge the real glass only in the running app.
- `.glassProminent` in an active window wipes out in `CheckRun.shot` whatever is drawn around it. On a plain ground use `PanelButton`.
- System colours (`.red`, `.green`) on glass come out as plain ink in `CheckRun.shot`; `Sign` in `PrintCheckView.swift` has its own.
- `CheckRun.real(name)` takes the picture macOS itself shows, with the true glass (`ScreenCaptureKit`, the app's own window only, no permission needed). Use it for
  panels full of photos or covers, whose greys `shot` repaints as ink, and for the bookshelf and everything in it: its light ground comes out there as a dark slab. In `shot` the
  buttons that stand on the stage ("Make Pages") also lie over every panel, which they do not in the window. It takes a moment: `shot` stays the one for things that move.
- Going back in a check: `while model.year != before, model.canUndo`, never only `canUndo`, or the pages made at the start are gone too.
