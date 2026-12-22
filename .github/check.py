import sys,yaml,os
h,n,want=sys.argv[1:]; c=yaml.safe_load(open(h+'/profiles/desktop/cordis.patch.yml',encoding='utf-8')); kf=h+'/.credentials.yaml'
k=yaml.safe_load(open(kf,encoding='utf-8')) if os.path.exists(kf) else {}
ids=[e.get('id') or 'insert:'+e['insert'][0]['id'] for e in c]; d=[e['config']['provider'] for e in c if e.get('id')=='agent-default-model']
got=f"{len(k.get('refs') or {})} rec={len(k.get('records') or {})} default={len(d)} ids={len(ids)}/{len(set(ids))} media={len(os.listdir(h+'/profiles/desktop/dsh-ru-media'))} bak={sum('backup' in f for f in os.listdir(h+'/profiles/desktop'))}"
print('ok  ' if got==want else 'FAIL',n,got,'' if got==want else 'want '+want); sys.exit(got!=want)
