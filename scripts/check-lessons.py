"""Checks every lesson pack the way ContentTests and LessonValidator do, without building the app.

usage: python3 -I scripts/check-lessons.py Vavy/Resources/Lessons
Prints the pack ids in path order, then any problems (or OK).
"""
import glob, json, string, sys, unicodedata

TONES = {"̀", "́", "̉", "̃", "̣"}

def strip(s):
    d = unicodedata.normalize("NFD", s)
    return unicodedata.normalize("NFC", "".join(c for c in d if c not in TONES))

def tone(s):
    return next((c for c in unicodedata.normalize("NFD", s) if c in TONES), "")

def norm(s):
    return unicodedata.normalize("NFC", s.lower())

def split(s):
    junk = string.punctuation + "“”‘’…"
    return [w.strip(junk) for w in s.split() if w.strip(junk)]

problems, packs = [], []
for f in glob.glob(sys.argv[1] + "/lesson-*.json"):
    p = json.load(open(f))
    packs.append(p)
    gloss = {norm(k) for k in p.get("glossary", {})}
    seen = set()
    for a in p["activities"]:
        tag = f"{p['id']}/{a['id']}"
        if a["id"] in seen: problems.append(f"{tag}: duplicate id")
        seen.add(a["id"])
        t = a["type"]
        if t == "quiz":
            for i, q in enumerate(a["questions"]):
                if not 0 <= q["answer"] < len(q["options"]): problems.append(f"{tag}[{i}] answer out of range")
                if len(set(q["options"])) != len(q["options"]): problems.append(f"{tag}[{i}] duplicate options")
        elif t == "vocab":
            if not a["cards"]: problems.append(f"{tag}: no cards")
            for c in a["cards"]:
                if not c["vi"] or not c["en"]: problems.append(f"{tag}: empty card {c}")
        elif t == "spotError":
            for i, it in enumerate(a["items"]):
                w = it["words"][it["index"]]
                if strip(w.lower()) != strip(it["correct"].lower()): problems.append(f"{tag}[{i}] {w}/{it['correct']} not tone twins")
                if tone(w) == tone(it["correct"]): problems.append(f"{tag}[{i}] same tone")
        elif t == "buildSentence":
            for i, it in enumerate(a["items"]):
                if it["answer"] != split(it["vi"]): problems.append(f"{tag}[{i}] answer {it['answer']} != {split(it['vi'])}")
                for w in it["answer"] + it["distractors"]:
                    if norm(w) not in gloss: problems.append(f"{tag}[{i}] no gloss for {w}")
                for d in it["distractors"]:
                    if d in it["answer"]: problems.append(f"{tag}[{i}] distractor {d} in answer")
        elif t == "phrasebook":
            for i, ph in enumerate(a["phrases"]):
                if not ph["words"]: problems.append(f"{tag}[{i}] no words")

ids = {p["id"] for p in packs}
orders = [p["order"] for p in packs]
if len(set(orders)) != len(orders): problems.append("duplicate order numbers")
for p in packs:
    for r in p.get("requires", []):
        if r not in ids: problems.append(f"{p['id']} requires missing {r}")
cards = [norm(c["vi"]) for p in packs for a in p["activities"] if a["type"] == "vocab" for c in a["cards"]]
dups = sorted({c for c in cards if cards.count(c) > 1})
if dups: problems.append(f"cards in more than one deck: {dups}")
print([p["id"] for p in sorted(packs, key=lambda p: (p["order"], p["id"]))])
print(f"{len(packs)} packs, {len(cards)} cards")
print("\n".join(problems) or "OK")
