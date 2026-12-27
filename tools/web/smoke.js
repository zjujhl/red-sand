// 网页版自检：node smoke.js 网址 版本号 截图.png。自动开一局，画面与声音脚本都不能报错。
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright-core');
(async () => {
	const [url, version, shot] = process.argv.slice(2);
	const exe = process.env.CHROME || '/usr/bin/google-chrome';
	const b = await chromium.launch({ executablePath: exe, args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist', '--autoplay-policy=no-user-gesture-required', '--no-sandbox'] });
	const p = await b.newPage({ viewport: { width: 640, height: 360 } });
	const bad = [];
	let ok = false, night = false, war = false, replay = false, pic, pic2;
	const snap = async (path) => {                     // 拍完告诉游戏一声，它才往下走
		const r = await p.screenshot({ path, timeout: 120000 }).catch((e) => console.log('截图失败 ' + e.message));
		await p.evaluate(() => { window.SHOTS_DONE = (window.SHOTS_DONE || 0) + 1; }).catch(() => {});
		return r;
	};
	p.on('pageerror', (e) => bad.push('页面错误 ' + e.message));
	p.on('crash', () => bad.push('页面崩溃'));
	p.on('console', (m) => {
		const t = m.text();
		if (/ReadPixels/.test(t)) return;
		console.log(t.slice(0, 500));
		if (/GL_INVALID/.test(t)) bad.push(t);             // 多半是贴图没传上去
		if (/SCRIPT ERROR|SHADER ERROR|Shader (compilation|linking) failed/i.test(t)) bad.push(t);
		if (/^SMOKE GAME/.test(t)) pic = snap(shot);
		if (/^SMOKE NIGHT dark=1(\.0)? black=true/.test(t)) night = true;
		if (/^SMOKE WAR (\d+) 人，倒下 [1-9]/.test(t)) war = true;
		if (/^SMOKE REPLAY true/.test(t)) { replay = true; pic2 = snap(shot.replace('.png', '_replay.png')); }
		if (/^SMOKE OK/.test(t)) ok = true;
	});
	if (process.env.NOLATE) await p.route(/\/hi-[^/]*\.bin/, (r) => r.abort());        // 高清包一直下不来：游戏要照常
	const t0 = Date.now();
	await p.goto(url + (url.includes('?') ? '&' : '?') + 'args=--smoke=user://' + (process.env.ARGS || ''));
	const title = await p.title();
	while (!ok && !bad.length && Date.now() - t0 < 800000) await new Promise((r) => setTimeout(r, 200));
	const img = await pic;
	await pic2;
	if (ok && (!img || img.length < 120000)) bad.push('画面几乎没有内容（截图 ' + (img ? img.length : 0) + ' 字节），可能是黑屏');
	const text = await p.content().catch(() => version);
	if (/night/.test(process.env.ARGS || '') && !night) bad.push('没有黑到深夜、停电');
	if (/war/.test(process.env.ARGS || '') && !war) bad.push('大战役没有打起来');
	if (/night/.test(process.env.ARGS || '') && !replay) bad.push('没有放出精彩回放');
	if (!text.includes(version)) bad.push('页面里没有版本号 ' + version);
	console.log(await p.evaluate(() => { const l = Object.values(RS_CONFIG.later || {}).flat(), t = RS.times; return `后台包到了 ${l.filter((x) => RS.done[x]).length}，失败 ${l.filter((x) => RS.fail[x]).length}；还原 ${(t.packs / 1000).toFixed(1)} 秒，启动 ${((t.start - t.packs) / 1000).toFixed(1)} 秒`; }).catch(() => ''));
	await b.close();
	if (!ok || bad.length) { console.error('没有通过：' + url + '\n' + bad.join('\n').slice(0, 4000)); process.exit(1); }
	console.log(`通过：${title}，${((Date.now() - t0) / 1000).toFixed(0)} 秒`);
})();
