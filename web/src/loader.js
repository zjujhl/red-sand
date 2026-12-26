// 载入：下载素材包，在浏览器里还原成引擎的 PCK，然后启动游戏。
(function () {
'use strict';
const $ = (id) => document.getElementById(id);
const CFG = window.RS_CONFIG;                    // 由 tools/web/build.py 写入：素材清单、引擎文件、版本号
const MB = (n) => (n / 1048576).toFixed(n < 1e7 ? 1 : 0);
const store = { get(k) { try { return localStorage.getItem(k); } catch (e) { return null; } }, set(k, v) { try { localStorage.setItem(k, v); } catch (e) { /* 隐私模式 */ } } };

// ---------- 最近的错误，放进体检报告 ----------
const errs = [];
const note = (t) => { t = String(t).replace(/\s+/g, ' ').slice(0, 180); if (t && !errs.includes(t)) { errs.push(t); if (errs.length > 6) errs.shift(); } };
window.addEventListener('error', (e) => note(e.message));
window.addEventListener('unhandledrejection', (e) => note(e.reason && e.reason.message || e.reason));
const cerr = console.error.bind(console);
console.error = (...a) => { note(a.join(' ')); cerr(...a); };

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

const STALL = 20000;                             // 这么久没有收到任何数据，就断开重连
const gentle = () => window.RS_RTC && RS_RTC.links.size;     // 正在联机：后台下载限到每秒 400 KB，别挤占对局的网络
async function fromNet(f, size, got, back) {
	let cache = null;
	try { cache = await caches.open('red-sand'); const r = await cache.match(f); if (r) { const b = new Uint8Array(await r.arrayBuffer()); if (b.length === size) { got(size); return b; } } } catch (e) { /* 没有缓存功能 */ }
	const out = new Uint8Array(size);
	let at = 0;
	for (let tries = 0; ; tries++) {
		const ctl = new AbortController();
		let t = 0;
		const alive = () => { clearTimeout(t); t = setTimeout(() => ctl.abort(), STALL); };
		alive();
		try {
			const r = await fetch(CFG.root + f, { signal: ctl.signal, headers: at ? { Range: 'bytes=' + at + '-' } : {} });   // 断了从断点接着下
			if (r.status === 404 || r.status === 410) throw Object.assign(new Error('游戏已经更新到新版本，请刷新页面（按 F5）'), { stale: true });
			if (!r.ok) throw new Error('服务器返回 ' + r.status);
			if (at && r.status !== 206) at = 0;
			const rd = r.body.getReader();
			for (;;) {
				const { done, value } = await rd.read();
				if (done) break;
				if (at + value.length > size) { at = 0; throw new Error('文件大小不对'); }
				out.set(value, at); at += value.length; got(at); tries = 0; if (!back) RS.slow = ''; alive();
				if (back && gentle()) await new Promise((r) => setTimeout(r, value.length / 400));
			}
			if (at === size) break;
			throw new Error('连接中断');
		} catch (e) {
			if (e.stale) throw e;
			const why = ctl.signal.aborted ? '网络长时间没有数据' : e.message;
			if (tries >= 5) throw new Error('下载失败（' + why + '）。请检查网络后重试，已经下载的部分不会白费');
			if (!back) RS.slow = '网络不稳，正在重新连接…';
			await new Promise((r) => setTimeout(r, 600 * (tries + 1)));
		} finally { clearTimeout(t); }
	}
	if (cache) cache.put(f, new Response(out.slice())).catch(() => {});
	return out;
}
const forget = async (f) => { try { await (await caches.open('red-sand')).delete(f); } catch (e) { /* 没有缓存功能 */ } };
const get = (f, size, got, back) => (inline[f] ? fromPage(f, got) : fromNet(f, size, got, back));

async function tidy() {                          // 清掉旧版本留下的缓存
	try {
		const keep = new Set([CFG.engine.f, ...Object.values(CFG.packs).flatMap((p) => p.x ? [p.f, p.x.f] : [p.f])]), c = await caches.open('red-sand');
		for (const r of await c.keys()) if (!keep.has(r.url.split('/').pop())) c.delete(r);
	} catch (e) { /* 没有缓存功能 */ }
}

// ---------- 还原 ----------
const b64 = (s) => Uint8Array.from(atob(s), (c) => c.charCodeAt(0));
class Pool {
	constructor(n) {
		const url = URL.createObjectURL(new Blob([CFG.worker], { type: 'text/javascript' })), wasm = b64(CFG.bc), lz = b64(CFG.lz);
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
			w.postMessage({ wasm, lz });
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

// tail：末尾多留一段，给每版都变的那部分
async function unpack(b, pool, got, tail) {
	const dv = new DataView(b.buffer, b.byteOffset);
	if (dv.getUint32(0, true) !== 0x31575352) throw new Error('素材包已损坏，请刷新页面重试');
	const n = dv.getUint32(4, true), meta = JSON.parse(new TextDecoder().decode(b.subarray(8, 8 + n)));
	const out = new Uint8Array(meta.size + (tail || 0)), wavs = {};
	let at = 8 + n;
	// 其余部分按顺序填进贴图之间的空隙
	const rest = pool.run({ data: b.slice(at, at + meta.lz), raw: meta.raw }).then((v) => {
		let last = 0, i = 0;
		for (const t of [...meta.tex, { o: meta.size, z: 0 }]) { out.set(v.subarray(i, i + t.o - last), last); i += t.o - last; last = t.o + t.z; }
		if (i !== v.length) throw new Error('素材包已损坏，请刷新页面重试');
	});
	at += meta.lz;
	await Promise.all([rest, ...meta.tex.map((t) => {
		const data = b.slice(at, at + t.n); at += t.n;
		return pool.run({ data, w: t.w, h: t.h, m: t.m, k: t.k, p: t.p }).then((r) => {
			if (r.length !== t.z) throw new Error('贴图还原后大小不对');
			out.set(r, t.o); got(t.z);
		});
	})]);
	for (const [name, len] of meta.wav) { wavs[name] = b.slice(at, at + len).buffer; at += len; }
	return { pck: out, wavs };
}

// ---------- 对外：游戏里换地图时也用这一套 ----------
const RS = window.RS = {
	version: CFG.version, single: !!CFG.single, engine: null, done: {}, fail: {}, slow: '', times: {},
	// 每个素材包的进度：[已下载, 总量, 已还原, 总量]；正在进行的任务，几张地图共用的包只做一次
	prog: {}, job: {}, _pool: null, _using: 0, fresh: [], _late: null, _calm: false,
	bring(names) { return Promise.all(names.filter((n) => !this.done[n]).map((n) => this.job[n] || (this.job[n] = this.one(n).finally(() => { delete this.job[n]; })))); },
	pool() { return this._pool = this._pool || new Pool(Math.max(1, Math.min(6, (navigator.hardwareConcurrency || 4) - 1))); },
	free() { if (!--this._using) { this._pool.close(); this._pool = null; } },
	async one(n) {
		const c = CFG.packs[n], x = c.x, back = n.startsWith('hi-'), p = this.prog[n] = [0, c.n + (x ? x.n : 0), 0, c.t], got = [0, 0];
		const load = (k, d) => get(d.f, d.n, (v) => { got[k] = v; p[0] = got[0] + got[1]; }, back);
		if (!back) this._using++;
		const pool = back ? new Pool(1) : this.pool();        // 后台的只用一个线程，不跟游戏抢处理器
		try {
			let have;
			for (let again = 0; ; again++) {
				const [a, b] = await Promise.all([load(0, c), x ? load(1, x) : null]);
				p[2] = 0;
				try {
					have = await unpack(a, pool, (z) => { p[2] += z; }, x ? x.t : 0);
					if (x) {                             // 文件头和末尾一段来自另一个小文件
						const m = (await unpack(b, pool, () => {})).pck;
						have.pck.set(m.subarray(0, m.length - x.t)); have.pck.set(m.subarray(m.length - x.t), have.pck.length - x.t);
					}
					break;
				} catch (e) {                            // 多半是浏览器缓存坏了：删掉重下一次
					if (again || this.single) throw e;
					await forget(c.f); if (x) await forget(x.f);
				}
			}
			await this.ready;
			this.engine.copyToFS('/packs/' + n + '.pck', have.pck);
			have.pck = null;
			await RS_AUDIO.load(have.wavs);
			this.done[n] = 1;
			if (c.up) this.fresh.push(n);
		} finally { if (back) pool.close(); else this.free(); }
	},
	// 进了游戏以后，把先放了小图的贴图换成原尺寸的：一包一包下，断了就算了，下次打开接着来
	later() {
		if (this._late || !this._calm) return;
		const n = Object.keys(this.done).flatMap((g) => CFG.later[g] || []).find((x) => !this.done[x] && !this.fail[x]);
		if (!n) return;
		this._late = this.bring([n]).catch((e) => { this.fail[n] = e.message; }).then(() => { this._late = null; setTimeout(() => this.later(), 50); });
	},
	// 游戏来取刚到的一包：'包名;素材,文件;素材,文件…'
	takeFresh() { const n = this.fresh.shift(); return n ? n + ';' + CFG.packs[n].up.map((x) => x.join(',')).join(';') : ''; },
	need(map) {
		const names = (CFG.maps[map] || []).filter((n) => !this.done[n] && !this.job[n]);
		if (!names.length) return;
		delete this.fail[map];
		this.bring(CFG.maps[map]).then(() => this.later()).catch((e) => { this.fail[map] = e.message; note(e.message); });
	},
	// 供游戏查询："" 就绪；"!" 开头为出错；其余为进度文字
	status(map) {
		const l = (CFG.maps[map] || []).filter((n) => !this.done[n]);
		if (!l.length) return '';
		if (this.fail[map]) return '!' + this.fail[map];
		return this.text(this.sum(l));
	},
	packs(map) { return (CFG.maps[map] || []).join(','); },
	sum(names) { return names.map((n) => this.prog[n] || [0, 0, 0, 0]).reduce((a, b) => a.map((v, i) => v + b[i]), [0, 0, 0, 0]); },
	text(p) {
		if (p[0] < p[1] || !p[1]) return (this.single ? '读取素材 ' + Math.floor(p[0] / Math.max(1, p[1]) * 100) + '%' : '下载素材 ' + MB(p[0]) + ' / ' + MB(p[1]) + ' MB') + (this.slow ? '　' + this.slow : '');
		return '处理贴图 ' + Math.floor(p[2] / Math.max(1, p[3]) * 100) + '%';
	},
	// 体检报告里网页独有的部分；不含地址、名字
	diag() {
		const u = navigator.userAgentData, b = u && u.brands && u.brands.find((x) => /Chrome|Edge|Opera/.test(x.brand)) || null, t = this.times, s = (v) => v === undefined ? '?' : (v / 1000).toFixed(1);
		const m = performance.memory, l = ['浏览器 ' + (b ? b.brand + ' ' + b.version + '（' + u.platform + '）' : navigator.userAgent.slice(0, 160)) + (this.single ? '   单文件版' : ''),
			'显卡 ' + (this.gpu || '未知'),
			`载入：下载并还原 ${s(t.packs)} 秒   启动引擎 ${s(t.start - t.packs)} 秒   准备画面 ${s(t.ready - t.start)} 秒   ${t.cached ? '来自缓存' : '首次下载'}`,
			`设备内存 ${navigator.deviceMemory || '?'} GB 以上   网页占用 ${m ? Math.round(m.usedJSHeapSize / 1048576) + ' / ' + Math.round(m.jsHeapSizeLimit / 1048576) + ' MB' : '未知'}   像素比 ${devicePixelRatio}`];
		const hi = Object.keys(this.done).flatMap((g) => CFG.later[g] || []); if (hi.length) l.push(`后台素材：到了 ${hi.filter((x) => this.done[x]).length} / ${hi.length} 包` + (hi.some((x) => this.fail[x]) ? '，有的没下成' : ''));
		const r = window.RS_RTC && RS_RTC.info(); if (r) l.push('联机：' + r);
		for (const e of errs) l.push('错误 ' + e);
		return l.join('\n');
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
	reload() { if (!this.playing) location.reload(); },
	copy(t) { const f = () => { const a = document.createElement('textarea'); a.value = t; document.body.appendChild(a); a.select(); document.execCommand('copy'); a.remove(); }; if (navigator.clipboard) navigator.clipboard.writeText(t).catch(f); else f(); },
	hide() { store.set('rs_ran', '1'); this.times.ready = performance.now() - this.times.t0; const l = $('load'); if (l) { l.classList.add('gone'); setTimeout(() => l.remove(), 700); } },
	die(msg) {
		if (!$('load')) document.body.appendChild(this.cover);
		$('load').classList.remove('gone'); $('load').classList.add('err');
		$('msg').textContent = msg;
		this.ask([['重新载入', () => location.reload(), true]]);
	},
	ask(l) { const b = $('ask'); b.textContent = ''; for (const [t, f, main] of l) { const e = document.createElement('button'); e.textContent = t; if (main) e.className = 'main'; e.onclick = () => f(e); b.appendChild(e); } },
};

// 手机、平板和微信自带的浏览器：先说明，不浪费流量
function wrong() {
	const ua = navigator.userAgent, mq = (q) => window.matchMedia(q).matches;
	const phone = (navigator.userAgentData && navigator.userAgentData.mobile) || /Android|iPhone|iPad|iPod|Mobile|HarmonyOS/i.test(ua) || (navigator.maxTouchPoints > 1 && !mq('(any-pointer: fine)'));
	if (phone) return '这个游戏要用键盘和鼠标玩，目前不支持手机和平板。请把链接发到电脑上，用 Chrome 或 Edge 打开。';
	if (/MicroMessenger|QQBrowser\/|QQ\//i.test(ua)) return '建议复制链接，用 Chrome 或 Edge 打开。聊天软件自带的浏览器可能锁不住鼠标，或者画面不正常。';
	return '';
}
const consent = (msg) => new Promise((go) => {
	const link = location.href, l = $('load');
	l.classList.add('err'); $('msg').textContent = msg;
	RS.ask([['复制链接', (b) => { RS.copy(link); b.textContent = '已复制'; }, true], ['仍要在这里打开', () => { l.classList.remove('err'); RS.ask([]); go(); }]]);
});

function unfit() {
	if (!window.WebAssembly || !window.OffscreenCanvas || !window.Worker) return '浏览器版本太旧，请用最新版的 Chrome 或 Edge 打开';
	const gl = document.createElement('canvas').getContext('webgl2');
	if (!gl) return '这个浏览器没有开启 WebGL 2（硬件加速）。请在浏览器设置里打开“使用图形加速”，或换用最新版的 Chrome / Edge';
	const info = gl.getExtension('WEBGL_debug_renderer_info');
	RS.gpu = info ? gl.getParameter(info.UNMASKED_RENDERER_WEBGL) : gl.getParameter(gl.RENDERER);
	if (!gl.getExtension('WEBGL_compressed_texture_s3tc')) return '这台设备的显卡不支持游戏所用的贴图格式。网页版面向电脑浏览器，手机和平板无法运行';
	const x = gl.getExtension('WEBGL_lose_context'); if (x) x.loseContext();
	return '';
}

// 从邀请链接打开：不等游戏下载完，马上给出回应码。之后引擎用同一个邀请码接手这条连接
function invited(load) {
	const m = location.hash.match(/j=([\w-]{60,})/), box = $('inv');
	if (!m || !window.RS_RTC || !window.RTCPeerConnection) return;
	const [head, row, tip] = box.children, [code, copy] = row.children;
	const say = (h, t, c) => { if (head.textContent !== h) { head.textContent = h; box.className = c || ''; } if (tip.textContent !== t) tip.textContent = t; };
	const bad = RS_RTC.ahead(m[1], load);
	box.hidden = false;
	if (bad) { say('这张邀请用不了', bad, 'bad'); row.hidden = true; row.style.display = 'none'; return; }
	copy.onclick = () => { RS.copy(code.value); RS_RTC.copied = true; copy.textContent = '已复制'; };
	code.onfocus = () => code.select();
	const t = setInterval(() => {
		const l = RS_RTC.last;
		if (!$('load') || !RS_RTC.early) { clearInterval(t); return; }
		if (RS_RTC.err) say('没能生成回应码', RS_RTC.err, 'bad');
		else if (l && l.open && !l.dead) say('已经和房主连上了', '游戏下载完会自动进入房间，请不要关闭或刷新这个网页。', 'on');
		else if (l && l.dead) say('和房主的连接断开了', '请让房主重新发一张邀请。游戏会继续下载，下次打开就快了。', 'bad');
		else if (!RS_RTC.code) say('你收到了朋友的邀请', '正在生成回应码…');
		else {
			if (!code.value) { code.value = RS_RTC.code; copy.disabled = false; }
			say('先把这段回应码发回给房主', RS_RTC.copied ? '用微信、QQ 等发给房主，他填入后就会连上。游戏在继续下载，不用等它；请不要关闭或刷新这个网页。' : '不用等游戏下载完。请不要关闭或刷新这个网页，否则要重新邀请。');
		}
	}, 100);
}

async function boot() {
	const cover = RS.cover = $('load');
	const ask = CFG.single ? '' : wrong();
	if (ask) await consent(ask);
	const bad = unfit();
	if (bad) { RS.die(bad); return; }
	const q = new URLSearchParams(location.search);
	let map = q.get('map') || store.get('rs_map');
	if (!CFG.maps[map]) map = Object.keys(CFG.maps).includes('town') ? 'town' : Object.keys(CFG.maps)[0];
	const names = ['base', ...CFG.maps[map]], t0 = RS.times.t0 = performance.now();
	const eng = RS.prog.engine = [0, CFG.engine.n, 0, 0];
	const bar = $('bar'), msg = $('msg');
	const tick = setInterval(() => {
		if (!$('load') || cover.classList.contains('err')) { clearInterval(tick); return; }
		const p = RS.sum(['engine', ...names]);
		bar.style.transform = 'scaleX(' + (0.7 * p[0] / Math.max(1, p[1]) + 0.27 * (p[3] ? p[2] / p[3] : 0)) + ')';
		msg.textContent = p[0] >= p[1] && p[2] >= p[3] && p[3] ? (store.get('rs_ran') ? '启动引擎' : '准备画面，第一次会久一点，请稍等') : RS.text(p);
	}, 100);
	invited(() => { const p = RS.sum(['engine', ...names]); return Math.floor(90 * p[0] / Math.max(1, p[1])); });
	try { RS.times.cached = !!(await (await caches.open('red-sand')).match(CFG.packs.base.f)); } catch (e) { /* 没有缓存功能 */ }
	RS_AUDIO.create();
	const real = window.fetch.bind(window);
	const wasm = get(CFG.engine.f, CFG.engine.n, (v) => { eng[0] = v; }).then(async (b) => {
		RS._using++;
		try { return await RS.pool().run({ data: b, raw: CFG.engine.raw }); }
		catch (e) { await forget(CFG.engine.f); throw new Error('引擎文件不完整，请重新载入'); }
		finally { RS.free(); }
	});
	wasm.catch(() => 0);
	// 引擎只会按文件名去取 wasm：把已经拿到的数据给它
	window.fetch = (u, o) => (u === 'red-sand.wasm' ? wasm.then((b) => new Response(new Blob([b]), { headers: { 'content-type': 'application/wasm' } })) : real(u, o));
	const args = ['--main-pack', '/packs/base.pck', '--audio-driver', 'Dummy', ...(q.get('eargs') || '').split(' ').filter(Boolean), '--'].concat((q.get('args') || '').split(' ').filter(Boolean), ['webmap=' + map]);
	const engine = RS.engine = new Engine({ args, canvas: $('canvas'), canvasResizePolicy: 2, executable: 'red-sand', focusCanvas: true, persistentPaths: ['/userfs'], unloadAfterInit: true, onExit() { RS.exit(); } });
	RS.ready = engine.init('red-sand');
	await Promise.all([RS.ready, RS.bring(names)]);
	window.fetch = real;
	RS.times.packs = performance.now() - t0;
	bar.style.transform = 'scaleX(1)';
	await new Promise((r) => setTimeout(r, 60));
	await engine.start({});
	RS.times.start = performance.now() - t0;
	tidy();
	RS._calm = true;
	RS.later();
}
RS.exit = () => { if (document.exitPointerLock) document.exitPointerLock(); location.reload(); };
document.addEventListener('pointerlockchange', () => { if (!document.pointerLockElement && RS.want) { RS.want = false; RS.lost = true; } });
// 引擎自己的粘贴要等剪贴板异步返回，第一次总是贴出旧内容：按键不交给引擎，改用浏览器的粘贴事件
window.addEventListener('keydown', (e) => { if ((e.ctrlKey || e.metaKey) && e.code === 'KeyV' && !document.pointerLockElement) e.stopImmediatePropagation(); }, true);
window.addEventListener('paste', (e) => { if (!RS.engine) return; RS.pasted = e.clipboardData.getData('text'); e.preventDefault(); e.stopImmediatePropagation(); }, true);
window.addEventListener('contextmenu', (e) => e.preventDefault());
// 对局中、房间里、正等着朋友连进来时，刷新或关闭前先问一声
window.addEventListener('beforeunload', (e) => { if (RS.playing || (window.RS_RTC && RS_RTC.links.size)) { e.preventDefault(); e.returnValue = ''; } });
boot().catch((e) => { console.error(e); RS.die(e.message || String(e)); });
})();
