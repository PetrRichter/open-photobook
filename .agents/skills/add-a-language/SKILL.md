---
name: add-a-language
description: Translate Open Photobook into another language, or improve one of its translations. Use when someone wants the app in their language or finds a wrong or clumsy word.
---

# Add a language

English in the code is the key; `Languages/<code>.lproj` holds the words. To improve a word, change it there and go to step 5.

1. **Decide the tone** with the person: German says "du", Czech "vy", French "vous", Italian "tu", Spanish "tú", like Apple's own apps in that language. Take the words for page, double page, chapter, spine and so on from `GLOSSARY.md`, and add the
   new language's words there first, in the brackets. Use the words Apple Photos uses in that language.
2. **Files:** copy `Languages/de.lproj` to `<code>.lproj` and translate `Localizable.strings`, `Localizable.stringsdict` (all plural forms the language has) and `InfoPlist.strings`. Whole
   sentences; `%@` and `%lld` stay, `%1$@` where the order changes. Add the plurals to `en.lproj` too if a key is new.
3. **Tell the app and the check:** the code in `CFBundleLocalizations` in `Info.plist`, and its plural forms in `forms` in `Languages/check.py`. By hand too: `for CODE in` in `.github/workflows/checks.yml`, or GitHub
   never shows the language's pictures and says nothing; `PB_LANG` in `check.sh` with the country of its dates; `all` in `LanguageTests.swift`; the languages in `README.md` and `docs/help.md`.
   `grep -rnE "\bit\b.{1,8}\bes\b" check.sh docs .agents .github Sources Tests` finds the other lists.
4. **Words the app writes itself** are in code, because they go into the book. Find each place with `grep -rn '"cs"' Sources`: months and spans of days (`Draft.swift`), towns (`others` in `Places.swift`), what
   pictures show (`others` in `Things.swift`), suggestions (`Suggest.swift`, `SuggestModel.swift`). A language missing there gets English. For suggestions, plain facts are enough: only English and German ask Apple's model.
   Pages of printers in that language are in `shops` in `Printers.swift`: only ones the printer itself links. Done when every hit has the new language or a reason not to.
5. **See it:** `./test.sh`, then `PB_LANG=<code> ./check.sh Languages`, and look at all its pictures for words that are cut off, in the smallest window too.

**American English** is no translation: `en-US.lproj` holds only the texts of the code that are spelled otherwise in America ("Colour", "Centred", "Grey"). `check.py` names the missing ones by the British words it
knows (`british`); add a word there when it overlooks one. The counted texts are those of `en.lproj`. For another English, say `en-CA`, do the same and add it wherever `grep -rn "en-US" . --include=*.{sh,py,plist,yml,swift}` finds this one.

Say honestly how good the translation is, and ask for someone who speaks the language to read it before it is given to others.
