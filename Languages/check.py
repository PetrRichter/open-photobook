#!/usr/bin/env python3
"""Every visible word is there in every language. `check.py <folder>`: the compiler has written there which texts the code shows
(`-emit-localized-strings`, see test.sh). Fails when a key has no translation, when one has other placeholders than its key, or when one is left over.
American English (en-US) holds only the texts that are spelled otherwise than in the code, and fails when one with a British word is missing."""
import glob, json, os, plistlib, re, subprocess, sys

home = os.path.dirname(os.path.abspath(__file__))
forms = {"en": {"one", "other"}, "de": {"one", "other"}, "cs": {"one", "few", "many", "other"},
         "fr": {"one", "many", "other"}, "it": {"one", "many", "other"}, "es": {"one", "many", "other"}}  # whole numbers only, from CLDR; "many" is for round millions
british = r"colour|favour|flavour|harbour|honour|neighbour|behaviour|\bgrey|centre|metre|theatre|catalogue|dialogue|programme\b|licence|jewell|cancell|travell|labell|modell|fulfil\b" \
          r"|(organ|recogn|real|custom|personal|optim|minim|maxim|summar|synchron)is(e|ing|ation)|analys(e|ing)\b|\baluminium|\bcheque"  # spelled otherwise in America
same = {"mm", "Aa", "Open Photobook"}  # the same in every language


def placeholders(text):
    """What is put in, by its place: "%2$@ of %1$lld" and "%lld by %@" are the same."""
    found = re.findall(r"%(?:(\d+)\$)?(@|lld|lf|#@\w+@)", text.replace("%%", ""))
    return sorted((int(at) if at else i + 1, kind) for i, (at, kind) in enumerate(found))


def read(file):
    return plistlib.loads(subprocess.run(["plutil", "-convert", "xml1", "-o", "-", file], check=True, capture_output=True).stdout)


keys = set()
for file in glob.glob(os.path.join(sys.argv[1], "*.stringsdata")):
    data = json.load(open(file))
    if "/Checks/" in data["source"] or "/Tests/" in data["source"] or not os.path.exists(data["source"]): continue
    keys |= {entry["key"] for entry in data["tables"].get("Localizable", [])}
keys = {key for key in keys if re.search(r"[^\W\d_]{2}|“", re.sub(r"%(@|lld|lf)", "", key))} - same
if len(keys) < 300: sys.exit(f"The compiler wrote only {len(keys)} texts to {sys.argv[1]}. Remove .build/strings and run it again.")

problems = []
for language in forms:
    folder = os.path.join(home, f"{language}.lproj")
    counted = read(os.path.join(folder, "Localizable.stringsdict"))
    file = os.path.join(folder, "Localizable.strings")
    words = read(file) if os.path.exists(file) else {}
    if os.path.exists(file):  # the parser keeps silent about these
        lines = [match[1] for match in re.finditer(r'^"(.*)" = ".*";$', open(file, encoding="utf-8").read(), re.M)]
        problems += [f"{language}: twice: {key}" for key in sorted({key for key in lines if lines.count(key) > 1})]
    for key, value in counted.items():
        parts = [name for _, name in sorted(re.findall(r"%(?:(\d+)\$)?#@(\w+)@", value["NSStringLocalizedFormatKey"]))]
        if len(parts) != len(placeholders(key)): problems.append(f"{language}: other placeholders: {key}")
        for part in parts:
            if not forms[language] <= value[part].keys(): problems.append(f"{language}: a plural is missing: {key}")
            problems += [f"{language}: other placeholders: {text}" for form, text in value[part].items() if form in ("one", "few", "many", "other") and placeholders(text) != [(1, "lld")]]
    problems += [f"{language}: other placeholders: {key} = {text}" for key, text in words.items() if placeholders(key) != placeholders(text)]
    if words: problems += [f"{language}: missing: {key}" for key in sorted(keys - words.keys() - counted.keys())]
    problems += [f"{language}: left over: {key}" for key in sorted((words.keys() | counted.keys()) - keys)]
american = read(os.path.join(home, "en-US.lproj", "Localizable.strings"))
problems += [f"en-US: missing: {key}" for key in sorted(keys - american.keys()) if re.search(british, key, re.I)]
problems += [f"en-US: still British: {text}" for text in american.values() if re.search(british, text, re.I)]
problems += [f"en-US: the same as in the code: {key}" for key, text in american.items() if key == text]
problems += [f"en-US: other placeholders: {key} = {text}" for key, text in american.items() if placeholders(key) != placeholders(text)]
problems += [f"en-US: left over: {key}" for key in sorted(american.keys() - keys)]
# Counted texts come from en.lproj in America too (make-app.sh), so they have no word that is spelled otherwise.
problems += [f"en-US: a counted text needs a stringsdict of its own: {key}" for key in read(os.path.join(home, "en.lproj", "Localizable.stringsdict")) if re.search(british, key, re.I)]
print("\n".join(problems) or f"All {len(keys)} texts are there in {len(forms)} languages, and {len(american)} are spelled the American way.")
sys.exit(1 if problems else 0)
