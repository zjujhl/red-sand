#!/usr/bin/env python3
"""把 Godot 导出的 PCK 拆成网页用的小包：公共包 + 各地图包。

显卡压缩贴图（BC1/BC5/BC7）体积大又压不动，所以包里只放高质量 WebP，
由浏览器在载入时重新压成同样的格式、填回原来的位置（web/src/loader.js）。

用法：pack.py 导出.pck 素材清单.json 输出目录 [缓存目录]
"""
import collections, gzip, hashlib, io, json, os, re, struct, sys, threading
from concurrent.futures import ThreadPoolExecutor

import numpy as np
from PIL import Image

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
BLOCK = {17: 8, 21: 16, 22: 16}                 # Image.Format -> 每 4x4 块的字节数
KIND = {17: 1, 21: 5, 22: 7}
HEAD = 128
QUALITY = {'color': 85, 'normal': 82, 'packed': 78}


def read_pck(path):
    b = open(path, 'rb').read()
    magic, ver, a, i, p, flags, base, dir_at = struct.unpack_from('<4s5IQQ', b, 0)
    assert magic == b'GDPC' and ver == 3 and not flags & 1, 'PCK 格式变了'
    n, = struct.unpack_from('<I', b, dir_at)
    at, files = dir_at + 4, []
    for _ in range(n):
        l, = struct.unpack_from('<I', b, at)
        name = b[at + 4:at + 4 + l].rstrip(b'\0').decode()
        at += 4 + l
        ofs, size = struct.unpack_from('<QQ', b, at)
        at += 16 + 16 + 4
        files.append((name.removeprefix('res://'), b[base + ofs:base + ofs + size]))
    return (a, i, p), files


def write_pck(engine, files):
    """返回 (PCK 字节, {名字: 数据起点})"""
    head = 4 + 20 + 16 + 64
    pad = lambda v: (v + 63) & ~63
    base, at, body, where = pad(head), 0, [], {}
    for name, data in files:
        where[name] = base + at
        body.append(data.ljust(pad(len(data)), b'\0'))
        at += len(body[-1])
    d = [struct.pack('<I', len(files))]
    for name, data in files:
        s = name.encode()
        s = s.ljust((len(s) + 3) & ~3, b'\0')
        d.append(struct.pack('<I', len(s)) + s + struct.pack('<QQ', where[name] - base, len(data)) + hashlib.md5(data).digest() + struct.pack('<I', 0))
    h = struct.pack('<4s5IQQ', b'GDPC', 3, *engine, 2, base, base + at).ljust(base, b'\0')
    return h + b''.join(body) + b''.join(d), where


def ctex(data):
    """显卡压缩贴图返回 (宽, 高, 层数, 格式)，其余返回 None"""
    if data[:4] != b'GST2':
        return None
    kind, w, h, mips, fmt = struct.unpack_from('<IHHII', data, 36)
    if kind != 0 or fmt not in BLOCK or min(w, h) < 16:
        return None
    n, x, y = 0, w, h
    for _ in range(mips + 1):
        n += ((x + 3) // 4) * ((y + 3) // 4) * BLOCK[fmt]
        x, y = max(1, x >> 1), max(1, y >> 1)
    assert n == len(data) - 52, ('贴图大小对不上', w, h, mips, fmt, n, len(data) - 52)
    return w, h, mips + 1, fmt


def webp(src, w, h, fmt, cache):
    packed = fmt == 17 and re.search(r'_(o|orm)\.jpg$', src)
    use = 'normal' if fmt == 21 else 'packed' if packed else 'color'
    raw = open(os.path.join(ROOT, src), 'rb').read()
    key = hashlib.sha256(raw + f'{w}x{h}{use}{QUALITY[use]}v1'.encode()).hexdigest()[:24]
    planes = {'normal': 2, 'packed': 3, 'color': 0}[use]
    f = os.path.join(cache, key + '.webp')
    if not os.path.exists(f):
        im = Image.open(io.BytesIO(raw)).convert('RGB')
        if im.size != (w, h):
            im = im.resize((w, h), Image.LANCZOS)
        if planes:
            a = np.asarray(im)
            im = Image.fromarray(np.concatenate([a[..., k] for k in range(planes)], 0)).convert('RGB')
        o = io.BytesIO()
        im.save(o, 'WEBP', quality=QUALITY[use], method=5, use_sharp_yuv=not planes)
        # 内容相同的贴图会被几个线程同时处理：临时文件各写各的，最后改名
        tmp = f'{f}.{threading.get_ident()}.tmp'
        with open(tmp, 'wb') as t:
            t.write(o.getvalue())
        os.replace(tmp, f)
    return planes, open(f, 'rb').read()


def steady(name):
    """很少变动的素材。脚本、场景、工程设置等每版都变的另存一个小文件，更新时只需重下它"""
    return name.startswith(('.godot/imported/', 'assets/')) and not name.endswith(('.import', '.remap'))


def whole(p):
    return p['n'] + p.get('x', {'n': 0})['n']


def seal(meta, body, bodies):
    m = json.dumps(dict(meta, gz=len(body)), separators=(',', ':')).encode()
    m = m.ljust((len(m) + 3) & ~3)
    return struct.pack('<4sI', b'RSW1', len(m)) + m + body + b''.join(bodies)


def main():
    pck, trace, out = sys.argv[1:4]
    cache = sys.argv[4] if len(sys.argv) > 4 else os.path.join(ROOT, 'build', 'webp')
    os.makedirs(cache, exist_ok=True)
    os.makedirs(out, exist_ok=True)
    engine, files = read_pck(pck)
    used = collections.defaultdict(set)
    maps = json.load(open(trace))
    for m, l in maps.items():
        for p in l:
            used[p.removeprefix('res://')].add(m)
    # 源素材 <-> 导入后的文件
    dest = {}
    for name, data in files:
        if name.endswith('.import'):
            for d in re.findall(r'^path[.\w]*="res://([^"]+)"', data.decode(), re.M):
                dest[d] = name[:-7]
    groups = collections.defaultdict(list)
    for name, data in files:
        src = dest.get(name, name[:-7] if name.endswith('.import') else name)
        s = used.get(src, set())
        if name.endswith('.import') or not s or len(s) == len(maps):
            s = set()                                  # .import 很小，全放公共包，ResourceLoader.exists 才不会误报
        groups['-'.join(sorted(s)) or 'base'].append((name, data, src))
    # 声音单独打包，网页声音引擎直接解码，不进引擎
    index = {'packs': {}, 'maps': {m: [] for m in maps}}
    sounds = [(n[:-7], n) for n, d, s in groups['base'] + [x for g in groups if g != 'base' for x in groups[g]] if n.endswith(('.wav.import', '.ogg.import'))]
    jobs, plan = [], {}
    with ThreadPoolExecutor(os.cpu_count()) as ex:
        for g, l in groups.items():
            keep = [(n, d, s) for n, d, s in l if not n.endswith(('.sample', '.oggvorbisstr', '.wav.import', '.ogg.import'))]
            keep.sort(key=lambda x: (not steady(x[0]), x[0]))
            tex = []
            for n, d, s in keep:
                t = ctex(d) if n.endswith('.ctex') else None
                if t:
                    tex.append((n, t, ex.submit(webp, s, *t[:2], t[3], cache)))
            plan[g] = keep, tex
        for g, (keep, tex) in plan.items():
            blob, where = write_pck(engine, [(n, d) for n, d, _ in keep])
            holes, bodies, at = [], [], 0
            for n, (w, h, mips, fmt), job in tex:
                planes, b = job.result()
                size = next(len(d) for m, d, _ in keep if m == n) - 52
                holes.append({'o': where[n] + 52, 'z': size, 'w': w, 'h': h, 'm': mips, 'k': KIND[fmt], 'p': planes, 'n': len(b)})
                bodies.append(b)
            order = sorted(range(len(holes)), key=lambda i: holes[i]['o'])
            holes, bodies = [holes[i] for i in order], [bodies[i] for i in order]
            # 前段是素材，后段是每版都变的文件和目录；开头 128 字节的文件头也算后段
            cut = min([where[n] for n, _, _ in keep if not steady(n)] or [len(blob)])
            tail = blob[:HEAD] + blob[cut:] if cut < len(blob) else b''
            front = bytes(HEAD) + blob[HEAD:cut] if tail else blob
            assert not holes or holes[-1]['o'] + holes[-1]['z'] <= cut
            rest, last = [], 0
            for x in holes:
                rest.append(front[last:x['o']])
                last = x['o'] + x['z']
            rest.append(front[last:])
            wavs = {}
            for wav, imp in sounds:
                s = used.get(wav, set())
                if ('-'.join(sorted(s)) if s and len(s) < len(maps) else 'base') == g:
                    wavs[os.path.basename(wav)[:-4]] = open(os.path.join(ROOT, wav), 'rb').read()
            body = gzip.compress(b''.join(rest) + b''.join(wavs.values()), 9, mtime=0)
            data = seal({'size': len(front), 'tex': holes, 'wav': [[k, len(v)] for k, v in wavs.items()]}, body, bodies)

            def save(name, b):
                f = '%s-%s.bin' % (name, hashlib.sha256(b).hexdigest()[:10])
                open(os.path.join(out, f), 'wb').write(b)
                return f
            index['packs'][g] = {'f': save(g, data), 'n': len(data), 't': sum(x['z'] for x in holes)}
            if tail:
                more = seal({'size': len(tail), 'tex': [], 'wav': []}, gzip.compress(tail, 9, mtime=0), [])
                index['packs'][g]['x'] = {'f': save(g + '-code', more), 'n': len(more), 't': len(tail) - HEAD}
                print('%-12s 每版都变的部分 %.2f MB' % (g, len(more) / 1e6))
            print('%-12s 解开 %6.1f MB  下载 %5.1f MB（贴图 %.1f，其余 %.1f）' % (g, len(blob) / 1e6, len(data) / 1e6, sum(map(len, bodies)) / 1e6, len(body) / 1e6))
            if g != 'base':
                for m in g.split('-'):
                    index['maps'][m].append(g)
    json.dump(index, open(os.path.join(out, 'index.json'), 'w'), separators=(',', ':'))
    for m, l in index['maps'].items():
        print('首次进入 %s：%.1f MB' % (m, sum(whole(index['packs'][g]) for g in ['base'] + l) / 1e6))
    print('全部：%.1f MB' % (sum(map(whole, index['packs'].values())) / 1e6))


main()
