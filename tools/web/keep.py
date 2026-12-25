#!/usr/bin/env python3
"""把线上那一版的素材也放进新网站：keep.py 线上网址 网站目录。取不到就算了，不影响发布"""
import hashlib, os, re, sys, urllib.request

site, out = sys.argv[1:3]
get = lambda u: urllib.request.urlopen(u, timeout=120).read()
try:
    page = get(site).decode()
    conf = page[page.index('window.RS_CONFIG='):]
    names = set(re.findall(r'"f":"([a-z-]+-[0-9a-f]{10}\.bin)"', conf[:200000]))
except Exception as e:
    print('没有上一版：', e)
    sys.exit(0)
for n in sorted(names):
    f = os.path.join(out, 'data', n)
    if os.path.exists(f):
        print('没有变', n)
        continue
    try:
        b = get(site + 'data/' + n)
    except Exception as e:
        print('取不到', n, e)
        continue
    if hashlib.sha256(b).hexdigest()[:10] != re.search(r'-([0-9a-f]{10})\.bin', n)[1]:
        print('内容不对，丢弃', n)
        continue
    open(f, 'wb').write(b)
    print('保留 %s %.1f MB' % (n, len(b) / 1e6))
