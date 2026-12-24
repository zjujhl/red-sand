// 网页联机：没有服务器，两台浏览器靠互相发送一次“邀请码 / 回应码”直接连上（WebRTC）。
(function () {
'use strict';
const STUN = ['stun:stun.miwifi.com:3478', 'stun:stun.qq.com:3478', 'stun:stun.cloudflare.com:3478', 'stun:stun.l.google.com:19302'];
const PART = 16000;

// ---------- 连接信息 <-> 短码 ----------
const te = new TextEncoder(), td = new TextDecoder();
const sum = (b, n) => { let a = 1, c = 0; for (let i = 0; i < n; i++) { a = (a + b[i]) % 251; c = (c + a) % 251; } return [a, c]; };

function encode(sdp, answer, id) {
	const one = (r) => (sdp.match(r) || [])[1] || '';
	const out = [1, answer ? 1 : 0, id >>> 24 & 255, id >>> 16 & 255, id >>> 8 & 255, id & 255];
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
	if (b[0] !== 1 || s[0] !== b[b.length - 2] || s[1] !== b[b.length - 1]) return null;
	let at = 6;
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
	const answer = b[1] === 1;
	return { answer, id: (b[2] << 24 | b[3] << 16 | b[4] << 8 | b[5]) >>> 0, sdp: ['v=0', 'o=- 1 1 IN IP4 127.0.0.1', 's=-', 't=0 0', 'a=group:BUNDLE 0', 'a=msid-semantic: WMS', 'm=application 9 UDP/DTLS/SCTP webrtc-datachannel', 'c=IN IP4 0.0.0.0', ...c,
		'a=ice-ufrag:' + ufrag, 'a=ice-pwd:' + pwd, 'a=ice-options:trickle', 'a=fingerprint:sha-256 ' + fp, 'a=setup:' + (answer ? 'active' : 'actpass'), 'a=mid:0', 'a=sctp-port:5000', 'a=max-message-size:262144', ''].join('\r\n') };
}

// ---------- 一条连接 ----------
class Link {
	constructor(rtc, id) {
		this.rtc = rtc; this.id = id; this.open = false; this.dead = false; this.rtt = 0; this.limit = 12000; this.quiet = 0; this.part = [];
		this.pc = new RTCPeerConnection({ iceServers: [{ urls: rtc.stun }] });
		this.main = this.pc.createDataChannel('m', { negotiated: true, id: 0, ordered: true });
		this.fast = this.pc.createDataChannel('f', { negotiated: true, id: 1, ordered: false, maxRetransmits: 0 });
		this.main.binaryType = this.fast.binaryType = 'arraybuffer';
		const up = () => { if (!this.open && this.main.readyState === 'open' && this.fast.readyState === 'open') { this.open = true; rtc.ev.push('c' + id); } };
		this.main.onopen = this.fast.onopen = up;
		this.main.onclose = () => this.gone();
		this.main.onmessage = (e) => {
			const b = new Uint8Array(e.data);
			this.part.push(b.subarray(1));
			if (b[0]) return;
			rtc.push(id, this.part); this.part = [];
		};
		this.fast.onmessage = (e) => rtc.push(id, [new Uint8Array(e.data)]);
		this.pc.oniceconnectionstatechange = () => {
			const s = this.pc.iceConnectionState;
			this.quiet = s === 'disconnected' || s === 'failed' ? this.quiet || performance.now() : 0;
		};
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
		if (this.open) this.rtc.ev.push('d' + this.id);
		this.rtc.links.delete(this.id);
		try { this.pc.close(); } catch (e) { /* 已关 */ }
	}
	tick(now) {
		if (this.open && this.quiet && now - this.quiet > this.limit) { this.gone(); return; }
		if (this.open && now - (this.asked || 0) > 1000) {
			this.asked = now;
			this.pc.getStats().then((s) => s.forEach((x) => { if (x.type === 'candidate-pair' && x.nominated && x.currentRoundTripTime !== undefined) this.rtt = Math.round(x.currentRoundTripTime * 1000); })).catch(() => {});
		}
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
	stun: STUN, links: new Map(), ev: [], inbox: [], size: 0, code: '', err: '', pend: null, encode, decode,
	push(id, parts) { const n = parts.reduce((s, p) => s + p.length, 0); this.inbox.push([id, n, parts]); this.size += 8 + n; },
	// 房主：做一张新的邀请码；每张只能用一次
	invite() {
		this.code = ''; this.err = '';
		if (this.pend) this.pend.gone();
		const id = 2 + Math.floor(Math.random() * 2147483000), l = this.pend = new Link(this, id);
		this.links.set(id, l);
		l.pc.createOffer().then((d) => l.local(d)).then((s) => { if (this.pend === l) this.code = encode(s, false, id); }).catch((e) => { this.err = '无法生成邀请码：' + e.message; });
	},
	link(code) { return RS.single || location.protocol === 'file:' ? code : location.origin + location.pathname + '#j=' + code; },
	// 房主：填入朋友发回的回应码；返回空串或错误说明
	accept(text) {
		const d = decode(text);
		if (!d) return '回应码不完整，请让朋友重新复制';
		if (!d.answer) return '这是邀请码。请粘贴朋友发回来的回应码';
		const l = this.links.get(d.id);
		if (!l || l !== this.pend) return '这个回应码对应的邀请已经失效，请重新邀请';
		this.pend = null; this.code = '';
		l.pc.setRemoteDescription({ type: 'answer', sdp: d.sdp }).catch((e) => { this.err = '连接失败：' + e.message; l.gone(); });
		return '';
	},
	// 朋友：填入邀请码，稍后从 code 取回应码
	join(text) {
		this.close();
		const d = decode(text);
		if (!d) return '邀请码不完整，请让房主重新复制';
		if (d.answer) return '这是回应码，应当发给房主。请粘贴房主发来的邀请码';
		this.me = d.id;
		const l = new Link(this, 1);
		this.links.set(1, l);
		l.pc.setRemoteDescription({ type: 'offer', sdp: d.sdp }).then(() => l.pc.createAnswer()).then((a) => l.local(a)).then((s) => { if (!l.dead) this.code = encode(s, true, d.id); }).catch((e) => { this.err = '无法使用这个邀请码：' + e.message; });
		return '';
	},
	myId() { return this.me || 1; },
	events() {
		const now = performance.now();
		for (const l of [...this.links.values()]) l.tick(now);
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
		this.links.clear(); this.ev = []; this.inbox = []; this.size = 0; this.pend = null; this.code = ''; this.err = ''; this.me = 0;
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
