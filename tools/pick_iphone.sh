#!/bin/bash
# Обычный iPhone Pro на самой новой iOS. Складные не берём: у них своя сборка системы и другая раскладка экрана.
xcrun simctl list devices available -j | python3 -c "
import json,re,sys
a=[]
for k,v in json.load(sys.stdin)['devices'].items():
    m=re.search(r'iOS-(\d+)-(\d+)',k)
    if m: a+=[(bool(re.fullmatch(r'iPhone \d+ Pro',x['name'])),bool(re.fullmatch(r'iPhone \d+.*',x['name'])),int(m[1]),int(m[2]),x['name'],x['udid']) for x in v if x['name'].startswith('iPhone')]
b=max(a); print(f'{b[5]}|{b[4]}, iOS {b[2]}.{b[3]}')"
