#!/usr/bin/env python3
"""把 Godot 导出的 PCK 拆成网页用的小包：公共包 + 各地图包 + 进游戏后才下的高清包。

显卡压缩贴图（BC1/BC5/BC7）体积大又压不动，所以包里只放高质量 WebP，
由浏览器在载入时重新压成同样的格式、填回原来的位置（web/src/loader.js）。

人物、武器的 2048 贴图和材质的粗糙度贴图，首包里先放一半尺寸的；原尺寸的另装成 hi-* 小包，
进游戏后在后台下载、原地换上（scripts/web.gd）。其余数据用 LZMA（tools/web/lz.c 解压）。

用法：pack.py 导出.pck 素材清单.json 输出目录 [--full]
--full 给单文件版用：一开始就是原尺寸贴图和原样的声音，没有后台部分。
"""
import collections, ctypes, hashlib, io, json, lzma, os, re, struct, subprocess, sys, threading
from concurrent.futures import ThreadPoolExecutor

import numpy as np
from PIL import Image

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
BLOCK = {17: 8, 21: 16, 22: 16}                 # Image.Format -> 每 4x4 块的字节数
KIND = {17: 1, 21: 5, 22: 7}
HEAD = 128
QUALITY = {'color': 85, 'normal': 82, 'packed': 78}
LATER = 24 << 20                                # 高清包每个还原后不超过这么大，搬进引擎时不至于卡一下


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


def halved(src, data):
    """去掉最大一级的贴图；不适合先放小图的返回 None"""
    t = ctex(data)
    if not t or t[2] < 4 or not (src.startswith(('assets/characters/', 'assets/weapons/')) and t[0] >= 2048 or re.search(r'maps/mat/.*_o\.jpg$', src)):
        return None
    w, h, mips, fmt = t
    if w % 8 or h % 8:                              # 显卡压缩贴图的边长必须是 4 的倍数
        return None
    skip = ((w + 3) // 4) * ((h + 3) // 4) * BLOCK[fmt]
    head = bytearray(data[:52])
    struct.pack_into('<II', head, 8, w // 2, h // 2)
    struct.pack_into('<HHI', head, 40, w // 2, h // 2, mips - 2)
    return bytes(head) + data[52 + skip:]


def loosen(data):
    """Godot 把模型逐块压成 zstd，再压就压不动了：换成不压缩的 zstd 块，引擎照样能读，整体压缩后小得多"""
    if data[:4] != b'RSCC':
        return data
    mode, size, total = struct.unpack_from('<3I', data, 4)
    if mode != 2:
        return data
    n = total // size + 1
    lens = struct.unpack_from('<%dI' % n, data, 16)
    at, out = 16 + 4 * n, []
    for i, l in enumerate(lens):
        want = size if i < n - 1 else total % size
        if not want:
            out.append(data[at:at + l])
        else:
            buf = ctypes.create_string_buffer(want)
            assert ZSTD.ZSTD_decompress(buf, want, data[at:at + l], l) == want, '模型数据解不开'
            blocks = [buf.raw[k:k + (1 << 17)] for k in range(0, want, 1 << 17)]
            out.append(b'\x28\xb5\x2f\xfd\xa0' + struct.pack('<I', want) + b''.join(((len(b) << 3) | (k == len(blocks) - 1)).to_bytes(3, 'little') + b for k, b in enumerate(blocks)))
        at += l
    return data[:16] + struct.pack('<%dI' % n, *map(len, out)) + b''.join(out) + data[at:]


ZSTD = ctypes.CDLL('libzstd.so.1')
ZSTD.ZSTD_decompress.restype = ctypes.c_size_t


def cached(cache, tag, raw, make):
    f = os.path.join(cache, hashlib.sha256(raw + tag.encode()).hexdigest()[:24] + '.' + tag)
    if not os.path.exists(f):
        b = make(raw)
        with open(f + '.tmp', 'wb') as t:
            t.write(b)
        os.replace(f + '.tmp', f)
    return open(f, 'rb').read()


def pack7(raw):
    """LZMA：13 字节文件头 + 数据，原长写在清单里"""
    return lzma.compress(raw, format=lzma.FORMAT_ALONE, filters=[{'id': lzma.FILTER_LZMA1, 'preset': 9 | lzma.PRESET_EXTREME, 'dict_size': 1 << 26, 'pb': 2, 'nice_len': 273}])


def sound(raw):
    """WAV 转高码率 Vorbis；本来就是 Vorbis 的不动。四分之一秒以内的短声也不动：省不了多少，浏览器解码还会少掉末尾 3 毫秒"""
    if raw[:4] != b'RIFF' or len(raw) < 24000:
        return raw
    return subprocess.run(['oggenc', '-Q', '-q', '8', '-s', '1', '-o', '-', '-'], input=raw, stdout=subprocess.PIPE, check=True).stdout


def steady(name):
    """很少变动的素材。脚本、场景、工程设置等每版都变的另存一个小文件，更新时只需重下它"""
    return name.startswith(('.godot/imported/', 'assets/')) and not name.endswith(('.import', '.remap'))


def whole(p):
    return p['n'] + p.get('x', {'n': 0})['n']


def seal(meta, raw, body, bodies):
    m = json.dumps(dict(meta, lz=len(body), raw=raw), separators=(',', ':')).encode()
    m = m.ljust((len(m) + 3) & ~3)
    return struct.pack('<4sI', b'RSW1', len(m)) + m + body + b''.join(bodies)


def main():
    pck, trace, out = sys.argv[1:4]
    full = '--full' in sys.argv[4:]
    cache = os.path.join(ROOT, 'build', 'webp')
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
    groups, later, up = collections.defaultdict(list), collections.defaultdict(list), {}
    for name, data in files:
        src = dest.get(name, name[:-7] if name.endswith('.import') else name)
        s = used.get(src, set())
        if name.endswith('.import') or not s or len(s) == len(maps):
            s = set()                                  # .import 很小，全放公共包，ResourceLoader.exists 才不会误报
        g = '-'.join(sorted(s)) or 'base'
        small = halved(src, data) if name.endswith('.ctex') and not full else None
        if small:
            later[g].append((name, data, src))
        groups[g].append((name, small or loosen(data), src))
    # 声音单独打包，网页声音引擎直接解码，不进引擎
    index = {'packs': {}, 'maps': {m: [] for m in maps}, 'later': {}}
    sounds = collections.defaultdict(list)
    for l in groups.values():
        for n, _, _ in l:
            if n.endswith(('.wav.import', '.ogg.import')):
                s = used.get(n[:-7], set())
                sounds['-'.join(sorted(s)) if s and len(s) < len(maps) else 'base'].append(n[:-7])
    late = lambda x: (0 if 'arms_' in x[2] else 1 if '/weapons/' in x[2] else 2, x[2])      # 先换离镜头最近的
    for g, l in later.items():
        part, size, names = [], 0, index['later'].setdefault(g, [])
        for x in sorted(l, key=late) + [None]:
            if part and (x is None or size + len(x[1]) > LATER):
                n = 'hi-%s-%s' % (g, chr(97 + len(names)))
                names.append(n)
                groups[n], part, size = part, [], 0
                up[n] = [[s, f] for f, _, s in groups[n]]
            if x:
                part.append(x)
                size += len(x[1])
    raw = lambda w: open(os.path.join(ROOT, w), 'rb').read()
    voice = lambda w: raw(w) if full else cached(cache, 'v2.ogg', raw(w), sound)
    plan = {}
    with ThreadPoolExecutor(os.cpu_count()) as ex:
        for g, l in groups.items():
            keep = [(n, d, s) for n, d, s in l if not n.endswith(('.sample', '.oggvorbisstr', '.wav.import', '.ogg.import'))]
            keep.sort(key=lambda x: (not steady(x[0]), x[0]))
            tex = []
            for n, d, s in keep:
                t = ctex(d) if n.endswith('.ctex') else None
                if t:
                    tex.append((n, t, ex.submit(webp, s, *t[:2], t[3], cache)))
            blob, where = write_pck(engine, [(n, d) for n, d, _ in keep])
            sizes = {n: len(d) - 52 for n, d, _ in keep}
            tex.sort(key=lambda x: where[x[0]])
            holes = [{'o': where[n] + 52, 'z': sizes[n], 'w': w, 'h': h, 'm': mips, 'k': KIND[fmt]} for n, (w, h, mips, fmt), _ in tex]
            # 前段是素材，后段是每版都变的文件和目录；开头 128 字节的文件头也算后段
            cut = min([where[n] for n, _, _ in keep if not steady(n)] or [len(blob)])
            tail = blob[:HEAD] + blob[cut:] if cut < len(blob) else b''
            front = bytes(HEAD) + blob[HEAD:cut] if tail else blob
            assert not holes or holes[-1]['o'] + holes[-1]['z'] <= cut
            rest, last = [], 0
            for x in holes:
                rest.append(front[last:x['o']])
                last = x['o'] + x['z']
            rest = b''.join(rest) + front[last:]
            snd = [(os.path.basename(w)[:-4], ex.submit(voice, w)) for w in sounds.get(g, [])]
            plan[g] = len(blob), len(front), tail, len(rest), holes, [j for _, _, j in tex], ex.submit(cached, cache, 'lz', rest, pack7), snd
        for g, (total, size, tail, raw_n, holes, jobs, body, snd) in plan.items():
            bodies = []
            for x, j in zip(holes, jobs):
                x['p'], b = j.result()
                x['n'] = len(b)
                bodies.append(b)
            wavs, body = [(k, j.result()) for k, j in snd], body.result()
            data = seal({'size': size, 'tex': holes, 'wav': [[k, len(v)] for k, v in wavs]}, raw_n, body, bodies + [v for _, v in wavs])

            def save(name, b):
                f = '%s-%s.bin' % (name, hashlib.sha256(b).hexdigest()[:10])
                open(os.path.join(out, f), 'wb').write(b)
                return f
            index['packs'][g] = {'f': save(g, data), 'n': len(data), 't': sum(x['z'] for x in holes)}
            if g in up:
                index['packs'][g]['up'] = up[g]
            if tail:
                more = seal({'size': len(tail), 'tex': [], 'wav': []}, len(tail), pack7(tail), [])
                index['packs'][g]['x'] = {'f': save(g + '-code', more), 'n': len(more), 't': len(tail) - HEAD}
                print('%-14s 每版都变的部分 %.2f MB' % (g, len(more) / 1e6))
            print('%-14s 解开 %6.1f MB  下载 %5.1f MB（贴图 %.1f，声音 %.1f，其余 %.1f）' % (g, total / 1e6, len(data) / 1e6, sum(map(len, bodies)) / 1e6, sum(len(v) for _, v in wavs) / 1e6, len(body) / 1e6))
            if g != 'base' and not g.startswith('hi-'):
                for m in g.split('-'):
                    index['maps'][m].append(g)
    json.dump(index, open(os.path.join(out, 'index.json'), 'w'), separators=(',', ':'))
    for m, l in index['maps'].items():
        hi = [h for g in ['base'] + l for h in index['later'].get(g, [])]
        print('首次进入 %s：%.1f MB，进游戏后在后台再下 %.1f MB' % (m, sum(whole(index['packs'][g]) for g in ['base'] + l) / 1e6, sum(index['packs'][h]['n'] for h in hi) / 1e6))
    print('全部：%.1f MB' % (sum(map(whole, index['packs'].values())) / 1e6))


main()
