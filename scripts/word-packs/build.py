"""Build the vocabulary packs (lesson-words-*.json) from words.json + curate.py and renumber the path order.

usage: python3 -I scripts/word-packs/build.py
Edit curate.py (themes, fixes) and rerun. Words that are already a card in another lesson are left out.
"""
import glob, json, math, os, random, re, sys, unicodedata

S = os.path.dirname(os.path.abspath(__file__))
LESSONS = os.path.join(S, "..", "..", "Vavy", "Resources", "Lessons")
sys.path.insert(0, S)
from curate import THEMES, SKIP, FIX  # noqa: E402

nfc = lambda s: unicodedata.normalize("NFC", s)
key = lambda s: nfc(s.lower().strip())

META = {  # theme: (vi, en, summary, icon, anchor)
    "people":   ("Con người", "People", "Pronouns, family and the people around you.", "person.2", "pho-stall"),
    "time":     ("Thời gian", "Time", "When, how often, how long.", "clock", "numbers"),
    "verbs":    ("Hành động", "Everyday actions", "The verbs you use all day.", "figure.walk", "directions"),
    "feelings": ("Cảm xúc & tính cách", "Feelings & personality", "Say how you feel and what people are like.", "face.smiling", "family"),
    "home":     ("Nhà cửa & thiên nhiên", "Home, food & nature", "Things at home, food, weather and nature.", "house", "outings"),
    "describe": ("Miêu tả", "Describing things", "Size, quality, position and direction.", "ruler", "cafe"),
    "little":   ("Từ nhỏ, câu quen", "Little words & set phrases", "The glue words and replies you hear everywhere.", "text.bubble", "grab"),
    "talk":     ("Nói & học", "Talking & learning", "Ask, answer, explain, understand.", "bubble.left.and.bubble.right", "shopping"),
    "body":     ("Cơ thể & sức khỏe", "Body & health", "Body parts and how you feel physically.", "figure.arms.open", "clothes"),
    "life":     ("Cuộc sống & công việc", "Life & work", "Work, study, plans and big life events.", "briefcase", "airport"),
    "stories":  ("Phim & truyện", "Films & stories", "Dramatic words from films, games and stories.", "film", "genz"),
}
SITUATIONAL = ["greetings", "tones", "pho-stall", "numbers", "directions", "family", "outings", "cafe", "grab",
               "places", "shopping", "clothes", "airport", "meetup", "genz"]
ACCENTS = ["green", "clay", "gold"]
DECK, SPLIT = 12, 50

def sentence(s):
    s = nfc(s or "").replace("。", ".").replace("「", "").replace("」", "").strip()
    s = re.sub(r"\s+", " ", s)
    if not s: return None
    s = s[0].upper() + s[1:]
    return s if s[-1] in ".!?…" else s + "."

def gloss(s):
    s = re.sub(r"\s+", " ", nfc(s).strip().rstrip("."))
    for us, uk in [("neighbor", "neighbour"), ("color", "colour"), ("favor", "favour")]: s = s.replace(us, uk)
    keep = re.match(r"^(I\b|[A-Z]{2}|German|English|Vietnamese)", s)
    return s if keep else s[:1].lower() + s[1:]

# Every curated key must exist, every word must have exactly one theme.
rows = json.load(open(f"{S}/words.json"))
by_key = {r["key"]: r for r in rows}
themed = {}
for theme, words in THEMES.items():
    for w in (x.strip() for x in words.split("|")):
        assert w in by_key, f"theme {theme}: unknown word {w!r}"
        assert w not in themed, f"{w!r} in {themed.get(w)} and {theme}"
        themed[w] = theme
for k in FIX: assert k in by_key, f"FIX: unknown word {k!r}"

existing = set()
for f in glob.glob(f"{LESSONS}/lesson-*.json"):
    if "words-" in f: continue
    for a in json.load(open(f))["activities"]:
        if a["type"] == "vocab": existing |= {key(c["vi"]) for c in a["cards"]}

cards = {t: [] for t in THEMES}
unthemed, dropped = [], []
for r in rows:
    if r["key"] in existing or r["key"] in SKIP: continue
    if r["key"] not in themed: unthemed.append(r["vi"]); continue
    fx = FIX.get(r["key"], {})
    vi = fx.get("vi") or r["key"]
    if key(vi) in existing: dropped.append(vi); continue
    card = {"vi": vi, "en": gloss(fx.get("en") or r["en"])}
    ex, exEn = sentence(fx.get("ex") or r["example"]), sentence(fx.get("exEn") or r["exampleEn"])
    if ex and exEn: card |= {"example": ex, "exampleEn": exEn}
    cards[themed[r["key"]]].append(card)
assert not unthemed, f"no theme: {unthemed}"

def quiz(pack_id, deck):
    rng = random.Random(pack_id)
    picks = rng.sample(deck, min(8, len(deck)))
    qs = []
    for i, c in enumerate(picks):
        others = [o for o in deck if o["vi"] != c["vi"] and o["en"] != c["en"]]
        wrong = rng.sample(others, 3)
        meaning = i < 5
        options = [o["en" if meaning else "vi"] for o in wrong] + [c["en" if meaning else "vi"]]
        rng.shuffle(options)
        note = f"{c['vi']} = {c['en']}."
        if "example" in c: note += f" {c['example']} = {c['exampleEn']}"
        q = {"ask": {"vi": "Chọn nghĩa đúng", "en": "Pick the meaning"} if meaning else {"vi": "Dịch sang tiếng Việt", "en": "Translate"},
             "prompt": c["vi"] if meaning else c["en"]}
        if meaning: q["audio"] = c["vi"]
        q |= {"options": options, "answer": options.index(c["en" if meaning else "vi"]), "note": note}
        qs.append(q)
    return qs

line = lambda obj: json.dumps(obj, ensure_ascii=False, separators=(", ", ": "))

def write_pack(pack):
    out = ["{"]
    for k in ["schemaVersion", "id", "order", "title", "summary", "icon", "accent", "requires"]:
        out.append(f'  "{k}": {line(pack[k])},')
    g = list(pack["glossary"].items())
    out.append('  "glossary": {')
    for i in range(0, len(g), 4):
        chunk = ", ".join(f"{line(a)}: {line(b)}" for a, b in g[i:i + 4])
        out.append(f"    {chunk}{',' if i + 4 < len(g) else ''}")
    out.append("  },")
    out.append('  "activities": [')
    acts = []
    for a in pack["activities"]:
        items_key = "cards" if a["type"] == "vocab" else "questions"
        head = {k: v for k, v in a.items() if k != items_key}
        body = ",\n".join(f"        {line(x)}" for x in a[items_key])
        fields = ",\n".join(f'      "{k}": {line(v)}' for k, v in head.items())
        acts.append(f'    {{\n{fields},\n      "{items_key}": [\n{body}\n      ]\n    }}')
    out.append(",\n".join(acts))
    out.append("  ]")
    out.append("}")
    open(f"{LESSONS}/lesson-{pack['id']}.json", "w").write("\n".join(out) + "\n")

# Build packs (a theme over SPLIT words becomes two packs, the second requiring the first).
packs_after = {}  # anchor -> [pack ids]
built = []
for n, (theme, words) in enumerate(cards.items()):
    vi, en, summary, icon, anchor = META[theme]
    parts = [words] if len(words) <= SPLIT else [words[: math.ceil(len(words) / 2)], words[math.ceil(len(words) / 2):]]
    prev = anchor
    for p, part in enumerate(parts):
        pid = f"words-{theme}" + (f"-{p + 1}" if len(parts) > 1 else "")
        suffix = f" {p + 1}" if len(parts) > 1 else ""
        decks = math.ceil(len(part) / DECK)
        size = math.ceil(len(part) / decks)
        acts = [{"type": "vocab", "id": f"{pid}-deck-{d + 1}",
                 "title": {"vi": f"Bộ thẻ {d + 1}", "en": f"Deck {d + 1} of {decks}"},
                 "cards": part[d * size:(d + 1) * size]} for d in range(decks)]
        acts.append({"type": "quiz", "id": f"{pid}-quiz", "title": {"vi": "Kiểm tra nhanh", "en": "Quick check"},
                     "questions": quiz(pid, part)})
        pack = {"schemaVersion": 1, "id": pid, "order": 0,
                "title": {"vi": f"Từ vựng: {vi}{suffix}", "en": f"Words: {en}{suffix}"},
                "summary": summary, "icon": icon, "accent": ACCENTS[n % 3], "requires": [prev],
                "glossary": {c["vi"]: c["en"] for c in part}, "activities": acts}
        packs_after.setdefault(anchor, []).append(pack)
        built.append(pack)
        prev = pid

# Path order: each situational unit, then the word packs anchored to it.
sequence = []
for sid in SITUATIONAL:
    sequence.append(sid)
    sequence += [p["id"] for p in packs_after.get(sid, [])]
order = {pid: i + 1 for i, pid in enumerate(sequence)}

for f in glob.glob(f"{LESSONS}/lesson-words-*.json"): os.remove(f)
for pack in built:
    pack["order"] = order[pack["id"]]
    write_pack(pack)
for f in glob.glob(f"{LESSONS}/lesson-*.json"):
    if "words-" in f: continue
    text = open(f).read()
    pid = json.loads(text)["id"]
    text = re.sub(r'"order": \d+', f'"order": {order[pid]}', text, count=1)
    open(f, "w").write(text)

print("left out (already a card elsewhere):", ", ".join(dropped))
print("total cards:", sum(len(c) for c in cards.values()))
for pid in sequence:
    p = next((b for b in built if b["id"] == pid), None)
    print(order[pid], pid, "" if p is None else f"{sum(len(a.get('cards', [])) for a in p['activities'])} cards, "
          f"{len(p['activities']) - 1} decks")
print(json.dumps(sequence))
