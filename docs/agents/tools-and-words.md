# The side bar, its tools, and every word on screen

Rules of `Sources/PhotoBook/Tools` and of anything that shows words.

## Tools

- `Tools.swift` holds what is stored, what is selected and the side bar's state. The rest of the type is beside it: `Trying.swift` (try on and keep), `Laying.swift`, `PhotosAndPages.swift`
  (use, crop, remove, move), `Typing.swift`, `Clicks.swift` (and keys), and what `Notes.swift`, `Texts.swift`, `ByKey.swift` and others add for their own part.
- What is tried on, cropped or typed first lies over the scene (`Tools.laid`, in `Tools/Laying.swift`); the book gets it in one `BookModel.edit`. The page
  itself draws typed text, `Hands` only adds the cursor: do not lay a text field over it, it would never stand exactly the same.
- The bar at a photo stands beside the photo and its words (`Tools.withItsWords`), the way to a font beside the line (`besideWords`), and both leave room for what else has words there. While something is
  tried on, the bar is only unseen, so that nothing jumps. While a photo is cropped the bar keeps its width: a slider that moves aside under the pointer jumps to another value. nil as
  `Placed.focus` leaves the visible part to the app, and "Reset" sets it.
- `corner(of:beside:)` pushes every side it is offered back into the window and takes the cheapest, and it knows nothing of the side bar. So offer no side without room: the bar of a photo across both pages may
  only stand above or below it (`Beside.photo`). Try a change with larger text in the smallest window, where the least is left.
- What belongs to the extras shows its lock wherever it can be reached: `ToolButton(isLocked:)`, `SmallLock`, `ExtraName` in menus, `asExtra` for VoiceOver. `Tools.isLocked`, `hasLockedWords` and
  `BookShelf.isNewLocked` say what is locked; in the self-built app nothing ever is.
- What is typed in one go is one undo step: `Strokes` says where a new one begins, `Hands` raises `typingNumber` for it, and the history joins what has the same number. `Tools.typed` by
  itself never begins one.
- macOS draws its red lines in a text view nobody sees, so `Hands` asks `NSSpellChecker` and `Ink` draws the dots. The answer comes from another process, a moment later; without a window
  (tests) nobody asks.
- A note in the hand can be on another page than in the book: `Grasp.field` is where it is now, `Grasp.home` where the book has it, and `laid` leaves it out there. `letGo` moves it in one step.
- `Tools.scope` is for border, look, texts and the title's place. `showLooks` may set it to the whole book by itself (`choseBook`); then it ends with the looks.
- A cover text's stored size is a wish. What the slider and the number show comes from `Cover.size(of:on:)` and `sizes(of:on:upTo:)`, and the number is always as printed (`printedPoints`).
- The side bar (`Tools/Rail.swift`) takes its room with `Stage.makeRoom`: `stage.size` is the window without it, `stage.window` all of it. A placement
  that fills the window needs `window`, everything about the book `size`. Bar and book move with the same spring (`Rail.spring`, `StageView.springs[4]`).
- Nobody chooses the whole book unseen: `showLooks` from far away sets `scope`, and the next part of the side bar sets it back unless the person chose it. In Layouts the scope belongs to the border alone.
- `Tools.markedPage` is the page the open side bar works on; `StageView.outline` draws a line around it on the stage only, so it is in no picture of a page. Commands that need a page and may have none go
  through `pageAtHand` and `atHand`. In Flow it is a page in sight or none: beside a month without pages the nearest one lies outside the window.
- `StageScene.lay` shows a tried page as it would be kept: photos that leave are unseen, those that join come from the tray, and `PhotoSpot.edge` goes with them.
- `Tools.thumb` loads six at a time, the newest wish first, and forgets what was scrolled past: whatever is in sight asks again when the next picture arrives.
- A photo from the side bar that is nowhere on the stage is dragged as `Drag.new`; it joins the book only with the drop. While it is over the side bar, whose glass lies above the stage, `Stage.carried` shows it.
- **Suggest** (`Tools/Suggest.swift`): facts first (`PageFacts.plain`), then Apple's model on this Mac (`written`), whose answers pass `fault`: every word must come from the facts,
  from `Thing` (what Vision sees) or from the short list of words that claim nothing. Loosen it only by adding words there. Tests never ask the real model. All languages but English and German always come from facts:
  a new one needs its scenes (`others` in `Things.swift`), seasons, spans and the words `at` and `and` in `Suggest.swift`.
  A word that only begins like a thing (sun, "Sunday") goes into `alikeEnglish` or `alikeGerman`. The cover looks at 16 photos of the book, but its dates are those of all.
- Towns come from `Places/places.bin` (GeoNames, made by `Places/make-places.sh`), never from a network or `CLGeocoder`. Parts of a city that GeoNames lists as towns of their own ("Paradise" for the Strip in Las Vegas) are joined in that script, by name; everything in Jerusalem is only Jerusalem, and `Town.land` never says a country for it; after a change look at the spots in `PlacesTests`. Coordinates are read when needed and never saved in books.
- Do not move the keyboard focus right in `onDisappear`: without animation the whole SwiftUI window then stops updating. `Stage.takeKeysBack` waits for it.

## Words and sizes

- Words: English in the code is the key, `Languages/{de,cs,fr,it,es}.lproj` hold German (du), Czech (vy), French (vous), Italian (tu) and Spanish (tú), with the words of `GLOSSARY.md`; what counts something goes into the
  `.stringsdict` of all of them. French has a hard space (U+00A0) before `: ; ! ?` and inside « », Czech one after the prepositions k, s, v, z, o and u, so that none ends a line. Whole sentences only, nothing glued; a month or chapter name stands after a colon or in quotes, so that no case ending is wrong. `LanguageTests` asks for some counted texts by their
  English key, which `check.py` does not see: change it there too.
  The English is British. `en-US.lproj` holds only what is spelled otherwise in America, so a new text with "colour", "centre" or "grey" goes there too (`check.py` says which); `make-app.sh` lays the counted texts of
  `en.lproj` beside it, because macOS takes all texts of a language from one folder. `appLanguage` is "en" for both.
  A helper that shows words takes `LocalizedStringKey` or `LocalizedStringResource`; a plain `String` stays English and no test notices. Never compare a shown word in code.
  The narrowest place is the side bar's row of symbols ("Layouts", "Design", "Spine", …): a word has 54 points at 10 pt, about eleven letters, and what is wider is cut off.
  Checks find controls by English names, so they run in English unless `PB_LANG` says otherwise.
- A text with `minimumScaleFactor` also gets smaller when a list beside it wants its height: such a group needs `.fixedSize(horizontal: false, vertical: true)`.
- Inside `.foregroundStyle(.tint)` the style `.primary` is the tint too; `Color.primary` is the ink. An explicit `.foregroundStyle(.foreground)` on a symbol comes out as ink, not as the tint around it: set none. The ground of a chosen segment or a field is `Ground`, which has a line around it with "Increase contrast".
- Heights and widths of the app's own controls go through `ui(_:)`, like fonts through `Font.ui`, or the words outgrow them with "Larger Text and Buttons".
  `PB_LARGE=1` starts any check that way; the smallest window is 900 instead of 820 points wide then (`Reading.leastWidth`). A button that is only a symbol gets its name under it: `NamedIcon`, `ToolButton(word:)`; a cross that closes, plain arrows and text alignment need none.
- The bookshelf (`Shell/Bookshelf.swift`, state in `Shell/Shelf.swift`) is where books are opened, made, renamed and thrown away, and their versions kept. It looks at closed books through
  `BookModel.glance`, which loads them without opening them.
- The print panel has 820 x 560 points to live in, above the bar with the four views. Whatever is added to it comes off the list's room (`PrintPanel.problems`); where too little is left, the lines around the list scroll with it, after the problems (`isTight`, `PrintPanel.list`). A row that is higher
  than others goes through `PrintPanel.height(of:hasButton:)`, or the list is cut in the wrong place. A printer's `about` is read before it is chosen, its `notes(in:)` when ordering.
- `SizeChooser` is the one list of printers and sizes: in the form for a new book (`BookShelf.isChoosingSize`) and in the print panel (`PrintDesk.Panel.sizes`), which a book without pages
  opens with “Size” at the top. `BookShelf.size` is nil while only the shape is decided; the book is Saal's then, as ever, and `PrintDesk.lacksPrinter` says that nobody chose it.
- `stage.wish` (`Shell/PageWish.swift`) asks how many pages, and is the question before pages are made again. "Make Pages" of an empty month never asks. In a text with a count no name can stand (`check.py`
  wants every placeholder in the `.stringsdict` counted), so `Stage.inform` has the month in a line of its own.
  "Too few pages" in the print check leads there only once every month has pages: before that it leads to the buttons of the empty ones, for a number for the whole book replaces pages that are done.
  `Likely.left` are all photos without room, also those that lie in the tray for that reason already: `BookModel.waiting` says how many more it will be.
- Only the open book can be renamed, deleted or started over: `BookShelf.onceOpen` opens it for the question, and `goHome` goes back afterwards, also on Cancel. Every new answer to such a question has to call it.
- Albums and days are chosen in one place, `PhotoChoice`, for a new book and for chapters (`BookShelf.use`). In a low window the form for a new book scrolls as a whole.
  In the smallest one (`NewBook.isTight`) it shows an album or both days only by a few points, with larger text not even a whole album: whatever is added to it or grows there pushes them out of sight.
- The offer (`Shell/Shop.swift`) says why it came (`offer(because:)`) where the thing that was clicked does not say it, and thanks only when nothing was wanted: else what was wanted goes on by
  itself. `PretendCashier.isOffline` and `.owned` play a missing price and a refund.
- A scroll bar that always shows (with a mouse, or the setting; GitHub's Macs have it) takes some 17 points from a list. In the side bar what a list holds is `wideInItsList` and the
  list stands `besideItsBar`, so that its bar lies in the free strip beside the symbols. Ask `ScrollBars.shared`, never `NSScroller` itself: nothing would draw again when the answer changes. A list inside such a list shows no bar of its own.
  A scroll view first lays its content out without the bar and then centres it: `wideInItsList` puts it back to the edge. `asWideAsTheRest` alone is for what does not scroll.
- What grows under the pointer in a list needs air around the list (`PageGrid.air`): a scroll view cuts off what reaches over its edge.
- "Across Both Pages" is `Choice.across`, `Tools.setAcross` for menu, keys and VoiceOver. The others of both pages go to the tray in the same step. Any chosen layout or number of photos ends it.
  Dropping on it replaces or swaps the photo; a photo added to the empty right page by a click lets both show on their pages again. Title and text wait, so `Tools.fields(of:)` leaves them out.
- `Tools.pageToJoin` says where "Put on Page" lays a loose photo; nil means that there is no such page in sight. At the cover the photo then goes to its own month (`BookModel.putInItsMonth`), but where the
  chapter has no pages yet "Make Pages for …" is offered instead: ask `canPutOnPage` before offering it.
- "Photos on This Page" is `Choice.count`: the smallest photos go to the tray, favourites last, the nearest in time join (`YearBook.setCount`).
