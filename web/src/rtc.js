// 网页联机：没有服务器，两台浏览器靠互相发送一次“邀请码 / 回应码”直接连上（WebRTC）。
(function () {
'use strict';
const STUN = ['stun:stun.miwifi.com:3478', 'stun:stun.qq.com:3478', 'stun:stun.cloudflare.com:3478', 'stun:stun.l.google.com:19302'];
const PART = 16000;
const REPUNCH = 5000;        // 没连上之前，每隔这么久重新试一次对方的全部地址
const LOADING = 60000;       // 朋友还在下载游戏时，断线这么久才放弃
const WAITING = 12;          // 房主最多同时等着这么多张邀请

// ---------- 连接信息 <-> 短码 ----------
const te = new TextEncoder(), td = new TextDecoder();
const sum = (b, n) => { let a = 1, c = 0; for (let i = 0; i < n; i++) { a = (a + b[i]) % 251; c = (c + a) % 251; } return [a, c]; };

const VER = () => String(RS.version || '0.0.0').split('.').map((x) => parseInt(x, 10) & 255).concat(0, 0, 0).slice(0, 3);

// 格式 2：[2][是否回应 + 网络类型 * 2][编号 4][版本 3]…；格式 1 是 0.7.0 用的，没有版本号
function encode(sdp, answer, id, net) {
	const one = (r) => (sdp.match(r) || [])[1] || '';
	const out = [2, (answer ? 1 : 0) | (net || 0) << 1, id >>> 24 & 255, id >>> 16 & 255, id >>> 8 & 255, id & 255, ...VER()];
	for (const s of [one(/a=ice-ufrag:(\S+)/), one(/a=ice-pwd:(\S+)/)]) { const b = te.encode(s); out.push(b.length, ...b); }
	out.push(...one(/a=fingerprint:sha-256 (\S+)/i).split(':').map((x) => parseInt(x, 16)));
	const cands = [], seen = new Set();
	for (const m of sdp.matchAll(/a=candidate:\S+ 1 udp \d+ (\S+) (\d+) typ (host|srflx)/gi)) {
		const [, ip, port, typ] = m, k = ip + port;
		if (seen.has(k)) continue;
		seen.add(k);
		let kind, b;
		if (/^[0-9a-f-]{36}\.local$/i.test(ip)) { kind = 2; b = ip.slice(0, 36).replace(/-/g, '').match(/../g).map((x) => parseInt(x, 16)); }
		else if (ip.includes(':')) {
			kind = 1;
			const [h, t] = ip.split('::'), hs = h ? h.split(':') : [], ts = t ? t.split(':') : [];
			const w = t === undefined ? hs : [...hs, ...Array(8 - hs.length - ts.length).fill('0'), ...ts];
			b = w.flatMap((x) => { const v = parseInt(x || '0', 16); return [v >> 8, v & 255]; });
		} else { kind = 0; b = ip.split('.').map(Number); }
		cands.push([typ === 'srflx' ? 0 : 1, [kind | (typ === 'srflx' ? 4 : 0), ...b, port >> 8, port & 255]]);
	}
	cands.sort((a, b) => a[0] - b[0]);
	const use = cands.slice(0, 8);
	out.push(use.length);
	for (const c of use) out.push(...c[1]);
	out.push(...sum(out, out.length));
	return btoa(String.fromCharCode(...out)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function decode(text) {
	const m = String(text).replace(/\s+/g, '').match(/(?:[#&?]j=)?([A-Za-z0-9_-]{60,})$/);
	if (!m) return null;
	let b;
	try { b = Uint8Array.from(atob(m[1].replace(/-/g, '+').replace(/_/g, '/')), (c) => c.charCodeAt(0)); } catch (e) { return null; }
	const s = sum(b, b.length - 2);
	if (s[0] !== b[b.length - 2] || s[1] !== b[b.length - 1]) return null;
	if (b[0] === 1) return { ver: '0.7.0', answer: b[1] === 1 };
	if (b[0] !== 2) return { ver: '更新的版本', answer: false };
	let at = 9;
	const ver = Array.from(b.subarray(6, 9)).join('.');
	const str = () => { const n = b[at++]; at += n; return td.decode(b.subarray(at - n, at)); };
	const hex = (x) => x.toString(16).padStart(2, '0');
	const ufrag = str(), pwd = str(), fp = Array.from(b.subarray(at, at += 32), hex).join(':').toUpperCase(), n = b[at++], c = [];
	for (let i = 0; i < n; i++) {
		const k = b[at++], kind = k & 3, len = kind === 0 ? 4 : 16, a = Array.from(b.subarray(at, at += len));
		const port = b[at++] << 8 | b[at++];
		let ip;
		if (kind === 0) ip = a.join('.');
		else if (kind === 1) ip = Array.from({ length: 8 }, (_, j) => (a[j * 2] << 8 | a[j * 2 + 1]).toString(16)).join(':');
		else ip = a.map(hex).join('').replace(/^(.{8})(.{4})(.{4})(.{4})(.{12})$/, '$1-$2-$3-$4-$5') + '.local';
		c.push((k & 4) ? `a=candidate:${i + 1} 1 udp ${1686052607 - i} ${ip} ${port} typ srflx raddr 0.0.0.0 rport 0` : `a=candidate:${i + 1} 1 udp ${2122260223 - i} ${ip} ${port} typ host`);
	}
	const answer = !!(b[1] & 1);
	return { answer, ver, net: b[1] >> 1 & 3, cands: c.map((x) => x.slice(2)), id: (b[2] << 24 | b[3] << 16 | b[4] << 8 | b[5]) >>> 0, sdp: ['v=0', 'o=- 1 1 IN IP4 127.0.0.1', 's=-', 't=0 0', 'a=group:BUNDLE 0', 'a=msid-semantic: WMS', 'm=application 9 UDP/DTLS/SCTP webrtc-datachannel', 'c=IN IP4 0.0.0.0', ...c,
		'a=ice-ufrag:' + ufrag, 'a=ice-pwd:' + pwd, 'a=ice-options:trickle', 'a=fingerprint:sha-256 ' + fp, 'a=setup:' + (answer ? 'active' : 'actpass'), 'a=mid:0', 'a=sctp-port:5000', 'a=max-message-size:262144', ''].join('\r\n') };
}

const old = (v, who) => { const n = (x) => x.split('.').reduce((a, b) => a * 256 + (parseInt(b, 10) || 0), 0); return `版本不一致：${who}是 ${v}，你是 ${RS.version}。请${v === '更新的版本' || n(v) > n(RS.version) ? '你' : who}刷新网页（按 F5）更新后，再重新邀请`; };

// 本机网络的类型：0 普通；1 查不到公网地址；2 对不同的服务器用不同的端口（对称型）
function kind(sdp) {
	const by = {};
	for (const [, ip, port, ra, rp] of sdp.matchAll(/a=candidate:\S+ 1 udp \d+ ([\d.]+) (\d+) typ srflx raddr (\S+) rport (\d+)/gi)) (by[ip + ra + rp] = by[ip + ra + rp] || new Set()).add(port);
	const l = Object.values(by), hosts = Math.max(1, (sdp.match(/typ host/g) || []).length);   // 本机地址被浏览器隐去时，几块网卡会混在一起
	return l.length ? (l.some((x) => x.size > hosts) ? 2 : 0) : (/typ srflx/.test(sdp) ? 0 : 1);
}

// ---------- 一条连接 ----------
class Link {
	constructor(rtc, id) {
		this.rtc = rtc; this.id = id; this.open = false; this.dead = false; this.rtt = 0; this.limit = 12000; this.quiet = 0; this.part = [];
		this.ready = false; this.pct = 0;       // 对方（房主看朋友）或自己的游戏载入好了没有
		this.pc = new RTCPeerConnection({ iceServers: [{ urls: rtc.stun }] });
		this.main = this.pc.createDataChannel('m', { negotiated: true, id: 0, ordered: true });
		this.fast = this.pc.createDataChannel('f', { negotiated: true, id: 1, ordered: false, maxRetransmits: 0 });
		this.main.binaryType = this.fast.binaryType = 'arraybuffer';
		const up = () => { if (!this.open && this.main.readyState === 'open' && this.fast.readyState === 'open') { this.open = true; this.took = ((performance.now() - (this.t0 || 0)) / 1000).toFixed(1); if (id === 1) rtc.ev.push('c1'); } };
		this.main.onopen = this.fast.onopen = up;
		this.main.onclose = () => this.gone();
		// 只收二进制；一条消息拼起来不能无限长（房主只会收到很短的请求，加入者会收到整局现状）
		const most = id === 1 ? 16 << 20 : 64 << 10;
		let sum = 0;
		this.main.onmessage = (e) => {
			if (!(e.data instanceof ArrayBuffer) || !e.data.byteLength) return;
			const b = new Uint8Array(e.data);
			if (b[0] === 2) {                    // 朋友的载入进度；满 100 才算进来，之前不惊动游戏
				if (id === 1 || this.ready) return;
				this.pct = Math.min(100, b[1] || 0);
				if (this.pct === 100) { this.ready = true; rtc.ev.push('c' + id); }
				return;
			}
			if (id !== 1 && !this.ready) return;
			sum += b.length;
			if (sum > most) { this.gone(); return; }
			this.part.push(b.subarray(1));
			if (b[0]) return;
			rtc.push(id, this.part); this.part = []; sum = 0;
		};
		this.fast.onmessage = (e) => { if (e.data instanceof ArrayBuffer) rtc.push(id, [new Uint8Array(e.data)]); };
		this.pc.oniceconnectionstatechange = () => {
			const s = this.pc.iceConnectionState;
			this.quiet = s === 'disconnected' || s === 'failed' ? this.quiet || performance.now() : 0;
		};
	}
	// 知道了对方的地址：从现在起一直试，直到连上。
	// 浏览器自己只试约 15 秒，而两边用聊天软件来回传码往往更久；停下来之后路由器上的通道会关闭，后到的一方就连不进来
	aim(d) { this.far = d; this.t0 = this.shot = performance.now(); }
	punch(now) {
		this.shot = now;
		for (const c of this.far.cands) {
			const w = c.split(' '); w[0] = 'candidate:' + Math.floor(Math.random() * 1e9);
			this.pc.addIceCandidate({ candidate: w.join(' '), sdpMid: '0' }).catch(() => {});
		}
	}
	async local(d) {
		await this.pc.setLocalDescription(d);
		await new Promise((ok) => {
			let first = 0;
			const t = setInterval(() => {
				const s = this.pc.localDescription.sdp;
				if (/typ srflx/.test(s) && !first) first = performance.now();
				if (this.pc.iceGatheringState === 'complete' || (first && performance.now() - first > 300)) { clearInterval(t); clearTimeout(z); ok(); }
			}, 50);
			const z = setTimeout(() => { clearInterval(t); ok(); }, 3500);
		});
		return this.pc.localDescription.sdp;
	}
	gone() {
		if (this.dead) return;
		this.dead = true;
		if (this.open && (this.ready || this.id === 1)) this.rtc.ev.push('d' + this.id);
		this.rtc.links.delete(this.id);
		try { this.pc.close(); } catch (e) { /* 已关 */ }
	}
	tick(now) {
		if (!this.open && this.far && !this.dead && now - this.shot > REPUNCH) this.punch(now);
		if (this.open && this.quiet && now - this.quiet > (this.ready ? this.limit : LOADING)) { this.gone(); return; }
		if (this.open && now - (this.asked || 0) > 1000) {
			this.asked = now;
			this.pc.getStats().then((s) => s.forEach((x) => { if (x.type === 'candidate-pair' && x.nominated && x.currentRoundTripTime !== undefined) this.rtt = Math.round(x.currentRoundTripTime * 1000); })).catch(() => {});
		}
	}
	// 朋友这边：告诉房主载入了多少
	tell(n) {
		if (!this.open || this.dead || this.ready || (n === this.pct && n < 100)) return;
		this.pct = n; this.ready = n === 100;
		try { this.main.send(new Uint8Array([2, n])); } catch (e) { /* 正在断开 */ }
	}
	send(b, reliable) {
		if (!this.open || this.dead) return;
		try {
			if (!reliable) { if (this.fast.bufferedAmount < 60000) this.fast.send(b); return; }
			for (let i = 0; i < b.length || i === 0; i += PART) {
				const c = b.subarray(i, i + PART), o = new Uint8Array(c.length + 1);
				o[0] = i + PART < b.length ? 1 : 0; o.set(c, 1);
				this.main.send(o);
			}
		} catch (e) { /* 正在断开 */ }
	}
}

const R = window.RS_RTC = {
	stun: STUN, links: new Map(), ev: [], inbox: [], size: 0, code: '', err: '', pend: null, used: new Set(), last: null, early: 0, copied: false, encode, decode,
	push(id, parts) { const n = parts.reduce((s, p) => s + p.length, 0); this.inbox.push([id, n, parts]); this.size += 8 + n; },
	// 房主：取得一张邀请码。上一张还没人用就继续用它；fresh 时另做一张，之前发出去的仍然有效
	invite(fresh) {
		this.err = '';
		if (this.pend && !this.pend.dead && !fresh) return;
		const wait = [...this.links.values()].filter((l) => !l.far && !l.open);
		if (wait.length >= WAITING) wait[0].gone();
		this.code = '';
		const id = 2 + Math.floor(Math.random() * 2147483000), l = this.pend = new Link(this, id);
		this.links.set(id, l);
		l.pc.createOffer().then((d) => l.local(d)).then((s) => { l.sdp = s; if (this.pend === l) this.code = encode(s, false, id, kind(s)); }).catch((e) => { this.err = '无法生成邀请码：' + e.message; if (this.pend === l) this.pend = null; l.gone(); });
	},
	// 还在等回应的邀请有几张
	waiting() { return [...this.links.values()].filter((l) => !l.far && !l.open).length; },
	link(code) { return RS.single || location.protocol === 'file:' ? code : location.origin + location.pathname + '#j=' + code; },
	// 粘贴的内容是不是一段完整的回应码 / 邀请码
	isAnswer(text) { const d = decode(text); return !!d && d.answer; },
	isInvite(text) { const d = decode(text); return !!d && !d.answer; },
	// 房主：填入朋友发回的回应码；返回空串或错误说明
	accept(text) {
		const d = decode(text);
		if (!d) return '回应码不完整，请让朋友重新复制';
		if (!d.answer) return '这是邀请码。请粘贴朋友发回来的回应码';
		if (d.ver !== RS.version) return old(d.ver, '朋友');
		if (this.used.has(d.id)) return '这个回应码已经用过了。每位朋友要各用一张邀请码';
		const l = this.links.get(d.id);
		if (!l) return '这个回应码对应的邀请已经失效（关闭房间或刷新网页后，之前的邀请都不能再用），请重新邀请';
		this.used.add(d.id);
		if (l === this.pend) { this.pend = null; this.code = ''; }
		this.last = l; l.aim(d);
		l.pc.setRemoteDescription({ type: 'answer', sdp: d.sdp }).catch((e) => { this.err = '连接失败：' + e.message; l.gone(); });
		return '';
	},
	// 朋友：填入邀请码，稍后从 code 取回应码
	join(text) {
		const d = decode(text), e = this.early;
		this.early = 0;
		if (e && d && d.id === e && this.me === e && this.last) {        // 载入页面时已经用这个邀请码生成了回应码，接着用同一条连接
			clearInterval(this.beat);
			if (!this.last.dead) return '';
			this.close();
			return '刚才已经和房主连上，但在下载游戏时断开了。请让房主重新发一张邀请';
		}
		this.close();
		if (!d) return '邀请码不完整，请让房主重新复制';
		if (d.answer) return '这是回应码，应当发给房主。请粘贴房主发来的邀请码';
		if (d.ver !== RS.version) return old(d.ver, '房主');
		this.me = d.id;
		const l = new Link(this, 1);
		this.links.set(1, l); this.last = l; l.aim(d);
		l.pc.setRemoteDescription({ type: 'offer', sdp: d.sdp }).then(() => l.pc.createAnswer()).then((a) => l.local(a)).then((s) => { if (l.dead) return; l.sdp = s; this.code = encode(s, true, d.id, kind(s)); }).catch((e) => { this.err = '无法使用这个邀请码：' + e.message; });
		return '';
	},
	// 朋友：游戏还没下载完就先用邀请码，load 返回已载入的百分比。引擎启动后再用同一个邀请码 join 就会接手
	ahead(text, load) {
		const why = this.join(text);
		if (why) return why;
		this.early = this.me;
		this.beat = setInterval(() => { const now = performance.now(); for (const l of [...this.links.values()]) { l.tick(now); l.tell(Math.min(99, load())); } }, 500);
		return '';
	},
	// 房主：连上了但还在下载游戏的朋友载入了百分之几；没有则为 -1
	loading() { const l = [...this.links.values()].filter((x) => x.open && !x.ready).pop(); return l ? l.pct : -1; },
	// 正在连的这一条：连了多少秒（-1 为没有在连）
	trying() { const l = this.last; return l && !l.open && !l.dead ? (performance.now() - l.t0) / 1000 : -1; },
	joined() { return !!(this.last && this.last.open); },
	give() { if (this.last && !this.last.open) this.last.gone(); this.last = null; },
	// 没连上的可能原因，给玩家看
	why() {
		const l = this.last;
		if (!l || !l.far) return '';
		const a = l.sdp ? kind(l.sdp) : 0, b = l.far.net;
		if (a === 1 || b === 1) return (a === 1 && b === 1 ? '你们两边' : a === 1 ? '你这边' : '朋友那边') + '的网络查不到自己的公网地址，可能拦截了这类连接（常见于公司网、校园网、VPN）。请换个网络，或关掉 VPN 再试。';
		if (a === 2 && b === 2) return '你们两边的路由器都会不断更换端口，几乎无法直接相连。其中一边换个网络（例如改用手机热点）再试。';
		if (a === 2 || b === 2) return (a === 2 ? '你这边' : '朋友那边') + '的路由器会不断更换端口，不容易直接相连。这一边换个网络（例如改用手机热点）再试。';
		return '两边的网络可能不允许直接连接。可以其中一边换个网络（例如改用手机热点）再试。';
	},
	// 给性能报告用；不含地址
	info() {
		const l = this.last;
		if (!l) return '';
		const n = (s, t) => (s.match(new RegExp('typ ' + t, 'g')) || []).length, k = ['普通', '查不到公网地址', '端口会变', '未知'];
		const mine = l.sdp || '', far = l.far ? l.far.cands.join('\n') : '';
		return `网络 ${k[kind(mine)]} / 对方 ${l.far ? k[l.far.net] : '未知'}，地址 ${n(mine, 'host')}+${n(mine, 'srflx')} / ${n(far, 'host')}+${n(far, 'srflx')}，状态 ${l.open ? '已连上' : l.pc.iceConnectionState}${l.took ? '，用时 ' + l.took + ' 秒' : ''}`;
	},
	myId() { return this.me || 1; },
	events() {
		const now = performance.now();
		for (const l of [...this.links.values()]) { l.tick(now); if (l.id === 1) l.tell(100); }
		if (!this.ev.length) return '';
		const s = this.ev.join(','); this.ev = [];
		return s;
	},
	// 收到的全部消息拼成一块：[来源 u32][长度 u32][内容]…
	take() {
		if (!this.size) return null;
		const o = new Uint8Array(this.size), v = new DataView(o.buffer);
		let at = 0;
		for (const [id, n, parts] of this.inbox) { v.setUint32(at, id, true); v.setUint32(at + 4, n, true); at += 8; for (const p of parts) { o.set(p, at); at += p.length; } }
		this.inbox = []; this.size = 0;
		return o.buffer;
	},
	send(id, b64, reliable) {
		const l = this.links.get(id);
		if (l) l.send(Uint8Array.from(atob(b64), (c) => c.charCodeAt(0)), reliable);
	},
	rtt(id) { const l = this.links.get(id); return l ? l.rtt : 0; },
	patience(id, long) { const l = this.links.get(id); if (l) l.limit = long ? 60000 : 12000; },
	cut(id) { const l = this.links.get(id); if (l) l.gone(); },
	close() {
		for (const l of [...this.links.values()]) { l.open = false; const pc = l.pc; l.dead = true; setTimeout(() => pc.close(), 400); }   // 让告别消息送到
		this.links.clear(); this.ev = []; this.inbox = []; this.size = 0; this.pend = null; this.last = null; this.used.clear(); this.code = ''; this.err = ''; this.me = 0; this.early = 0; this.copied = false; clearInterval(this.beat);
	},
};
window.addEventListener('pagehide', () => { for (const l of R.links.values()) l.pc.close(); });

// ---------- 切到别的标签页时，联机的一方仍要继续运算 ----------
const real = window.requestAnimationFrame.bind(window);
let list = [], clock = null, asked = false, no = 0;
const flush = (t) => { const l = list; list = []; for (const x of l) x[1](t); };
window.requestAnimationFrame = (f) => { list.push([++no, f]); if (!asked) { asked = true; real((t) => { asked = false; flush(t); }); } return no; };
window.cancelAnimationFrame = (n) => { list = list.filter((x) => x[0] !== n); };
document.addEventListener('visibilitychange', () => {
	if (document.hidden && R.links.size && !clock) {
		clock = new Worker(URL.createObjectURL(new Blob(['setInterval(()=>postMessage(0),15)'], { type: 'text/javascript' })));
		clock.onmessage = () => { if (document.hidden) flush(performance.now()); };
	} else if (!document.hidden && clock) { clock.terminate(); clock = null; }
});
})();
