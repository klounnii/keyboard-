"""Считает пары слов и долю заглавных по куску корпуса. usage: count_corpus.py shard out.pkl lang maxlines"""
import re, sys, pickle
from collections import Counter
import wordfreq
shard, out, lang, maxlines = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
alpha = "а-яё" if lang == "ru" else "a-z'"
TOK = re.compile(rf"[{alpha}{alpha.upper()}]+|[.!?:;,\"«»()\n]|[^\s]")
WORD = re.compile(rf"^[{alpha}{alpha.upper()}]+$")
INFORMAL = re.compile(r"\b(я|ты|мне|тебя|тебе|меня|привет|спасибо|давай|думаю|знаю|хочу|завтра|сегодня)\b" if lang == "ru"
                      else r"\b(i|i'm|you|me|my|hello|thanks|think|want|today|tomorrow)\b", re.I)
top = set(sorted((d := wordfreq.get_frequency_dict(lang, "best")), key=d.get, reverse=True)[:60000])
bi, lower, upper, seen = Counter(), Counter(), Counter(), set()
with open(shard, encoding="utf-8", errors="ignore") as f:
    for n, line in enumerate(f):
        if n >= maxlines: break
        h = hash(line[:60])
        if h in seen or len(line) > 600: continue
        seen.add(h)
        weight = 6 if INFORMAL.search(line) else 1
        prev, start = None, True
        for t in TOK.findall(line):
            if WORD.match(t):
                low = t.lower().replace("ё", "е")
                if not start:
                    if t[0].isupper(): upper[low] += 1
                    else: lower[low] += 1
                if prev in top and low in top or (low.replace("е","ё") in top and prev in top): bi[prev, low] += weight
                prev, start = low, False
            else:
                prev = None
                if t in ".!?:\"«\n": start = True
bi = Counter({k: v for k, v in bi.items() if v >= 2})
pickle.dump((bi, lower, upper), open(out, "wb"), 4)
