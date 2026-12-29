# Books, pages, printing

Rules of `Sources/BookCore`. Names: [`GLOSSARY.md`](../../GLOSSARY.md).

## Books

- `BookModel.opened` holds only the *other* years and books. The open one lives in `year`; an old copy of it must never win, and a
  deleted or replaced book must leave `opened`, or the next save writes its files again.
- A trip or any other book is a `YearBook` with `own`: its number (10,000 and up) stands where a year has its year, its chapters 1...n where
  a year has months. Ask `year.numbers`, `name(_:)` and `title`; never write `1...12` or a month's name in a view.
- Near-identical limits in `Draft.swift` were measured on real photos; the July 2025 car case is a test.
- Only the App Store version sells (`Shop`, `Extras`; `-DSTORE`). Elsewhere `stage.shop` has no cashier and nothing is locked. Ask `shop.extras` only before
  something new is made; a book that is there must always open, change and print. `./check.sh Shop` has a stand-in for the App Store.

## Where photos come from

- `PhotoSource` stands before `ApplePhotos` and `FolderPhotos` and holds the person's choice; one place for all books. Everything keeps what it knows of photos by their ids,
  so after the first photo was shown a change goes through `Workbench`, which starts book and stage anew. `FolderLibrary` is only the checks' stand-in.
- A photo's id in a folder is its path from that folder on: never the whole path, or a moved folder loses every book. "Trips/" is the album of what lies beside the sub-folders of "Trips".
- `FolderPhotos` looks at the folder again only in `albums()`, at every start. What it read lies in `PhotoBook/Folders` in the app's support folder; nothing is written into the person's folder.

## Pages

- A page is either automatic (`TreeLayouter`, photos whole) or uses a `LayoutTemplate` (photos cropped to its cells).
  Positions go stale when photos, text, border or template change; `Page.needsLayout` decides that in one place.
- `LayoutTemplate.all` is what someone can choose; automatic work (`best`, `PrintCheck`) only takes `plain`, where nothing overlaps. Books keep the ids: change
  or remove none. In a template a photo over another one has paper around it (`Page.edge(of:)`), which every view, the turner and the PDF draw themselves.
- `Page.seat` puts a photo into its cell with its caption under it; `Placed.slot` is always the photo alone. Never set a slot past it.
- How a text is set is `TextStyle` (nil: as the look says) and reaches the drawing as `Lettering`. `Page.words` and `Cover.items` are drawn over the photos.
- Where a note lies on the page (`Page.notes`) is only what the hand wanted: `Page.drawn(_:)` keeps it where it is printed safely. Draw, measure and grip that one.
  A note in the hand or without a letter yet is `Tools.held`, not in the book.
- Fonts for measuring and PDFs go through `Fonts`: asking macOS for them from many threads at once froze the app.

## Printing

- `Printers.swift` holds what the printers publish, as plain data; sources in `docs/research.md`. Never estimate a size or a spine: a product without
  published sizes has `side: nil`, and the app asks for `TemplateSizes`. Another paper or book needs its own table.
- In the app every page is `PageSize.trim` wide and `CoverSheet` counts in the same mm, whatever is printed. Only `PrintPDF` makes files of the real
  size (`PrintFormat.scale`); compare points, dpi and real mm with it. A book without a `product` is Saal's 28x28.
- How high a page is follows the book's shape: `Page.tall` in mm, `YearBook.tall` as a part of the width; never write `width * side` or a square frame for a
  page. `Page.height` is nil in a square book, so its files stay as they were. Change the shape only with `YearBook.choose` or `setSizes`.
- `Cover.items(on:)` decides where everything on the cover goes; the screen and the PDF both draw that list.
- `PrintCheck` measures with the code that draws. A new way for a page or the cover to go wrong in print gets its `Kind` there.
