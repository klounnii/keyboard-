#!/bin/bash
# Обычный iPhone Pro на самой новой iOS (или MODEL: e — экран 390 pt, Max — 440 pt). Складные не берём: у них своя сборка системы и другая раскладка экрана.
xcrun simctl list devices available -j | MODEL="${MODEL:-Pro}" python3 -c "
import json,os,re,sys
want={'e':r'iPhone \d+e|iPhone 1[2-4]','Max':r'iPhone \d+ Pro Max'}.get(os.environ['MODEL'],r'iPhone \d+ Pro')
a=[]
for k,v in json.load(sys.stdin)['devices'].items():
    m=re.search(r'iOS-(\d+)-(\d+)',k)
    if m: a+=[(bool(re.fullmatch(want,x['name'])),bool(re.fullmatch(r'iPhone \d+.*',x['name'])),int(m[1]),int(m[2]),x['name'],x['udid']) for x in v if x['name'].startswith('iPhone')]
b=max(a); print(f'{b[5]}|{b[4]}, iOS {b[2]}.{b[3]}')"
