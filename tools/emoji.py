#!/usr/bin/env python3
"""Собирает Resources/emoji.txt: emoji.py <папка emojibase-data> [журнал tools/emoji_order.m]
Строка: эмодзи, версия, варианты по тону кожи через пробел, слова для поиска. Строка с # начинает раздел.
Порядок берётся из системного списка macOS, если он дан; слова — из emojibase (MIT) на русском и английском."""
import json, re, sys
base = sys.argv[1]; ru = json.load(open(base + '/ru/data.json')); en = {e['hexcode']: e for e in json.load(open(base + '/en/data.json'))}
key = lambda s: s.replace('\ufe0f', '')
groups = [('people', (0, 1)), ('nature', (3,)), ('food', (4,)), ('activity', (6,)), ('travel', (5,)), ('objects', (7,)), ('symbols', (8,)), ('flags', (9,))]
info = {}
for e in ru:
    if e.get('group') in (None, 2): continue
    n = en.get(e['hexcode'], {}); words, seen = [], set()
    for w in [e['label']] + e.get('tags', []) + [n.get('label', '')] + n.get('tags', []):
        for x in re.findall(r"[\w-]+", w.lower().replace('ё', 'е')):
            if x not in seen and len(x) > 1: seen.add(x); words.append(x)
    tones = [s['emoji'] for s in sorted(e.get('skins', []), key=lambda s: str(s.get('tone'))) if isinstance(s.get('tone'), int)]
    info[key(e['emoji'])] = (e['emoji'], e['version'], tones if len(tones) == 5 else [], words, e['group'], e['order'])
order = {}
if len(sys.argv) > 2:
    names = {'People': 'people', 'Nature': 'nature', 'FoodAndDrink': 'food', 'Activity': 'activity', 'TravelAndPlaces': 'travel', 'Objects': 'objects', 'Symbols': 'symbols', 'Flags': 'flags'}
    for l in open(sys.argv[2], encoding='utf-8', errors='ignore'):
        m = re.search(r'EMOJI-RAW EMFEmojiCategory(\w+) \[.*?\] \d+ (.*)', l)
        if m and m[1] in names: order[names[m[1]]] = m[2].split()
out, used, lost = [], set(), []
for name, gs in groups:
    out.append('#' + name); mine = [key(x) for x in order.get(name, [])]
    lost += [x for x in mine if x not in info]
    rest = [k for k, v in sorted(info.items(), key=lambda t: t[1][5]) if v[4] in gs]
    if order: known = {key(x) for l in order.values() for x in l}; rest = [k for k in rest if k not in known and info[k][1] > 16]   # новее системы сборки
    for k in mine + rest:
        if k in used or k not in info: continue
        used.add(k); v = info[k]; out.append('\t'.join([v[0], str(v[1]), ' '.join(v[2]), ' '.join(v[3])]))
open('Resources/emoji.txt', 'w', encoding='utf-8').write('\n'.join(out) + '\n')
print('эмодзи', len(used), 'нет описания', lost[:20], 'не попали', [info[k][0] for k in info if k not in used][:40])
