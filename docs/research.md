# Photo book app: research (26 Dec 2026)

Since 27 December 2026 the app no longer uses fotobuch; it has its own layout calculator.

## Answer

The whole chain is possible: Apple Photos → own layout → PDF → printer → book by post.
No printer partnership is needed. The app makes a PDF, the user uploads it and orders.

## 1. Printing your own layout

You need an inside-pages PDF and a cover (separate file, or one combined file, depending on the printer).
Two terms: *bleed* = about 3 mm extra picture around the edge that gets cut off;
*spine* = the book's back, which gets wider with more pages.

| Printer | Takes your own PDF? | Notes |
|---|---|---|
| Saal Digital | Yes | PDF or JPG upload in the shop. sRGB colour. 28x28 book: 26–160 pages, layflat included, from €29.99 until 27 Dec 2026 (list €44.99). |
| CEWE | Yes | Germany and UK pages confirm it; CEWE Switzerland has an upload page too (loads, upload not tried). Two PDFs: cover + inside. 26 pages minimum, then steps of 4 or 8 (section 5). CEWE documents this for Adobe InDesign only. |
| WhiteWall | Yes | Any design software. Two PDFs, sRGB, inside max 1 GB, cover max 250 MB. Books from €37.95. |
| Prodigi | Yes, also automatic | Has an API (the app could order by itself). Layflat 18–122 pages. Price not checked. |
| Rossmann | Not confirmed | Only its own editor/software found. |

First choice: Saal Digital (simple rules, layflat included, proven with fotobuch). Second: CEWE.
Automatic ordering through Prodigi can wait: it only saves the upload step.

## 2. Apple Photos access

- Apple's official PhotoKit lets a Mac app read folders, albums, dates, places and favourites, after a one-time permission prompt.
  Month and trip folders in Photos can therefore be the book's structure.
- Photos stored only in iCloud must be downloaded first; the framework can do that.
- Photo analysis runs on the Mac with Apple's Vision framework (macOS 15+; this Mac has 27.3):
  a quality score per photo, and "how similar are these two photos". No upload, no cost per photo.
- No official access to the names of recognised people was found.

## 3. What already exists

- **fotobuch** (EddyXorb, open source, Mac app + command line). Active: v0.3.1 on 8 Dec 2026, 30 GitHub stars.
  Automatic multi-photo pages, no cropping, important photos larger, each folder = one group that stays together,
  sorted by date. Exports a 300-DPI PDF. Its author printed 7 books and tested against Saal Digital; CEWE steps documented.
  - Missing: reading Apple Photos, choosing the best photos, matching by look, titles at the start of a group, overview of several books.
  - Licence AGPL-3.0: free for own use. If an app containing it is given to others, the source code must be shared.
- **PrestoPhoto**: Apple Photos extension with templates and digital export. **Mimeo Photos**, **Motif**: Photos extensions with automatic placement.
  None found with a month → trip structure.
- **blurbflow**, **PhotoCollage**: narrower, not a base for this.

## 4. Recommended path

1. Test fotobuch on one real month (trips as subfolders + one "camera roll" folder). Question: do the pages look good enough?
2. If yes: build a native Mac app (Swift) that reads Apple Photos, builds month → trips → camera roll, picks and groups photos,
   and uses fotobuch as the layout engine. If no: write an own layout engine; much more work.
3. Print one small test book before relying on it.

## 5. File rules of each product in the app (read on 27 December 2026)

All of this is data in `Sources/BookCore/Printers.swift`. Nothing has been uploaded or printed yet, at neither printer.

**Saal, hardcover 28x28 and 19x19**, unpadded, photo cover, glossy, matte or silk photo paper. Source: the tables at
https://www.saal-digital.eu/photo-book/professional-zone/ (choose the size, then "Image resolution" → Spine, Fold-over, Bleed).

| | 28x28 | 19x19 |
|---|---|---|
| Double page with bleed | 6449 x 3260 px at 300 dpi = 546 x 276 mm | 4527 x 2299 px at 301 dpi = 382 x 194 mm |
| Bleed of the pages | 35 px = 3 mm | 36 px = 3 mm |
| Finished page | 270 x 270 mm | 188 x 188 mm |
| Pages | 26–160, steps of 2 | 26–130, steps of 2 |
| Cover height with bleed | 3402 px | 206.0 mm |
| Cover bleed, sides / top and bottom | 110 / 83 px | 10.2 / 7.0 mm |
| Cover width, spine, fold | one row per page count | one row per page count |

- 19x19: the table shows whole pixels at a rounded 302 dpi. The links to Saal's templates in the same rows carry tenths of a mm; the app uses those,
  and a test compares them with the pixels. Glossy, matte and silk paper have the same table, "HighEnd print matte" another one.
- Smallest text: 8 pt, serif fonts 10 pt. The book starts with the first double page, the inside of the cover is printed, two PDFs are accepted.
  https://www.saal-digital.eu/service/professional-zone/create-your-files-in-indesign
- Published but not in the app: 15x15 (145 mm pages, 26–130 pages), because the page texts of 11 pt would shrink to 5.9 pt.
  Of the books that are not square, 42x28, 21x15 and 15x21 are not in the app either.

**Saal, landscape and portrait** (read 28 Dec 2026 in the same calculator, hardcover, cover glossy, unpadded, standard barcode;
https://www.saal-digital.eu/photo-book/professional-zone/)

| | 28x19 | 21x28 |
|---|---|---|
| Double page with bleed | 6730 x 2307 px at 302 dpi = 566 x 194 mm | 5031 x 3260 px at 300 dpi = 426 x 276 mm |
| Finished page | 280 x 188 mm | 210 x 270 mm |
| Bleed of the pages | 3 mm | 3 mm |
| Pages | 26–160, steps of 2 | 26–160, steps of 2 |
| Cover height with bleed | 206.0 mm (2449 px) | 288.0 mm (3402 px) |
| Cover bleed, sides / top and bottom | 10.2 / 7.0 mm | 9.3 / 7.0 mm |
| Cover width, spine, fold | one row per page count | one row per page count |

- As for 19x19 the app uses the tenths of a mm from the links to the templates, and a test compares them with the pixels.
- Papers compared: matte for both, silk for both, glossy for 28x19; all have the same table. Not compared: glossy for 21x28.

**CEWE, hardcover, about 30x30 (XL Square) and about 21x21 (Square).**

| Rule | Number | Source |
|---|---|---|
| Two PDFs, cover and pages; PDF 1.3, sRGB, fonts embedded, no crop marks | | [guide DE][1], [guide UK][2] |
| Pages are single; the first is a right page, the last a left page | | guide DE, page 3; guide UK |
| Bleed of the pages | 3 mm, "the red frame on the outside" of the page | guide UK; guide DE, page 4 |
| Bleed of the cover | 10 mm for hardcovers (UK), "10 bis 15 mm" by product (DE, CH) | guides |
| Pages | 26–202, the most depends on the paper | [XL][3], [Square][4] |
| Steps | 4 (DE, UK), 8 ([CH][5]); templates only in sets of 8 (UK) | guides |
| Smallest text | 6 pt, 8 pt on photo paper | guide DE, page 1 |
| **Exact page size, cover size, spine** | **not published** | product pages say "ca. 30 x 30 cm" only |

- The app takes steps of 8: they are right in all three countries, the spine can only be looked up for them, and 202 is one of them.
- The exact sizes are only in CEWE's Template Generator, a free download that opens its templates in Adobe InDesign. The upload page shows no sizes
  either: it takes both files and then says whether they fit a product. So the app asks for the page, the cover, the cover's bleed and the spine, and
  asks for the cover's width and the spine again when the number of pages changes. It estimates none of them.
- Not verified: that CEWE takes a PDF that InDesign did not make, that "outside" means bleed on all four sides of a page, also at the fold,
  and how the generator shows the spine (it was not downloaded).
- Upload: https://www.cewe.de/cewe-fotobuch-von-pdf-konfigurator.html · https://www.cewe.ch/de/fotobuch/cewe-fotobuch-von-pdf-konfigurator.html ·
  https://www.cewe.co.uk/photo-books/photobook-from-pdf.html. The app opens the one of the Mac's region, otherwise the German one.
- Templates: https://www.cewe.de/cewe-fotobuch-von-pdf-bestellen.html · https://www.cewe.ch/de/fotobuch/cewe-fotobuch-von-pdf-bestellen.html ·
  https://www.cewe.co.uk/pdf2book.html (all open on 27 Dec 2026)

[1]: https://dls.photoprintit.com/cops-de/de/default/User_Guide-CEWE_FOTOBUCH_mit_Adobe_InDesign_gestalten-3.pdf
[2]: https://www.cewe.co.uk/pdf-to-book-user-guide.html
[3]: https://www.cewe.de/cewe-fotobuch/xl.html
[4]: https://www.cewe.de/cewe-fotobuch/quadratisch.html
[5]: https://dls.photoprintit.com/cops-ch/cewe/pdf2book/User_Guide-CEWEFOTOBUCH_mit_Adobe_InDesign_gestalten.pdf

**CEWE, landscape and portrait.** "Large Landscape", about 28 x 21 cm, and "Large Portrait", about 21 x 28 cm, 26–202 pages, with a hardcover
([formats][6], [Groß][7], [UK landscape][8], [UK portrait][9], read 28 Dec 2026). The exact sizes are not published here either, so the app also asks for the
height of a page. Some of CEWE's pages name 178 pages as the most. Not in the app: the XXL sizes, 38 x 29 and 28 x 36 cm.

[6]: https://www.cewe.de/cewe-fotobuch/formate.html
[7]: https://www.cewe.de/cewe-fotobuch/gross.html
[8]: https://www.cewe.co.uk/photo-books/large-landscape-photo-book.html
[9]: https://www.cewe.co.uk/photo-books/large-portrait-photo-book.html

## Not checked

- Delivery cost and final price for a real page count; print quality first-hand.
- CEWE accepting a PDF not made in InDesign (fotobuch's docs describe the steps, but do not report a printed CEWE book).
- fotobuch was not installed or run.

## Sources

- Saal Digital: https://www.saal-digital.eu/photo-book/professional-zone/ (exact sizes) · https://saal-digital.eu/service/professional-zone/create-your-files-in-indesign · https://www.saal-digital.eu/photo-book/28-x-28-photo-book
- CEWE: https://www.cewe.de/cewe-fotobuch-von-pdf-bestellen.html · https://cewe.co.uk/pdf-to-book-user-guide.html · https://www.cewe.ch/de/fotobuch/cewe-fotobuch-von-pdf-konfigurator.html
- WhiteWall: https://www.whitewall.com/eu/coffee-table-book/pdf-upload · https://www.whitewall.com/eu/coffee-table-book
- Prodigi: https://www.prodigi.com/blog/photo-books-technical-guide · https://www.prodigi.com/blog/photo-books-now-available/
- Rossmann: https://www.rossmann.de/de/service-und-hilfe/fotoservice
- fotobuch: https://github.com/EddyXorb/fotobuch
- PrestoPhoto: https://prestophoto.com/create/prestophoto-for-mac · Mimeo: https://mimeophotos.com/apple-photo-extensions · Motif: https://imore.com/how-use-motif-create-perfect-photo-book
- blurbflow: https://github.com/richardkchapman/blurbflow · PhotoCollage: https://github.com/adrienverge/PhotoCollage
- Apple: https://developer.apple.com/documentation/photos/phcollectionlist · https://developer.apple.com/documentation/photos/phasset · https://developer.apple.com/documentation/vision/calculateimageaestheticsscoresrequest · https://developer.apple.com/documentation/vision/generateimagefeatureprintrequest
