---
name: add-a-printer
description: Add a printing company, book size or paper to Open Photobook, or correct one. Use when someone wants to print at a printer or in a size that the app does not list, or when a printer rejected the PDF files.
---

# Add a printer

A wrong millimetre is a ruined book, and nobody sees it before it is printed. So every number is **published**: read on the printer's own page or in its own template, with address and
date. What cannot be found published stays empty, and the app asks the person for it.

1. **Collect** for one product: the size of a finished page, bleed, page counts and steps, whether a sheet of the file is a double page or one page, smallest text size, the size of the
   cover file and the spine **for each number of pages**, and how the cover folds. Put the numbers, each with its address and the day, into `docs/printers-to-add.md`, and how they were found
   and what was looked for in vain into `docs/research.md`, section 6, in the way the others are there.
   Done when every field below has a source or is known to be unpublished.
2. **Write it down** in `Sources/BookCore/Printers.swift`, as a `PrintProduct` in `PrintProduct.all`:
   - sizes published: like `saal28`, with `side`, `high` for a page that is not square, and a `CoverTable` whose rows begin at a number of pages;
   - several books of one printer: like `whiteWall`, a function for what they share, and a `CoverTable` made from one side of the cover and the list of spines;
   - not published: with `side: nil` and `covers: nil`; the app then asks for `TemplateSizes`. No product is like that at the moment.
   - `bleedsAtFold` is false when single pages have no bleed at the binding edge. `smallestSans` and `smallestSerif` are nil when the printer names no size.
   - `leastDpi` is the number of pixels per inch under which the printer itself warns, and `mostIn` how many pages a region's own shop may stop at when that is not certain.
   - Captions of 9 pt must still print at 6 pt or more, else leave the size out (`docs/research.md` says which were).
   - `reach` and `shops` decide where the printer stands in the list for a new book (`PrintProduct.printers(in:)`). For `reach: .only` with another country than CH, change the text
     "Switzerland only" in `Sources/PhotoBook/SizeChooser.swift`: it is fixed, and no test notices.
   - `id` is saved in books: choose it once. `step`, `pageCounts` and `hasSpreads` are as the printer counts.
3. **Test** in `Tests/BookCoreTests/PrinterTests.swift` (`ShapeTests.swift` for landscape and portrait, `Preflight.published` in `PreflightTests.swift` for the sheet with bleed): the size of the page and cover files for at least two page counts, copied from the printer's own
   template and not from the table you typed.
4. **See it:** `./test.sh`, then `./check.sh Print` and `PART=New ./check.sh Shapes`, which shows the list of printers and sizes. Words you added (`choice`, `note`, `about`) need every language in `Languages`, in the printer's own product names.
5. **Tell people:** the table under "Printing" in `README.md`, and for a new printer also "Not connected with" at its end.

Tell the person at the end that nobody has printed this product yet, which numbers were not published, and that they should look at the printer's own preview before paying.

A printer whose files are not one PDF for the pages and one for the cover needs changes in `Sources/BookCore/PrintPDF.swift`; settle that before typing in numbers.
