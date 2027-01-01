# Books, pages, printing

Rules of `Sources/BookCore`. Names: [`GLOSSARY.md`](../../GLOSSARY.md).

## Books

- `BookModel.opened` holds only the *other* years and books. The open one lives in `year`; an old copy of it must never win, and a
  deleted or replaced book must leave `opened`, or the next save writes its files again.
- A trip or any other book is a `YearBook` with `own`: its number (10,000 and up) stands where a year has its year, its chapters 1...n where
  a year has months. Ask `year.numbers`, `name(_:)` and `title`; never write `1...12` or a month's name in a view.
- The number of a chapter names its file and makes ids, so chapters are only added at the end, renamed or given other photos (`addChapters`, `renameChapter`, `takeChapter`), never taken away or put in another
  order. `BookModel.year` notices when they change, also by an undo, and reads `offered` anew once no pages are being made.
- A year is never deleted, only started over (`BookModel.startOver`): one undo step, with a version from before. Its files stay, with nothing in them, so ask `BookStore.hasPages` and not whether there are files.
- A version (`Versions.swift`) is a copy of the files in `Versions` in the book's home, each folder a small `BookStore`. Whatever lists or copies a book's files asks
  `files(of:)`, which does not see versions; deleting a book of its own takes them along. `keepByItself` keeps one unless the newest
  version holds the same (`hasSame` compares what the files say, not their bytes: the order of the names in JSON changes from save to save). A fill asks for it when the chapter
  had pages, "Bring Back the Pages from Before" too, `BookModel.edit` when the height of the pages or more than ten of them change at once; one look tried after the other counts once.
  Saving for printing keeps one with a name, and bringing in a book keeps the one it replaces. Going back replaces the files, not only the parts that differ, so that it also mends a file that cannot be read.
- A later version of the app that puts something into a file that 1.0 would drop has to write `"format": 2` into that file and raise `BookStore.format`: every reader goes through
  `BookStore.read`, which leaves files with a higher number alone. As long as nothing needs it no number is written.
- The cover follows the first page only while pages are made (`YearBook.put`). When a hand changes that page the cover keeps its photo, also one nobody chose: the owner decided so. `Tools.change`, `Stage.drop`
  and `removeSelected` ask `keepsOnCover(since:)` and say in one line that the photo is still there; another way to take a photo off its page has to ask it too.
  Where the deed was about another photo (`Tools.setAcross`), VoiceOver hears one text with both, the deed first: a second announcement cuts off the first.
- Command-S is "Keep a Version", for the book saves itself. `keepByHand` makes no second one while nothing has changed.
- A cover that cannot be read is shown as a plain one, and `BookModel.edit` takes back every change to it: it could never be saved, and what is unsaved blocks going back to a version.
- `BookModel.lossAtQuitting` decides whether the app may end; `Leaving` in `PhotoBookApp.swift` only asks. Closing the window ends the app too, and by then the window is gone, so its
  button is off while something would be lost. The check build ends without a question.
- A day, month or year of a photo is asked of `Clocks` and `bookCalendar`, never of `Calendar.current`: Apple Photos gives a moment, and on a trip overseas the evening belongs to another day than at
  home; and this Mac's calendar may have 13 months. `PhotoLibrary.clocks` knows the places, `Source.clocks` carries them into a fill, `BookModel.day(of:)` says a date in words. In a folder the camera's clock is right already.
- `likelyPages` tells the form for a new book about how many pages there will be; it shares `photosOnPage` with the pages themselves, so change both ways of dividing together.
- What a chapter is made of decides how it is made (`Part`): a whole album says its days on its second page, one by dates does not; by dates over more than two weeks 11 photos go on a page (6 when there
  are at most 40), else 6; one cut by years has its months as titles. An odd number of pages is evened out by dividing the fullest one, or the printer's empty page would follow.
- Making pages again leaves alone what a hand put into the tray (`YearBook.leftOut`), and `put` moves to the tray whatever it does not know. No photo may leave a month by itself.
- `BookModel.late` are photos that came after the pages of their month were made: offered by the library and nowhere in the book. They are in no file, and `late` is only right because a fill puts every photo
  of its month on a page or in the tray. `fillLate` adds pages behind the others, `leaveLate` puts them into the tray for good.
- While pages are made, undo waits only for steps that change that month (`YearHistory.undoParts`).
- Near-identical limits in `Draft.swift` were measured on real photos; the July 2025 car case is a test. They do not hold for flat drawings: saved as a JPEG, one was
  0.31 from itself. So a test that asks Vision copies its drawing without loss, and no drawing is a reason to change a limit.
- Favourites are no field of `Photo`: books would keep an old answer, and the same photo from the library and from a book would no longer be equal. `BookModel.favourites` holds
  the ids, fresh from Apple Photos; `fill`, `setCount` and `laidOut` get them. A page that is laid out without them loses the larger place, so go through `BookModel.laidOut`.
  The page comes first: a favourite gets a larger place only on a page that stays at least nine tenths as full as without the mark and, with all photos counted the same, costs
  at most a fifth more; otherwise it just does not get smaller. Both numbers in `TreeLayouter` were chosen by looking at pages, so look again before changing one.
- **How many pages** (`Length.swift`): a wish for a chapter is `MonthBook.length`, one for the book `Cover.length`, which `YearBook.lengths` shares out by photos. nil has to give exactly the pages it
  always gave (`LengthTests` holds them as they were); so nothing of it may run without a wish. With one, up to `fullestPage` photos go on a page, then the weaker ones to the tray, never favourites
  or `byHand`. A trip has a page of its own at least, so a chapter can become longer than wished: `likely` drafts the pages and says what will really come.
  Where that makes an odd number, the page that `evenOut` would add takes photos from the tray instead.
- The tray also holds what the app put there by itself, and `MonthBook.leftOut` says which and why: `weaker` is offered again whenever pages are made, all else in the tray stays there. The marks go
  when a photo leaves the tray.
- A month of a year by date (one nameless `Source`) gets its trips only when pages are made (`BookModel.withTrips`): opening a book must not read all albums, and what the month offers is the same.
  "2025-07" or "July" as an album's name is no trip.
- Receipts and documents (`PhotoAnalysis.isUseful`) wait in the tray where photos came by date. `BookModel.leavesOutUseful` turns it off. All in doubt goes on a page: Apple's word alone is not
  enough, the picture must also score under 0 and show nobody. That limit is a guess until somebody has tried it on a real library.
- `fillAll` makes the whole book anew and puts it there in one edit at the end; until then its months wait in `whole`, and stopping one stops all.
- Only the App Store version sells (`Shop`, `Extras`; `-DSTORE`). Elsewhere `stage.shop` has no cashier and nothing is locked. Ask `shop.extras` only before
  something new is made; a book that is there must always open, change and print. `./check.sh Shop` has a stand-in for the App Store.
- `FrozenTests` holds a saved book with every optional field, and all words and layout ids that saved books contain. A new field, look, font or layout is added there; what stands
  there is never changed to make a test pass.

## Where photos come from

- `PhotoSource` stands before `ApplePhotos` and `FolderPhotos` and holds the person's choice; one place for all books. Everything keeps what it knows of photos by their ids,
  so after the first photo was shown a change goes through `Workbench`, which starts book and stage anew. `FolderLibrary` is only the checks' stand-in.
- A photo's id in a folder is its path from that folder on: never the whole path, or a moved folder loses every book. "Trips/" is the album of what lies beside the sub-folders of "Trips".
- `PhotoLibrary` has no default answers: `PhotoSource` once forgot to pass the favourites on, and the default said "none" in the real app only, which no check sees. A new question
  goes into every library, the tests' stand-ins too.
- `FolderPhotos` looks at the folder again only in `albums()`; until that look is done, and while the disk is away, the last one answers. What it read lies in `PhotoBook/Folders` in the app's
  support folder; nothing is written into the person's folder. When `Entry` gets another meaning, `Memory.now` goes up. A photo's date is what the camera's clock showed, taken as this Mac's time.
- Whoever comes back to the app gets what is new (`Stage.lookAgain`, `BookModel.refresh`): albums, years, photos, edited pictures. Whatever keeps photos or pictures by itself has to
  follow `BookModel.arrivals` or get a `forget`.
- `BookModel.lookUp` compares the open book with the library when it opens, on coming back and before a file is saved. Photos moved inside the folder get their new ids in the undo steps too
  (`YearHistory.move`), so that is no step itself. One that was cropped or turned (`YearBook.reshape`) is one step, told, with a version from before; undone, it stays so until the book is opened again.
  A book with other sizes in the same shape stays as it is: `BookModel.current` has the real ones for the print check. Photos the library does not know (`gone`) stay in the file, but out of the tray.
- Draw a picture with `Photo.aspect(in:)`, never with `photo.aspect` alone: it may be a newer one of another shape.

## Pages

- A page is either automatic (`TreeLayouter`, photos whole) or uses a `LayoutTemplate` (photos cropped to its cells).
  Positions go stale when photos, text, border or template change; `Page.needsLayout` decides that in one place.
- `LayoutTemplate.all` is what someone can choose; automatic work (`best`, `PrintCheck`) only takes `plain`, where nothing overlaps. Books keep the ids: change
  or remove none. In a template a photo over another one has paper around it (`Page.edge(of:)`), which every view, the turner and the PDF draw themselves.
- `Page.seat` puts a photo into its cell with its caption under it; `Placed.slot` is always the photo alone. Never set a slot past it.
- `Placed.focus` and `Cover.Picture.focus` are only what a hand chose. Draw `Placed.shown`: without a choice it keeps the photo's `subject` in sight.
  The subject is saved with the place, not with the `Photo`, and only for photos that an edit places or crops anew (`YearBook.unseen`): a book from
  before must not get other crops by being opened. `BookModel.edit` fills it in, so nothing that builds pages has to.
- Nobody waits for subjects: a fill took half as long again when each photo was also searched for faces, and `isArranging` must not count it, or no check comes to rest.
  Automatic pages crop nothing, so a filled book asks for its cover only. `BookModel.look` looks at what is really cropped (`YearBook.cropped`), once no page waits for its
  layout, two photos at a time; only the files for printing wait for it. Each batch changes `year` and saves once, so do not count on `year` staying equal while `isLooking`:
  `year.isLike(before)` says whether a person changed anything, and is what tools, drags and checks have to ask.
- How a text is set is `TextStyle` (nil: as the look says) and reaches the drawing as `Lettering`. `Page.words` and `Cover.items` are drawn over the photos.
- What leaves a page goes to the tray through `MonthBook.putAside`, never by `aside.append`: it keeps the caption and the crop (`MonthBook.kept`), and `lift` gives them back to the page the photo comes to.
  `kept` follows `aside` by itself. A crop made for both pages goes with neither: `BookModel.edit` lets go of it (`forgetCrops`) as soon as the photo shows on one page.
- Once a month has pages only its tray is shown beside them, and what is in no file counts as new. So whoever makes the first page of a month puts its photos into the tray in the same step (`YearBook.begin`).
- Page numbers (`PageNumbers`) are a choice of the book (`Cover.pageNumbers`, like its printer) and no part of a page: whoever draws one calls `Page.words(with:)` with
  `year.pageNumbers?[place]`. They stand in the 10 mm that every page with a border keeps free, so `photoArea` and `needsLayout` know nothing of them and no photo moves. Where something
  covers that spot there is none. At printers with an empty first page our first is 2: name pages by `Spread.leftNumber` and `YearBook.firstNumber`, never by `number * 2 - 1`.
- A photo across both pages (`Across.swift`): the book keeps only `Page.across`, the id of the photo on a left page, whose own place on that page stays worked out. Whether it lies
  across says `laidAcross` alone: alone on a left page, an empty right page beside it. So no edit has to repair anything; a page that moved simply shows its photo again. `pages`,
  `page(_:)` and `Spread.left` are what is edited, `shownPages`, `shownPage`, `Spread.shown` and `shown(with:)` what is drawn, printed and checked. Never put a shown page into the book: its title
  and text are gone. Both shown pages hold the photo in a place 546 mm wide, so whatever draws one page draws its half by itself. The first crop goes beside the fold (`focus(besideFoldFor:)`).
- Where a note lies on the page (`Page.notes`) is only what the hand wanted: `Page.drawn(_:)` keeps it where it is printed safely. Draw, measure and grip that one.
  A note in the hand or without a letter yet is `Tools.held`, not in the book.
- Fonts for measuring and PDFs go through `Fonts`: asking macOS for them from many threads at once froze the app.

## Printing

- `Printers.swift` holds what the printers publish, as plain data; sources in `docs/research.md`. Never estimate a size or a spine: a product without
  published sizes has `side: nil`, and the app asks for `TemplateSizes`. Another paper or book needs its own table.
- The app once had to ask for CEWE's sizes. Such a book keeps what was typed in, and an old Large one the height of its name (`Cover.knowsHeight` is nil), until a size is chosen
  again: ask `cover.format`, never `product.side`, and choose only with `Cover.choose` or `YearBook.choose`.
- `CoverTable` and `pageCounts` count as the printer does, `ownPages` and `TemplateSizes.pages` as the app does: two empty pages apart where a sheet is one page.
- In the app every page is `PageSize.trim` wide and `CoverSheet` counts in the same mm, whatever is printed. Only `PrintPDF` makes files of the real
  size (`PrintFormat.scale`); compare points, dpi and real mm with it. A book without a `product` is Saal's 28x28.
- Whether somebody chose that printer is `Cover.isChosen`, and `leavesPrinterOpen` is the question to ask: a book from before the field, for Saal's first size of its shape, counts as open too.
  Then the panel says so, and the first save opens the panel; nothing is ever refused for it.
- Not every printer wants bleed on all four sides of a single page: CEWE and WhiteWall want none at the fold (`bleedsAtFold`). Then the finished page lies elsewhere on odd and even sheets,
  so ask for the trim box of the one sheet, never `sheet.width - 2 * bleed`.
- How high a page is follows the book's shape: `Page.tall` in mm, `YearBook.tall` as a part of the width; never write `width * side` or a square frame for a
  page. `Page.height` is nil in a square book, so its files stay as they were. Change the shape only with `YearBook.choose` or `setSizes`.
- A cover design brings its own side, font and size for the words (`plainAlign`, `plainFont`, `plainSize`), used until somebody chooses one. `Cover.place` is a wish too: ask `titlePlace`. "Only the Photo" keeps the title in the book and only leaves it off the front: ask `design.hasWords`.
- `Cover.items(on:)` decides where everything on the cover goes; the screen and the PDF both draw that list.
- `PrintCheck` measures with the code that draws. A new way for a page or the cover to go wrong in print gets its `Kind` there.
  What stands for many pages (`smallText`, `faintText`) is one problem with their number in `pages`, and its fix changes all of them.
- What somebody said is fine (`YearBook.accept`) is in `Cover.accepted`, absent in older files. `PrintCheck.problems` still returns it, marked `isAccepted`. It holds only for what was seen: with
  another crop, or a photo that got softer by ten dpi, it is a new problem (`PrintProblem.state`). Its words (`AcceptedProblem.what`) are saved, so they never change.
- A photo across both pages is drawn once on a sheet of two pages; on single pages each has its half, clipped at the trim or going on into the bleed at the fold (`bleedsAtFold`).
  Which books lie flat is not in the product data, so the print check says nothing about it.
- Photos that are gone come from `PhotoLibrary.missing`, asked anew each time, never from what a library remembers. It answers with nothing when it cannot know (only some photos allowed, the
  folder's disk away), and most of a book's photos missing is one problem without a fix: nobody should empty a book because another place was chosen.
- How sharp a photo has to be is `PrintFormat.sharpness`, not `scale`: some printers ask for more than our 150 dpi (`leastDpi`).
- `BookModel.export` makes both files in the temporary folder and `putInPlace` moves them together, by way of the goal's own disk: `replaceItemAt` cannot cross disks. CoreGraphics does not say
  when a disk is full, so `isWhole` reads each file again.
- Contexts are filled with zeros, which is black: draw white under a photo that may have clear parts (`CGImage.hasClearParts`), on the screen as in the file.
- `PreflightTests` reads the written PDFs back and checks sizes, bleed, dpi, colour and fonts; a new product in `PrintProduct.all` is checked by itself.
- A proof (`writeProof`) is drawn by the same code on the same sheets, only `Sheet.shown` is the trimmed part, so what is changed for print shows there too. It may be see-through
  and must work without a printer's sizes.
- Print files must stay free of transparency: CoreGraphics chooses the PDF version itself, and PDF 1.3 (CEWE's guide) has nothing see-through. So no alpha below 1,
  no `setShadow`, soft mask or blend mode where a print file is drawn. The shadow of a note is mixed there with what it lies on: with paper in full colours (`Note.Drawn.shade`),
  with a photo in its pixels before they become JPEG. The screen keeps its faint shapes, and both look the same: an outline or a shadow that stops at a photo does not.
- CoreText writes an emoji into a PDF as invisible letters (`ca 0`) and a picture with a soft mask, which made the file PDF 1.4. For print `PageText.draw(isPrint:)` draws it as an opaque
  picture cut out by a path of small dots, so it needs no knowledge of what lies below. Parts less than half there (the inside of a soap bubble) are left out.
