"""Turn the two Anki text exports into words.json: one row per word, duplicates merged.

usage: python3 -I scripts/word-packs/parse_decks.py <common deck.txt> <intermediate deck.txt>

The common deck has the word in column 0, English in 2, example in 5/6. The intermediate deck has
word + example on the front (column 0) and English + translation on the back (column 1).
"""
import csv, html, json, os, re, sys, unicodedata

csv.field_size_limit(10**8)
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "words.json")

def clean(s):
    s = re.sub(r"\[sound:[^\]]*\]", "", s or "")
    s = re.sub(r"<!--.*", "", s, flags=re.S)  # pitch-accent template tail
    s = re.sub(r"<br\s*/?>|</div>", "\n", s)
    s = re.sub(r"<[^>]+>", "", s)
    s = unicodedata.normalize("NFC", html.unescape(s).replace("\xa0", " "))
    return "\n".join(l.strip() for l in s.splitlines() if l.strip())

def rows(path):
    with open(path, encoding="utf-8") as f:
        return list(csv.reader([l for l in f if not l.startswith("#")], delimiter="\t"))

words = []
for r in rows(sys.argv[1]):
    if not r or not r[0].strip(): continue
    r += [""] * 16
    words.append({"vi": clean(r[0]), "en": clean(r[2]), "example": clean(r[5]), "exampleEn": clean(r[6])})
for r in rows(sys.argv[2]):
    front, back = clean(r[0]).splitlines(), clean(r[1] if len(r) > 1 else "").splitlines()
    if not front: continue
    words.append({"vi": front[0], "en": back[0] if back else "", "example": front[1] if len(front) > 1 else "",
                  "exampleEn": back[1] if len(back) > 1 else ""})

merged = {}
for w in words:
    k = unicodedata.normalize("NFC", w["vi"].lower().strip())
    if k not in merged:
        merged[k] = dict(w, key=k)
        continue
    m = merged[k]
    if not m["example"] and w["example"]: m["example"], m["exampleEn"] = w["example"], w["exampleEn"]
    if w["en"].lower() not in m["en"].lower(): m["en_alt"] = w["en"]

json.dump(list(merged.values()), open(OUT, "w"), ensure_ascii=False, indent=1)
print(f"{len(words)} notes, {len(merged)} unique words → {OUT}")
