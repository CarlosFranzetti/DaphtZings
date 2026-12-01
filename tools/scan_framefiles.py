import os, re, json, sys
root = sys.argv[1]
out = {}
for dp, dn, fn in os.walk(root):
    if '/.git' in dp: continue
    for f in fn:
        if not f.lower().endswith('.txt') or f.lower() in ('readme.txt',): continue
        p = os.path.join(dp, f)
        try: lines = open(p, errors='ignore').read().splitlines()
        except: continue
        media = [l.split()[-1] for l in lines[1:] if re.match(r'^\s*-?\d+\s+\S+\.(m2v|mpg|mp4)\s*$', l, re.I)]
        if not media: continue
        rel = os.path.relpath(p, root)
        out[rel] = {"dir": lines[0].strip(), "count": len(media), "files": media}
json.dump(out, open('framefiles.json','w'), indent=1)
for k,v in sorted(out.items()):
    print(f"{k} | dir={v['dir']} | {v['count']} | {', '.join(v['files'][:4])}{' …' if v['count']>4 else ''}")
