# Open Photobook

Mac app that turns photos from Apple Photos into print-ready photo books: years with their months, trips, albums, any span of days.
Swift + SwiftUI + Metal, macOS 26, built with SwiftPM from the command line. There is no Xcode project, and none is needed.

## The person's library and books are real

- The Apple Photos library is read only. Nothing may change it.
- **Start the app only through `./check.sh` or `./show.command`.** They use a folder of photos (`PB_DEMO`) and throwaway books. The app from `./make-app.sh` opens the person's real
  books in `~/Library/Application Support/PhotoBook`: build it, then leave opening it to them.
- Books people have saved must open unchanged and save back unchanged. New fields are optional, ids stay as they are, and a changed format gets a test with an old file.
- The app makes no network connections. Photos, books and pictures of the app stay out of git.

## Commands

- `./test.sh` runs all tests; plain `swift test` cannot find Apple's Testing framework without Xcode. It also fails when a text the app shows is missing in one of its languages.
- `./check.sh <Name>` drives the real window by itself and leaves pictures in `.build/shots/<Name>`. How to choose a check and read its pictures: skill `see-it-run`.
- `./make-app.sh` builds `Open Photobook.app`.
- `Brand/make-icon.sh` makes `AppIcon.icns` from `Brand/bloom.js`; only needed after a change there.
- Shell scripts use bash: a folder hook in zsh can end `set -e` scripts silently.

## Where things are

| Part | What it does | Read before changing it |
|---|---|---|
| `Sources/BookCore` | books, pages, layouts, covers, printers, PDF files; no window | [`docs/agents/books-and-pages.md`](docs/agents/books-and-pages.md) |
| `Sources/PhotoBook/Stage`, `Views`, `PageTurner*`, `Shell/Intro`, `Shell/Guide` | everything that flies, turns and is dragged | [`docs/agents/stage-and-views.md`](docs/agents/stage-and-views.md) |
| `Sources/PhotoBook/Tools`, `Languages`, any visible word | side bar, text, notes, suggestions, translations | [`docs/agents/tools-and-words.md`](docs/agents/tools-and-words.md) |
| `Sources/PhotoBook/Checks`, `check.sh`, `show.command` | the app playing itself | [`docs/agents/checks.md`](docs/agents/checks.md) |

These files hold what the code does not tell: read the one for your part first, and add a line there when something bites you.
What the app tells the people who use it: [`docs/help.md`](docs/help.md), opened by its Help menu; keep it true when a menu, a button or the way to the printer changes.
Words for things, in code and on screen: [`GLOSSARY.md`](GLOSSARY.md). Printers and their sources: [`docs/research.md`](docs/research.md).

Ready recipes in `.agents/skills`: `see-it-run`, `add-a-design` (look, font, layout), `add-a-printer`, `add-a-language`.

## Everywhere

- A photo is on one page or in the tray (`aside`), never in two places. Every edit in `YearBook.swift` and `Model.swift` keeps that true.
- The book changes only through `BookModel.edit` and `drop`; that is what makes every change undoable. Views never touch layers.
- `TreeLayouter` works out automatic pages and is our own work: write it from its own tests and from looking at pages, never from the code of other layout programs
  (licences). Its weights were tuned on some 500 pages; change one only after looking at many pages of 1 to 12 photos.
- The look is the product: calm, glassy, like something Apple made. After a visible change, look at the pictures of a check, light and dark, before calling it done.
- Licence: AGPL-3.0, and the owner may also give the app out under other terms (App Store). So no code under the GPL or AGPL of others: a new dependency or font
  needs a loose licence such as MIT, Apache-2.0 or OFL.
