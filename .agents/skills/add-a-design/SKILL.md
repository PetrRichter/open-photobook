---
name: add-a-design
description: Add or change how pages can look in Open Photobook. Use for a new paper colour or look, a font for titles and captions, a colour for text, or a page layout.
---

# Add a design

Books save the raw value or id of each design. Add new ones; keep the existing names and ids, or old books lose theirs.

## A look (paper, ink, fonts of a page)

1. `Sources/BookCore/Look.swift`: a `case` with `paper`, `ink` and, if it uses the serif fonts, `hasSerifs`. The paper is printed: muted colours, and ink against paper with a contrast of at least 7 to 1.
2. Its shown name in `extension Look` in `Sources/PhotoBook/Tools/Controls.swift`, as `String(localized:)`, with its translations in `Languages`.
3. Its name in the line "The looks Warm, Sky, Forest and Night" in `Sources/PhotoBook/Shell/Shop.swift`, in all languages: every look but White is an extra in the App Store version, and this
   line says what is sold. No compiler error or test points to it.

The compiler points to every `switch` that lacks it. All views, the turning page and the PDF read these values, so nothing else is needed.

## A font for text

1. `TextStyle.Face` in `Sources/BookCore/TextStyle.swift`: a `case`, its PostScript name for titles, one for longer text, and `hasSerifs`. Only fonts every Mac has: `ls /System/Library/Fonts /System/Library/Fonts/Supplemental`.
2. Its name in `extension TextStyle.Face` in `Sources/PhotoBook/Tools/Texts.swift`: the font's own name stays, a describing word is translated.

## A layout

`Sources/BookCore/LayoutTemplate.swift`. A layout is a plan of cells in parts of the page, so it works for square, landscape and portrait alike:

- photos that lie over each other: a line in `piles`, as `(x, y, width, height)` between 0 and 1, one entry per photo, the first at the bottom;
- stripes and corners: `found.append(LayoutTemplate(.cut(...)))` in `rich`.

Ids are made from the plan, so changing a plan changes its id: add a new line rather than edit one. `plain` is what the app takes by itself; add there only what never covers a photo.

Whatever is new is added to the lists in `Tests/BookCoreTests/FrozenTests.swift` and `FrozenLayouts.swift`, which make sure that later versions still know it. Never change what stands there.

## Done when

`./test.sh` passes; `./check.sh Tools` with `PART=Layouts` or `PART=Texts` is `true` throughout; and you have looked at the new design on a page with 1, 3 and 6 photos, upright and wide ones
mixed. How to run and read a check: skill `see-it-run`.
