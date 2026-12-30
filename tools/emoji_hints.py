#!/usr/bin/env python3
"""Собирает Resources/hints.txt: emoji_hints.py <папка emojibase-data>   (нужен pymorphy3)
Строка: слово, табуляция, эмодзи через пробел; строки идут по порядку байтов, клавиатура ищет в файле делением пополам.
Главный список — tools/emoji_words.txt, остальное добавляют точные названия эмодзи из emojibase (MIT) на русском и английском."""
import collections, json, os, re, sys
import pymorphy3
base = sys.argv[1]; here = os.path.dirname(os.path.abspath(__file__)); M = pymorphy3.MorphAnalyzer(); fold = lambda s: s.lower().replace('ё', 'е')
hints = collections.OrderedDict(); known = {}
for l in ('ru', 'en'):
    for e in json.load(open(f'{base}/{l}/data.json')):
        for x in [e] + e.get('skins', []): known[x['emoji'].replace('\ufe0f', '')] = x['version']
def put(w, e):
    v = hints.setdefault(w, [])
    if e not in v and len(v) < 3: v.append(e)
def forms(w):
    """Все падежи слова. Форму, которую чаще читают как другое слово («пила», «три»), пропускаем."""
    p = [x for x in M.parse(w) if fold(x.normal_form) == w or x.tag.POS in ('NOUN', 'ADJF')]; r = {w}
    if not p: return r
    noun = next((x for x in p if x.tag.POS == 'NOUN'), p[0])
    for f in noun.lexeme:
        t = fold(f.word); q = M.parse(f.word)
        if t != w and any(fold(x.normal_form) == t for x in q): continue   # «душа» — не форма слова «душ»
        if len(t) > 2 and q and (q[0].normal_form == noun.normal_form or sum(x.score for x in q if x.normal_form == noun.normal_form) > 0.45): r.add(t)
    return r
listed = set(); later = []
for l in open(here + '/emoji_words.txt', encoding='utf-8'):
    if l.startswith('#') or not l.strip(): continue
    e, *ws = l.split(); assert known.get(e.replace('\ufe0f', ''), 99) <= 14, 'нет в iOS 16: ' + l
    for w in ws:
        exact = w.startswith('='); w = fold(w.lstrip('=')); assert re.fullmatch(r'[а-я-]+', w), w
        listed.add(w); put(w, e)
        if not exact: later.append((w, e))
for w, e in later:
    for f in sorted(forms(w)):
        if f not in listed: put(f, e)
curated = set(hints)
# Слова, которые слишком обычны или многозначны для намёка: «знак», «право», «новое».
skip = set('знак вход выход право левый правый стоп назад вперед скоро новое бесплатно первое конец вызов режим минус плюс умножить деление ноль один два три четыре пять шесть семь восемь девять десять близнецы рак дева весы козерог рыбы телец стрелец водолей овен лицо человек время год месяц место работа помощь тело точка пара линия половина звук кадр верх низ запад восток север юг герой кнопка прибор обмен значок группа защита голос вид путь маня сара виктория доминик шар есть душа душ рука руки'.split())
skip_en = set('on back new free up cool soon end top id ok no yes on in out it love person man woman boy girl older check stop next last play pause record eject plus minus multiply divide one two three four five us light time face men women left right old name part peace red blue green black white brown orange purple circle square'.split())
for l, bad in (('ru', skip), ('en', skip_en)):
    for e in sorted(json.load(open(f'{base}/{l}/data.json')), key=lambda e: e.get('order', 9999)):
        if e.get('group') in (None, 2) or e['version'] > 14: continue
        w = fold(e['label'].split(':')[-1].strip())
        if e['group'] == 9 and ':' not in e['label'] or not re.fullmatch('[а-я-]{3,}' if l == 'ru' else '[a-z]{3,}', w) or w in bad or w in curated: continue
        if l == 'ru' and M.parse(w)[0].tag.POS != 'NOUN': continue
        for f in sorted(forms(w)) if l == 'ru' else (w, w + 's'):
            if f not in curated: put(f, e['emoji'])
english = '''👋 hi hello hey bye
❤️ love heart
😂 lol lmao haha hahaha
🔥 fire lit
🙏 please thanks thx pls
👍 ok okay good nice
🎉 congrats congratulations party
🎂 birthday cake
😭 crying
😢 sad
😡 angry
😴 sleep sleepy tired
🤔 hmm why
💀 dead
💩 shit poop
🖕 fuck
🐱 cat kitty
🐶 dog puppy
☕ coffee
🍺 beer
🍷 wine
🍕 pizza
🏠 home house
🚗 car
✈️ plane flight
📱 phone
💻 laptop computer
🎮 game gaming
🎵 music song
💰 money
☀️ sun sunny
🌧️ rain rainy
❄️ snow
🌙 night
🎁 gift present
💋 kiss
👑 king queen
🗡️ dagger
🔪 knife
⚔️ sword
🍔 burger
🍎 apple
🌹 rose
⭐ star'''
for l in english.split('\n'):
    e, *ws = l.split()
    for w in ws: hints[w] = [e] + [x for x in hints.get(w, []) if x != e][:2]
rows = sorted((w.encode(), ' '.join(v)) for w, v in hints.items())
open(here + '/../Resources/hints.txt', 'wb').write(b''.join(w + b'\t' + v.encode() + b'\n' for w, v in rows))
print('слов', len(rows), 'из списка', len(curated)); auto = [w for w in hints if w not in curated and M.parse(w)[0].normal_form.replace('ё', 'е') == w and re.match('[а-я]', w)]
print('добавлено по названиям:', ' '.join(w + hints[w][0] for w in auto))
