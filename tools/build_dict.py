"""Собирает бинарный словарь клавиатуры. usage: build_dict.py ru|en out.klx data_dir
Источники: wordfreq (частоты), OpenCorpora через pymorphy3 (формы, имена, ё), ParaCrawl en-ru (пары слов).
Для русского частоты наполовину из живых диалогов (uni_*.pkl: слово → сколько раз), пары и тройки слов лежат отдельно в ru.grams."""
import sys, re, math, pickle, glob, struct, zlib
from collections import defaultdict
import numpy as np, wordfreq
lang, out, data = sys.argv[1:4]
fold = lambda w: w.replace("ё", "е")
CH = {c: i + 1 for i, c in enumerate("абвгдежзийклмнопрстуфхцчшщъыьэюя-" if lang == "ru" else "abcdefghijklmnopqrstuvwxyz'-")}
enc = lambda w: bytes(CH[c] for c in w)
ok = lambda w: 0 < len(w) <= 28 and all(c in CH for c in w) and w[0] not in "-'" and w[-1] not in "-'"
PROPER, INF, TSYA, WEAK, PRED, RUDE = 1, 8, 16, 32, 64, 128           # биты 1-2: прошедшее время 1=м 2=ж 3=мн
z = lambda f: math.log10(f) + 9

freq = defaultdict(float)
for w, f in wordfreq.get_frequency_dict(lang, "best").items():
    w = fold(w.replace("’", "'"))
    if ok(w): freq[w] += f

from collections import Counter
rude = re.compile(r"^((за|на|вы|у|от|по|про|пере|до|о|под|подъ|разъ|съ|въ|объ|долбо|ни|а|не|рас|при|из|вз|ис|об|недо|полу|с)?-?(еб[аеиклнуысщт]|хуй|хуе|хуя|хую|хуи|хул[иь]$|пизд|пезд|бля|дроч|сра[лнт]|ссал|ссан|ссат)"
                  r"|(за|от|по|вы|пере|при)?трах[аину]|(на|за|вы|об|у)?говн|сук[аиуео]$|сукин|сучк|сучар|сучий|муд[ао][^р]|мудил|мудак|манд[аоу]|залуп|дерьм|жоп|шлюх|пид[оа]р|педик|педрил|г[ао]ндон|минет|порн|сперм|сиськ|сисеч|писеч|пись?к[аиуео]|куколд|чурк|хач[иаую]?$|хохл[аоыуя]|хохол$|жид[аоуы]?$|жидо|жидя|нигг|нигер[^и]?|шалав|потаску|целк[аиу]$|вагин|влагалищ|клитор|мастурб|(из)?насил|педофил|(по)?фапа|какаш|(на|об|за|вы|про|по)сра|обосс|посса|(по)?перд[еуия])")
notrude = re.compile(r"^(мудр|педикюр|сукн|мандар|мандат|мандол|блях|нигери|хохлом|срав|насили|изнасилова|педикул|срат|страх|трахе|хулио|порнич|себ|насильств|насилу$|ассал|ассан|нисс|писку[нм]|пискар|писко|пискат|вагинов|посрам|хохлат|хохлов|хохлак|хохлач|муданьц|пердик|порноиндус|сучков|жидовству)")
bi, lower, upper = Counter(), Counter(), Counter()
for p in glob.glob(f"{data}/cnt_{lang}_*.pkl"):
    b, l, u = pickle.load(open(p, "rb")); bi.update(b); lower.update(l); upper.update(u)
def ratio(w):
    n = lower[w] + upper[w]
    return (upper[w] + 0.5) / (n + 1), n

entries, bloom_words = {}, set()
if lang == "ru":
    import pymorphy3
    m = pymorphy3.MorphAnalyzer()
    bloom_words = {fold(k) for k in m.dictionary.words.iterkeys()} if hasattr(m.dictionary.words, "iterkeys") else {fold(k) for k in m.dictionary.words.keys()}
    conv = Counter()                                       # живая речь: субтитры, диалоги из книг, форум
    for p in glob.glob(f"{data}/uni_*.pkl"): conv.update({w: c * (.35 if "chan" in p else 1) for w, c in pickle.load(open(p, "rb")).items()})
    total = sum(conv.values())
    for w in {w for w, c in conv.items() if c >= 15 and ok(w) and "-" not in w}:
        known = w in bloom_words
        if w in freq or known or (conv[w] >= 100 and rude.match(w) and not notrude.match(w)): freq[w] = .55 * freq[w] + .45 * conv[w] / total
    lines = [l.split() for l in open(f"{sys.path[0]}/hyphen_ru.txt", encoding="utf-8")]
    hyphen = {l[0]: "proper" in l for l in lines}
    for l in lines: freq[l[0]] = max(float(l[1]), 0.1) * 1e-6
    names = set(open(f"{sys.path[0]}/names_ru.txt", encoding="utf-8").read().split())
    for w in names: freq[w] = max(freq[w], 10 ** (3.0 - 9))
    slang = open(f"{sys.path[0]}/slang_ru.txt", encoding="utf-8").read().split()
    for w in slang: freq[w] = max(freq[w], 10 ** (3.2 - 9))
    slang = set(slang)
    single = set("аиявксуо")
    PN = ("Name", "Geox", "Patr", "Surn")
    def analyse(chunk):
        res = {}
        for w, f in chunk:
            if len(w) == 1 and w not in single: continue
            zz = z(f)
            if zz < 1.5: continue
            known = w in bloom_words
            isrude = bool(rude.match(w) and not notrude.match(w))
            if w in hyphen: res[w] = (zz, PROPER if hyphen[w] else 0, w.index("все-") + 3 if "все-" in w else 128 + 1 if "ее" in w else 0); continue
            if not known and zz < 2.6 and w not in slang and w not in names and not isrude: continue
            flags = yo = 0
            if known:
                ps = [p for p in m.parse(w) if p.is_known]
                tags = [p.tag for p in ps]
                r, n = ratio(w)
                pn = [any(t in x for t in PN) for x in tags]
                strong = sum(p.score for p, q in zip(ps, pn) if q)
                if tags and ((all(pn) and (n < 8 or r > .6)) or (any(pn) and n >= 12 and r > .88 and strong > .2) or (any(x in ("Name", "Geox") for t in tags for x in t.grammemes) and n >= 12 and r > .93)): flags |= PROPER
                verbs = [t for t in tags if t.POS == "VERB" and t.tense == "past"]
                if tags and len(verbs) == len(tags):
                    g = {("pl" if t.number == "plur" else t.gender) for t in verbs}
                    if g == {"masc"}: flags |= 1 << 1
                    elif g == {"femn"}: flags |= 2 << 1
                    elif g == {"pl"}: flags |= 3 << 1
                if any(t.POS == "INFN" for t in tags): flags |= INF
                if any(t.POS in ('VERB', 'INFN', 'PRED', 'ADJS', 'PRTS') for t in tags) and not any(t.POS in ('NOUN', 'NPRO') for t in tags): flags |= PRED
                if w.endswith("тся") and all(t.POS == "VERB" for t in tags): flags |= TSYA
                vs = {p.word for p in ps}
                ys = {v for v in vs if "ё" in v}
                if len(ys) == 1:
                    pos = next(iter(ys)).index("ё") + 1
                    yo = pos if len(vs) == 1 else 128 + pos
            else:
                flags |= WEAK
                r, n = ratio(w)
                if n >= 10 and r > .93 and w not in slang and len(w) > 3: flags |= PROPER
            if w in names and not (known and w in ("рита", "алка", "лера", "вика", "данил", "влад", "гоша", "рус", "вовка") and ratio(w)[0] < .5): flags |= PROPER
            if isrude: flags |= RUDE
            res[w] = (zz, flags, yo)
        return res
    import multiprocessing as mp
    items = [(w, f) for w, f in freq.items() if z(f) >= 1.5]
    with mp.get_context("fork").Pool(4) as pool:
        for r in pool.map(analyse, [items[i::16] for i in range(16)]): entries.update(r)
else:
    raw = [l.strip() for l in open(glob.glob(f"{data}/wam/usr/share/dict/*huge")[0], encoding="utf-8")]
    low = {w for w in raw if w == w.lower() and ok(w)}
    cap = {w.lower() for w in raw if w[0].isupper() and w[1:] == w[1:].lower() and ok(w.lower())}
    bloom_words = low | cap
    for w, f in freq.items():
        zz = z(f)
        if zz < 1.0 or len(w) == 1 and w not in "ai": continue
        known = w in bloom_words
        if not known and zz < 2.8 : continue
        r, n = ratio(w)
        flags = 0 if known else WEAK
        if w == "i" or w.startswith("i'") or (w in cap and w not in low and (n < 8 or r > .7)) or (w in cap and n >= 12 and r > .97): flags |= PROPER
        entries[w] = (zz, flags, 0)

if lang == "ru":
    # «спосибо», «лагер»: частые в сети ошибки не считаем словами, если рядом есть намного более частое настоящее
    keep, drop = slang | names | set(hyphen), []
    pairs_ = [("о", "а"), ("е", "и"), ("и", "й"), ("ы", "и"), ("з", "с"), ("д", "т"), ("б", "п"), ("г", "к"), ("в", "ф"), ("ж", "ш"), ("ш", "щ"), ("э", "е"), ("ц", "с"), ("я", "е"), ("ч", "ш"), ("я", "и"), ("ь", "ъ")]
    alike = defaultdict(str)
    for a, b in pairs_: alike[a] += b; alike[b] += a
    for w, (zz, fl_, _) in entries.items():
        if not fl_ & WEAK or fl_ & RUDE or w in keep or len(w) < 4: continue
        near = {w[:i] + w[i + 1:] for i in range(len(w))} | {w[:i] + c + w[i + 1:] for i in range(len(w)) for c in alike[w[i]]} | {w[:i] + w[i + 1] + w[i] + w[i + 2:] for i in range(len(w) - 1)}
        near |= {w[:i] + c + w[i:] for i in range(1, len(w) + 1) for c in "ьъйтсн" + w[i - 1]}
        if any(v != w and v in entries and not entries[v][1] & (WEAK | RUDE) and entries[v][0] > zz + 1.7 for v in near): drop.append(w)
    print("ошибки, а не слова:", len(drop), " ".join(sorted(drop, key=lambda w: -entries[w][0])[:400]))
    for w in drop: del entries[w]
words = sorted(entries, key=enc)
idx = {w: i for i, w in enumerate(words)}
n = len(words)
blob = b"".join(enc(w) for w in words)
offs = np.cumsum([0] + [len(w) for w in words]).astype("<u4")
fr = np.array([min(255, round(entries[w][0] * 28)) for w in words], "u1")
fl = np.array([entries[w][1] for w in words], "u1"); yo = np.array([entries[w][2] for w in words], "u1")

tot = Counter()
for (a, b), c in bi.items(): tot[a] += c
LIMIT = 0 if lang == "ru" else 220000       # русские пары в ru.grams
pairs = [(c, a, b) for (a, b), c in bi.items() if a in idx and b in idx and c >= 5 and a != b]
pairs.sort(reverse=True); pairs = pairs[:LIMIT]
rows = defaultdict(list)
for c, a, b in pairs:
    q = min(255, round(-math.log10(c / (tot[a] + 30)) * 40)); rows[idx[a]].append((idx[b], q))
bidx, bval = [0], []
for i in range(n):
    for b, q in sorted(rows.get(i, ())): bval.append(b << 8 | q)
    bidx.append(len(bval))
bidx = np.array(bidx, "<u4"); bval = np.array(bval, "<u4")

# фильтр Блума: все словарные формы, чтобы не «чинить» редкие, но верные слова
bw = [w for w in bloom_words if ok(w) and w not in idx]
bits = max(64, (len(bw) * 9 + 63) // 64 * 64)
def fnv(bs, seed):
    h = seed
    for b in bs: h = ((h ^ b) * 16777619) & 0xffffffff
    return h
M = np.zeros((len(bw), 28), "u1"); L = np.array([len(w) for w in bw])
for i, w in enumerate(bw): M[i, :len(w)] = list(enc(w))
def vf(seed):
    h = np.full(len(bw), seed, "u8")
    for j in range(28):
        a = L > j; h[a] = ((h[a] ^ M[a, j]) * 16777619) & 0xffffffff
    return h
h1, h2 = vf(2166136261), vf(84696351) | 1
arr = np.zeros(bits // 8, "u1")
for k in range(5):
    p = (h1 + k * h2) % bits; np.bitwise_or.at(arr, (p // 8).astype("i8"), (1 << (p % 8)).astype("u1"))

pad = lambda b: b + b"\0" * (-len(b) % 4)
secs = [pad(x) for x in (offs.tobytes(), blob, fr.tobytes(), fl.tobytes(), yo.tobytes(), bidx.tobytes(), bval.tobytes(), arr.tobytes())]
hdr = b"KLX1" + struct.pack("<III", n, len(bval), bits)
pos = 16 + 4 * len(secs); so = []
for s in secs: so.append(pos); pos += len(s)
open(out, "wb").write(hdr + struct.pack(f"<{len(secs)}I", *so) + b"".join(secs))
if lang == "ru": print("грубые:", " ".join(sorted((w for w in words if entries[w][1] & RUDE), key=lambda w: -entries[w][0])))
print(lang, "words", n, "bigrams", len(bval), "bloom", len(bw), "size MB", round(pos / 1e6, 2))
show = "саша москве маша вера роман надежда думаю пришла пришел учится учиться еще все зеленый кринж иван россии мая".split() if lang == "ru" else "i london may john paris will".split()
for w in show:
    if w in entries: print(w, [round(entries[w][0], 1), bin(entries[w][1]), entries[w][2]], [round(x, 2) for x in ratio(w)])
