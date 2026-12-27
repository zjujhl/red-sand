#!/usr/bin/env python3
"""程序化生成全部音效 -> assets/sfx/*.wav（44.1kHz / 16bit / 单声道）。
用法: python3 tools/gen_sfx.py            # 全部
      python3 tools/gen_sfx.py ambience   # 只生成环境音循环"""
import os, struct, sys, wave
import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "sfx")
rng = np.random.default_rng(20240607)


def T(d):
    return np.arange(int(SR * d)) / SR


def noise(d):
    return rng.uniform(-1, 1, int(SR * d))


def filt(x, lo=None, hi=None, order=2):
    """频域巴特沃斯式滤波，lo=低切 hi=高切。"""
    n = len(x)
    X = np.fft.rfft(x, n * 2)
    f = np.fft.rfftfreq(n * 2, 1 / SR)
    g = np.ones_like(f)
    if lo:
        g *= 1 / np.sqrt(1 + (lo / np.maximum(f, 1e-3)) ** (2 * order))
    if hi:
        g *= 1 / np.sqrt(1 + (f / hi) ** (2 * order))
    return np.fft.irfft(X * g)[:n]


def nz(d, lo=None, hi=None):
    """带通噪声，按 RMS 归一，避免窄带层被低频淹没。"""
    x = filt(noise(d), lo, hi)
    return x / np.sqrt((x ** 2).mean()) * 0.38


def env(d, tau, attack=0.0005):
    t = T(d)
    return np.minimum(t / attack, 1) * np.exp(-t / tau)


def sweep(d, f0, f1, tau, phase=0.0):
    t = T(d)
    f = f1 + (f0 - f1) * np.exp(-t / tau)
    return np.sin(2 * np.pi * np.cumsum(f) / SR + phase)


def tone(d, f, tau, attack=0.001):
    return np.sin(2 * np.pi * f * T(d)) * env(d, tau, attack)


def mix(d, *parts):
    """parts: (信号, 增益, 起始秒)"""
    out = np.zeros(int(SR * d))
    for s, g, at in parts:
        i = int(at * SR)
        n = min(len(s), len(out) - i)
        if n > 0:
            out[i:i + n] += s[:n] * g
    return out


def reverb(x, d, tau, wet=0.3, lo=150, hi=4500, pre=0.012):
    """早期反射 + 指数衰减噪声卷积。"""
    ir = np.zeros(int(SR * d))
    for _ in range(9):
        k = int(SR * (pre + rng.uniform(0, 0.06)))
        if k < len(ir):
            ir[k] += rng.choice([-1, 1]) * rng.uniform(0.4, 1.0)
    tail = nz(d, lo, hi) * np.exp(-T(d) / tau)
    tail[:int(pre * SR)] = 0
    ir += tail * 0.22
    n = len(x) + len(ir)
    y = np.fft.irfft(np.fft.rfft(x, n) * np.fft.rfft(ir, n), n)
    y /= max(np.abs(y).max(), 1e-9)
    out = np.zeros(n)
    out[:len(x)] = x
    return out + y * wet * np.abs(x).max()


def sat(x, k=1.5):
    return np.tanh(x * k) / np.tanh(k)


def save(name, x, peak=0.9, fade=0.02):
    x = np.asarray(x, float)
    x = x - x.mean()
    # 截掉尾部静音
    a = np.abs(x) / max(np.abs(x).max(), 1e-9)
    idx = np.nonzero(a > 0.0015)[0]
    x = x[: idx[-1] + 1].copy()
    n = min(int(fade * SR), len(x))
    x[-n:] *= np.linspace(1, 0, n)
    x = x / np.abs(x).max() * peak
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes((x * 32767).astype("<i2").tobytes())


def click(d=0.05, f=2600, tau=0.006, body=900):
    """金属机件咔嗒声"""
    s = nz(d, f * 0.6, f * 2.2) * env(d, tau, 0.0002)
    for k, a in ((1, .5), (1.63, .35), (2.41, .22), (3.17, .12)):
        s += tone(d, body * k, tau * 1.8, 0.0003) * a
    return s


def gun(body=110, crack=5000, blast=0.05, tail=0.25, boom=0.7, bright=1.0, mech=0.25,
        length=0.9, room=0.3, hi=9000, k=2.2):
    d = 0.45
    snap = nz(d, 1800, 14000) * env(d, 0.004, 0.0001) * bright
    crk = nz(d, 500, crack) * env(d, blast * 0.45, 0.0003)
    bl = nz(d, 90, 1700) * env(d, blast, 0.0006)
    low = sweep(d, body * 3.2, body * 0.55, 0.02) * env(d, blast * 1.5, 0.0008)
    x = mix(length, (snap, 1.1, 0), (crk, 1.35, 0.0004), (bl, .8, .001), (low, boom * .62, .0005))
    x = sat(x, k)
    x += mix(length, (click(), mech, .035), (click(f=3400, body=1300), mech * .7, .062))
    x = reverb(x, length, tail, room)
    return filt(x[:int(length * SR)], 60, hi)


def thud(d, f0, f1, tau, n_hi, n_tau, n_gain):
    return sweep(d, f0, f1, .02) * env(d, tau, .001) + nz(d, 60, n_hi) * env(d, n_tau, .001) * n_gain


def guns():
    save("shot_g9", gun(160, 6000, .028, .13, .5, 1.0, .3, .55, .22), .74)
    save("shot_u45", gun(120, 3600, .036, .14, .75, .6, .3, .6, .24, 7000), .76)
    save("shot_hawk", gun(85, 5200, .07, .26, 1.0, 1.1, .22, .95, .36, k=3), .92)
    save("shot_v10", gun(175, 6500, .023, .1, .45, .9, .35, .42, .2), .7)
    save("shot_k47", gun(98, 5200, .055, .2, .95, 1.1, .28, .8, .32, k=2.8), .88)
    save("shot_r4", gun(118, 3000, .034, .12, .7, .28, .42, .5, .2, 5200, 1.8), .68)
    save("shot_s12", gun(70, 5600, .085, .34, 1.2, 1.2, .3, 1.3, .42, k=3.2), .96)
    x = gun(62, 6000, .11, .5, 1.25, 1.4, .1, 1.9, .5, k=3.6)
    e = mix(1.9, (filt(x[:int(.35 * SR)], 80, 1300), .28, .23), (filt(x[:int(.35 * SR)], 80, 900), .16, .47))
    save("shot_n96", sat(x / np.abs(x).max() + e / np.abs(x).max(), 1.3), .99, .1)


def carbine():
    """C9：比 V10 低沉、比步枪短促"""
    global rng
    keep, rng = rng, np.random.default_rng(909)
    save("shot_c9", gun(138, 5000, .030, .12, .62, .85, .42, .5, .22, 8000, 2.0), .72)
    rng = keep


def machine_gun():
    """M80：比步枪更沉更厚，枪机声重，弹链哗啦一下；远处听是一串闷响"""
    global rng
    keep, rng = rng, np.random.default_rng(808)
    x = gun(82, 4600, .062, .17, 1.15, 1.0, .5, .72, .28, 8200, 3.0)
    x[:int(.09 * SR)] += sum(tone(.09, f, .012, .0006) * a for f, a in ((2350, .05), (3120, .04), (4480, .025)))
    save("shot_m80", x, .9)
    x = filt(load("shot_m80"), 50, 1250, 1)
    out = np.zeros(int(SR * 1.5))
    for at, g, f in ((0, 1, 1250), (.09, .32, 1000), (.165, .24, 860), (.29, .18, 680), (.44, .1, 560)):
        y = filt(x, None, f, 1)
        i = int(at * SR); m = min(len(y), len(out) - i)
        out[i:i + m] += y[:m] * g
    save("shot_m80_far", reverb(out, 1.5, .38, .5, 80, 950, .03)[:len(out)], .78, .3)
    rng = keep


def handling():
    d = .22
    t = T(d)
    w = nz(d, 500, 3800) * np.sin(np.pi * np.clip(t / .19, 0, 1)) ** 2.5
    save("knife_swing", w, .45)
    save("knife_hit", mix(.25, (thud(.2, 190, 70, .035, 1600, .025, .9), 1, .004),
                          (nz(.1, 2500, 9000) * env(.1, .012), .5, 0)), .7)
    save("dry", mix(.12, (click(.06, 3200, .004, 1500), 1, 0), (click(.05, 2400, .004, 1000), .4, .03)), .45)
    slide = lambda d, a, b: nz(d, a, b) * np.sin(np.pi * T(d) / d) ** 1.2
    save("reload_out", reverb(mix(.32, (click(.06, 2300, .007, 700), .9, 0), (slide(.13, 900, 5000), .28, .03),
                                  (click(.06, 1500, .009, 420), .5, .15)), .12, .03, .12), .55)
    save("reload_in", reverb(mix(.32, (slide(.09, 700, 4200), .25, 0), (click(.08, 1700, .011, 520), 1.1, .085),
                                 (thud(.08, 210, 110, .015, 1300, .01, .5), .6, .085)), .12, .03, .12), .6)
    save("bolt", reverb(mix(.5, (click(.06, 2600, .007, 850), .8, 0), (slide(.12, 1200, 6500), .35, .03),
                            (click(.07, 2100, .009, 700), .8, .14), (slide(.1, 1200, 6500), .35, .22),
                            (click(.08, 1800, .012, 560), 1.1, .32)), .15, .035, .14), .6)
    save("draw", mix(.3, (slide(.18, 300, 2200), .5, 0), (click(.05, 2500, .005, 900), .5, .14)), .4)


def movement():
    for i in range(4):
        f = (92, 84, 100, 88)[i]
        d = .2
        heel = thud(d, f * 1.9, f, .022, 900, .014, .8)
        toe = nz(d, 300, 2600 + 300 * i) * env(d, .018, .003)
        grit = nz(d, 2200, 7500) * env(d, .03, .006) * (rng.random(int(SR * d)) > .82)
        save(f"step{i + 1}", mix(.24, (heel, .45, 0), (toe, .6, .035 + .004 * i), (grit, .65, .012)), .6)
    save("land", mix(.32, (thud(.28, 150, 55, .05, 800, .03, .9), 1, 0),
                     (nz(.2, 1500, 6500) * env(.2, .04, .005), .3, .01)), .7)
    save("jump", mix(.22, (thud(.15, 140, 80, .02, 1100, .02, .7), .6, 0),
                     (nz(.18, 350, 1900) * np.sin(np.pi * T(.18) / .18) ** 2, .45, .02)), .45)


def impacts():
    save("hit_flesh", mix(.2, (thud(.18, 200, 75, .03, 900, .025, 1.1), 1, 0),
                          (nz(.1, 800, 3500) * env(.1, .012), .4, .003)), .7)
    save("hit_head", mix(.28, (thud(.15, 260, 100, .025, 1500, .02, 1), .9, 0),
                         (nz(.1, 1800, 7000) * env(.1, .01), .8, 0), (tone(.2, 1180, .02), .3, .001)), .8)
    d = .5
    ring = sum(tone(d, f, tau) * a for f, tau, a in
               ((2350, .09, 1), (3870, .06, .7), (5230, .045, .45), (6910, .03, .3), (1420, .05, .4)))
    save("hit_helmet", mix(d, (ring, .6, 0), (nz(.05, 2500, 12000) * env(.05, .004), .9, 0),
                           (thud(.1, 240, 110, .02, 1200, .01, .5), .5, 0)), .85)
    save("impact_stone", mix(.3, (nz(.12, 900, 8000) * env(.12, .012, .0002), 1, 0),
                             (thud(.1, 320, 140, .015, 1500, .01, .6), .6, 0),
                             (nz(.25, 2500, 9000) * env(.25, .06) * (rng.random(int(SR * .25)) > .95), 1.0, .02)), .55)
    save("impact_wood", mix(.22, (tone(.15, 410, .022), .7, 0), (tone(.15, 655, .016), .45, 0),
                            (tone(.15, 1130, .009), .3, 0), (nz(.1, 500, 5000) * env(.1, .01), .7, 0)), .55)
    d = .45
    t = T(d)
    f = 3300 * np.exp(-t * 2.1) + 90 * np.sin(2 * np.pi * 31 * t)
    whine = np.sin(2 * np.pi * np.cumsum(f) / SR) * env(d, .11, .004)
    save("ricochet", mix(d, (whine, .55, .003), (filt(whine * noise(d), 1500, 7000), .5, 0),
                         (nz(.05, 2000, 10000) * env(.05, .005), .9, 0)), .5)
    d = .16
    t = T(d)
    c = np.exp(-((t - .045) / .02) ** 2)
    save("whiz", nz(d, 1500, 6500) * c + sweep(d, 3800, 1200, .06) * c * .15
         + mix(d, (nz(.02, 2500, 12000) * env(.02, .002, .0001), .9, .04)), .55)
    d = .55
    t = T(d)
    voice = sum(np.sin(2 * np.pi * np.cumsum(h * (165 - 90 * t / d)) / SR) / h for h in range(1, 9))
    grunt = filt(voice, 220, 1100) * np.minimum(t / .02, 1) * np.exp(-t / .13)
    save("death", mix(.7, (grunt, .5, 0), (nz(d, 400, 1800) * env(d, .1, .02), .4, 0),
                      (thud(.25, 120, 50, .06, 700, .04, 1), 1.0, .38)), .6)


def marks():
    """给自己听的命中提示：短、干、不刺耳"""
    save("mark_hit", mix(.12, (thud(.09, 260, 120, .016, 2400, .010, .7), .8, 0), (click(.04, 3400, .003, 1500), .45, .001)), .6)
    d = .34
    ring = sum(tone(d, f, tau) * a for f, tau, a in ((2480, .070, 1), (3710, .050, .6), (5150, .035, .35), (1540, .040, .35)))
    save("mark_head", mix(d, (ring, .55, .001), (nz(.04, 3000, 11000) * env(.04, .004), .6, 0), (thud(.08, 280, 130, .016, 1500, .01, .5), .6, 0)), .7)
    d = .42
    save("mark_kill", mix(d, (thud(.16, 170, 62, .035, 900, .02, .5), .9, 0), (tone(.3, 622, .060, .004), .42, .035), (tone(.3, 1244, .035, .004), .14, .035),
                          (tone(.3, 932, .085, .004), .46, .105), (tone(.3, 1864, .045, .004), .14, .105)), .65)


def nades():
    d = .3
    save("nade_throw", mix(d, (click(.05, 4200, .006, 1900), .5, 0),
                           (nz(.2, 400, 2600) * np.sin(np.pi * T(.2) / .2) ** 2, .7, .06)), .45)
    save("nade_bounce", mix(.25, (click(.1, 2600, .012, 620), .9, 0), (tone(.2, 1720, .035), .3, 0),
                            (thud(.1, 220, 120, .015, 900, .01, .5), .5, 0)), .5)

    def boom(f, tau, length, tail, k=3):
        d = length
        x = sat(mix(d, (sweep(d, f * 4, f * .6, .05) * env(d, tau, .001), .9, 0),
                    (nz(d, 40, 900) * env(d, tau * .8, .001), 1.3, 0),
                    (nz(d, 600, 7000) * env(d, .06, .0002), 1.5, 0)), k)
        deb = nz(d, 900, 6000) * env(d, tau * 1.8, .1) * (rng.random(len(T(d))) > .985)
        return filt(reverb(x + deb * .8, d, tail, .45, 60, 2600)[:int(d * SR)], 28, 9000)

    save("he_explode", boom(58, .16, 1.8, .4), .95, .15)
    save("bomb_explode", boom(38, .55, 3.6, .9, 4), .99, .5)
    x = boom(120, .06, 1.0, .22, 3)
    ring = sum(tone(1.0, f, .25, .002) for f in (3150, 4400)) * .08
    save("flash_explode", x / np.abs(x).max() + ring, .92, .1)
    d = 1.5
    hiss = nz(d, 700, 5200) * (np.minimum(T(d) / .04, 1) * np.exp(-T(d) / .5))
    save("smoke_pop", mix(d, (thud(.25, 190, 70, .05, 1100, .035, 1), 1, 0), (hiss, .55, .03)), .65, .2)
    d = 2.6
    t = T(d)
    r = np.sin(2 * np.pi * 3420 * t) + .55 * np.sin(2 * np.pi * 3433 * t) + .2 * np.sin(2 * np.pi * 5120 * t)
    save("ear_ring", r * np.minimum(t / .03, 1) * (1 - t / d) ** 1.6, .4, .3)


def beep(f, d, sq=.25, tau=None):
    t = T(d)
    x = np.sin(2 * np.pi * f * t) + sq * np.sin(2 * np.pi * 3 * f * t)
    e = np.minimum(np.minimum(t / .003, (d - t) / .012), 1)
    return x * e * (np.exp(-t / tau) if tau else 1)


def events():
    save("bomb_beep", beep(2093, .09), .6)
    save("bomb_plant_key", mix(.12, (beep(1568, .06, .15), .7, .006), (click(.05, 3000, .004, 1200), .5, 0)), .45)
    save("bomb_planted", reverb(mix(.8, *[(beep(f, .11), .8, i * .13) for i, f in enumerate((1175, 1175, 1760))]),
                                .3, .07, .15), .65)
    save("defuse_start", reverb(mix(.5, (click(.08, 2400, .01, 800), 1, 0), (beep(988, .07, .1), .35, .1),
                                    (click(.07, 3400, .007, 1500), .8, .2)), .15, .03, .15), .55)
    save("bomb_defused", reverb(mix(1.0, *[(beep(f, .16, .1, .1), .7, i * .11) for i, f in
                                           enumerate((1046, 1318, 1568, 2093))]), .4, .1, .2), .65)
    save("buy", mix(.3, (click(.06, 2100, .008, 650), 1, 0), (click(.06, 3000, .007, 1050), .8, .075)), .5)
    save("buy_fail", mix(.3, (beep(196, .1, .5), .6, 0), (beep(165, .13, .5), .6, .12)), .4)
    save("pickup", mix(.25, (nz(.12, 400, 2800) * np.sin(np.pi * T(.12) / .12), .4, 0),
                       (click(.06, 2300, .008, 760), 1, .07)), .5)
    save("ui_click", click(.04, 3600, .003, 1700), .35)

    def horn(notes, d, bright=2400):
        """铜管/弦乐感的短和弦"""
        out = np.zeros(int(SR * d))
        for f, at, ln, g in notes:
            t = T(ln)
            s = np.zeros_like(t)
            for det in (-.004, 0, .0045):
                for h in range(1, 10):
                    if f * h < 9000:
                        s += np.sin(2 * np.pi * f * h * (1 + det) * t + h * det * 700) / h
            e = np.minimum(t / .025, 1) * np.exp(-t / (ln * .45)) * np.minimum((ln - t) / .06, 1)
            out += mix(d, (filt(s, 60, bright) * e, g, at))
        hit = thud(.4, 130, 48, .1, 500, .05, .7)
        return reverb(out / np.abs(out).max() + mix(d, (hit, .5, 0)), .8, .2, .25)[:int(d * SR)]

    save("round_start", horn([(146.8, 0, .5, 1), (220, 0, .5, .8), (293.7, .22, .8, 1), (440, .22, .8, .5)], 1.2), .55, .15)
    save("round_win", horn([(196, 0, .35, 1), (293.7, 0, .35, .8), (261.6, .18, .4, 1), (329.6, .36, 1.2, 1),
                            (392, .36, 1.2, .9), (523.3, .36, 1.2, .6), (130.8, .36, 1.2, .9)], 1.7, 3000), .6, .25)
    save("round_lose", horn([(220, 0, .45, 1), (261.6, 0, .45, .8), (196, .25, .5, 1), (146.8, .5, 1.1, 1),
                             (174.6, .5, 1.1, .8), (220, .5, 1.1, .6)], 1.7, 1500), .6, .25)


# ── 环境音循环：所有成分都按循环长度做周期构造（频域噪声、整数周期包络、回绕叠加），首尾天然相接 ──

def ambience(D=16.0):
    n = int(SR * D)
    t = np.arange(n) / SR
    r = np.random.default_rng(4242)

    def pnoise(lo, hi, order=2):
        f = np.fft.rfftfreq(n, 1 / SR)
        g = 1 / np.sqrt(1 + (lo / np.maximum(f, 1e-3)) ** (2 * order)) / np.sqrt(1 + (f / hi) ** (2 * order))
        x = np.fft.irfft(np.fft.rfft(r.standard_normal(n)) * g, n)
        return x / np.sqrt((x ** 2).mean())

    def swell(cycles, depth, sharp=1.0):
        """若干整数周期正弦叠出的 0..1 起伏"""
        e = sum(np.sin(2 * np.pi * (c * t / D + r.random())) / (i + 1) for i, c in enumerate(cycles))
        e = (e - e.min()) / (e.max() - e.min())
        return 1 - depth + depth * e ** sharp

    def put(out, x, at, g):
        out[(int(at * SR) + np.arange(len(x))) % n] += x * g

    def far(x, tail, hi, wet=0.7):
        """远处声：低通 + 环形混响"""
        m = int(SR * tail)
        ir = np.zeros(n)
        ir[0] = 1 - wet
        ir[:m] += r.standard_normal(m) * np.exp(-np.arange(m) / (m * 0.28)) * wet * 0.03
        f = np.fft.rfftfreq(n, 1 / SR)
        return np.fft.irfft(np.fft.rfft(x) * np.fft.rfft(ir) / np.sqrt(1 + (f / hi) ** 4), n)

    def glide(d, pts, harm, vib=0.0):
        k = T(d)
        f = np.interp(k / d, [p[0] for p in pts], [p[1] for p in pts]) * (1 + vib * np.sin(2 * np.pi * 27 * k))
        ph = 2 * np.pi * np.cumsum(f) / SR
        e = np.sin(np.pi * np.clip(k / d, 0, 1)) ** 0.6
        return sum(np.sin(ph * (i + 1)) * h for i, h in enumerate(harm)) * e

    def clang(d, freqs, tau):
        k = T(d)
        x = sum(np.sin(2 * np.pi * f * k + i) * np.exp(-k / (tau / (1 + i * .5))) / (1 + i * .4) for i, f in enumerate(freqs))
        return x * np.minimum(k / .002, 1) * np.minimum((d - k) / .02, 1)

    def write(name, x, rms):
        x = x - x.mean()
        x = np.tanh(x * rms / np.sqrt((x ** 2).mean()) / .7) * .7
        pcm = (x * 32767).astype("<i2").tobytes()
        # smpl 段记录循环点，引擎导入时可自动识别为循环
        smpl = struct.pack("<9I6I", 0, 0, int(1e9 / SR), 60, 0, 0, 0, 1, 0, 0, 0, 0, n - 1, 0, 0)
        body = b"WAVEfmt " + struct.pack("<IHHIIHH", 16, 1, 1, SR, SR * 2, 2, 16)
        body += b"data" + struct.pack("<I", len(pcm)) + pcm + b"smpl" + struct.pack("<I", len(smpl)) + smpl
        with open(os.path.join(OUT, name + ".wav"), "wb") as fo:
            fo.write(b"RIFF" + struct.pack("<I", len(body)) + body)

    # 小镇：干热的风、沙粒掠过、远处犬吠与敲打
    gust = swell((1, 2, 3, 5), .75, 1.4)
    x = pnoise(90, 420) * gust + pnoise(380, 900) * .34 * gust ** 2 + pnoise(2600, 6500) * .055 * swell((2, 3, 7), .9, 2)
    ev = np.zeros(n)
    for at, f0 in ((3.1, 520), (3.55, 500), (11.7, 455)):
        put(ev, glide(.17, [(0, f0 * .8), (.25, f0 * 1.25), (1, f0 * .6)], [1, .7, .5, .3, .2]) + .25 * noise_like(r, .17), at, .5)
    for i, at in enumerate((6.6, 7.25, 7.95, 8.6)):
        put(ev, clang(.35, [910, 1475, 2230], .05), at, .32 + .06 * (i % 2))
    put(ev, clang(1.6, [1318, 2790, 4120], .5), 13.9, .16)
    write("amb_town", x + far(ev, 1.3, 1700) * 1.5, .055)

    # 港口：涌浪拍岸、柴油机低鸣、箱体碰撞、海鸥、雾笛
    wave_env = swell((3, 6, 7), .85, 1.8)
    x = pnoise(60, 260) * (.45 + .5 * wave_env) + pnoise(320, 1500) * .42 * wave_env + pnoise(1800, 5200) * .10 * np.roll(wave_env, int(.35 * SR)) ** 2
    hum = sum(np.sin(2 * np.pi * round(f * D) / D * t + i) * g for i, (f, g) in enumerate(((50, .5), (75, .35), (100, .3), (150, .12), (225, .05))))
    x += hum * .5 * (1 + .25 * np.sin(2 * np.pi * round(6.5 * D) / D * t)) * swell((1, 2), .4)
    ev = np.zeros(n)
    for at, base, k in ((2.2, 1500, 4), (9.4, 1330, 3), (14.6, 1600, 2)):
        for j in range(k):
            f = base * (1 - .035 * j)
            put(ev, glide(.30 - .02 * j, [(0, f * .72), (.22, f * 1.12), (.6, f), (1, f * .66)], [1, .55, .32, .12], .012), at + j * .36, .26 * (1 - .14 * j))
    for at, g in ((5.6, .8), (5.78, .4), (12.3, .6)):
        put(ev, clang(1.5, [172, 291, 437, 689, 1105], .32), at, g)
    horn = glide(2.4, [(0, 116), (.08, 123), (.92, 123), (1, 118)], [1, .8, .5, .28, .12])
    put(ev, horn, 6.9, .30)
    write("amb_port", x + far(ev, 2.2, 2100, .8) * 1.5, .055)

    # 雪山小镇：屋檐间的冷风、细雪沙沙、远处教堂的钟、索道的吱呀、一声渡鸦
    gust = swell((1, 2, 3, 5), .8, 1.3)
    whistle = np.zeros(n)
    for f0, w in ((410, 26), (655, 34)):
        whistle += pnoise(f0 - w, f0 + w, 6) * swell((2, 3, 5), 1.0, 2.6) * .30
    x = pnoise(70, 330) * gust + pnoise(300, 800) * .30 * gust ** 2 + whistle * gust + pnoise(4200, 9000) * .045 * swell((2, 5, 7), .8, 1.5)
    ev = np.zeros(n)
    for at in (2.2, 4.5, 6.8):
        k = T(5.2)
        bell = sum(np.sin(2 * np.pi * 294 * h * k + i) * g * np.exp(-k / tau) for i, (h, g, tau) in enumerate(((.5, .55, 2.1), (1, .8, 1.5), (1.19, .65, 1.1), (1.5, .3, .8), (2, .9, .9), (2.52, .3, .5), (3.01, .3, .4), (4.17, .18, .25))))
        put(ev, bell * np.minimum(k / .003, 1) * np.minimum((5.2 - k) / .3, 1), at, .20)
    for at, f0 in ((12.4, 610), (12.75, 575), (13.15, 560)):
        put(ev, glide(.22, [(0, f0 * .85), (.2, f0), (1, f0 * .72)], [1, .9, .8, .6, .5, .3], .08) + .5 * noise_like(r, .22), at, .28)
    put(ev, glide(1.1, [(0, 180), (.4, 212), (.7, 196), (1, 228)], [.3, .6, 1, .5, .4, .3], .02), 14.3, .05)
    write("amb_frost", x + far(ev, 2.6, 1500, .85) * 1.5, .055)


def load(name):
    with wave.open(os.path.join(OUT, name + ".wav")) as w:
        return np.frombuffer(w.readframes(w.getnframes()), "<i2") / 32768.0


def distant():
    """远处听到的枪声和爆炸：高频被空气吃掉，先到一声闷响，再是楼宇间的回声和长尾。由近处音效推出，不影响其他音效。"""
    global rng
    keep, rng = rng, np.random.default_rng(77)
    for n, hi, d, pk in (("shot_g9", 1500, 1.3, .55), ("shot_hawk", 1500, 1.6, .75), ("shot_v10", 1600, 1.2, .55), ("shot_c9", 1450, 1.25, .55), ("shot_k47", 1400, 1.6, .75),
                         ("shot_r4", 1100, 1.1, .45), ("shot_u45", 1100, 1.0, .42), ("shot_s12", 1200, 1.8, .85), ("shot_n96", 1500, 2.2, .95), ("he_explode", 900, 2.4, .95)):
        x = load(n)
        dry = filt(x, 55, hi, 1)
        out = np.zeros(int(SR * d))
        for at, g, f in ((0, 1, hi), (.085, .34, hi * .8), (.150, .26, hi * .7), (.262, .20, hi * .55), (.410, .12, hi * .45)):
            y = filt(dry, None, f, 1)
            i = int(at * SR); m = min(len(y), len(out) - i)
            out[i:i + m] += y[:m] * g
        out = reverb(out, d, .42 * d / 1.6, .55, 80, hi * .8, .03)[:len(out)]
        save(n + "_far", out, pk, .3)
    rng = keep


def wall_break():
    """墙塌：一声闷响，砖石一阵乱滚，最后几块零星落地"""
    global rng
    keep, rng = rng, np.random.default_rng(79)
    d = 1.9
    parts = [(thud(.5, 130, 46, .10, 700, .05, 1), 1.0, 0), (nz(.9, 180, 2600) * env(.9, .20, .012), .55, .02)]
    for i in range(46):
        at = .03 + rng.gamma(1.6, .22)
        k = rng.uniform(.45, 1.5)
        w = .10 / k
        parts.append((mix(w * 2, (thud(w, 300 * k, 130 * k, .02 / k, 1800 * k, .012, .8), .7, 0), (nz(w, 700 * k, 5200 * k) * env(w, .012 / k), .6, 0)),
                      rng.uniform(.15, .6) * np.exp(-at / .9), at))
    save("wall_break", reverb(sat(mix(d, *parts), 1.2), .8, .16, .25)[:int(SR * d)], .9, .3)
    rng = keep


def surfaces():
    """木板、石板和铁皮上的脚步"""
    global rng
    keep, rng = rng, np.random.default_rng(78)
    for i in range(4):
        d = .26
        f = (150, 138, 162, 145)[i]
        knock = sum(tone(d, f * k, .030 / k ** .5, .0015) * g for k, g in ((1, 1), (1.72, .55), (2.64, .30), (4.1, .14)))
        heel = thud(d, 170, 84, .024, 1300, .012, .7)
        board = nz(d, 500, 2400) * env(d, .012, .002)
        creak = sweep(d, 520 + 40 * i, 390, .06) * env(d, .035, .02) * (.10 if i % 2 else .03)
        save(f"step_wood{i + 1}", mix(d, (knock, .55, .001), (heel, .5, 0), (board, .45, .030 + .004 * i), (creak, 1, .04)), .62)
        base = (243, 228, 259, 236)[i]
        ring = sum(tone(d, base * k, t, .0008) * g for k, t, g in ((1, .055, .8), (1.51, .048, .6), (2.32, .040, .5), (3.77, .030, .32), (5.9, .020, .2), (8.3, .012, .12)))
        save(f"step_stone{i + 1}", mix(.2, (thud(.18, 210 + 9 * i, 96, .015, 1500, .008, 1), .55, 0), (nz(.1, 1400, 6000) * env(.1, .005, .0008), .5, .001),
                                      (nz(.1, 700, 3400) * env(.1, .010, .002), .42, .034 + .004 * i)), .58)
        save(f"step_metal{i + 1}", mix(d, (ring, .42, .001), (thud(d, 150, 70, .026, 2200, .010, .9), .55, 0), (nz(d, 2500, 9000) * env(d, .008, .001), .35, .002)), .66)
    rng = keep


def snow():
    """踩雪：雪粒被一层层压碎的咯吱声，先脚跟后脚掌"""
    global rng
    keep, rng = rng, np.random.default_rng(79)
    for i in range(4):
        d = .30
        out = np.zeros(int(SR * d))
        for at, dur, cnt, g in ((0, .075, 34, 1.0), (.085 + .008 * i, .11, 46, .8)):
            for _ in range(cnt):
                u = rng.beta(1.3, 1.9) * dur
                m = rng.uniform(.004, .014)
                f = rng.uniform(420, 2600)
                c = nz(m, f, f * 2.4) * env(m, m * .35, .0004) * rng.uniform(.25, 1.0) * g
                j = int((at + u) * SR)
                k = min(len(c), len(out) - j)
                out[j:j + k] += c[:k]
        squeak = sweep(.11, 880 + 70 * i, 640, .05) * env(.11, .030, .02) * (1 + .8 * np.sin(2 * np.pi * 95 * T(.11)))
        save(f"step_snow{i + 1}", mix(d, (filt(out, 160, 5200), 1.0, 0), (thud(d, 120, 62, .030, 700, .016, .6), .55, 0), (nz(d, 900, 4200) * env(d, .05, .02), .16, 0), (squeak, .07, .09)), .56)
    rng = keep


def fire():
    """燃烧瓶与燃烧弹：玻璃碎裂、轰地燃起、持续燃烧（约 1.5 秒重叠播放一次）、熄灭、灼烧"""
    global rng
    keep, rng = rng, np.random.default_rng(606)
    d = .7
    shards = np.zeros(int(SR * d))
    for _ in range(26):
        at = rng.exponential(.085); f = rng.uniform(2600, 9200); tau = rng.uniform(.006, .035)
        if at < d - .15:
            y = tone(.14, f, tau, .0004) * rng.uniform(.1, .5) + tone(.14, f * 1.47, tau * .7, .0004) * .15
            i = int(at * SR); shards[i:i + len(y)] += y
    save("glass", mix(d, (nz(.05, 2500, 13000) * env(.05, .007, .0002), 1.1, 0), (shards, .8, .002), (thud(.12, 260, 120, .016, 1800, .012, .6), .5, 0)), .8, .1)

    def crackle(d, rate):
        x = np.zeros(int(SR * d))
        for _ in range(int(rate * d)):
            i = rng.integers(0, len(x) - int(.03 * SR)); y = nz(.028, rng.uniform(900, 2600), rng.uniform(4500, 11000)) * env(.028, rng.uniform(.0015, .006), .0002)
            x[i:i + len(y)] += y * rng.pareto(2.2) * .35
        return np.clip(x, -1.6, 1.6)

    d = 1.4
    t = T(d)
    whoosh = nz(d, 60, 1500) * np.minimum(t / .09, 1) * np.exp(-t / .34) + .55 * nz(d, 30, 260) * np.minimum(t / .05, 1) * np.exp(-t / .22)
    save("fire_start", mix(d, (whoosh, 1.1, 0), (crackle(d, 26), .35, .1)), .85, .3)
    d = 2.1
    t = T(d)
    slow = np.interp(t, np.linspace(0, d, 26), rng.uniform(.55, 1.0, 26))      # 火势忽大忽小
    x = nz(d, 45, 420) * slow * 1.1 + nz(d, 400, 2300) * slow ** 2 * .22 + crackle(d, 34) * .55
    save("fire_loop", x * np.sin(np.pi * np.clip(np.minimum(t, d - t) / .6, 0, 1) / 2), .55, .01)
    d = .9
    t = T(d)
    save("fire_out", nz(d, 1400, 8500) * np.minimum(t / .02, 1) * np.exp(-t / .24) + .3 * nz(d, 200, 900) * np.exp(-t / .1), .5, .2)
    d = .3
    t = T(d)
    save("burn", nz(d, 1800, 7000) * np.minimum(t / .02, 1) * np.exp(-t / .07) + .5 * crackle(d, 40), .4, .05)
    rng = keep


def shield():
    """盾牌：子弹敲在钢板上（三种）、盾牌倒地；通讯兵的呼叫器"""
    global rng
    keep, rng = rng, np.random.default_rng(1212)
    for i in range(3):
        d = .55
        base = (612, 688, 560)[i]
        ring = sum(tone(d, base * k, t, .0004) * g for k, t, g in
                   ((1, .085, .8), (1.58, .075, .7), (2.34, .060, .75), (3.41, .045, .6), (4.87, .030, .45), (6.62, .018, .3)))
        save(f"shield_hit{i + 1}", mix(d, (ring, .5, .0005), (nz(.06, 2200, 12000) * env(.06, .004, .0001), 1.1, 0),
                                       (thud(.16, 230 - 20 * i, 95, .030, 1500, .012, .7), .8, 0)), .85)
    d = 1.15
    slab = lambda f, q: sum(tone(.6, f * k, t * q, .0006) * g for k, t, g in ((1, .10, 1), (1.47, .085, .7), (2.63, .06, .5), (4.2, .035, .3)))
    save("shield_drop", mix(d, (slab(318, 1), .7, 0), (thud(.25, 150, 55, .05, 1100, .03, 1), 1, 0), (nz(.2, 900, 6000) * env(.2, .02, .0005), .6, 0),
                            (slab(334, .8), .5, .24), (thud(.2, 160, 70, .03, 1200, .02, 1), .6, .24),
                            (slab(329, .6), .32, .40), (slab(338, .5), .22, .50), (slab(342, .4), .16, .57), (nz(.4, 700, 4200) * env(.4, .12, .05), .16, .45)), .8, .1)
    # 呼叫器：两声短促的提示音，夹着电流声，一次约 0.7 秒，呼叫期间反复放
    d = .72
    t = T(d)
    pip = lambda f, l: np.sign(np.sin(2 * np.pi * f * T(l))) * .35 * np.minimum(np.minimum(T(l) / .004, (l - T(l)) / .008), 1)
    hiss = nz(d, 900, 3600) * (.5 + .5 * (rng.random(len(t)) > .3)) * np.minimum(np.minimum(t / .02, (d - t) / .05), 1)
    save("radio_call", filt(mix(d, (pip(1480, .09), 1, .02), (pip(1480, .09), 1, .16), (pip(1110, .20), 1, .32), (hiss, .22, 0)), 420, 3400), .7)
    rng = keep


def noise_like(r, d):
    x = r.standard_normal(int(SR * d))
    return x * np.sin(np.pi * np.arange(len(x)) / len(x))


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    only = [f for f in (guns, marks, ambience, distant, wall_break, surfaces, snow, fire, carbine, shield, machine_gun) if f.__name__ in sys.argv[1:]]
    for fn in only or (guns, carbine, handling, movement, impacts, nades, events, ambience, marks, distant, wall_break, surfaces, snow, fire, shield, machine_gun):
        fn()
    files = sorted(f for f in os.listdir(OUT) if f.endswith(".wav"))
    print(len(files), "files", sum(os.path.getsize(os.path.join(OUT, f)) for f in files) // 1024, "KB")
