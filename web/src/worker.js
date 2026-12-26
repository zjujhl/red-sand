// 后台线程：把 WebP 解成像素，再压成显卡格式并生成各级缩小图；也负责 LZMA 解压
let ready = null, lz = null;
async function unlzma(data, raw) {                 // 每次用新的内存，用完整块还给系统
	const x = (await WebAssembly.instantiate(await lz, {})).exports;
	x.reset();
	const src = x.alloc(data.length), out = x.alloc(raw);
	if (!src || !out) throw new Error('内存不足');
	new Uint8Array(x.memory.buffer).set(data, src);
	const bad = x.unlzma(src, data.length, out, raw);
	if (bad) throw new Error('数据解不开（' + bad + '）');
	return new Uint8Array(x.memory.buffer).slice(out, out + raw);
}
onmessage = async (e) => {
	const { id, wasm, data, w, h, m, k, p, raw } = e.data;
	if (wasm) { ready = WebAssembly.instantiate(wasm, {}); lz = WebAssembly.compile(e.data.lz); ready.catch(() => 0); lz.catch(() => 0); return; }
	try {
		if (raw !== undefined) { const res = await unlzma(data, raw); postMessage({ id, res }, [res.buffer]); return; }
		const bc = (await ready).instance.exports;       // 任务可能比模块先到
		const img = await createImageBitmap(new Blob([data], { type: 'image/webp' }), { premultiplyAlpha: 'none', colorSpaceConversion: 'none' });
		const ih = p ? h * p : h;
		if (img.width !== w || img.height !== ih) throw new Error('贴图尺寸不对');
		const cv = new OffscreenCanvas(w, ih), cx = cv.getContext('2d', { willReadFrequently: true });
		cx.drawImage(img, 0, 0);
		img.close();
		const px = cx.getImageData(0, 0, w, ih).data;
		bc.reset();
		const src = bc.alloc(px.length), a = p ? bc.alloc(w * h * 4) : src, b = bc.alloc(w * h * 2 + 64), out = bc.alloc(w * h * 2 + 256);
		if (!out || !src) throw new Error('内存不足');
		new Uint8Array(bc.memory.buffer).set(px, src);
		if (p) bc.planes(src, w, h, p, a);
		let at = 0, cw = w, ch = h, s = a, d = b;
		for (let i = 0; i < m; i++) {
			at += bc.encode(s, cw, ch, out + at, k);
			if (i + 1 < m) {
				bc.half(s, cw, ch, d, k === 5 ? 1 : 0);
				cw = Math.max(1, cw >> 1); ch = Math.max(1, ch >> 1);
				const t = s; s = d; d = t;
			}
		}
		const res = new Uint8Array(bc.memory.buffer).slice(out, out + at);
		postMessage({ id, res }, [res.buffer]);
	} catch (err) {
		postMessage({ id, err: String(err && err.message || err) });
	}
};
