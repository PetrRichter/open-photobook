# The stage, the four views, the turning page

Rules of `Sources/PhotoBook/Stage`, `Views`, `PageTurner*.swift` and `Shell/Intro.swift`, `Shell/Guide.swift`.

## The stage

- `Stage` shows the year, `Placement` (one per view, `Views/`) says where everything lies, `StageView` moves layers there.
  Its files are one type: `StageView.swift` holds what is stored, `StageViewBodies.swift` what lies there, `StageViewScene.swift` takes over a scene, `StageViewFrame.swift` draws each
  frame, and beside them are `StageViewOpening`, `StageViewPins` (controls that stick to something), `StageViewHands` (pointer and keys) and `StageViewPicture` (for checks).
  `Stage/Scene.swift` is the contract. Views never touch layers; the book changes only through `BookModel.edit` and `drop`.
- `Placement.scene` runs for every frame the camera moves: pure, and cached for whatever does not depend on the camera.
  Name photos with `PhotoNames`, pages first, then loose, or they jump instead of flying when the view changes.
- Ask `spread.shown(page)` for the page before `spots`. A photo across both pages is one `PhotoSpot`, the left page's, as wide as both; `isHalf: true` gives each page its part, for pictures of
  one page (the turner's textures, the side bar). What lays other versions of pages over a scene goes through `year.shown(with:)`, or the page beside is forgotten.
- In Live a photo on a page is there twice: the page has its real name, the grid `PhotoID.inGrid`. Look photos up by id, not by
  `photo.id`, and move only the real one. What stays in the window while the grid scrolls has `Place.isInWindow`.
- A placement with a state of its own calls `stage.changed()` (things spring there) or `stage.again()` (straight, next frame too).
- What a view plays by itself (`Placement.play`, `staged`: a month filling itself, a carried spread) is laid over the finished scene.
  The book is changed first and never waits for it.
- `Stage.reduceMotion` follows this Mac's setting unless `isCalm` says otherwise. GitHub's Macs ask for less motion: a test or check that
  needs one or the other sets `isCalm`. Without motion there is no flight, so nothing may wait for one to learn where the camera goes.
  In SwiftUI the same holds: `Stage.barSpring` in place of `Rail.spring`, `.opacity` in place of a transition that slides or grows.
- A held photo goes where `Drag.goal` says. Within 64 points of an edge the window moves along (`Drag.push`), and `Stage.advance` asks for the goal again after every such step:
  a drop takes what lies under the hand in the last frame, not what did when the hand stopped (`aPhotoHeldStillAtTheEdgeGoesToWhatLiesUnderItWhenItIsLetGo`).
- To dim much at once use `StageScene.veil`, not a thousand opacities.
- Everything on the stage moves by `StageView.step(dt)`, never by its own clock or a Core Animation animation, so that it can
  be stepped evenly for videos. Only the cross-fade for reduced motion is an exception.
- `isHome` is about the camera (at the top of a scrolled view it is true); whether the top bar offers Back says `hasBack`. `Goal.all` is the top of a scrolled view; the whole book is
  `showWhole`. `month` never names a month without pages in Live: ask `emptyMonth`, which `show` uses too, for such a month has no spread to go to.
- After undo and redo `BookModel.wentBack` lets the stage open the pages that changed (`YearBook.changedPlaces`), unless one of them is in sight. A check that undoes something and
  goes on somewhere else flies there first.
- Where every book was left is in the settings (`Stage.places`), only for a stage that was given `settings`: a test without them remembers nothing.
- With less motion a scene that comes while the camera moves, or with a photo in the hand, does not fade: people would see everything twice.
- A layer over the stage must take the size it is offered. One that asks for the stage's size makes the window grow.
- While the camera moves only the layers of the controls on the stage follow (`placePins(flies:)`), and clicks and VoiceOver go by their frames. The frames are set with the frame that stands still, or at
  the latest in `step` when all comes to rest: a flight may end in a frame that moved.
- SwiftUI does not notice `stage.window` and `stage.size`, which are the size of an AppKit view: what takes another form in a small window asks `stage.windowSize` or `roomWidth`.
- SwiftUI glass that changes size costs 5 to 10 ms a frame. Do not animate it while the camera flies.
- Words of a cover are cut to its paper (`PagePainter.texts`) and fill their picture to the last pixel, or a line of the photo shows at the edge on a screen that is no Retina one.
- The controls of Book leave when the pointer rests, but not under a pointer that is on one (`StageView.isOnControl`), nor with VoiceOver, Switch Control or the keys on a control.

## Who gets a key or a command

- `Stage.bookWaits`: the intro, the bookshelf, a question about a book or the offer lies over the book. `StageView.keyDown` and the menus Page, Month, View and Undo ask it; a new command that works on the
  book does too. The print panel is not among them: the book beside it can be worked on, and only Command-Delete is left to its number fields.
- One panel at a time: each `open` closes the others. What opens or takes the book away calls `StageTools.finish` first, which keeps the typed text and the crop. Only Escape in a crop throws it away.
- A panel that closes calls `Stage.takeKeysBack`; one that takes the keys has to be asked for there, or the keys go to the book behind it.
- A panel gets a new `id` with each opening (`Doorway.openings`), and the closed bookshelf is made anew after a second (`sweeps`): SwiftUI lost a panel that was closed and opened in one go, and left one
  standing that was closed while it still came in. The state was right both times, so a check asks for a control of the panel (`run.control`), not only for the state.
  A new `id` was not enough: the print panel and the form for a new book were each lost now and then. So the print panel, the bookshelf, the question how many pages and the offer go through a
  `Doorway`: `isOpen` or `panel` says at once what is so, `door.shown` is what the window holds, and lets a panel in only after the old one's `onDisappear` (`through`). Before a check
  clicks on a panel that was closed a moment ago it waits for `door.shown`.
- What fades out still takes clicks. `PageWishPanel` lies over the whole window, so it has `allowsHitTesting(wish.isOpen)` outside the `if`: inside, a view on its way out keeps its old values.
- What is selected must be what one sees: `look` lets go of a page when another double page is under the eye, in Flow `Tools.follow` does once the scrolling has come to rest.
- While the pages of a month are made its old ones take nothing. `BookModel.edit` refuses, and `Stage.refuse` is the one place that says so: a beep, and words over the bar at the bottom (`Stage.notice`). A new tool
  asks `Tools.isRefused(page)` before it begins or says what it has done; what only shows whether something is possible asks `isBeingMade`.
- The open side bar hides pages that run on under it: whatever takes a point of the window for a page has to compare it with `stage.size.width` first, as `Stage.moveDrag` does.
- Every command on a page or a photo calls `endCloser` first, or it works behind the large photo.

## VoiceOver

- `Stage/VoiceOver.swift` reads the book as one tree, the same in every view, made from the scene only when somebody asks. An element (`Spoken`) looks up its name and
  place each time, so the camera costs nothing, and it stays the same object while its photo is in the book. `Placement.elements` is only for what is not in the book itself.
- Its actions call what the menus call, through `Stage.arrive(at:)`, which first opens the pages: far away `Stage.look` takes back what is selected. Something new that can be
  done by dragging gets a step in `Tools/ByKey.swift`, the Page menu and `deeds`, and says in a few words what happened (`Stage.say`, silent for the pointer).
- A flight counts frames, each 0.05 s at most, so on a slow Mac it takes longer than its seconds. What waits for one asks `isFlying` and never a clock: `PrintDesk.show` gave up after
  1.6 s, selected its photo on the way, and `Stage.look` took it back.
- SwiftUI: `.accessibilityElement(children: .ignore)` on a button takes its press away; add `.accessibilityAction`.

## Single views

- The Canvas wall (`WallShape`) gives a month without pages the room its pages will need, so filling moves no other month. In a month with pages only as many loose photos
  count as a usual fill leaves, or a shortened book gets tiny.
- The camera of Canvas may rest wherever a month is framed (`CanvasPlacement.bounds`), and it has its full freedom from 1.1 times the whole wall, where `isHome` ends. In a book of
  few months one of them is nearly as large as the wall; pulled back to the wall's middle after a flight, the camera lay over the month beside it, and the title, `emptyMonth`,
  Make Pages and Add Page meant that one.
- On Canvas two fingers move the wall every way, as in Freeform; a pinch or Command and two fingers zoom, and a mouse wheel zooms by itself (`hasPreciseScrollingDeltas` tells them apart; a Magic Mouse counts
  as fingers). The owner chose this. What rolls on after the fingers are gone keeps doing what they did, and past the end of the wall (`CanvasPlacement.bounds`, the same for `scroll` and `settle`) it stops, or `settle` would have to wait for it.
- What stands beside a month's name there shares one line: the name, its detail and "Make Pages". `CanvasPlacement.detail` drops the detail first, a pin at the `end` may then reach up to
  its `room`, and all of them change to their `short` form together. New words in that line need a look at the small windows in all languages.
- `Stage.refresh` holds on to what is nearest to the middle of the window: in Canvas a page, or a photo of a tray that did not change; if it did, all its photos lie elsewhere, and the month's
  name is held instead. A page that goes from one side of its double page to the other (an undone page before it) would take the camera to the edge: `hasTurned` puts the pages back into the middle.
- In Flow a month's first trip has its name beside the month's own, so a button of a month with pages goes to `.own("beside 7")`, after whatever stands in that line now, and not to the month's label.
- Under the open pages lie at most `mostInTray` loose photos, those nearest in time, and never on the next double page; `TrayRest` leads to the others.
- Flow puts a loose photo under the double page nearest in time, but one that was just taken off stays under its old pages while they are in sight (`noteTakenOff`).
- Flow's `camera.morph` is -1 for the wall, 0 for the rows, 1 for the pages, and 1 to 2 for the straight way from pages to the wall (2 is
  the same picture as -1). `camera.rows` moves rows or wall only on the way and is 0 at rest; go through `FlowPlacement.moved`,
  `setMorph` or `morph(to:)`, never set `morph` alone.
- Where a double page comes to rest in Flow is `FlowPlacement.landing` alone. Names slide sideways between 60 and 94 points from the top, so a page with a trip's name of its own stays at 134 or
  lower, and the first one of a month at 126 or higher, where the month before is gone.
- Live at the very top (less than 10 points scrolled) means the cover. The first pages open there too, so only scrolling up to it turns to the cover.
- The opening (`Stage/Opening.swift`): photos stand as grey paper and get their colour in a wave from the middle; any click, key or scroll ends it.
  The intro (`Shell/Intro.swift`) shows by itself only to someone without books and without the settings `year` and `introSeen`. Its grey photos
  (`Stage/Scatter.swift`, drawn by `GreyPhoto`; never put a real photo into the app) lie on the stage, and `StageView.open` lets photos of the book take over from them.
- A month's name in Canvas is made smaller for its button only where the word fits then with the whole wall in sight (`CanvasPlacement.title`). Decided for each zoom, a camera at rest found names
  halfway between.
- The guide (`Shell/Guide.swift`) never blocks a click: it watches (`look`) and follows whoever goes on by themselves. A button it points at says where it is
  with `guideMark`. `PB_DEMO=<few photos> ./check.sh Guide` tries a small book.
  All its texts are in `Guide.text`. They grow easily: each must fit the card in the smallest window with larger text, in German and French (`Languages`, `PART=Guide`). A month it sends
  somebody to has pages and is named, for a click on an empty one leads out of the guide. "Well done" for the first pages waits until the stage has played how they fill.
  A control without room beside something must not be offered that side (`Guide.places`): `corner` pushes it back into the window, over the thing, and with much in the way that can be the cheapest place.
  What the app says for a moment (`Stage.notice`) stands over the bar or above the card; the finished card over the bar says it itself (`Guide.notice`), for above it is the photo's own bar.

## The turning page

- `BookTurner` (`PageTurnerMetal.swift`), used by Book and Live, draws the book in one Metal layer that always holds the whole picture. At rest it lies under
  the stage's pages, while something bends or leans it lies over them; the hand-over is only `zPosition`. That works because its page
  textures are put together from the very pictures `StageView` shows. Change how a page looks there (fold, text, crop) and in
  `PageTextures` and the page shader together; `./check.sh Book` compares the pixels.
- Everything the turner has a texture of has whole points for its size, the cover too (`coverSpots(at:isFitted:)`): half a point is invisible on a Retina screen and a blur on others.
- Whether a page let go falls over is asked of the hand (`HandWay`, with the times of its events), not of the leaf: the leaf follows on a spring from frame to frame, and after one
  late frame a quick flick fell back.
- A page's number is not in the `Page`: `PageTextures.Source` and `SmallPages.Leaf` hold it beside the page, or a picture with an old number would stay.
- The Metal layer appears in `CheckRun.shot` because `StageView.picture` hands the turners' layers to `CARenderer` beside `world`; it
  shows what was presented last. To step the stage by itself, for a video, set `BookTurner.waits`, or frames may be left out: the
  turner asks macOS for pictures in the background and never lets the window wait for one.
- The closed back is `Focused.isAtBack`: the spread under the eye is still the last one, but nobody sees it. What works on "the open pages" asks for both; the scene hides them
  like the neighbours, `Stage.month` is nil and there is no side bar. The back is edited on the opened cover (`Tools.editBack`).
- Two sheets that only meet are both half see-through in the pixel they share, and what lies behind shows as a line. On the opened cover the back reaches a millimetre under the spine (`Tools.layCover`).
- A held arrow key asks for pages faster than they turn: `Leaves.go` puts one fan in place of the leaves that have not started. Whether a leaf is drawn small is settled when it is laid.
- A page's edge can be taken while another leaf still falls: `BookPlacement.press` lifts it as soon as it can. The same for a photo (`StageView.pressMove` asks `canDrag` again).
- `LeavesTests` and `PageTurnerLeaves.swift` hold the whole logic of turning, in page sides, without Metal.
