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

All of this is data in `Sources/BookCore/Printers.swift`. Nothing has been uploaded or printed yet, at no printer.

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
- "A discreet barcode is placed on the back cover of every Photo Book", and it can be removed with one click while ordering; the page names no price for that (read 31 Dec 2026).
  https://www.saal-digital.com/photo-book/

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
| **Exact page size, cover size, spine** | **not on any page**, but in CEWE's template generator: section 6 | product pages say "ca. 30 x 30 cm" only |

- The app takes steps of 8: they are right in all three countries, the spine can only be looked up for them, and 202 is one of them.
- **In the app since 29 Dec 2026:** the exact sizes and spines from CEWE's template generator (section 6), for Digitaldruck Standard. A book that was made before keeps the numbers somebody
  typed in, or goes on asking for them, until a size is chosen again; the Large ones then get pages of 205 x 270 mm instead of the 210 x 280 of their name.
- Not verified: that CEWE takes a PDF that InDesign did not make. **Now known:** "outside" means top, bottom and the outer edge; at the fold there is no bleed (section 6). The app
  leaves it out there since 29 Dec 2026.
- Upload: https://www.cewe.de/cewe-fotobuch-von-pdf-konfigurator.html · https://www.cewe.ch/de/fotobuch/cewe-fotobuch-von-pdf-konfigurator.html ·
  https://www.cewe.co.uk/photo-books/photobook-from-pdf.html. The app opens the one of the Mac's region, otherwise the German one.
- Templates: https://www.cewe.de/cewe-fotobuch-von-pdf-bestellen.html · https://www.cewe.ch/de/fotobuch/cewe-fotobuch-von-pdf-bestellen.html ·
  https://www.cewe.co.uk/pdf2book.html (all open on 27 Dec 2026)
- **In French, read on 29 Dec 2026.** CEWE France has no page for PDFs (none in https://www.cewe.fr/sitemap.xml), so the app opens the German one there. CEWE Belgium has
  https://www.cewe.be/fr/livre-photo-cewe/indesign.html and https://www.cewe.be/nl/cewe-fotoboeken/indesign.html; its generator
  (https://dls.photoprintit.com/pdf2book/23319/CEWE_Photobook_Template_Generator_Install_Mac.zip) has the very same table of sizes as the Swiss one, so XXL landscape is not offered there.
  Saal: https://www.saal-digital.fr/album-photo/infos-pro/ · WhiteWall: https://www.whitewall.com/fr/beau-livre/telechargement-pdf, `/ch-fr/` and `/be-fr/` with the same end,
  https://www.whitewall.com/be/koffietafelboek/pdf-upload. All of these are linked as translations (`hreflang`) on the page the app opened before.
- **In Italian, read on 29 Dec 2026.** CEWE: https://www.cewe.it/fotolibro-cewe-da-pdf-configuratore.html (upload), explained on
  https://www.cewe.it/creare-un-fotolibro-cewe-da-file-pdf.html; its generator
  (https://dls.photoprintit.com/pdf2book/7892/CEWE_FOTOBUCH_Vorlagen_Generator_Install_Mac.zip) has the same table as the Swiss one, so no XXL landscape there either.
  Saal: https://www.saal-digital.it/fotolibro/area-professionisti/ · WhiteWall: https://www.whitewall.com/it/libro-di-foto/pdf-upload
- **In Spanish, read on 29 Dec 2026.** CEWE Spain has no page for PDFs (none in https://www.cewe.es/sitemap.xml), so the German one opens.
  Saal: https://www.saal-digital.es/album-de-fotos/zona-pro/ · WhiteWall: https://www.whitewall.com/es/libro-fotografico/pdf-upload

[1]: https://dls.photoprintit.com/cops-de/de/default/User_Guide-CEWE_FOTOBUCH_mit_Adobe_InDesign_gestalten-3.pdf
[2]: https://www.cewe.co.uk/pdf-to-book-user-guide.html
[3]: https://www.cewe.de/cewe-fotobuch/xl.html
[4]: https://www.cewe.de/cewe-fotobuch/quadratisch.html
[5]: https://dls.photoprintit.com/cops-ch/cewe/pdf2book/User_Guide-CEWEFOTOBUCH_mit_Adobe_InDesign_gestalten.pdf

**CEWE, landscape and portrait.** "Large Landscape", about 28 x 21 cm, and "Large Portrait", about 21 x 28 cm, 26–202 pages, with a hardcover
([formats][6], [Groß][7], [UK landscape][8], [UK portrait][9], read 28 Dec 2026). The exact sizes are in the generator only (section 6). Some of CEWE's pages name 178 pages as the most. The XXL sizes, 38 x 29 and 28 x 36 cm, came later, from the generator too.

[6]: https://www.cewe.de/cewe-fotobuch/formate.html
[7]: https://www.cewe.de/cewe-fotobuch/gross.html
[8]: https://www.cewe.co.uk/photo-books/large-landscape-photo-book.html
[9]: https://www.cewe.co.uk/photo-books/large-portrait-photo-book.html

## 6. Which printers take an own file, and in which sizes (read on 29 December 2026)

Question: from which sizes can somebody choose for a new book, at each printer? Only the printers' own pages, calculators and template files were used.
The numbers themselves, ready to be typed in, are in [`printers-to-add.md`](printers-to-add.md). Nothing was uploaded or printed.

**Usable now: page, bleed, pages, cover and spine are all published**

| Printer | Takes | Sizes with a hardcover | Pages | What is special | Sources |
|---|---|---|---|---|---|
| CEWE | 2 PDFs, single pages | 7: 20.5 x 20.5, 29 x 29, 27 x 20.5, 20.5 x 27, 19 x 14.8, 38.2 x 29, 27 x 35.6 cm | 26–202 | no bleed at the fold | [generator][10], [update list][11], [its page][12], [CZ][13] |
| Bookfactory (CH) | 2 PDFs, single pages | 9, from 14.8 x 21 to 40 x 29.4 cm | 16–318 (Profibulk 170 g), steps of 2 | PDF/X-4, RGB is fine; delivers in Switzerland | [sizes][14], [file rules and samples][15], [cover][16] |
| WhiteWall | 2 PDFs, single pages | 6: 20.5 x 20.5, 29 x 29, 27 x 20.5, 20.5 x 27, 38.2 x 29, 27 x 35.6 cm | 28–200, steps of 4 | no bleed at the fold; sRGB, PDF 1.4 or newer | [upload page][17], [sizes][18], [design][19], [PDF][20] |
| Lulu | 2 PDFs, single pages | 7 in the size of a photo book, 7.5 x 7.5 in to A4 | 24–800 | sRGB; inches | [guide][21], [file rules][22], [cover][23], [templates][24] |
| Blurb | 2 PDFs, single pages | 5, from 7 x 7 to 13 x 11 in | 20–440, even | no bleed at the fold; **CMYK, PDF/X-3**, which the app does not write | [calculator][25], [rules][26] |
| Prodigi | 1 PDF with the cover's pages in it | 8 hardcover, 4 layflat | 24–300, layflat 18–122, even | no bleed, Prodigi makes the spine; an API too | [hardcover][27], [layflat][28], [technical guide][29] |

- **CEWE's exact sizes are published after all**, in the template generator that CEWE hands out for this very purpose (version 0.1.25, 6 Sep 2023, still the newest in its update list). It was
  unpacked and read, not run. The names are rounded up: "30 x 30" is 290 x 290 mm, "21 x 21" is 205 x 205 mm, "28 x 21" is 270 x 205 mm. The guides (PDF and pages) state no sizes.
- **It also showed a mistake in the app, corrected on 29 Dec 2026:** a page has 3 mm of bleed at the top, the bottom and outside, but 0 mm at the fold. The app's CEWE pages had 3 mm there too.
- CEWE's file contradicts itself for three spines (Large with 202 pages, Compact with 186); they are listed in `printers-to-add.md` and should not be offered.
- Bookfactory's spines were read from the sample PDF of every page count for two sizes, and compared at three page counts for the others. WhiteWall's come from some 700 of its InDesign templates.

**Usable with numbers the person must enter, or only in part**

| Printer | What is published | What is missing |
|---|---|---|
| Saal, four more sizes | closed size: 15x15 = 15.1 x 15.1, 15x21 = 15.2 x 20.6, 21x15 = 20.5 x 15.0, 42x28 = 42.7 x 27.5 cm ([15x15][30], [15x21][31], [21x15][32], [42x28][33]); 15x15 also has 145 mm pages, 26–130 (section 5) | pages, bleed, cover and spines of the other three. They are in Saal's calculator, whose data service answered 403 to this machine; somebody has to open it in an ordinary browser |
| Saal Professional Line | five more: 21x21, 30x30, 30x21, 40x30, 22x30 ([overview][34]) | all file sizes; same calculator, not read |
| TIGRIS (CZ) | PDFs by e-mail: 209 x 296, 290 x 290, 230 x 230 mm; 40–112 pages in steps of 8; 3 mm bleed **with crop marks**; RGB or CMYK ([conditions][35]) | cover and spine: "we send a drawing on request". For professionals only, says the page |
| MILK | every size of page and double page, with 3 mm bleed, as sRGB JPG at 300 dpi ([list][36]) | the cover is made in MILK's own editor; pages have to be placed there one by one |
| Printique | cover bleed 0.25 in, 20–200 pages ([product][37]); templates for the inner pages in 15 sizes ([FAQ][38]) | spine: "varies by page count", to be looked up in the editor; the cover is made there |
| Gelato | 1 PDF: cover as a sheet, an empty page, the pages, an empty page; 3 mm bleed, PDF/X-4, sRGB or CMYK, text from 7 pt; 30–200 pages ([photo books][39], [PDFs][40]) | sizes and spines are in a template for each product; the shop and the API's documentation answered 403 |
| Peecho | 1 PDF, single pages, RGB, 220 dpi or more, 1 cm free at the edges ([how to][41]) | the page with the sizes answered 403. Peecho makes bleed and spine itself |
| Mixbook | whole pages can be uploaded as pictures ([how to][42]) | the pixels are shown only inside its editor; the help pages answered 403 |

**Not usable**

| Printer | Why |
|---|---|
| ifolor (CH) | "Bedauerlicherweise ist es nicht möglich PDF-Dateien in Fotobücher zu importieren" ([FAQ][43]). Sizes it sells: 13x13, 13x19, 21x21, 28x28, A6, A5, A4, A3 ([books][44]) |
| fotobuch.de | "Es ist nicht möglich, mit einem PDF … zu bestellen" ([FAQ][45]); it suggests 300 dpi JPGs as backgrounds in its own software |
| fotobuch-profi.de | has closed: "Wir haben unseren Service eingestellt" ([page][46]) |
| Pixum, Rossmann, dm, Mpix, Albelli, Bontia | no way to hand in a finished book found: [Pixum][47] and [Mpix][48] list photo formats only, [Rossmann's FAQ][49], [dm][50], [Albelli][51] and [Bontia][52] do not mention PDF for books. That is "not found", not a "no" from the printer |

**Not verified**

- That any of these printers accepts a PDF written by the app. PDF/X is asked for by Bookfactory, Blurb, Prodigi and Gelato; the app writes plain PDFs.
- That CEWE's upload check still works with the sizes of 2023, and that CEWE Switzerland takes more pages than its generator of 2020 (178, Square 154).
- Photobox and bonusprint (whose address now leads to Photobox): the help pages could not be read. Happy Foto, Fotolab and Copy General: no answer or nothing about own PDFs found. A search result said
  that Copy General takes PDFs for photo books; its site did not answer.
- The smallest text at Bookfactory, Lulu and Blurb, and the hinge at Blurb: not published.
- Prices and delivery.

**In the app** (`Sources/BookCore/Printers.swift`, added 29 Dec 2026; the numbers and their sources: `printers-to-add.md`)

- CEWE: all seven sizes, for Digitaldruck Standard. The most pages: 202 for XL and Square, 194 for the two Large (its table contradicts itself at 202). The new ones end where all countries still
  print: 74 for 19 x 15, 178 for the two XXL (the most named on https://www.cewe.co.uk/photo-books.html and in the Swiss generator, read 29 Dec 2026). CEWE Switzerland, Belgium and Italy may stop at 154
  (Square) or 178 (XL, Large): `PrintProduct.mostIn`, which the print check says as "worth a look", two pages less as the app counts. XXL Landscape is not offered in Switzerland: the generator there has other spines for it.
- Bookfactory: eight hardcovers with glued binding, Profibulk 1.1 with 170 g. The ninth, A5 hoch (148 x 210), is left out for the reason that keeps Saal's 15x15 out: texts of 11 pt would come
  out as 6.0 pt and captions of 9 pt as 4.9. Bookfactory names no smallest text, so this is a rule of our own: captions stay at 6 pt or more in every size the app offers.
  The Flatbook is not in the app: its page 1 lies inside the front cover. The three other sizes (Pocket, Taschenbuch, Notebook) are not sold as this hardcover.
- WhiteWall: all six, silk-matt inkjet paper. Its other papers have other spines.
- Lulu: the three hardcover sizes nearest to a photo book, 8.5 x 8.5, 11 x 8.5 and 8.5 x 11 in.
- Left out, because they want another kind of file: Blurb (CMYK, PDF/X-3), Prodigi and Peecho (one PDF with the covers in it, no bleed), Gelato (one PDF with the cover as a sheet).
- Smallest text: of the new printers none names one, so the print check says nothing there. No CEWE size is left out for it: on the smallest, 19 x 15, texts of 11 pt come out as 7.7 pt and captions of 9 pt
  as 6.3 pt, and CEWE allows 6.
- Words on the spine: the thinnest spines are 6 mm (Bookfactory) and 6.35 mm (Lulu), where 10 pt do not fit. There the app goes down to 8 pt: a rule of our own, not a printer's.
- WhiteWall wants PDF 1.4 or newer, Bookfactory PDF/X-4; CoreGraphics writes PDF 1.3 as long as nothing is see-through. One upload at each has to show whether they mind.

**Recommendation** (followed on 29 Dec 2026). Put in CEWE's exact numbers first (nobody has to type anything any more, and the page file gets right), then Bookfactory for Switzerland, then WhiteWall; Lulu is a cheap fourth.
In "new book" choose the printer first, then its sizes by shape. The reasons and the order in detail are at the top of `printers-to-add.md`.

[10]: https://dls.photoprintit.com/pdf2book/6822/CEWE_FOTOBUCH_Vorlagen_Generator_Install_Mac.zip
[11]: https://dls.photoprintit.com/pdf2book/6822/updates.xml
[12]: https://www.cewe.de/cewe-fotobuch-von-pdf-bestellen.html
[13]: https://www.cewe.cz/cewe-fotosvet-profi.html
[14]: https://pdf-to-book.bookfactory.ch/de/sortiment
[15]: https://pdf-to-book.bookfactory.ch/de/gelungener-projektstart
[16]: https://pdf-to-book.bookfactory.ch/de/umschlaggestaltung
[17]: https://www.whitewall.com/eu/editor/pdf-coffee-table-book/create
[18]: https://service.whitewall.com/hc/en-us/articles/4411250911377-03-Setting-the-correct-dimensions-for-cover-and-content-pages
[19]: https://service.whitewall.com/hc/en-us/articles/4411236486929-04-Notes-on-design
[20]: https://service.whitewall.com/hc/en-us/articles/4411222658321-05-PDF-file-requirements-and-export-instructions
[21]: https://assets.lulu.com/media/guides/en/lulu-book-creation-guide.pdf
[22]: https://help.lulu.com/en/support/solutions/articles/64000255519
[23]: https://help.lulu.com/en/support/solutions/articles/64000308572-creating-your-hardcover-casewrap-cover
[24]: https://www.lulu.com/pricing
[25]: https://www.blurb.com/make/pdf_to_book/booksize_calculator
[26]: https://www.blurb.com/pdf-to-book
[27]: https://www.prodigi.com/download/print-guides/hardcover-photo-book-print-guide.pdf
[28]: https://www.prodigi.com/download/print-guides/layflat-photo-book-print-guide.pdf
[29]: https://www.prodigi.com/blog/photo-books-technical-guide/
[30]: https://www.saal-digital.eu/photo-book/15-x-15-photo-book/
[31]: https://www.saal-digital.eu/photo-book/15-x-21-photo-book/
[32]: https://www.saal-digital.eu/photo-book/21-x-15-photo-book/
[33]: https://www.saal-digital.eu/photo-book/42-x-28-photo-book/
[34]: https://www.saal-digital.eu/photo-book/
[35]: https://www.tigrisfotoknihy.cz/cs/tisk-fotoknihy-z-pdf-souboru/
[36]: https://support.milkbooks.com/knowledge/custom-spreads
[37]: https://www.printique.com/products/photo-books/
[38]: https://www.printique.com/company/faq/
[39]: https://support.gelato.com/en/articles/8996282-how-do-i-design-a-photo-book
[40]: https://support.gelato.com/en/articles/8996349-what-are-the-design-requirements-for-pdf-uploads
[41]: https://www.peecho.com/blog/pdf-to-book-printing
[42]: https://www.mixbook.com/inspiration/creating-your-own-pages-for-your-photo-book
[43]: https://www.ifolor.ch/kundendienst/faq/produkte/fotobuecher
[44]: https://www.ifolor.ch/fotobuecher
[45]: https://www.fotobuch.de/info/faq/bestellung/bestellung_per_pdf
[46]: https://www.fotobuch-profi.de/
[47]: https://www.pixum.de/service/uploadmoeglichkeiten
[48]: https://www.mpix.com/help/topics?id=3
[49]: https://www.rossmann-fotowelt.de/service/fragen-und-antworten
[50]: https://foto.dm.de/
[51]: https://www.albelli.nl/fotoboek-formaten
[52]: https://www.bontia.cz/fotoknihy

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
