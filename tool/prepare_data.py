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

fr = {r[0]: r[2] for r in rows("fr.bz2") if 3 <= len(WORD.findall(r[2])) <= 16}
links = [r for r in rows("links.bz2") if r[0] in fr]
wanted = {r[1] for r in links}
en = {r[0]: r[2] for r in rows("en.bz2") if r[0] in wanted}
pairs = collections.defaultdict(list)
for a, b in links:
    if b in en and len(pairs[fr[a]]) < 4: pairs[fr[a]].append(en[b])

def grams(s):
    s = norm(s); m = list(WORD.finditer(s))
    return [s[m[i].start():m[i + n - 1].end()] for n in range(1, 5) for i in range(len(m) - n + 1)]

def entries():
    with open(RAW / "dict.jsonl", encoding="utf-8") as f:
        for line in f:
            e = json.loads(line)
            yield norm(e.get("word", "")), e.get("senses", [])

needed = {g for s in pairs for g in grams(s)}
own, formof = collections.defaultdict(list), collections.defaultdict(list)
for w, senses in entries():
    if w not in needed: continue
    for s in senses:
        if s.get("form_of"): formof[w].append(norm(s["form_of"][0]["word"]))
        elif s.get("glosses") and len(own[w]) < 3: own[w].append(s["glosses"][-1])
targets = {t for v in formof.values() for t in v}
for w, senses in entries():
    if w in targets and w not in needed:
        own[w] += [s["glosses"][-1] for s in senses if s.get("glosses") and not s.get("form_of")][:3]

CORE = ("être", "avoir", "aller", "faire")
lemma = {}
for w in needed:
    f = formof.get(w, [])
    core = next((c for c in CORE if c in f), None)
    if core: lemma[w] = core
    elif own.get(w): lemma[w] = w
    elif f: lemma[w] = f[0]

units = lambda s: [norm(x) for x in WORD.findall(norm(s))]
count = collections.Counter(lemma[w] for s in pairs for w in units(s) if w in lemma)
rank = {l: i for i, (l, _) in enumerate(count.most_common())}
items = sorted(({"f": s, "e": e, "r": max((rank[lemma[w]] for w in units(s) if w in lemma), default=0)}
                for s, e in pairs.items()), key=lambda x: (x["r"], len(x["f"])))
items = items[::max(1, len(items) // 8000)]

keys = {g for i in items for g in grams(i["f"]) if g in lemma}
forms = {k: lemma[k] for k in keys}
gloss = {k: "; ".join(own[k][:2])[:120] for k in set(forms.values()) | keys if own.get(k)}
pathlib.Path("assets").mkdir(exist_ok=True)
pathlib.Path("assets/data.json").write_text(json.dumps(
    {"sentences": items, "forms": forms, "gloss": gloss, "rank": {l: rank[l] for l in set(forms.values()) if l in rank}},
    ensure_ascii=False), encoding="utf-8")
print(len(items), "sentences,", len(gloss), "dictionary entries")
assert len(items) > 100 and len(gloss) > 100, "data looks wrong"
