<p align="center"><img src="Brand/icon.png" width="128" alt=""></p>
<h1 align="center">Open Photobook</h1>
<p align="center">Turns the photos on your Mac into a real printed book.<br>Free and open source, and your photos never leave your Mac.</p>

## What it does

- **Any book:** a trip, a few albums, a span of days, or a whole year with its months as chapters; square, landscape or portrait.
- **It makes the first version.** Near-identical shots are found and the best one stays, the rest are grouped by trip and date and laid out on pages.
  Of near-identical shots your favourite in Apple Photos stays, and favourites get the larger places. Whatever is left out waits beside the book, nothing is lost.
  In a year by date, short albums become trips with pages and titles of their own, and receipts and documents wait beside the book too.
- **As long as you like.** Say how many pages a month or the whole book shall have, and see what your printer binds. With fewer pages the best photos of every day stay.
- **From Apple Photos or a folder.** A folder's sub-folders are its albums. All books take their photos from one of the two at a time; change it under File, Photos From.
  A folder named after a year, with sub-folders such as *7-July*, says itself what each month holds; months without such a folder take their photos by date.
- **Any photo, any layout.** Click a photo and take another one from all your albums, try dozens of layouts with your own photos in them, choose font, size and
  colour of every text, and write under your photos.
- **One photo across both pages.** A panorama fills the whole double page, with faces kept away from the fold where the photo has the room.
- **Page numbers** if you want them: one switch for the whole book, and they match the pages of the printed one.
- **Notes anywhere:** plain words, a paper note or a speech bubble, on the page or right on a photo.
- **Words when you ask for them.** "Suggest" offers titles and captions from the place, the date and what is in your photos, "Add Place" writes the town.
  Both work on your Mac alone. The app brings its own list of towns, and in English and German Apple's model in macOS finds more words, if it is switched on; in the other
  languages the suggestions are plain facts such as place and season. Nothing is written without your click.
- **You change everything by dragging.** Swap photos, move them to another page, carry whole double pages, crop, try a layout or a cover before you choose it.
- **Books that go on.** Rename a chapter, give it another album, or add chapters at the end; start a year over when it was only a try.
- **Versions of your book.** Keep one with Command-S before you try something bold, and go back whenever you like. The app also keeps one by itself before large changes.
- **Faces stay in the picture.** Where a layout or the cover crops a photo, it keeps the faces, or whatever draws the eye, until you choose the visible part yourself.
- **Four views of the same book:** *Canvas* shows every page at once, *Flow* scrolls from a wall of photos into finished pages, *Live* puts your library beside the open book, and *Book* lets you leaf through it.
- **It shows you around.** A guide leads through your own first book and can be called again from the Help menu. There are words under the symbols, larger text and buttons if you want them, and the keys you know from Apple Photos.
- **For VoiceOver and the keyboard too.** VoiceOver reads the whole book, from the chapters down to every photo and its caption, in all four views. Moving and
  swapping photos, pages and double pages is also in the Page menu and among VoiceOver's actions.
- **English, German, Czech, French, Italian and Spanish,** whichever your Mac speaks.
- **Checked before printing:** photos too small for their place, faces that are cut off, faces in the fold, text that does not fit, empty pages, wrong page counts.
- **Starts from what can be printed:** choose a printer and one of its sizes for a new book, or only a shape, and the printer later.
- **PDF files for printers** such as Saal Digital, CEWE and WhiteWall. You upload and order there yourself.
- **A proof to share:** one small PDF of the whole book, for the family to look through before you order.

Your books save themselves on your Mac. **File, Show My Books in Finder** leads to the folder they are in, *PhotoBook*: copy it to back them up, or to take them to another Mac,
and choose it there under **File, Bring In Books**. Their versions come along; the photos have to be there too, which works best with photos from a folder.

**Questions about using it?** [Open Photobook Help](docs/help.md) is for you: choosing a printer, ordering, photos that are not in the book, going back, and where your books are.

It reads Apple Photos or a folder of photos, and changes neither. Videos are left out, and so are screenshots where photos come by date. The app makes no network connections; a photo that is only in iCloud is loaded by macOS.

## What you need

macOS 26 or newer and Apple's command line tools (`xcode-select --install`). Xcode itself is not needed.
Only tried on a Mac with Apple silicon, and a ready-made app from here will run only on one.
Your photos are in Apple Photos, or in a folder (JPEG, HEIC, PNG, TIFF, RAW and whatever else macOS can read), with sub-folders if you like.

## Build it

There is no finished download yet, but building it takes only two steps. Open Terminal, which is on every Mac, and paste this:

```bash
git clone https://github.com/PetrRichter/open-photobook && cd open-photobook
./make-app.sh
```

This makes `Open Photobook.app` in the new folder *open-photobook*, which lies in your home folder. Open it and allow access to Photos, or choose a folder instead.

## Printing

For a new book you choose the printer and one of its sizes, or only the shape and the printer later. Before the first page you find this under
“Size” at the top right, afterwards under File, Check for Printing; another shape lays the pages out anew.

| Printer | Finished pages, in cm | What to know |
|---|---|---|
| Saal Digital | 27 x 27, 18.8 x 18.8, landscape 28 x 18.8, portrait 21 x 27 | Pages lie flat. |
| CEWE | 20.5 x 20.5, 29 x 29, landscape 19 x 14.8, 27 x 20.5, 38.2 x 29, portrait 20.5 x 27, 27 x 35.6 | Digital printing on standard paper. The sizes come from CEWE's own template generator of 2023. 38.2 x 29 is not offered in Switzerland, Belgium and Italy, where CEWE has other spines for it. |
| Bookfactory | 20.5 x 20.5, 30 x 29.4, landscape 20.5 x 15, 27 x 20.5, 29.7 x 21, 40 x 29.4, portrait 20.5 x 27, 21 x 29.7 | Delivers in Switzerland only. It asks for PDF/X-4, which the app does not make: not known yet whether it takes the files. |
| WhiteWall | 20.5 x 20.5, 29 x 29, landscape 27 x 20.5, 38.2 x 29, portrait 20.5 x 27, 27 x 35.6 | Silk-matt inkjet paper. It asks for PDF 1.4 or newer: not known yet whether it takes the files. |
| Lulu | 21.6 x 21.6, landscape 27.9 x 21.6, portrait 21.6 x 27.9 | For outside Europe too. Plainer paper than a photo book has. |

The app knows all these sizes from the printers themselves, and nothing has to be typed in. Only a book that was made for CEWE with an earlier version still
asks for them, until you choose its size once more.

No book has been printed from this app yet. Look at the printer's own preview before you order, and please report how it went.

## Make it yours

You do not need to program. Open this folder with a coding agent such as Claude Code or Codex and say what you want. It finds
[AGENTS.md](AGENTS.md), which explains how the app is built and what to leave alone, and four recipes:

- **"Show me that it works"** lets the app play by itself with a folder of your photos, without touching your library or your books.
- **"Add a dark blue page colour"**, another font or a layout with one big photo.
- **"I want to print at ..."** another printer or in another size, from the printer's own published numbers.
- **"Translate it into Dutch"**, or improve one of the languages it has.

By hand: `./test.sh` runs all tests, `./show.command` plays the best moments, and `./check.sh <name>` tries the real window without a person.
The last two need a folder of photos. For `./check.sh` a painted year will do, which these two commands make beside this folder, where it is looked for:

```bash
mkdir -p .build && swiftc -O .github/demo-photos.swift -o .build/demo-photos
.build/demo-photos ../demo-12
./check.sh Stage
```

The show is nicer with your own, as `<year>/<number>-<Month>/<Album>/<photo>.jpeg`: about 40 a month, and in July about 100, in three albums and a "Camera Roll".
The files must end in `.jpeg` and carry the date they were taken:

```bash
PB_DEMO=~/my-year ./show.command
```

What was found out about printers is in [docs/research.md](docs/research.md). Changes that others could use are welcome here.

## Licence

Open source under the GNU Affero General Public License 3.0 (AGPL-3.0), Copyright 2026 [PetrRichter](https://github.com/PetrRichter). Use it, change it
and share it, at home and at work. Whoever passes on a version, or offers one over a network, gives its code along under the same licence, so
Open Photobook and everything made from it stays open. The exact words are in [LICENSE](LICENSE).

If you send in a change, you keep your rights to it and allow the owner, and whoever owns the project later, to use it in any way, also under
another licence or in a paid version. The licence is for the code: please give an app of your own another name and icon.

## Place names

By [GeoNames](https://www.geonames.org) (places with more than 500 people), under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), made smaller for the app by `Places/make-places.sh`.

## Not connected with

Apple, Saal Digital, CEWE, Bookfactory, WhiteWall or Lulu. Apple Photos and Mac are trademarks of Apple Inc.
