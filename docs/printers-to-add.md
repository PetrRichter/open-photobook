# Printers and book sizes to add

Read on 29 December 2026, only on the printers' own pages, in their own calculators and in the template files they hand out. Nothing here is estimated.
How each number was found, and what was looked at in vain: [`research.md`](research.md), section 6. Nothing has been uploaded or printed.

**In the app since 29 Dec 2026:** CEWE (all seven, Digitaldruck Standard), eight of Bookfactory's nine glued hardcovers (not A5 hoch, whose captions would be 4.9 pt), WhiteWall's six on silk-matt paper, and Lulu's 8.5 x 8.5, 11 x 8.5 and 8.5 x 11 in;
bleed at the fold is a field of each product (`bleedsAtFold`). What follows is what was found and advised before that. It stays, because it holds the source of every number and the tables that are not in the app yet.

## Which first

1. **CEWE: give the four books in the app their exact sizes**, and correct their page file (next section). Then add XXL 38 x 29, XXL 28 x 36 and Compact 19 x 15.
2. **Bookfactory (CH)**, hardcover: 21 x 21, 21 x 27, 27 x 21, 30 x 29, then the others. It is Swiss, sells single books, and its files are what the app already writes.
   It delivers inside Switzerland only.
3. **WhiteWall**, hardcover: all six sizes. The same page change as CEWE.
4. **Lulu**, hardcover: 8.5 x 8.5, 11 x 8.5 and 8.5 x 11 in, for people outside Europe. Fully published and also what the app already writes, but plainer paper than a photo book.
5. Later: Blurb (needs another kind of PDF), Prodigi (needs one file with the cover in it). Saal's 15 x 15, 15 x 21, 21 x 15 and 42 x 28 when somebody can open Saal's calculator.

**The choice for a new book:** first the printer, then its sizes under the headings Square, Landscape, Portrait, each with the real centimetres. Printer first, because a size
belongs to one printer (CEWE's "30 x 30" is 29 x 29 cm, Bookfactory's Maxi 30 x 29.4 cm) and because where a printer delivers decides more than a centimetre. Put printers
that deliver to the Mac's region first: Bookfactory only for `CH`. Binding and paper belong in the `choice` line, not in a third step: they change the spine and the
number of pages, not the page. Mark a book whose numbers the app has to ask for; after step 1 there is none left.

## What the code needs first

| Printer | Page file | Fits `PrintPDF.swift` today? |
|---|---|---|
| Bookfactory hardcover, glued · Lulu casewrap | single pages, bleed on all four sides, page 1 on the right | yes, `hasSpreads: false` |
| **CEWE** · WhiteWall · Blurb | single pages, bleed at the top, bottom and outside, **none at the fold** | **no**: `writePDF` puts bleed on all four sides |
| Bookfactory Flatbook | single pages, bleed on all four sides, but page 1 is on the left, inside the front cover | no: `emptyPages` would have to be 0 |
| Prodigi, Peecho | one PDF: front cover, pages, back cover, all without bleed | no |
| Gelato | one PDF: the cover as a sheet, an empty page, the pages, an empty page | no |

- **CEWE was wrong in the app until then.** Every page template of CEWE has 0 mm bleed at the fold. The app's page is 3 mm too wide; for XL it must be 293 x 296 mm, not 296 x 296 mm.
  Pages with an odd number are right pages: their bleed is on the right. A new field such as `bleedsAtFold` (true for Saal, Bookfactory and Lulu) is enough.
- `rows` in the tables below are `[from this many pages on, spine]`. The width that `CoverTable` wants, with bleed, is always `2 * half + spine + 2 * bleedX`, so one table of spines serves
  every size of a printer. Fold: see each printer.
- **Smallest text:** of these printers only CEWE names one. WhiteWall recommends 11 pt or larger (on its page about covers and spines); Bookfactory, Lulu and Blurb name no size. Do not invent one: make the field optional or decide on a rule of
  our own and call it that.
- Saved books: keep the four CEWE ids. When `side` is known, `Cover.format` no longer reads the typed `template`; keep it in the file so that it saves back unchanged. The pages become 205 x 270 and
  270 x 205 instead of the names' 210 x 280 and 280 x 210, so a page of an existing Large book gets another height (ratio 1.317, before 1.333). The square ones keep their shape.
- Bookfactory wants PDF/X-4 and accepts RGB; the app writes plain sRGB PDFs. Whether its check lets them through is not known: try one upload before offering it.

---

## CEWE

Source of all sizes and spines: **CEWE's own template generator**, the free download that CEWE's guide tells people to use, version 0.1.25 of 6 Sep 2023, the newest one that CEWE's
update list names (https://dls.photoprintit.com/pdf2book/6822/updates.xml). It was unpacked, not run. Linked on https://www.cewe.de/cewe-fotobuch-von-pdf-bestellen.html:
https://dls.photoprintit.com/pdf2book/6822/CEWE_FOTOBUCH_Vorlagen_Generator_Install_Mac.zip → `.pkg` → `.jar` → `tc_init.zip` → `tc_data/tc_fotobook.xml` (tenths of a mm: `usablesize`,
`coverextra…`, `bleedmargin…`, `spines`) and `tc_data/Templates/*.fbb` (InDesign files; page size, bleed, fold). The Swiss generator
(https://dls.photoprintit.com/pdf2book/1741/CEWE_FOTOBUCH_Vorlagen_Generator_Install_Mac.zip, version 0.1.24, 2020) has the same pages and covers, and the same spines except for XXL landscape.

| Product (id in the app) | Shape | Page, finished | Page in the file | Cover: half x height | Cover bleed, sides / top and bottom | CEWE's code |
|---|---|---|---|---|---|---|
| Square, "21 x 21" (`cewe-square`) | square | 205 x 205 | 208 x 211 | 210 x 210 | 10 / 10 | ALB17 |
| XL Square, "30 x 30" (`cewe-xl`) | square | 290 x 290 | 293 x 296 | 296 x 296 | 10 / 10 | ALB32 |
| Large Landscape, "28 x 21" (`cewe-landscape`) | landscape | 270 x 205 | 273 x 211 | 275 x 210 | 10 / 10 | ALB35 |
| Large Portrait, "21 x 28" (`cewe-portrait`) | portrait | 205 x 270 | 208 x 276 | 210 x 275 | 10 / 10 | ALB15 |
| Compact, "19 x 15" | landscape | 190 x 148 | 193 x 154 | 195 x 153 | 15 / 10 | ALB45 |
| XXL Landscape, "38 x 29" | landscape | 382 x 290 | 385 x 296 | 389 x 296 | 15 / 10 | ALB42 |
| XXL Portrait, "28 x 36" | portrait | 270 x 356 | 273 x 362 | 276 x 362 | 10 / 10 | ALB38 |

All mm. *Half* is the front or the back of the cover without bleed and without spine. Page bleed 3 mm, top, bottom and outside. Fold: 9 mm on each side of the spine ("Falz neben dem Buchrücken").
Two PDFs, single pages, page 1 on the right, the last on the left; 26 pages at least. PDF 1.3, sRGB, fonts embedded, no marks, 300 dpi: https://www.cewe.cz/cewe-fotosvet-profi.html
and the guide in research.md, section 5. Smallest text 6 pt, 8 pt on photo paper (the guide). CEWE also sells about 15 x 15 and 14 x 14 cm
(https://www.cewe.de/cewe-fotobuch/formate.html), but its generator has no template for them, so they cannot be made from a PDF this way.

Spines in tenths of a mm, `[from pages, spine]`, by paper:

```
Digitaldruck Standard, and mit Hochglanz-Veredelung (up to 154 pages); all sizes except XXL Landscape
[26, 70], [42, 83], [58, 96], [74, 109], [90, 122], [106, 135], [122, 148], [138, 161], [154, 174], [170, 187], [186, 200], [202, 213]

XXL Landscape, the same two papers
German generator: [26, 90], [42, 103], [58, 116], [74, 129], [90, 142], [106, 155], [122, 168], [138, 181], [154, 194], [170, 207], [186, 220], [202, 223]
Swiss generator:  [26, 86], [42, 100], [58, 113], [74, 127], [90, 140], [106, 154], [122, 168], [138, 182], [154, 196], [170, 210]

Fotopapier matt, glänzend, Premium-Matt (26-130 pages); Square, XL, Large Landscape, Large Portrait, Compact
[26, 90], [34, 105], [42, 120], [50, 135], [58, 150], [66, 165], [74, 180], [82, 195], [90, 210], [98, 225], [106, 240], [114, 255], [122, 270], [130, 285]
```

- **CEWE's table contradicts itself in three places. Do not offer these until CEWE has been asked:** Large Portrait and Large Landscape with 202 pages (`width` 18.7 but `spinetextwidth` 21.3 mm, and
  20.0 mm for fewer pages; Square and XL say 21.3); Compact with 186 pages (18.7 here, 20.0 in the other sizes). So let the two Large books end at 194 pages, Compact at 178.
  XXL Landscape with 202 pages (22.3 after 22.0 mm) also looks odd; end at 194 there too.
- "Digitaldruck Premium-Matt" has a table of its own, `[26, 75], [42, 90] … [202, 240]`, with odd values in some sizes; leave it out.
- Steps: the generators offer every 4 pages. The Swiss and Czech guides say 8. Steps of 8 stay right everywhere.
- Most pages, German generator: 202. Swiss generator: XL, Large and XXL 178, Square 154, Compact 74. It is older, and CEWE Switzerland may take more by now: not verified. For the region `CH` the lower
  number is the safe one.
- Not verified: that today's upload check still uses the numbers of 2023, and that it takes a PDF not made in InDesign.

For the tests, from the InDesign files in the generator (their spine is 7.5 mm, 8.6 for XXL Landscape), without bleed: XL cover 599.5 x 296, Square 427.5 x 210, Large Landscape 557.5 x 210,
Large Portrait 427.5 x 275, Compact 397.5 x 153, XXL Landscape 786.6 x 296, XXL Portrait 559.5 x 362.

Shops: as in the app. Czech: https://www.cewe.cz/cewe-fotosvet-profi.html (template: https://dls.photoprintit.com/pdf2book/4860/CEWE_fotosvet_profi_Install_Mac.zip, not unpacked).

---

## Bookfactory (Switzerland), PDF-to-Book, hardcover, glued

Sources: sizes and bindings https://pdf-to-book.bookfactory.ch/de/sortiment · file rules https://pdf-to-book.bookfactory.ch/de/gelungener-projektstart ("PDF-Grösse für Inhalt und Umschlag" makes a sample PDF for each
size, paper and number of pages) · the cover https://pdf-to-book.bookfactory.ch/de/umschlaggestaltung. A sample is
`https://pdf-to-book.bookfactory.ch/de/download-sample?montage=hang&binding=glue&width=205&height=205&paperCode=Profibulk-170&pages=40&intent=cover` (or `intent=content`).
Upload: https://pdf-to-book.bookfactory.ch/de-CH/konfigurator/start · Template page: https://pdf-to-book.bookfactory.ch/de/gelungener-projektstart

| Size | Shape | Page, finished | Page in the file | Cover: half x height | Spine table |
|---|---|---|---|---|---|
| Carré | square | 205 x 205 | 211 x 211 | 209 x 210 | A |
| Maxi | nearly square: its `high` is 294 | 300 x 294 | 306 x 300 | 304 x 299 | B |
| Panorama | landscape | 205 x 150 | 211 x 156 | 209 x 155 | A |
| Wide | landscape | 270 x 205 | 276 x 211 | 274 x 210 | B |
| A4 quer | landscape | 297 x 210 | 303 x 216 | 301 x 215 | B |
| Jumbo quer | landscape | 400 x 294 | 406 x 300 | 404 x 299 | B |
| A5 hoch | portrait | 148 x 210 | 154 x 216 | 152 x 215 | A |
| Standard | portrait | 205 x 270 | 211 x 276 | 209 x 275 | A |
| A4 hoch | portrait | 210 x 297 | 216 x 303 | 214 x 302 | B |

- Page bleed 3 mm on all four sides. Cover bleed 17 mm on all four sides. Fold ("Falz / Gelenk") 10 mm on each side of the spine.
- Pages for Profibulk 1.1 170 g: 16-318, steps of 2 (Magno Satin 170 g: 16-400). Single pages; the first is a right page behind the end paper (drawing on the page with the file rules).
- PDF/X-4, RGB or CMYK, fonts embedded, no marks, 300 dpi best, a warning below 220 dpi. Smallest text: not published.
- Pocket 140 x 140, Taschenbuch 130 x 190 and Notebook 175 x 260 are not sold as a hardcover with this binding.
- Delivery inside Switzerland (https://pdf-to-book.bookfactory.ch/de).
- What to choose there: Hardcover, Klebebindung, the size, Profibulk 1.1 170 g/m², "PDF mit 3mm Beschnitt".

Spines in tenths of a mm for **Profibulk 1.1, 170 g**, half-matt photo paper. Read from the sample covers for all 152 page counts, of Carré (A) and of Maxi (B); the other sizes were compared at 16, 40 and 100 pages.

```
A
[16, 60], [28, 61], [30, 63], [32, 65], [34, 67], [36, 69], [38, 71], [40, 72], [42, 74], [44, 76], [46, 78], [48, 80], [50, 82], [52, 84], [54, 86],
[56, 87], [58, 89], [60, 91], [62, 93], [64, 95], [66, 97], [68, 99], [70, 101], [72, 103], [74, 104], [76, 106], [78, 108], [80, 110], [82, 112],
[84, 114], [86, 116], [88, 118], [90, 119], [92, 121], [94, 123], [96, 125], [98, 127], [100, 129], [102, 131], [104, 133], [106, 134], [108, 136],
[110, 138], [112, 140], [114, 142], [116, 144], [118, 146], [120, 148], [122, 150], [124, 151], [126, 153], [128, 155], [130, 157], [132, 159],
[134, 161], [136, 163], [138, 165], [140, 166], [142, 168], [144, 170], [146, 172], [148, 174], [150, 176], [152, 178], [154, 180], [156, 181],
[158, 183], [160, 185], [162, 187], [164, 189], [166, 191], [168, 193], [170, 195], [172, 197], [174, 198], [176, 200], [178, 202], [180, 204],
[182, 206], [184, 208], [186, 210], [188, 212], [190, 213], [192, 215], [194, 217], [196, 219], [198, 221], [200, 223], [202, 225], [204, 227],
[206, 228], [208, 230], [210, 232], [212, 234], [214, 236], [216, 238], [218, 240], [220, 242], [222, 244], [224, 245], [226, 247], [228, 249],
[230, 251], [232, 253], [234, 255], [236, 257], [238, 259], [240, 260], [242, 262], [244, 264], [246, 266], [248, 268], [250, 270], [252, 272],
[254, 274], [256, 275], [258, 277], [260, 279], [262, 281], [264, 283], [266, 285], [268, 287], [270, 289], [272, 291], [274, 292], [276, 294],
[278, 296], [280, 298], [282, 300], [284, 302], [286, 304], [288, 306], [290, 307], [292, 309], [294, 311], [296, 313], [298, 315], [300, 317],
[302, 319], [304, 321], [306, 322], [308, 324], [310, 326], [312, 328], [314, 330], [316, 332], [318, 334]

B
[16, 60], [26, 61], [28, 63], [30, 65], [32, 67], [34, 69], [36, 70], [38, 72], [40, 74], [42, 76], [44, 78], [46, 80], [48, 82], [50, 84], [52, 85],
[54, 87], [56, 89], [58, 91], [60, 93], [62, 95], [64, 97], [66, 99], [68, 101], [70, 102], [72, 104], [74, 106], [76, 108], [78, 110], [80, 112],
[82, 114], [84, 116], [86, 117], [88, 119], [90, 121], [92, 123], [94, 125], [96, 127], [98, 129], [100, 131], [102, 132], [104, 134], [106, 136],
[108, 138], [110, 140], [112, 142], [114, 144], [116, 146], [118, 148], [120, 149], [122, 151], [124, 153], [126, 155], [128, 157], [130, 159],
[132, 161], [134, 163], [136, 164], [138, 166], [140, 168], [142, 170], [144, 172], [146, 174], [148, 176], [150, 178], [152, 179], [154, 181],
[156, 183], [158, 185], [160, 187], [162, 189], [164, 191], [166, 193], [168, 195], [170, 196], [172, 198], [174, 200], [176, 202], [178, 204],
[180, 206], [182, 208], [184, 210], [186, 211], [188, 213], [190, 215], [192, 217], [194, 219], [196, 221], [198, 223], [200, 225], [202, 226],
[204, 228], [206, 230], [208, 232], [210, 234], [212, 236], [214, 238], [216, 240], [218, 242], [220, 243], [222, 245], [224, 247], [226, 249],
[228, 251], [230, 253], [232, 255], [234, 257], [236, 258], [238, 260], [240, 262], [242, 264], [244, 266], [246, 268], [248, 270], [250, 272],
[252, 273], [254, 275], [256, 277], [258, 279], [260, 281], [262, 283], [264, 285], [266, 287], [268, 289], [270, 290], [272, 292], [274, 294],
[276, 296], [278, 298], [280, 300], [282, 302], [284, 304], [286, 305], [288, 307], [290, 309], [292, 311], [294, 313], [296, 315], [298, 317],
[300, 319], [302, 320], [304, 322], [306, 324], [308, 326], [310, 328], [312, 330], [314, 332], [316, 334], [318, 336]
```

For the tests, sample covers as the printer writes them (without bleed, spine): Carré 40 pages 425.2 x 210, 7.2 · Carré 100 pages 430.9 x 210, 12.9 · Maxi 40 pages 615.4 x 299, 7.4 ·
Wide 100 pages 561.1 x 210, 13.1 · Standard 100 pages 430.9 x 275, 12.9. The file for Carré with 40 pages measures 459.2 x 244 mm.

### The same as a Flatbook (real photo paper, lies flat)

Better for photos across two pages, but it needs the page order named above: page 1 is on the inside of the front cover. Echtfotopapier Glanz or Matt 180 g, 16-100 pages, steps of 2. Sizes: Carré, Maxi, Panorama,
Jumbo quer, A5 hoch, Standard, A4 hoch; not Wide, not A4 quer. Pages, halves, bleed and fold as above. Spines read for all 43 page counts with matt paper, Carré (A) and Maxi (B):

```
A
[16, 64], [18, 67], [20, 71], [22, 74], [24, 78], [26, 82], [28, 85], [30, 89], [32, 92], [34, 96], [36, 100], [38, 103], [40, 107], [42, 110],
[44, 114], [46, 118], [48, 121], [50, 125], [52, 128], [54, 132], [56, 136], [58, 139], [60, 143], [62, 146], [64, 150], [66, 154], [68, 157],
[70, 161], [72, 164], [74, 168], [76, 172], [78, 175], [80, 179], [82, 182], [84, 186], [86, 190], [88, 193], [90, 197], [92, 200], [94, 204],
[96, 208], [98, 211], [100, 215]

B
[16, 65], [18, 69], [20, 73], [22, 76], [24, 80], [26, 83], [28, 87], [30, 91], [32, 94], [34, 98], [36, 101], [38, 105], [40, 109], [42, 112],
[44, 116], [46, 119], [48, 123], [50, 127], [52, 130], [54, 134], [56, 137], [58, 141], [60, 145], [62, 148], [64, 152], [66, 155], [68, 159],
[70, 163], [72, 166], [74, 170], [76, 173], [78, 177], [80, 181], [82, 184], [84, 188], [86, 191], [88, 195], [90, 199], [92, 202], [94, 206],
[96, 209], [98, 213], [100, 217]
```

For the tests: Carré 40 pages 428.7 x 210, spine 10.7 · Maxi 100 pages 629.7 x 299, spine 21.7 · Jumbo quer 40 pages 818.9 x 299, spine 10.9.

---

## WhiteWall, coffee table book, hardcover

Sources: the PDF upload's own page after "Start creating", https://www.whitewall.com/eu/editor/pdf-coffee-table-book/create (sizes, bleed, spine for the chosen book), and the InDesign templates it links, one for each size, paper and
number of pages: `https://downloads.whitewall.com/indesign/cover_A4square_paper-digital-matte_28.idml` (`block_…` for the pages). Read: every cover of two inkjet papers and one photo paper, four page counts of the other papers.
Rules: https://service.whitewall.com/hc/en-us/articles/4411250911377 (sizes) · …/4411236486929 (design) · …/4411222658321 (PDF).
Upload: https://www.whitewall.com/eu/coffee-table-book/pdf-upload · Switzerland https://www.whitewall.com/ch/bildband/pdf-upload

| Product | Shape | Page, finished | Page in the file | Cover: half x height | Cover bleed, sides / top and bottom | Name in the templates |
|---|---|---|---|---|---|---|
| Story Square | square | 205 x 205 | 208 x 211 | 210 x 210 | 10 / 10 | A4square |
| Gallery Square | square | 290 x 290 | 293 x 296 | 296 x 296 | 10 / 10 | A3square |
| Exhibition A4 Landscape | landscape | 270 x 205 | 273 x 211 | 275 x 210 | 10 / 10 | A4landscape |
| Portfolio A3 Landscape | landscape | 382 x 290 | 385 x 296 | 389 x 296 | 15 / 10 | A3landscape |
| Exhibition A4 Portrait | portrait | 205 x 270 | 208 x 276 | 210 x 275 | 10 / 10 | A4portrait |
| Portfolio A3 Portrait | portrait | 270 x 356 | 273 x 362 | 276 x 362 | 10 / 10 | A3portrait |

- Page bleed 3 mm at the top, the bottom and outside, 0 at the fold. Single pages, page 1 on the right. Fold: "10 to 12 mm from the spine onto the cover".
- 28-200 pages, steps of 4, on the inkjet papers. Photo paper 28-112, A3 Landscape 28-100, none for A3 Portrait.
- PDF 1.4 or newer, sRGB, 180-300 ppi, fonts embedded, no marks. Cover up to 250 MB; pages up to 1 GB (help page) or 1.5 GB (upload page): keep to 1 GB.
- Keep text 5 mm from the edges and 2 mm from the edge of the spine; "we recommend a font size of 11 pt or larger" (same page as the spine).

Spines in tenths of a mm, the same for all sizes:

```
Inkjet silk-matt (Sappi Magno Volume 170 g)
[28, 84], [44, 99], [60, 114], [76, 129], [92, 144], [108, 159], [124, 174], [140, 189], [156, 204], [172, 219], [188, 234]

Inkjet glossy and high gloss (Fedrigoni Symbol Freelife Gloss 200 g)
[28, 82], [44, 93], [60, 104], [76, 115], [92, 126], [108, 137], [124, 148], [140, 159], [156, 170], [172, 181], [188, 192]

Photo paper, all three
[28, 110], [36, 125], [44, 140], [52, 155], [60, 170], [68, 185], [76, 200], [84, 215], [92, 230], [100, 245], [108, 260]
```

For the tests, cover without bleed: A4 Landscape, glossy, 28 pages 558.2 x 210 (with bleed 578.2 x 230, as the upload page shows it) · Gallery Square, silk-matt, 60 pages 603.4 x 296 · A3 Landscape,
photo paper, 100 pages 802.5 x 296 (with bleed 832.5 x 316).

---

## Lulu, hardcover casewrap

Sources: https://assets.lulu.com/media/guides/en/lulu-book-creation-guide.pdf (sizes p. 11-12, spines p. 14) · file rules https://help.lulu.com/en/support/solutions/articles/64000255519 ·
the cover https://help.lulu.com/en/support/solutions/articles/64000308572 · cover templates from https://www.lulu.com/pricing ("Custom Cover Template"), which are
`https://api.lulu.com/cover/api/v1/template/?binding_type=CW&mode=full&interior_width=8.5&interior_height=8.5&num_pages=60&pages_per_inch=444&target=print&theme=lulu2`.
Upload: https://www.lulu.com/create

| Size | Shape | Page, finished | Page in the file | Cover: half x height, in |
|---|---|---|---|---|
| Small Square | square | 7.5 x 7.5 in = 190.5 x 190.5 mm | 7.75 x 7.75 in | 7.75 x 8 |
| Square | square | 8.5 x 8.5 in = 215.9 x 215.9 mm | 8.75 x 8.75 in | 8.75 x 9 |
| Small Landscape | landscape | 9 x 7 in = 228.6 x 177.8 mm | 9.25 x 7.25 in | 9.25 x 7.5 |
| US Letter Landscape | landscape | 11 x 8.5 in = 279.4 x 215.9 mm | 11.25 x 8.75 in | 11.25 x 9 |
| A4 Landscape | landscape | 11.69 x 8.27 in = 296.9 x 210.1 mm | 11.94 x 8.52 in | 11.94 x 8.77 |
| US Letter | portrait | 8.5 x 11 in = 215.9 x 279.4 mm | 8.75 x 11.25 in | 8.75 x 11.5 |
| A4 | portrait | 8.27 x 11.69 in = 210.1 x 296.9 mm | 8.52 x 11.94 in | 8.52 x 12.19 |

- Page bleed 0.125 in = 3.175 mm on all four sides. Cover bleed ("wrap area") 0.625 in = 15.875 mm on all four sides. Fold ("hinge") about 0.25 in from the spine.
  Lulu's help page speaks of 0.75 in from the size of the pages; that is 0.625 in of wrap and 0.125 in by which the cover is larger. The templates decide.
- 24-800 pages. That the number must be even is not stated; use steps of 2. Single pages, page 1 on the right. sRGB, 300 ppi, fonts embedded, transparency flattened, no marks.
- What to choose there: Print Book or Photo Book, Hardcover Case Wrap, Premium Color, 80# Coated.
- Lulu makes many more, smaller sizes for novels; the guide lists them.

Spines in thousandths of an inch (`mm: 0.0254`), the same for all sizes; up to 224 pages compared with templates of the Square, at 24, 86 and 196 pages with all sizes in the table:

```
[24, 250], [85, 500], [141, 625], [169, 688], [195, 750], [223, 813], [251, 875], [279, 938], [307, 1000], [335, 1063], [361, 1125], [389, 1188], [417, 1250], [445, 1313],
[473, 1375], [501, 1438], [529, 1500], [557, 1563], [583, 1625], [611, 1688], [639, 1750], [667, 1813], [695, 1875], [723, 1938], [751, 2000], [779, 2063], [800, 2125]
```

For the tests, whole cover file with wrap: Square, 60 pages 19 x 10.25 in · US Letter Landscape, 86 pages 24.25 x 10.25 in · A4, 196 pages 19.04 x 13.44 in · Square, 224 pages 19.563 x 10.25 in.

---

## Blurb, hardcover ImageWrap

All numbers from Blurb's calculator, https://www.blurb.com/make/pdf_to_book/booksize_calculator, in points (`mm: 25.4 / 72`), read for every size and three papers. Rules: https://www.blurb.com/pdf-to-book.
Upload: https://www.blurb.com/pdf-to-book ("Upload PDF"; needs an account).

**Not ready for the app:** Blurb asks for PDF/X-3:2002 in CMYK. The app writes sRGB. The calculator's page allows RGB for files from Canva; whether that holds for others is not said.

| Size | Shape | Page, finished | Page in the file | Cover: half x height |
|---|---|---|---|---|
| Small Square, 7 x 7 in | nearly square: 486 wide, 477 high | 486 x 477 pt = 171.4 x 168.3 mm | 495 x 495 pt | 503 x 505 pt |
| Large Square, 12 x 12 in | square | 846 x 846 pt = 298.4 x 298.4 mm | 855 x 864 pt | 858 x 874 pt |
| Standard Landscape, 10 x 8 in | landscape | 684 x 576 pt = 241.3 x 203.2 mm | 693 x 594 pt | 703 x 604 pt |
| Large Landscape, 13 x 11 in | landscape | 900 x 765 pt = 317.5 x 269.9 mm | 909 x 783 pt | 918 x 793 pt |
| Standard Portrait, 8 x 10 in | portrait | 576 x 720 pt = 203.2 x 254.0 mm | 585 x 738 pt | 594 x 747 pt |

- Page bleed 9 pt at the top, the bottom and outside, none at the fold. Cover bleed 22 pt on all sides. Fold: not published. Keep text 18 pt from the edges, 36 pt from the fold (the page's text says 45).
- 20 pages at least, an even number. Most: 440 Standard, 240 Premium, 110 layflat. Single pages. 300 dpi, fonts embedded, 2 GB at most. The cover has the same height for every number of pages.
- Mini Square 5 x 5 in exists as a softcover only: page 360 x 360 pt, 20-80 pages. The dust jacket has flaps, which the app's cover does not know. Trade books and magazines were left out.

Spines in points:

```
Standard            [20, 33], [74, 41], [148, 54], [222, 66], [296, 79], [370, 89]
Premium lustre/matte [20, 33], [52, 41], [102, 54], [162, 66], [202, 79]
Mohawk proPhoto Pearl, layflat [20, 40], [36, 53], [44, 63], [54, 81], [64, 104], [82, 110], [94, 122], [100, 144]
```

For the tests, cover with bleed: Large Square, Standard, 40 pages 1793 x 918 pt · Standard Landscape, Standard, 440 pages 1539 x 648 pt · Small Square, layflat, 100 pages 1194 x 549 pt.

---

## Prodigi

Sources: https://www.prodigi.com/download/print-guides/hardcover-photo-book-print-guide.pdf · https://www.prodigi.com/download/print-guides/layflat-photo-book-print-guide.pdf ·
https://www.prodigi.com/blog/photo-books-technical-guide/. Fully specified for an order by hand, because Prodigi makes the bleed and the spine itself, but it is another kind of file:
**one PDF**, PDF/X-4, RGB, 300 dpi, every page exactly as large as the book, no bleed. First page = front cover, last = back cover, the pages between them, the first on the right. Text on the spine is typed into the order form.
Keep 10 mm free on all sides.

| | Square | Landscape | Portrait | Pages between the covers |
|---|---|---|---|---|
| Hardcover | 210 x 210, 294 x 294 | 210 x 148, 297 x 210, 279 x 216 | 148 x 210, 210 x 297, 216 x 279 | 24-300, even (to 500 on gloss 150 g) |
| Layflat | 210 x 210, 297 x 297 | 297 x 210 | 210 x 297 (guide; the technical guide lists landscape and square only) | 18-122, even |

The size that the technical guide calls 12 x 12 in is 294 mm in the hardcover guide and 297 mm in the layflat guide. Upload: Prodigi's order form, after signing up (https://www.prodigi.com).

---

## Standard sizes of each printer, by shape

Finished pages in cm where the printer publishes them, otherwise the name of the size (marked ~). Bold: all numbers known, see above.

| Printer | Square | Landscape | Portrait |
|---|---|---|---|
| Saal, in the app | **27 x 27** (28x28), **18.8 x 18.8** (19x19) | **28 x 18.8** (28x19) | **21 x 27** (21x28) |
| Saal, missing | 14.5 x 14.5 (15x15) | 42x28 ~, 21x15 ~ | 15x21 ~ |
| Saal Professional Line | 21x21 ~, 30x30 ~ | 30x21 ~, 40x30 ~ | 22x30 ~ |
| CEWE | **20.5 x 20.5**, **29 x 29** | **19 x 14.8**, **27 x 20.5**, **38.2 x 29** | **20.5 x 27**, **27 x 35.6** |
| Bookfactory | **20.5 x 20.5**, **30 x 29.4** | **20.5 x 15**, **27 x 20.5**, **29.7 x 21**, **40 x 29.4** | **14.8 x 21**, **20.5 x 27**, **21 x 29.7** |
| WhiteWall | **20.5 x 20.5**, **29 x 29** | **27 x 20.5**, **38.2 x 29** | **20.5 x 27**, **27 x 35.6** |
| Lulu | **19.1 x 19.1**, **21.6 x 21.6** | **22.9 x 17.8**, **27.9 x 21.6**, **29.7 x 21** | **21.6 x 27.9**, **21 x 29.7** |
| Blurb | **17.1 x 16.8**, **29.8 x 29.8** | **24.1 x 20.3**, **31.8 x 27** | **20.3 x 25.4** |
| Prodigi | **21 x 21**, **29.4 x 29.4** | **21 x 14.8**, **29.7 x 21**, **27.9 x 21.6** | **14.8 x 21**, **21 x 29.7**, **21.6 x 27.9** |
| TIGRIS (CZ) | 23 x 23, 29 x 29 | – | 20.9 x 29.6 |
| MILK (Premium, as JPG) | 20.3 x 20.3, 27.9 x 27.9 | 21.8 x 16.2, 32.3 x 24.1 | 16.2 x 21.8, 24.1 x 32.3, 30.7 x 41.1 |
| ifolor (no PDF) | 13x13 ~, 21x21 ~, 28x28 ~ | A5, A4, A3 and 13x19: which way round was not read | |

MILK's numbers are its spreads less 3 mm of bleed on each outer side, halved: 412.4 x 209.2 mm becomes 203.2 x 203.2 mm a page.
