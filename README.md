<p align="center"><img src="Brand/icon.png" width="128" alt=""></p>
<h1 align="center">Open Photobook</h1>
<p align="center">Turns the photos on your Mac into a real printed book.<br>Free, open source, and your photos never leave your Mac.</p>

<!-- Pictures and a video of the app go here once it is decided which photos may be shown. -->

## What it does

- **Any book:** a trip, a few albums, a span of days, or a whole year with its months as chapters.
- **It makes the first version.** Near-identical shots are found and the best one stays, the rest are grouped by trip and date and laid out on pages. Whatever is left out waits beside the book, nothing is lost.
- **You change everything by dragging.** Swap photos, move them to another page, carry whole double pages, crop, try a layout or a cover before you choose it.
- **Four views of the same book:** *Canvas* shows every page at once, *Flow* scrolls from a wall of photos into finished pages, *Live* puts your library beside the open book, and *Book* lets you leaf through it.
- **Checked before printing:** photos too small for their place, text that does not fit, empty pages, wrong page counts.
- **PDF files for printers** such as Saal Digital and CEWE. You upload and order there yourself.

It reads your Apple Photos library and never changes it. The app makes no network connections; a photo that is only in iCloud is loaded by macOS.

## What you need

macOS 26 or newer and Apple's command line tools (`xcode-select --install`). Xcode itself is not needed. Only tried on Apple silicon.

## Build it

```bash
./make-app.sh
```

This makes `Open Photobook.app` in the same folder. Open it and allow access to Photos.

## Printing

Choose the printer in the print check, at the top right.

| Printer | Books | What to know |
|---|---|---|
| Saal Digital | 28 x 28 cm, 19 x 19 cm | The app knows all sizes. |
| CEWE | 30 x 30 cm, 21 x 21 cm | CEWE does not publish its exact sizes. The app asks for five numbers from CEWE's own template, which opens in Adobe InDesign. |

No book has been printed from this app yet. Look at the printer's own preview before you order, and please report how it went.

## Working on it

```bash
./test.sh
```

runs all tests. `./check.sh <name>` opens the real window with sample photos and tries it out without a person. For that you need
sample photos of your own, as folders `<year>/<number>-<Month>/<Album>/<photo>.jpeg`:

```bash
PB_DEMO=~/sample-year ./check.sh Flow
```

Some checks expect full months, about 40 photos and more. How the app is built and what to watch out for is in [CLAUDE.md](CLAUDE.md),
written for people and for coding agents alike. What was found out about printers is in [docs/research.md](docs/research.md).

## Not connected with

Apple, Saal Digital or CEWE. Apple Photos and Mac are trademarks of Apple Inc.
