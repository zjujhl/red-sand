// 网页联机自检：node netsmoke.js 网址 截图目录 [朋友隔多少秒才把回应码发回来] [exp：打远征]
// 房主开房并发出邀请，朋友打开邀请链接，过一会儿才把回应码交回去，然后两边进入同一局。
// 朋友的下载限速：回应码要在游戏下载完之前就出现在载入页面上，之后游戏接手的是同一条连接。隔 0 秒交回时，还要在下载完之前就连上。
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright-core');
(async () => {
	const [url, dir, wait = '20', kind = ''] = process.argv.slice(2), t0 = Date.now(), sec = () => ((Date.now() - t0) / 1000).toFixed(0);
	const exe = process.env.CHROME || '/usr/bin/google-chrome', bad = [], done = {}, page = {}, all = [];
	let over = false, early = '', linked = false;
	const shot = async (k, n, ms) => { await new Promise((r) => setTimeout(r, ms)); await page[k].screenshot({ path: `${dir}/net_${n}.png`, timeout: 60000 }).catch(() => {}); };
	const open = async (role, hash) => {
		const b = await chromium.launch({ executablePath: exe, args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist', '--no-sandbox', '--disable-features=WebRtcHideLocalIpsWithMdns'] });
		all.push(b);
		const p = page[role] = await b.newPage({ viewport: { width: 960, height: 540 } });
		p.on('pageerror', (e) => bad.push(role + ' 页面错误 ' + e.message));
		p.on('crash', () => bad.push(role + ' 页面崩溃'));
		p.on('console', async (m) => {
			const t = m.text();
			if (over || done[role]) return;             // 游戏退出后网页会自己重开，别当成新的一轮
			if (/ReadPixels|cclusion|OpenGL|Build conf|Godot Eng/.test(t)) return;
			console.log(sec(), role, t.slice(0, 300));
			if (/SCRIPT ERROR|NET SMOKE FAIL/.test(t)) bad.push(role + ' ' + t);
			let r = t.match(/^INVITE (\S+)/);
			if (r) { await shot('host', 'invite', 6000); await open('guest', '#j=' + r[1]); loadPage().catch((e) => bad.push(e.message)); }
			r = t.match(/^ANSWER (\S+)/);
			if (r && r[1] !== early) bad.push('游戏接手后回应码变了');
			if (r && !linked) shot('guest', 'answer', 5000);
			if (/^NET SMOKE OK/.test(t)) done[role] = t;
		});
		if (role === 'guest') { const c = await b.contexts()[0].newCDPSession(p); await c.send('Network.enable'); await c.send('Network.emulateNetworkConditions', { offline: false, latency: 20, downloadThroughput: 4e6, uploadThroughput: 1e6 }); }
		await p.goto(`${url}?map=town&args=--smoke=user://+--net=${role}${kind ? '+--' + kind : ''}${hash}`);
	};
	const loadPage = async () => {
		const p = page.guest, t = Date.now(), state = () => p.evaluate(() => ({ code: document.querySelector('#inv input') ? document.querySelector('#inv input').value : '', up: RS.times.start !== undefined, open: !!(RS_RTC.last && RS_RTC.last.open), pct: Math.floor(RS.sum(['engine', 'base'])[0] / 1048576) }));
		let s;
		while (!(s = await state()).code && !s.up && Date.now() - t < 30000) await new Promise((r) => setTimeout(r, 100));
		if (!s.code || s.up) { bad.push('载入页面没有及时给出回应码 ' + JSON.stringify(s)); return; }
		early = s.code;
		console.log(sec(), `载入页面 ${((Date.now() - t) / 1000).toFixed(1)} 秒给出回应码，这时下载了 ${s.pct} MB`);
		await shot('guest', 'early', 300);
		setTimeout(() => { if (over) return; console.log(sec(), '交回回应码'); page.host.evaluate((c) => { window.MAIL = c; }, early); }, wait * 1000);
		if (+wait > 5) return;
		while (!(s = await state()).open && !s.up && !over) await new Promise((r) => setTimeout(r, 100));
		if (!s.open || s.up) bad.push('下载完之前没有连上 ' + JSON.stringify(s)); else { linked = true; console.log(sec(), `已经连上，这时下载了 ${s.pct} MB`); await shot('guest', 'linked', 700); await shot('host', 'loading', 100); }
	};
	await open('host', '');
	while (!(done.host && done.guest) && !bad.length && Date.now() - t0 < 400000) await new Promise((r) => setTimeout(r, 200));
	over = true;
	for (const k in page) await page[k].screenshot({ path: `${dir}/net_${k}.png`, timeout: 60000 }).catch(() => {});
	for (const k in page) console.log(k, await page[k].evaluate(() => { const l = Object.values(RS_CONFIG.later || {}).flat(); return `后台包到了 ${l.filter((x) => RS.done[x]).length} / ${l.length}`; }).catch(() => ''));
	await Promise.all(all.map((b) => b.close()));
	if (kind === 'exp' && !/远征/.test(done.host + done.guest)) bad.push('没有进入远征');
	if (!(done.host && done.guest) || bad.length) { console.error('联机没有通过\n' + bad.join('\n').slice(0, 3000)); process.exit(1); }
	console.log(`联机通过，${sec()} 秒`);
})();
