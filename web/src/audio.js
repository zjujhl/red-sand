// 网页版的声音：参数与 Windows 版完全相同（由 scripts/sfx.gd 每帧算好传来），
// 只是滤波、延迟、混响改用浏览器自带的音频线程来做，不占用游戏的主线程。
(function () {
'use strict';
const db = (x) => Math.pow(10, x / 20);
const EQ = [[500, 1.4], [1000, 1.4], [2000, 1.4], [4000, 1.4], [8000, 1.4], [13000, 0]];

// 与引擎内置混响相同的算法（八个梳状 + 四个全通），算出冲激响应交给卷积器
function impulse(fs, size, damp, pre, fb, hpf) {
	const combs = [0.025306122448979593, 0.026938775510204082, 0.028956916099773241, 0.03074829931972789, 0.032244897959183672, 0.03380952380952381, 0.035306122448979592, 0.036666666666666667];
	const alls = [0.0051020408163265302, 0.007732426303854875, 0.01, 0.012607709750566893];
	const feed = Math.min(0.98, Math.max(0.7, 0.7 + size * 0.28));
	let n = Math.ceil(fs * Math.min(2.6, 0.12 + pre / 1000 * 3 + 0.031 * 6.2 / -Math.log(feed)));
	const out = [];
	for (let ch = 0; ch < 2; ch++) {
		const spread = Math.round(ch * 0.000521 * fs);
		const src = new Float32Array(n);
		const p = Math.max(10, Math.round(pre / 1000 * fs));
		for (let i = 0, a = 1; i < n && a > 1e-4; i += p, a *= fb) src[i] = a;
		const k = Math.exp(-2 * Math.PI * hpf * 6000 / fs), a1 = (1 + k) / 2;
		for (let i = 0, h1 = 0, h2 = 0; i < n; i++) { const x = src[i]; h2 = src[i] = x * a1 - h1 * a1 + h2 * k; h1 = x; }
		let d = damp / 2 + 0.5; d *= d;
		const dm = Math.exp(-2 * Math.PI * d * 10000 / fs);
		const y = new Float32Array(n);
		for (const t of combs) {
			const len = Math.round(t * fs) + spread, b = new Float32Array(len);
			let pos = 0, h = 0;
			for (let i = 0; i < n; i++) {
				h = b[pos] * feed * (1 - dm) + h * dm;
				b[pos] = src[i] + h; y[i] += h;
				if (++pos >= len) pos = 0;
			}
		}
		for (const t of alls) {
			const len = Math.round(t * fs) + spread, b = new Float32Array(len);
			let pos = 0;
			for (let i = 0; i < n; i++) {
				const aux = b[pos], v = 0.7 * aux + y[i];
				b[pos] = v; y[i] = aux - 0.7 * v;
				if (++pos >= len) pos = 0;
			}
		}
		const fade = Math.floor(n * 0.75);
		for (let i = fade; i < n; i++) y[i] *= (n - i) / (n - fade);
		out.push(y);
	}
	return out;
}

class Room {
	constructor(ctx, to) {
		this.ctx = ctx;
		this.input = ctx.createGain();
		this.input.channelCount = 2; this.input.channelCountMode = 'explicit';
		this.input.connect(to);
		this.wet = ctx.createGain(); this.wet.gain.value = 0.03; this.wet.connect(to);
		this.slots = [0, 1].map(() => {
			const c = ctx.createConvolver(); c.normalize = false;
			const g = ctx.createGain(); g.gain.value = 0;
			c.connect(g); g.connect(this.wet);
			return { c, g };
		});
		this.on = 0;
	}
	swap(buf) {
		const t = this.ctx.currentTime, a = this.slots[this.on], b = this.slots[1 - this.on];
		b.c.buffer = buf;
		this.input.connect(b.c);
		b.g.gain.setTargetAtTime(1, t, 0.12);
		a.g.gain.setTargetAtTime(0, t, 0.12);
		this.on = 1 - this.on;
		clearTimeout(this.timer);
		this.timer = setTimeout(() => { try { this.input.disconnect(a.c); } catch (e) { /* 还没接上 */ } }, 900);
	}
}

class Voice {
	constructor(ctx, near, far) {
		this.ctx = ctx; this.near = near; this.far = far; this.src = null; this.end = 0;
		this.amp = ctx.createGain();
		this.low = ctx.createBiquadFilter(); this.low.type = 'lowpass'; this.low.Q.value = -3;
		this.amp.connect(this.low);
		let n = this.low;
		this.eq = EQ.map(([f, q]) => {
			const b = ctx.createBiquadFilter();
			b.type = q ? 'peaking' : 'highshelf'; b.frequency.value = f; if (q) b.Q.value = q;
			n.connect(b); n = b;
			return b;
		});
		this.merge = ctx.createChannelMerger(2);
		this.ear = [0, 1].map((ch) => {
			const d = ctx.createDelay(0.01), s = ctx.createBiquadFilter(), g = ctx.createGain();
			s.type = 'lowpass'; s.Q.value = -3;
			n.connect(d); d.connect(s); s.connect(g); g.connect(this.merge, 0, ch);
			return { d, s, g };
		});
		this.bus = null;
	}
	route(far) {
		const b = far ? this.far.input : this.near.input;
		if (b === this.bus) return;
		if (this.bus) this.merge.disconnect();
		this.merge.connect(b);
		this.bus = b;
	}
	// p: 总音量, 低通, 左右延迟(毫秒), 左右音量(dB), 左右遮挡, 六段均衡, 远近
	set(p, now) {
		const t = this.ctx.currentTime, top = this.ctx.sampleRate * 0.46;
		const put = (a, v) => { if (now) { a.cancelScheduledValues(t); a.setValueAtTime(v, t); } else a.setTargetAtTime(v, t, 0.012); };
		put(this.amp.gain, db(p[0]));
		put(this.low.frequency, Math.min(p[1], top));
		for (let c = 0; c < 2; c++) {
			put(this.ear[c].d.delayTime, p[2 + c] / 1000);
			put(this.ear[c].g.gain, db(p[4 + c]));
			put(this.ear[c].s.frequency, Math.min(top, p[6 + c] > 0 ? 24000 * Math.exp(-1.95 * p[6 + c]) : top));
		}
		for (let i = 0; i < 6; i++) put(this.eq[i].gain, p[8 + i]);
		this.route(p[14] > 0);
	}
	stop() {
		if (this.src) { this.src.onended = null; try { this.src.stop(); } catch (e) { /* 已停 */ } this.src.disconnect(); this.src = null; }
		if (this.bus) { this.merge.disconnect(); this.bus = null; }
		this.end = 0;
	}
	play(buf, rate, p) {
		this.stop();
		this.set(p, true);
		const s = this.src = this.ctx.createBufferSource();
		s.buffer = buf; s.playbackRate.value = rate;
		s.connect(this.amp);
		s.onended = () => { if (this.src === s) this.stop(); };
		s.start();
		this.end = this.ctx.currentTime + buf.duration / rate;
	}
}

const A = window.RS_AUDIO = {
	impulse,
	buffers: {}, names: new Set(), voices: [], ready: false, _amb: null, _want: '', _ambGain: 0.2, _room: null, _at: 0,
	create(ctx) {
		this.ctx = ctx || new (window.AudioContext || window.webkitAudioContext)({ latencyHint: 'interactive' });
		const c = this.ctx;
		this.limit = c.createDynamicsCompressor();
		this.limit.threshold.value = -2; this.limit.knee.value = 0; this.limit.ratio.value = 20; this.limit.attack.value = 0.002; this.limit.release.value = 0.08;
		const trim = c.createGain(); trim.gain.value = db(-1.14);          // 抵消压缩器自带的补偿增益
		this.limit.connect(trim);
		// 压缩器来不及反应的瞬间尖峰：0.8 以上平滑压到 0.97 以内
		const soft = c.createWaveShaper(), pre = c.createGain(), curve = new Float32Array(8193);
		for (let i = 0; i < curve.length; i++) { const x = (i / 4096 - 1) * 4, a = Math.abs(x); curve[i] = Math.sign(x) * (a < 0.8 ? a : 0.8 + 0.17 * Math.tanh((a - 0.8) / 0.17)); }
		soft.curve = curve; pre.gain.value = 0.25;
		trim.connect(pre); pre.connect(soft); soft.connect(c.destination);
		this.master = c.createGain(); this.master.connect(this.limit);
		this.world = c.createBiquadFilter(); this.world.type = 'lowpass'; this.world.Q.value = -3; this.world.frequency.value = c.sampleRate * 0.46;
		this.world.connect(this.master);
		this.near = new Room(c, this.world); this.far = new Room(c, this.world);
		this.air = c.createBiquadFilter(); this.air.type = 'lowpass'; this.air.Q.value = -3; this.air.frequency.value = c.sampleRate * 0.46;
		this.air.connect(this.world);
		for (let i = 0; i < 24; i++) this.voices.push(new Voice(c, this.near, this.far));
		if (!ctx) {
			const wake = () => { if (c.state !== 'running') c.resume(); };
			for (const e of ['pointerdown', 'keydown', 'touchend']) window.addEventListener(e, wake, true);
		}
		return this;
	},
	// files: {名字: ArrayBuffer}
	load(files) {
		return Promise.all(Object.keys(files).map((n) => {
			this.names.add(n);
			return this.ctx.decodeAudioData(files[n]).then((b) => { this.buffers[n] = b; if (n === this._want) this.ambience(n); }, () => { this.names.delete(n); });
		})).then(() => { this.ready = true; });
	},
	has(n) { return this.names.has(n); },
	live() { return this.ctx.state === 'running'; },
	play(i, n, rate, p) {
		const b = this.buffers[n];
		if (!b || !this.live()) return 0;
		this.voices[i].play(b, rate, p.split(',').map(Number));
		return b.duration / rate;
	},
	update(s) {
		for (const l of s.split(';')) {
			if (!l) continue;
			const p = l.split(',').map(Number), v = this.voices[p[0]];
			if (v.src) v.set(p.slice(1), false);
		}
	},
	ui(n, gain, rate) {
		const b = this.buffers[n];
		if (!b || !this.live()) return;
		const s = this.ctx.createBufferSource(), g = this.ctx.createGain();
		s.buffer = b; s.playbackRate.value = rate; g.gain.value = db(gain);
		s.connect(g); g.connect(this.master); s.onended = () => g.disconnect(); s.start();
	},
	ambience(n, gain) {
		this._want = n;
		if (gain !== undefined) this._ambGain = db(gain);
		if (this._amb) { try { this._amb.stop(); } catch (e) { /* 已停 */ } this._amb.disconnect(); this._amb = null; }
		const b = this.buffers[n];
		if (!b) return;
		const s = this._amb = this.ctx.createBufferSource();
		s.buffer = b; s.loop = true;
		const g = this.ctx.createGain(); g.gain.value = this._ambGain; g.connect(this.air); s.connect(g);
		s.onended = () => g.disconnect();
		s.start();
	},
	volume(v) { this.master.gain.setTargetAtTime(v, this.ctx.currentTime, 0.02); },
	dull(f) { this.world.frequency.setTargetAtTime(Math.min(f, this.ctx.sampleRate * 0.46), this.ctx.currentTime, 0.015); },
	room(size, damp, pre, fb, wet, wetFar, airFc) {
		const t = this.ctx.currentTime;
		this.near.wet.gain.setTargetAtTime(wet * 0.6, t, 0.05);
		this.far.wet.gain.setTargetAtTime(wetFar * 0.6, t, 0.05);
		this.air.frequency.setTargetAtTime(Math.min(airFc, this.ctx.sampleRate * 0.46), t, 0.05);
		const r = this._room, now = performance.now();
		if (r && (now - this._at < 1000 || (Math.abs(r[0] - size) < 0.04 && Math.abs(r[1] - damp) < 0.05 && Math.abs(r[2] - pre) < 7 && Math.abs(r[3] - fb) < 0.04))) return;
		this._room = [size, damp, pre, fb]; this._at = now;
		this._ask(size, damp, pre, fb);
	},
	_ask(size, damp, pre, fb) {
		const fs = this.ctx.sampleRate;
		const done = (ir) => {
			const b = this.ctx.createBuffer(2, ir[0].length, fs);
			b.copyToChannel(ir[0], 0); b.copyToChannel(ir[1], 1);
			this.near.swap(b); this.far.swap(b);
		};
		if (this._worker === undefined) {
			try {
				const u = URL.createObjectURL(new Blob([impulse.toString() + ';onmessage=e=>{const r=impulse(...e.data);postMessage(r,r.map(x=>x.buffer))}'], { type: 'text/javascript' }));
				this._worker = new Worker(u);
				this._worker.onmessage = (e) => done(e.data);
				this._worker.onerror = () => { this._worker = null; };
			} catch (e) { this._worker = null; }
		}
		if (this._worker) this._worker.postMessage([fs, size, damp, pre, fb, 0.12]);
		else done(impulse(fs, size, damp, pre, fb, 0.12));
	},
};
})();
