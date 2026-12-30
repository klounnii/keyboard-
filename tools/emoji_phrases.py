#!/usr/bin/env python3
"""Фразы для обучения модели «фраза → эмодзи»: emoji_phrases.py <папка для train.txt, test.txt, labels.txt> <тексты...>
Живых сообщений с эмодзи нет, поэтому учим по контексту: во фразе находим слово с известным эмодзи, чаще всего прячем его и просим угадать эмодзи по остальным.
Дальше: train_emoji <папка>/train.txt <папка>/labels.txt Resources/emoji.bin. Нужен pymorphy3."""
import collections,multiprocessing as mp,os,random,re,sys
import pymorphy3
R=os.path.dirname(os.path.abspath(__file__))+'/../'; OUT=sys.argv[1]+'/'; M=pymorphy3.MorphAnalyzer(); fold=lambda s:s.lower().replace('ё','е')
bad=set('''точно важно первый класс думаю смотри смотрю вижу слышу пока час часа часов часы глаз глаза глазами глазах глазам рот дом дома доме домой ма мир мира мире точка подумаю сто нельзя попал сделал сделала сделано ок окей хорошо ладно нормально норм мужчина женщина женщины мужчины мужчин женщин мужик мужика мужики интересно город города городе вопрос вопросы вопросов вопроса вопросу здорово карта ключ ключи нос язык нога ноги рост камера будущее вид поиск ищу след следы ручка ум ума уме база сигма лю ля ку час понял поняла принял черт черту черта сообщение счет мат мата нахуй похуй сука блядь блять говно хрень фигня первая тихо сила силы рука трек пара взгляд карту карты карте картой карт база базы мама приз лист капец имба блин блины держись еще мороз'''.split())
hint={}
for l in open(R+'tools/emoji_words.txt',encoding='utf-8'):
    if l[0]=='#': continue
    for w in l.split()[1:]:
        hint.setdefault(w.lstrip('=').lower().replace('ё','е'),l.split()[0])
H={}
cur=set(e for e in hint.values())
for l in open(R+'Resources/hints.txt',encoding='utf-8'):
    w,e=l.rstrip('\n').split('\t'); e=e.split(' ')[0]
    if e in cur and w not in bad and '-' not in w and re.match('[а-я]',w): H[w]=e
for l in open(R+'tools/emoji_soft.txt',encoding='utf-8'):
    if l[0]=='#': continue
    e,*ws=l.split(); cur.add(e)
    for w in ws:
        if '-' in w: continue
        if w[0]=='=': H[w[1:]]=e; continue
        p=[x for x in M.parse(w) if fold(x.normal_form)==w] or M.parse(w)[:1]; H[w]=e
        for f in p[0].lexeme:
            t=fold(f.word)
            if f.tag.POS not in('PRTF','PRTS','GRND','COMP') and len(t)>3 and t not in H and M.parse(f.word)[0].normal_form==p[0].normal_form: H[t]=e
W=re.compile('[а-яa-z]+')
def toks(ws):
    r=[]
    for w in ws:
        r.append(w)
        if len(w)>5: r.append(w[:5]+'*')
    return r
def work(a):
    path,k,n=a; out=[]; rnd=random.Random(k)
    size=os.path.getsize(path); f=open(path,'rb'); f.seek(size*k//n); 
    if k: f.readline()
    end=size*(k+1)//n
    while f.tell()<end:
        l=f.readline()
        if not l: break
        ws=W.findall(l.decode('utf-8','ignore').lower().replace('ё','е'))
        if not 3<=len(ws)<=16: continue
        t=[i for i,w in enumerate(ws) if w in H]
        if t:
            i=rnd.choice(t); e=H[ws[i]]
            out.append((e,ws[i],' '.join(ws[:i]+['_']+ws[i+1:])))
        elif rnd.random()<0.06: out.append(('none','',' '.join(ws)))
    return out
if __name__=='__main__':
    jobs=[(f,k,8) for f in sys.argv[2:] for k in range(8)]
    by=collections.defaultdict(list)
    with mp.Pool(4) as p:
        for r in p.imap_unordered(work,jobs):
            for x in r: by[x[0]].append(x)
    rnd=random.Random(1); tr=[]; te=[]; 
    print('классов',len(by),{k:len(v) for k,v in sorted(by.items(),key=lambda t:-len(t[1]))[:15]})
    for e,v in by.items():
        rnd.shuffle(v); cap=300000 if e=='none' else 25000
        h=min(len(v)//20,3000 if e=='none' else 300); te+=v[:h]; tr+=v[h:h+cap]
    rnd.shuffle(tr); lab={e:i for i,e in enumerate(sorted(by))}
    with open(OUT+'train.txt','w') as f:
        for e,w,s in tr:
            keep=rnd.random()<0.5; ws=[x if x!='_' else w for x in s.split() if x!='_' or (keep and w)]
            f.write(f"__label__{lab[e]} {' '.join(toks(ws))}\n")
    with open(OUT+'test.txt','w') as f:
        for e,w,s in te: f.write(f"{e}\t{w}\t{s}\n")
    open(OUT+'labels.txt','w').write('\n'.join(sorted(by))); print('обучение',len(tr),'проверка',len(te))
