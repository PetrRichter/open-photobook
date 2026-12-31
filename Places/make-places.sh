#!/bin/bash
# Turns GeoNames' list of all places with more than 500 people (cities500.zip from https://download.geonames.org/export/dump/, CC BY 4.0)
# into places.bin, which `Places.swift` reads and `make-app.sh` puts into the app: Places/make-places.sh <cities500.zip>
# Only needed for a newer list. The download is not trusted: it is unpacked into a new folder and only read as text.
set -e
ZIP=$(cd "$(dirname "${1:?where is cities500.zip?}")" && pwd)/$(basename "$1")
cd "$(dirname "$0")"
DIR=$(mktemp -d); trap 'rm -rf "$DIR"' EXIT
unzip -q "$ZIP" cities500.txt -d "$DIR"
python3 -I - "$DIR/cities500.txt" places.bin <<'P'
import math, re, struct, sys

def clean(name):
    # "Biel/Bienne", "Halle (Saale)", "Stadt Winterthur (Kreis 1)": what someone would write on a page.
    name = re.sub(r"^Stadt ", "", re.split(r"[(/,]", name)[0].strip())
    return {"New York City": "New York"}.get(name, name)

# Some parts of a city are in the list as towns of their own, though people name the city: by name, country, and how many km from its middle at most.
# Not Brooklyn and Queens, people say those.
known_parts = {
    ("New York", "US"): (10, {"Manhattan"}),
    ("Las Vegas", "US"): (16, {"Paradise", "Winchester", "Spring Valley"}),  # the Strip is not in Las Vegas itself
    ("Shanghai", "CN"): (9, {"Pudong", "Hongkou", "Huangpu", "Luwan", "Xuhui", "Changning", "Putuo", "Yangpu"}),
    ("London", "GB"): (3, {"King's Cross", "City of Westminster", "City of London", "Holborn", "Clerkenwell"}),
}
prague, parts_of_prague = None, []

places, districts = [], []
for line in open(sys.argv[1], encoding="utf-8"):
    f = line.rstrip("\n").split("\t")
    name, kind, land, people = clean(f[1]), f[7], f[8], int(f[14])
    if not name or not re.fullmatch("[A-Z]{2}", land) or kind in ("PPLQ", "PPLH", "PPLW", "PPLCH"): continue  # left or destroyed
    # "Paris 16 Passy", "Praha 4" are parts too.
    place = [float(f[4]), float(f[5]), land, people, name]
    (districts if kind == "PPLX" or re.search(r"\D \d\d?( |$)", name) else places).append(place)
    if land == "CZ" and name == "Prague": prague = place
    elif land == "CZ" and f[10] == "52": parts_of_prague.append(place)  # the city is a region of its own

def km(a, b): return math.hypot(a[0] - b[0], (a[1] - b[1]) * math.cos(math.radians(a[0]))) * 111.2

# The parts known by name first, with the people of the city like all others.
for (name, land), (reach, parts) in known_parts.items():
    city = max((p for p in places if p[4] == name and p[2] == land), key=lambda p: p[3])
    for p in places:
        if p[4] in parts and p[2] == land and km(p, city) < reach: p[3], p[4] = city[3], city[4]
for p in parts_of_prague: p[3], p[4] = prague[3], prague[4]

# A part of a town gets the town's name: the one that pulls most and is large enough to reach there.
cells = {}
for p in places: cells.setdefault((int(p[0] * 2), int(p[1] * 2)), []).append(p)
for d in districts:
    around = [p for i in (-1, 0, 1) for j in (-1, 0, 1) for p in cells.get((int(d[0] * 2) + i, int(d[1] * 2) + j), [])]
    reach = [p for p in around if p[2] == d[2] and p[3] > d[3] and km(d, p) < 2 + 0.01 * math.sqrt(p[3])]
    if reach:
        town = max(reach, key=lambda p: p[3] / (km(d, p) + 0.5) ** 2)
        d[3], d[4] = town[3], town[4]

# Everything in Jerusalem is Jerusalem, whichever side of the city it is on: any finer name says something about whose it is. Only the name changes: each part
# keeps its own people, so Bethany and Bethlehem beside it reach as far as before. The country is only there to find the city's name in other languages.
in_jerusalem = {"Old City", "East Jerusalem", "West Jerusalem", "Wadi al-Joz", "Nayot", "Qiryat HaYovel", "Shu‘fāţ", "Bayt Ḩanīnā", "Şūr Bāhir"}
jerusalem = max((p for p in places if p[4] == "Jerusalem" and p[2] == "IL"), key=lambda p: p[3])
for p in places + districts:
    if p[4] in in_jerusalem and p[2] in ("IL", "PS") and km(p, jerusalem) < 7: p[2], p[4] = jerusalem[2], jerusalem[4]

# Sorted from south to north. For each place 16 bytes: latitude and longitude in 1/100,000 degrees, where its name starts, its country,
# 8 times the binary logarithm of its people, the length of its name. Then all names, each once.
rows = sorted(places + districts, key=lambda p: (p[0], p[1], p[4]))
names, at = bytearray(), {}
for p in rows:
    if p[4] not in at: at[p[4]] = len(names); names += p[4].encode()
with open(sys.argv[2], "wb") as out:
    out.write(struct.pack("<I", len(rows)))
    for lat, lon, land, people, name in rows:
        out.write(struct.pack("<iiI2sBB", round(lat * 1e5), round(lon * 1e5), at[name], land.encode(), round(8 * math.log2(max(people, 1))), len(name.encode())))
    out.write(names)
print(f"{len(rows)} places, {(4 + 16 * len(rows) + len(names)) / 1e6:.1f} MB")
P
