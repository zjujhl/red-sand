#!/usr/bin/env python3
"""拼出网页版的两种成品：网址版目录、单个 HTML 文件。

用法：build.py 引擎目录（含 red-sand.js / red-sand.wasm.gz） 素材包目录 版本号 输出目录 [单文件的素材包目录 单文件输出路径]
"""
import base64, gzip, hashlib, json, lzma, os, re, shutil, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
SRC = os.path.join(ROOT, 'web', 'src')


def shrink(gz):
    """引擎改用 LZMA（小四成）。压一次要半分钟，结果留在 build/webp"""
    f = os.path.join(ROOT, 'build', 'webp', 'engine-%s.lz' % hashlib.sha256(gz).hexdigest()[:16])
    b = gzip.decompress(gz)
    if not os.path.exists(f):
        z = lzma.compress(b, format=lzma.FORMAT_ALONE, filters=[{'id': lzma.FILTER_LZMA1, 'preset': 9 | lzma.PRESET_EXTREME, 'dict_size': 1 << 26, 'pb': 0, 'nice_len': 273}])
        os.makedirs(os.path.dirname(f), exist_ok=True)
        open(f, 'wb').write(z)
    return open(f, 'rb').read(), len(b)


def main():
    engine, packs, version, out = sys.argv[1:5]
    full, single = sys.argv[5:7] if len(sys.argv) > 6 else (None, None)
    read = lambda *p: open(os.path.join(*p), encoding='utf-8').read()
    raw = lambda *p: open(os.path.join(*p), 'rb').read()
    index = json.load(open(os.path.join(packs, 'index.json')))
    index1 = json.load(open(os.path.join(full, 'index.json'))) if single else None
    wasm, size = shrink(raw(engine, 'red-sand.wasm.gz'))
    name = 'engine-%s.bin' % hashlib.sha256(wasm).hexdigest()[:10]
    cfg = dict(version=version, engine={'f': name, 'n': len(wasm), 'raw': size}, **index,
               worker=read(SRC, 'worker.js'), bc=base64.b64encode(raw(SRC, 'bc.wasm')).decode(), lz=base64.b64encode(raw(SRC, 'lz.wasm')).decode())
    whole = lambda p: p['n'] + p.get('x', {'n': 0})['n']
    files = lambda i: [y['f'] for x in i['packs'].values() for y in (x, x.get('x')) if y]
    safe = lambda s: s.replace('</script', '<\\/script').replace('<!--', '<\\!--')
    shell = read(SRC, 'shell.html')
    total = {m: (sum(whole(index['packs'][g]) for g in ['base'] + l) + len(wasm)) / 1048576 for m, l in index['maps'].items()}
    more = {m: sum(index['packs'][h]['n'] for g in ['base'] + l for h in index['later'].get(g, [])) / 1048576 for m, l in index['maps'].items()}
    up5 = lambda v: 5 * round(v / 5 + .4)

    def page(f, **kv):
        config = 'window.RS_CONFIG=' + json.dumps(dict(cfg, **kv), ensure_ascii=False, separators=(',', ':')) + ';'
        parts = dict(ICON=base64.b64encode(raw(ROOT, 'assets', 'icon.png')).decode(), VERSION=version, ENGINE=safe(read(engine, 'red-sand.js')), CONFIG=safe(config),
                     AUDIO=safe(read(SRC, 'audio.js')), RTC=safe(read(SRC, 'rtc.js')), LOADER=safe(read(SRC, 'loader.js')))
        if kv.get('single'):
            parts['TIP'] = '单文件版，素材都在这个文件里，不需要联网。'
        else:
            parts['TIP'] = '第一次打开约需下载 %d MB，进游戏后还会在后台再下约 %d MB 更清晰的贴图；之后都直接从浏览器缓存读取。' % (up5(max(total.values())), up5(max(more.values())))
        # 逐段写出，避免在超长文本里做替换
        for i, s in enumerate(re.split(r'%([A-Z]+)%', shell)):
            if i % 2 == 0:
                f.write(s.encode())
            elif s == 'PACKS':
                if kv.get('single'):
                    for n, b in [(name, wasm)] + [(x, raw(full, x)) for x in files(index1)]:
                        f.write(b'<script type="text/plain" data-pack="%s">' % n.encode() + base64.b64encode(b) + b'</script>\n')
            else:
                f.write(parts[s].encode())

    os.makedirs(os.path.join(out, 'data'), exist_ok=True)
    with open(os.path.join(out, 'index.html'), 'wb') as f:
        page(f, root='data/')
    open(os.path.join(out, 'data', name), 'wb').write(wasm)
    for x in files(index):
        shutil.copyfile(os.path.join(packs, x), os.path.join(out, 'data', x))
    shutil.copyfile(os.path.join(ROOT, 'web', 'og.jpg'), os.path.join(out, 'og.jpg'))
    print('网址版 %.1f MB' % (sum(os.path.getsize(os.path.join(r, f)) for r, _, fs in os.walk(out) for f in fs) / 1e6))
    if single:
        with open(single, 'wb') as f:
            page(f, single=True, root='', **index1)
        print('单文件版 %.1f MB' % (os.path.getsize(single) / 1e6))


main()
