"""Живой сленг из частот форума → Resources/slang.bin (хеши слов, которые клавиатура не «чинит»).
python3 build_slang.py <папка с uni_chan.pkl> <ответ `klava-eval Resources слова.txt balance fix`> <slang.bin>
Берём незнакомые словарю слова. Если клавиатура меняла бы слово на другое, оставляем его только тогда, когда оно слишком частое для опечатки."""
import pickle,re,struct,sys
d=sys.argv[1]+'/'
ch=pickle.load(open(d+'uni_chan.pkl','rb'))
R=[]
for l in open(sys.argv[2]):
    w,k,t=l.rstrip('\n').split('\t')
    if k=='0' and t!='=':
        t=t.replace('ё','е'); parts=re.findall('[а-я]+',t)
        R.append((w,t,ch[w],min([ch.get(p,1) for p in parts] or [1]),len(parts)))
rows=['йцукенгшщзхъ','фывапролджэ','ячсмитьбю']
pos={c:(i+(0,.25,.75)[r],r) for r,s in enumerate(rows) for i,c in enumerate(s)}
adj=lambda a,b:a in pos and b in pos and abs(pos[a][0]-pos[b][0])<=1.3 and abs(pos[a][1]-pos[b][1])<=1
def ph(w):
    w=re.sub('т?ь?ся$|ца$|цца$','ца',w); w=re.sub('[оо]','а',w); w=re.sub('[иеэяы]','и',w); w=w.replace('ь','').replace('ъ','').replace('ю','у').replace('щ','ш').replace('ч','ш').replace('ё','и')
    w=w.translate(str.maketrans('бвгджз','пфктшс')); w=re.sub('и?й','и',w); w=re.sub('стн','сн',w); return re.sub(r'(.)\1+',r'\1',w)
def slip(a,b):   # промах: одна буква рядом, пропуск, лишняя, перестановка
    if len(a)==len(b):
        d=[i for i in range(len(a)) if a[i]!=b[i]]
        return len(d)==1 and adj(a[d[0]],b[d[0]]) or len(d)==2 and d[1]==d[0]+1 and a[d[0]]==b[d[1]] and a[d[1]]==b[d[0]]
    if abs(len(a)-len(b))==1:
        l,s=(a,b) if len(a)>len(b) else (b,a); return any(l[:i]+l[i+1:]==s for i in range(len(l)))
    return False
N=27.6e6; fun='не ни я по на в за из без от как что то и а у с к до для это так же бы но мы ты он вы'.split()
# тот же список корней, что в Rules.isRude, и слова, у которых в словаре стоит пометка «грубое»
root='хуй хуя хуе хую хуи хуищ пизд пизж пезд ебан ебат ебал ебну еблан уеб гандон гондон пидор пидар пидр залуп мудак мудач мудил мудоз дроч шлюх говн жоп долбае долбое'.split()
pre='за на вы у от отъ по про пере пре при до о под подъ подь разъ разь изъ съ сь въ взъ объ обь недо полу мимо долбо ни а не рас'.split()+['']
more='хули хохл хохол педоф педо писеч писек минет нигер ниггер хач обосс ссан дерьм сисеч сиськ перд бля сука педик'.split()
def rude(x):
    x=x.replace('ё','е'); return any(r in x for r in root) or any(x.startswith(p+r) for p in pre for r in ('еб','бля','сук','суч')) or any(r in x for r in more)
def keep(r):
    w,t,c,m,n=r
    if rude(w) or rude(t):   # составное и нарочно искажённое не трогаем, меняем только явный промах: «бялть», «нахцй»
        return c>=15 and not (n==1 and slip(w,t) and c/m<.003 and ph(w)!=ph(t) and (len(w)>4 or len(w)<len(t)))
    if n>1:
        ps=re.findall('[а-я]+',t); e=1
        for p in ps: e*=ch.get(p,1)/N
        if '-' in t: return False
        if n==2 and ps[1] in 'на а и ты о с ок ой ом ник я ка он им ы'.split() and ps[0] not in fun+'кто где куда когда почему какой'.split() and c>=15 and ch.get(ps[0],1)<15000: return True
        if any(p in fun for p in (ps[0],ps[-1])) and min(ch.get(p,1) for p in ps if p not in fun or p==ps[0])>300: return False
        return c>=12 and c>.3*e*N and not ph(w)==ph(''.join(ps)) or c>=12 and c>3*e*N and ps[0] not in fun
    k=0
    while k<min(len(w),len(t)) and w[k]==t[k]: k+=1
    if k>=4 and k>=len(w)-3 and w!=t and (ph(w)!=ph(t) or w[-1]=='т' and t[-2:]=='ть') and not re.search(r'(.)\1$',w) and w[-1] in 'аеиоуыэюяйтшмхвьл' and c/m>=.01 and c>=8: return True   # другая форма того же слова
    if ph(w)==ph(t): return c/m>=1.5 and c>=60
    if '-' in t: return False
    q=c/m; s=slip(w,t)
    if c>=100 and not s: return True
    if q>=1: return c>=8
    if q>=.1: return c>=(12 if s else 8)
    if q>=.03: return c>=(25 if s else 10)
    return q>=.01 and c>=(200 if s else 20)
K=[r for r in R if keep(r)]
U=[w for w,k,t in (l.rstrip('\n').split('\t') for l in open(sys.argv[2])) if k=='0' and t=='=' and ch[w]>=15 and len(w)>1]
words={r[0] for r in K}|set(U)|set('прив капчую чото чот тнями тян няша охуенно голд стайл репорти рейт рэйт трэд тред похрен пофиг ваще щас'.split())
def h(w):
    x=2166136261
    for c in w: x=((x^ord(c))*16777619)&0xffffffff
    return x
hs=sorted({h(w) for w in words}); open(sys.argv[3],'wb').write(struct.pack(f'<{len(hs)}I',*hs)); print('слов',len(hs))
