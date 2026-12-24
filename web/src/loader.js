// 载入：下载素材包，在浏览器里还原成引擎的 PCK，然后启动游戏。
(function () {
'use strict';
const $ = (id) => document.getElementById(id);
const CFG = window.RS_CONFIG;                    // 由 tools/web/build.py 写入：素材清单、引擎文件、版本号
const MB = (n) => (n / 1048576).toFixed(n < 1e7 ? 1 : 0);
const store = { get(k) { try { return localStorage.getItem(k); } catch (e) { return null; } }, set(k, v) { try { localStorage.setItem(k, v); } catch (e) { /* 隐私模式 */ } } };

// ---------- 取文件：网址版走网络并存进浏览器缓存，单文件版从页面里取 ----------
const inline = {};
document.querySelectorAll('script[data-pack]').forEach((s) => { inline[s.dataset.pack] = s; });

async function fromPage(f, got) {
	const s = inline[f], t = s.textContent, n = t.length, step = 4 << 20;
	const pad = t.endsWith('==') ? 2 : t.endsWith('=') ? 1 : 0, out = new Uint8Array(n / 4 * 3 - pad);
	for (let i = 0, at = 0; i < n; i += step) {
		const c = t.slice(i, i + step);
		if (Uint8Array.fromBase64) { const b = Uint8Array.fromBase64(c); out.set(b, at); at += b.length; }
		else { const b = atob(c); for (let j = 0; j < b.length; j++) out[at++] = b.charCodeAt(j); }
		got(Math.min(out.length, at));
		await new Promise((r) => setTimeout(r));
	}
	s.remove(); delete inline[f];
	return out;
}

async function fromNet(f, size, got) {
	let cache = null;
	try { cache = await caches.open('red-sand'); const r = await cache.match(f); if (r) { const b = new Uint8Array(await r.arrayBuffer()); if (b.length === size) { got(size); return b; } } } catch (e) { cache = null; }
	const out = new Uint8Array(size);
	let at = 0;
	for (let tries = 0; ; tries++) {
		try {
			const r = await fetch(CFG.root + f, at ? { headers: { Range: 'bytes=' + at + '-' } } : {});   // 断了从断点接着下
			if (!r.ok) throw new Error('服务器返回 ' + r.status);
			if (at && r.status !== 206) at = 0;
			const rd = r.body.getReader();
			for (;;) {
				const { done, value } = await rd.read();
				if (done) break;
				if (at + value.length > size) throw new Error('文件大小不对');
				out.set(value, at); at += value.length; got(at); tries = 0;
			}
			if (at === size) break;
			throw new Error('连接中断');
		} catch (e) {
			if (tries >= 5) throw new Error('下载失败（' + e.message + '），请检查网络后刷新页面重试');
			await new Promise((r) => setTimeout(r, 600 * (tries + 1)));
		}
	}
	if (cache) cache.put(f, new Response(out.slice())).catch(() => {});
	return out;
}
const get = (f, size, got) => (inline[f] ? fromPage(f, got) : fromNet(f, size, got));

async function tidy() {                          // 清掉旧版本留下的缓存
	try {
		const keep = new Set([CFG.engine.f, ...Object.values(CFG.packs).map((p) => p.f)]), c = await caches.open('red-sand');
		for (const r of await c.keys()) if (!keep.has(r.url.split('/').pop())) c.delete(r);
	} catch (e) { /* 没有缓存功能 */ }
}

// ---------- 还原 ----------
const b64 = (s) => Uint8Array.from(atob(s), (c) => c.charCodeAt(0));
class Pool {
	constructor(n) {
		const url = URL.createObjectURL(new Blob([CFG.worker], { type: 'text/javascript' })), wasm = b64(CFG.bc);
		this.wait = []; this.jobs = new Map(); this.id = 0;
		this.idle = [];
		this.all = Array.from({ length: n }, () => {
			const w = new Worker(url);
			w.onmessage = (e) => {
				const j = this.jobs.get(e.data.id); this.jobs.delete(e.data.id);
				this.idle.push(w); this.next();
				if (e.data.err) j.no(new Error(e.data.err)); else j.ok(e.data.res);
			};
			w.onerror = (e) => { for (const j of this.jobs.values()) j.no(new Error(e.message || '后台线程出错')); this.jobs.clear(); };
			w.postMessage({ wasm });
			this.idle.push(w);
			return w;
		});
	}
	run(msg) { return new Promise((ok, no) => { this.wait.push({ msg, ok, no }); this.next(); }); }
	next() {
		while (this.wait.length && this.idle.length) {
			const j = this.wait.shift(), w = this.idle.pop(), id = this.id++;
			this.jobs.set(id, j);
			w.postMessage(Object.assign({ id }, j.msg), [j.msg.data.buffer]);
		}
	}
	close() { this.all.forEach((w) => w.terminate()); }
}

async function gunzip(b, sink) {
	const rd = new Blob([b]).stream().pipeThrough(new DecompressionStream('gzip')).getReader();
	for (;;) { const { done, value } = await rd.read(); if (done) return; sink(value); }
}

async function unpack(b, pool, got) {
	const dv = new DataView(b.buffer, b.byteOffset);
	if (dv.getUint32(0, true) !== 0x31575352) throw new Error('素材包已损坏，请刷新页面重试');
	const n = dv.getUint32(4, true), meta = JSON.parse(new TextDecoder().decode(b.subarray(8, 8 + n)));
	const out = new Uint8Array(meta.size), wavs = {};
	let at = 8 + n;
	// 其余部分按顺序填进贴图之间的空隙，后面接着声音
	const spans = [];
	let last = 0;
	for (const t of meta.tex) { spans.push([out, last, t.o]); last = t.o + t.z; }
	spans.push([out, last, meta.size]);
	for (const [name, len] of meta.wav) { const w = new Uint8Array(len); wavs[name] = w.buffer; spans.push([w, 0, len]); }
	let si = 0, pos = spans[0][1];
	const rest = gunzip(b.subarray(at, at + meta.gz), (v) => {
		for (let i = 0; i < v.length;) {
			while (pos >= spans[si][2]) { si++; pos = spans[si][1]; }
			const s = spans[si], c = Math.min(v.length - i, s[2] - pos);
			s[0].set(v.subarray(i, i + c), pos); i += c; pos += c;
		}
	});
	at += meta.gz;
	await Promise.all([rest, ...meta.tex.map((t) => {
		const data = b.slice(at, at + t.n); at += t.n;
		return pool.run({ data, w: t.w, h: t.h, m: t.m, k: t.k, p: t.p }).then((r) => {
			if (r.length !== t.z) throw new Error('贴图还原后大小不对');
			out.set(r, t.o); got(t.z);
		});
	})]);
	return { pck: out, wavs };
}

// ---------- 对外：游戏里换地图时也用这一套 ----------
const RS = window.RS = {
	version: CFG.version, single: !!CFG.single, engine: null, done: {}, busy: {}, fail: {}, prog: {},
	// 一组素材包：并行下载、还原；prog 为 [已下载, 总量, 已还原, 总量]
	async bring(names, p) {
		const todo = names.filter((n) => !this.done[n]);
		const have = {};
		p[1] += todo.reduce((s, n) => s + CFG.packs[n].n, 0);
		const pool = todo.length ? new Pool(Math.max(1, Math.min(6, (navigator.hardwareConcurrency || 4) - 1))) : null;
		try {
			await Promise.all(todo.map(async (n) => {
				let was = 0;
				const b = await get(CFG.packs[n].f, CFG.packs[n].n, (v) => { p[0] += v - was; was = v; });
				p[3] += CFG.packs[n].t;
				have[n] = await unpack(b, pool, (z) => { p[2] += z; });
			}));
		} finally { if (pool) pool.close(); }
		return have;
	},
	need(map) {
		if (this.busy[map]) return;
		const names = (CFG.maps[map] || []).filter((n) => !this.done[n]);
		if (!names.length) return;
		delete this.fail[map];
		this.busy[map] = 1;
		const p = this.prog[map] = [0, 0, 0, 0];
		this.bring(names, p).then((have) => this.mount(have)).catch((e) => { this.fail[map] = e.message; }).finally(() => { delete this.busy[map]; });
	},
	// 供游戏查询："" 就绪；"!" 开头为出错；其余为进度文字
	status(map) {
		if (this.fail[map]) return '!' + this.fail[map];
		if ((CFG.maps[map] || []).every((n) => this.done[n])) return '';
		return this.text(this.prog[map] || [0, 0, 0, 0]);
	},
	packs(map) { return (CFG.maps[map] || []).join(','); },
	text(p) {
		if (p[0] < p[1] || !p[1]) return this.single ? '读取素材 ' + Math.floor(p[0] / Math.max(1, p[1]) * 100) + '%' : '下载素材 ' + MB(p[0]) + ' / ' + MB(p[1]) + ' MB';
		return '处理贴图 ' + Math.floor(p[2] / Math.max(1, p[3]) * 100) + '%';
	},
	async mount(have) {
		for (const n of Object.keys(have)) {
			this.engine.copyToFS('/packs/' + n + '.pck', have[n].pck);
			await RS_AUDIO.load(have[n].wavs);
			this.done[n] = 1;
		}
	},
	setMap(m) { store.set('rs_map', m); },

	// ---------- 鼠标锁定与全屏 ----------
	// 引擎要求隐藏鼠标时调用 lock；浏览器只允许在点击之后锁定，按 Esc 解锁后约一秒内也会拒绝，所以要重试
	want: false, lost: false, full: true, _try: 0,
	lock() {
		this.want = true; this.lost = false;
		const id = ++this._try, end = performance.now() + 2600, cv = $('canvas');
		const again = (e) => {
			if (id !== this._try || !this.want || document.pointerLockElement === cv) return;
			if (performance.now() < end) setTimeout(go, 200); else { this.want = false; this.lost = true; this.why = String(e && e.message || e || ''); }
		};
		const go = () => {
			if (id !== this._try || !this.want) return;
			if (document.pointerLockElement === cv) { full(); return; }
			let r;
			const raw = !this.plain;
			try { r = cv.requestPointerLock({ unadjustedMovement: raw }); } catch (e) { again(e); return; }
			if (r && r.then) r.then(full, (e) => { if (e.name === 'NotSupportedError' && raw) { this.plain = true; go(); } else again(e); });
			else setTimeout(again, 300);
		};
		// 进全屏会用掉这次点击，之后就锁不住鼠标了，所以先锁鼠标再全屏
		const full = () => { if (this.full && this.want) this.enterFull(); };
		go();
	},
	unlock() { this.want = false; this._try++; if (document.pointerLockElement) document.exitPointerLock(); },
	async enterFull() {
		const el = document.documentElement;
		if (!document.fullscreenElement && el.requestFullscreen) { try { await el.requestFullscreen({ navigationUI: 'hide' }); } catch (e) { /* 没有点击，等下次 */ } }
		// 全屏时把 Esc、Ctrl+W 等组合键交给游戏
		if (document.fullscreenElement && navigator.keyboard && navigator.keyboard.lock) { try { await navigator.keyboard.lock(); } catch (e) { /* 不支持 */ } }
	},
	setFull(on) {
		this.full = on;
		if (!on && document.fullscreenElement) document.exitFullscreen();
	},
	// 从邀请链接打开时，取出其中的邀请码（只取一次）
	invited() { const m = location.hash.match(/j=([\w-]+)/); if (!m) return ''; history.replaceState(null, '', location.pathname + location.search); return m[1]; },
	hasInvite() { return /j=[\w-]{60,}/.test(location.hash); },
	takeLost() { const l = this.lost; this.lost = false; return l; },
	takePaste() { const t = this.pasted || ''; this.pasted = ''; return t; },
	setPlaying(on) { this.playing = on; },
	copy(t) { const f = () => { const a = document.createElement('textarea'); a.value = t; document.body.appendChild(a); a.select(); document.execCommand('copy'); a.remove(); }; if (navigator.clipboard) navigator.clipboard.writeText(t).catch(f); else f(); },
	hide() { store.set('rs_ran', '1'); const l = $('load'); if (l) { l.classList.add('gone'); setTimeout(() => l.remove(), 700); } },
	die(msg) {
		if (!$('load')) document.body.appendChild(this.cover);
		$('load').classList.remove('gone'); $('load').classList.add('err');
		$('msg').textContent = msg;
	},
};

function unfit() {
	if (!window.WebAssembly || !window.DecompressionStream || !window.OffscreenCanvas || !window.Worker) return '浏览器版本太旧，请用最新版的 Chrome 或 Edge 打开';
	const gl = document.createElement('canvas').getContext('webgl2');
	if (!gl) return '这个浏览器没有开启 WebGL 2（硬件加速）。请在浏览器设置里打开“使用图形加速”，或换用最新版的 Chrome / Edge';
	if (!gl.getExtension('WEBGL_compressed_texture_s3tc')) return '这台设备的显卡不支持游戏所用的贴图格式。网页版面向电脑浏览器，手机和平板无法运行';
	const x = gl.getExtension('WEBGL_lose_context'); if (x) x.loseContext();
	return '';
}

async function boot() {
	const cover = RS.cover = $('load');
	const bad = unfit();
	if (bad) { RS.die(bad); return; }
	const q = new URLSearchParams(location.search);
	let map = q.get('map') || store.get('rs_map');
	if (!CFG.maps[map]) map = Object.keys(CFG.maps).includes('town') ? 'town' : Object.keys(CFG.maps)[0];
	const p = [0, CFG.engine.n, 0, 0];
	const bar = $('bar'), msg = $('msg');
	const tick = setInterval(() => {
		if (!$('load') || cover.classList.contains('err')) { clearInterval(tick); return; }
		bar.style.transform = 'scaleX(' + (0.7 * p[0] / p[1] + 0.27 * (p[3] && p[0] >= p[1] ? p[2] / p[3] : 0)) + ')';
		msg.textContent = p[0] >= p[1] && p[2] >= p[3] && p[3] ? (store.get('rs_ran') ? '启动引擎' : '准备画面，第一次会久一点，请稍等') : RS.text(p);
	}, 100);
	RS_AUDIO.create();
	const real = window.fetch.bind(window);
	let was = 0;
	const wasm = get(CFG.engine.f, CFG.engine.n, (v) => { p[0] += v - was; was = v; });
	// 引擎只会按文件名去取 wasm：把已经拿到的数据给它
	window.fetch = (u, o) => (u === 'red-sand.wasm' ? wasm.then((b) => new Response(new Blob([b]).stream().pipeThrough(new DecompressionStream('gzip')), { headers: { 'content-type': 'application/wasm' } })) : real(u, o));
	const args = ['--main-pack', '/packs/base.pck', '--audio-driver', 'Dummy', ...(q.get('eargs') || '').split(' ').filter(Boolean), '--'].concat((q.get('args') || '').split(' ').filter(Boolean), ['webmap=' + map]);
	const engine = RS.engine = new Engine({ args, canvas: $('canvas'), canvasResizePolicy: 2, executable: 'red-sand', focusCanvas: true, persistentPaths: ['/userfs'], unloadAfterInit: true, onExit() { RS.exit(); } });
	const [have] = await Promise.all([RS.bring(['base', ...CFG.maps[map]], p), engine.init('red-sand')]);
	window.fetch = real;
	await RS.mount(have);
	bar.style.transform = 'scaleX(1)';
	await new Promise((r) => setTimeout(r, 60));
	await engine.start({});
	tidy();
}
RS.exit = () => { if (document.exitPointerLock) document.exitPointerLock(); location.reload(); };
document.addEventListener('pointerlockchange', () => { if (!document.pointerLockElement && RS.want) { RS.want = false; RS.lost = true; } });
// 引擎自己的粘贴要等剪贴板异步返回，第一次总是贴出旧内容：按键不交给引擎，改用浏览器的粘贴事件
window.addEventListener('keydown', (e) => { if ((e.ctrlKey || e.metaKey) && e.code === 'KeyV' && !document.pointerLockElement) e.stopImmediatePropagation(); }, true);
window.addEventListener('paste', (e) => { if (!RS.engine) return; RS.pasted = e.clipboardData.getData('text'); e.preventDefault(); e.stopImmediatePropagation(); }, true);
window.addEventListener('contextmenu', (e) => e.preventDefault());
window.addEventListener('beforeunload', (e) => { if (RS.playing) { e.preventDefault(); e.returnValue = ''; } });
boot().catch((e) => { console.error(e); RS.die(e.message || String(e)); });
})();
