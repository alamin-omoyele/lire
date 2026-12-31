import bz2, collections, json, pathlib, re, urllib.request

RAW = pathlib.Path("raw"); RAW.mkdir(exist_ok=True)
T = "https://downloads.tatoeba.org/exports/per_language/"
FILES = {"fr.bz2": T + "fra/fra_sentences.tsv.bz2", "en.bz2": T + "eng/eng_sentences.tsv.bz2",
         "links.bz2": T + "fra/fra-eng_links.tsv.bz2",
         "dict.jsonl": "https://kaikki.org/dictionary/French/kaikki.org-dictionary-French.jsonl"}
for name, url in FILES.items():
    if not (RAW / name).exists():
        print("downloading", url)
        req = urllib.request.Request(url, headers={"User-Agent": "lire-build"})
        with urllib.request.urlopen(req) as r, open(RAW / name, "wb") as f:
            while chunk := r.read(1 << 20): f.write(chunk)

def rows(name):
    with bz2.open(RAW / name, "rt", encoding="utf-8") as f:
        for line in f: yield line.rstrip("\n").split("\t")

WORD = re.compile(r"[^\W\d_]+(?:-[^\W\d_]+)*'?")
norm = lambda s: s.lower().replace("’", "'")

fr = {r[0]: r[2] for r in rows("fr.bz2") if 1 <= len(WORD.findall(r[2])) <= 10}
links = [r for r in rows("links.bz2") if r[0] in fr]
wanted = {r[1] for r in links}
en = {r[0]: r[2] for r in rows("en.bz2") if r[0] in wanted}
pairs = collections.defaultdict(list)
for a, b in links:
    if b in en and len(pairs[fr[a]]) < 3: pairs[fr[a]].append(en[b])

def grams(s):
    s = norm(s); m = list(WORD.finditer(s))
    return [s[m[i].start():m[i + n - 1].end()] for n in range(2, 5) for i in range(len(m) - n + 1)]
units = lambda s: [norm(x) for x in WORD.findall(s)]

def entries():
    with open(RAW / "dict.jsonl", encoding="utf-8") as f:
        for line in f:
            e = json.loads(line)
            yield norm(e.get("word", "")), e.get("senses", [])

needed = {w for s in pairs for w in units(s) + grams(s)}
own, forms = collections.defaultdict(list), collections.defaultdict(list)
for w, senses in entries():
    if w not in needed: continue
    for s in senses:
        g = (s.get("glosses") or [""])[-1]
        if s.get("form_of"): forms[w].append((norm(s["form_of"][0]["word"]), g))
        elif g and len(own[w]) < 2: own[w].append(g)
targets = {t for v in forms.values() for t, _ in v}
for w, senses in entries():
    if w in targets and w not in needed and not own[w]:
        own[w] = [s["glosses"][-1] for s in senses if s.get("glosses") and not s.get("form_of")][:2]

# order in which tenses are introduced
TENSES = [("present", 0), ("imperfect", 2), ("future", 3), ("conditional", 4), ("subjunctive", 5), ("past historic", 5)]
CORE = ("être", "avoir", "aller", "faire")
info = {}
for w in {w for s in pairs for w in units(s)}:
    f = forms.get(w, [])
    pick = next((x for c in CORE for x in f if x[0] == c), None) or (None if own.get(w) else (f[0] if f else None))
    if pick:
        lem, desc = pick
        all_desc = " ".join(d for l, d in f if l == lem)
        tense = next((t for n, t in TENSES if n in all_desc), 0)
        gloss = "; ".join(own.get(lem, []))
        info[w] = {"l": lem, "d": desc, "g": gloss[:100], "t": tense, "pp": "past participle" in all_desc}
    elif own.get(w):
        info[w] = {"l": w, "d": "", "g": "; ".join(own[w])[:100], "t": 0, "pp": False}

count = collections.Counter(info[w]["l"] for s in pairs for w in units(s) if w in info)
rank = {l: i for i, (l, _) in enumerate(count.most_common())}
items = []
for s, e in pairs.items():
    raw = WORD.findall(s)
    # skip sentences with unknown lowercase words; unknown capitalised words are names
    if any(norm(x) not in info and not x[0].isupper() for x in raw): continue
    u = [w for w in units(s) if w in info]
    if not u: continue
    r = max(rank[info[w]["l"]] for w in u)
    if r >= 2500: continue
    t = max(info[w]["t"] for w in u)
    for i, w in enumerate(u):
        if info[w]["l"] in ("avoir", "être") and any(info[x]["pp"] for x in u[i + 1:i + 3]):
            t = max(t, 1 if info[w]["t"] == 0 else info[w]["t"])
    p = [[g, "; ".join(own[g])[:100]] for g in grams(s) if own.get(g)]
    items.append({"f": s, "e": e, "u": u, "p": p, "t": t, "n": len(raw), "r": r})
items.sort(key=lambda x: (x["t"], x["n"], x["r"]))
kept, per = [], collections.Counter()
for x in items:
    key = (x["t"], x["n"])
    if per[key] < 500: per[key] += 1; kept.append(x)
used = {w for x in kept for w in x["u"]}
pathlib.Path("assets").mkdir(exist_ok=True)
pathlib.Path("assets/data.json").write_text(json.dumps(
    {"items": kept, "words": {w: info[w] for w in used}}, ensure_ascii=False), encoding="utf-8")
print(len(kept), "sentences,", len(used), "word forms")
assert len(kept) > 100, "data looks wrong"
