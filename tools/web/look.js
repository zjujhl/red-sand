// 网页版画质对比：在浏览器里跑 tests/look.tscn，把截图存下来。node look.js 网址 输出目录 [set=chars,guns,map,towns] [map=town] [ids=新镇子编号,…] [late=1 等高清贴图换好再拍]
// 要用从 tests/look.tscn 启动的包（LOOK=1 sh tools/web/make.sh）
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright-core'), fs = require('fs');
(async () => {
	const [url, dir, ...rest] = process.argv.slice(2);
	const b = await chromium.launch({ executablePath: process.env.CHROME || '/usr/bin/google-chrome', args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist', '--no-sandbox'] });
	const p = await b.newPage({ viewport: { width: 1280, height: 720 } });
	let ok = false, bad = '';
	const t0 = Date.now();
	p.on('pageerror', (e) => { bad = e.message; });
	p.on('console', (m) => { const t = m.text(); if (/LOOK OK/.test(t)) ok = true; if (/SCRIPT ERROR/.test(t)) bad = t; if (/shot|ERROR|LOOK/.test(t)) console.log(((Date.now() - t0) / 1000).toFixed(0) + 's', t.slice(0, 200)); });
	fs.mkdirSync(dir, { recursive: true });
	if (process.env.NOLATE) await p.route(/\/hi-[^/]*\.bin/, (r) => r.abort());       // 高清包一直下不来的样子
	await p.goto(`${url}?args=${rest.join('+')}`);
	let n = 0;
	const save = async () => {
		const s = await p.evaluate(() => { const s = window.SHOTS || {}; window.SHOTS = {}; return s; }).catch(() => ({}));
		for (const k in s) { fs.writeFileSync(`${dir}/${k}.png`, Buffer.from(s[k], 'base64')); n++; }
	};
	for (let t = Date.now(); !ok && !bad && Date.now() - t < 1500000;) { await new Promise((r) => setTimeout(r, 1000)); await save(); }
	await save();
	console.log(n + ' 张', await p.evaluate(() => JSON.stringify(RS.times) + ' ' + Object.keys(RS.done).join(' ') + ' 失败 ' + Object.keys(RS.fail).join(' ')).catch(() => ''));
	await b.close();
	if (bad || !ok) { console.error(bad || '超时'); process.exit(1); }
})();
