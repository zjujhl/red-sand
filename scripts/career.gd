class_name Career
## 生涯：累计数据、纪录、挑战。只存在本机 user://career.json；训练场和新手试玩不计入。

const PATH := "user://career.json"
const BAK := "user://career.bak"
const TMP := "user://career.tmp"
const WEB := "red-sand-career"   # 网页版另存一份到 localStorage：写入立刻生效，慢电脑上存完马上关页面也不丢
const VER := 1
const HEAD := "RSC1."
const KEEP := 30
const DAYS := 60                 # 每日远征的成绩留多少天
const TIERS := ["铜", "银", "金"]

const TOTAL := ["matches", "wins", "rounds", "kills", "deaths", "assists", "heads", "shots", "hits", "dmg", "plants", "defuses", "mvps", "multi3", "multi5", "secs", "hard_wins", "dm_matches", "dm_first", "dm_kills", "dm_secs", "exp_runs", "exp_wins", "exp_stages", "exp_kills", "exp_days"]
const BEST := ["kills", "rating", "longest", "multi", "streak", "dm_kills", "exp_ladder", "exp_score"]

## [名称, 说明, 三档目标, 算进度]
static var CHALLENGES: Array = [
	["老兵", "打完 %d 场对局", [10, 50, 200], func() -> float: return data.total.matches + data.total.dm_matches],
	["常胜", "赢下 %d 场爆破", [1, 10, 50], func() -> float: return data.total.wins],
	["连胜", "爆破连赢 %d 场", [2, 4, 7], func() -> float: return data.best.streak],
	["硬仗", "在困难难度赢 %d 场", [1, 5, 20], func() -> float: return data.total.hard_wins],
	["踏遍三图", "在 %d 张地图上赢过", [1, 2, 3], func() -> float: return data.maps.values().filter(func(m: Dictionary) -> bool: return m.w > 0).size()],
	["最有价值", "拿 %d 次 MVP", [5, 25, 100], func() -> float: return data.total.mvps],
	["战士", "击杀 %d 人", [50, 250, 1000], func() -> float: return data.total.kills],
	["神枪手", "爆头击杀 %d 人", [10, 50, 200], func() -> float: return data.total.heads],
	["三杀", "%d 个回合里击杀 3 人以上", [1, 10, 50], func() -> float: return data.total.multi3],
	["一打五", "%d 个回合里击杀 5 人", [1, 3, 10], func() -> float: return data.total.multi5],
	["爆破手", "安放 %d 次炸药包", [5, 25, 100], func() -> float: return data.total.plants],
	["拆弹专家", "拆除 %d 次炸药包", [3, 15, 50], func() -> float: return data.total.defuses],
	["步枪手", "用步枪击杀 %d 人", [30, 150, 500], func() -> float: return _by(["k47", "r4"])],
	["狙击手", "用 N96 击杀 %d 人", [10, 50, 200], func() -> float: return _by(["n96"])],
	["近身战", "用冲锋枪或霰弹枪击杀 %d 人", [20, 100, 300], func() -> float: return _by(["v10", "c9", "s12"])],
	["手枪行家", "用手枪击杀 %d 人", [10, 50, 200], func() -> float: return _by(["g9", "u45", "hawk"])],
	["匕首", "用匕首击杀 %d 人", [1, 5, 20], func() -> float: return _by(["knife"])],
	["投掷手", "用手雷或火焰击杀 %d 人", [3, 15, 50], func() -> float: return _by(["he", "molly", "inc"])],
	["千里之外", "从 %d 米外击杀", [30, 45, 60], func() -> float: return floorf(data.best.longest)],
	["远征队长", "打赢 %d 轮小队远征", [1, 5, 20], func() -> float: return data.total.exp_wins],
	["每天一局", "完成 %d 天的每日远征", [1, 7, 30], func() -> float: return data.total.exp_days],
	["层层加码", "解锁加码第 %d 级", [1, 3, 5], func() -> float: return data.best.exp_ladder],
	["老练的小队", "远征里累计打完 %d 关", [5, 40, 150], func() -> float: return data.total.exp_stages],
	["乱战之王", "死亡竞赛拿 %d 次第一", [1, 5, 20], func() -> float: return data.total.dm_first],
]

static var data := {}
static var locked := false       # 存档来自更新的版本：只看，不覆盖
static var note := ""            # 读取时发现的问题，在生涯页说明

static func _by(ids: Array) -> int:
	var n := 0
	for id: String in ids:
		n += data.guns.get(id, {}).get("k", 0)
	return n

static func blank() -> Dictionary:
	var d := {v = VER, total = {}, best = {}, guns = {}, maps = {}, last = [], streak = 0, daily = {}}
	for k: String in TOTAL:
		d.total[k] = 0
	for k: String in BEST:
		d.best[k] = 0
	return d

static func _num(v: Variant, top := 1e9) -> Variant:
	if (v is float or v is int) and is_finite(v) and v > 0:
		return minf(v, top) if v != floorf(v) else mini(int(minf(v, top)), int(top))
	return 0

## 只取认识的字段和合理的数值；不是存档就返回空
static func clean(raw: Variant) -> Dictionary:
	if not raw is Dictionary or not raw.get("total") is Dictionary or not (raw.get("v") is float or raw.get("v") is int):
		return {}
	var d := blank()
	for k: String in TOTAL:
		d.total[k] = int(_num(raw.total.get(k)))
	if raw.get("best") is Dictionary:
		for k: String in BEST:
			d.best[k] = _num(raw.best.get(k), 10000)
	if raw.get("guns") is Dictionary:
		for id: Variant in raw.guns:
			if id is String and Weapons.DATA.has(id) and raw.guns[id] is Dictionary:
				var g := {}
				for k in ["k", "s", "h"]:
					g[k] = int(_num(raw.guns[id].get(k)))
				d.guns[id] = g
	if raw.get("maps") is Dictionary:
		for m: Dictionary in GameMap.LIST:
			var x: Variant = raw.maps.get(m.id)
			if x is Dictionary:
				d.maps[m.id] = {n = int(_num(x.get("n"))), w = int(_num(x.get("w")))}
	if raw.get("last") is Array:
		for x: Variant in raw.last.slice(-KEEP):
			if x is Dictionary and x.get("map") is String:
				d.last.append({map = x.map.substr(0, 12), dm = x.get("dm") is bool and x.dm, win = x.get("win") is bool and x.win, k = int(_num(x.get("k"), 999)), d = int(_num(x.get("d"), 999)), r = float(_num(x.get("r"), 99))})
	d.streak = int(_num(raw.get("streak"), 100000))
	if raw.get("daily") is Dictionary:       # 日期 -> 那天第一次的成绩；score 为 -1 是打了一半
		var days: Array = raw.daily.keys().filter(func(k: Variant) -> bool: return k is String and k.length() == 10 and raw.daily[k] is Dictionary)
		days.sort()
		for k: String in days.slice(-DAYS):
			var r := {day = k}
			for f: String in ["stages", "left", "kills", "secs"]:
				r[f] = int(_num(raw.daily[k].get(f), 9999))
			r.score = -1 if raw.daily[k].get("score") is float and raw.daily[k].score < 0 or raw.daily[k].get("score") is int and raw.daily[k].score < 0 else int(_num(raw.daily[k].get("score"), 16383))
			d.daily[k] = r
	return d

static func _read(path: String) -> Variant:
	var text := ""
	if path == WEB:
		if OS.has_feature("web"):
			text = str(JavaScriptBridge.eval("(()=>{try{return localStorage.getItem('%s')||''}catch(e){return ''}})()" % WEB))
		if text == "":
			return null
	elif FileAccess.file_exists(path):
		text = FileAccess.get_file_as_string(path)
	else:
		return null
	var j := JSON.new()
	return j.data if j.parse(text) == OK else false

static func load_file() -> void:
	locked = false
	note = ""
	data = blank()
	for p: String in [WEB, PATH, BAK]:
		var raw: Variant = _read(p)
		var d := clean(raw)
		if not d.is_empty():
			data = d
			locked = raw.v > VER
			if locked:
				note = "这份生涯由更新的版本保存，在这个版本里只能查看，不会再记录。"
			elif p == BAK:
				note = "生涯文件损坏了，已用上一场之前的备份恢复。"
			return
		if raw != null and p == PATH:
			DirAccess.copy_absolute(PATH, "user://career.broken.json")
			note = "生涯文件损坏，已另存一份并重新开始记录。"

## 先写临时文件再替换，中途断电也留着上一份
static func save() -> bool:
	if locked:
		return false
	var text := JSON.stringify(data)
	if OS.has_feature("web"):          # 先删再写：写不进去时不留旧的
		JavaScriptBridge.eval("(()=>{try{localStorage.removeItem('%s');localStorage.setItem('%s',%s)}catch(e){}})()" % [WEB, WEB, JSON.stringify(text)])
	var f := FileAccess.open(TMP, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.close()
	if clean(_read(TMP)).is_empty():
		return false
	if not clean(_read(PATH)).is_empty():
		DirAccess.copy_absolute(PATH, BAK)
	return DirAccess.rename_absolute(TMP, PATH) == OK

# ---------- 记录一场 ----------

static func _done() -> Array:
	return CHALLENGES.map(tier)

## 已完成到第几档（0 未完成）
static func tier(c: Array) -> int:
	var v: float = c[3].call()
	return c[2].filter(func(t: int) -> bool: return v >= t).size()

## 大战役：击倒、伤害和时间计进总数，不算场次和连胜
static func record_war(g: WarGame) -> Array:
	if data.is_empty():
		load_file()
	var me := g.player
	if me == null or locked:
		return []
	var t: Dictionary = data.total
	var before := _done()
	for k: String in ["shots", "hits", "dmg"]:
		t[k] += me.rec.get(k)
	t.kills += me.kills
	t.deaths += me.deaths
	t.assists += me.assists
	t.heads += me.rec.head_kills
	t.secs += int(g.clock)
	for id: String in me.rec.guns:
		var x: Dictionary = data.guns.get_or_add(id, {k = 0, s = 0, h = 0})
		x.k += me.rec.guns[id].kills
		x.s += me.rec.guns[id].shots
		x.h += me.rec.guns[id].hits
	var out := []
	var after := _done()
	for i in after.size():
		if after[i] > before[i]:
			out.push_front(["完成挑战：%s · %s" % [CHALLENGES[i][0], TIERS[after[i] - 1]], true])
	if not save():
		out.append(["没能保存生涯数据", false])
	return out.slice(0, 5)

## 比赛结束时调用，返回结算页要显示的几行 [文字, 是否喜报]
static func record(g: Game, win: bool, diff: int) -> Array:
	if data.is_empty():
		load_file()
	var me := g.player
	if me == null or g.practice or g.dm and g.clock < 30.0 or not g.dm and g.history.is_empty():
		return []
	if locked:
		return [[note, false]]
	var r := me.rec
	var t: Dictionary = data.total
	var before := _done()
	var out := []
	var secs := int(g.clock)
	var score := me.kills / maxf(secs / 60.0, 0.1) if g.dm else StatsView.rating(me, g.history.size())
	var past: Array = data.last.filter(func(x: Dictionary) -> bool: return x.dm == g.dm).slice(-10)
	if past.size() >= 3:
		var avg: float = past.reduce(func(a: float, x: Dictionary) -> float: return a + x.r, 0.0) / past.size()
		out.append(["%s %.2f，最近 %d 场平均 %.2f" % ["每分钟击杀" if g.dm else "综合评分", score, past.size(), avg], score > avg * 1.05])
	var best := func(k: String, v: float, text: String) -> void:
		if v > data.best[k]:
			if data.best[k] > 0:
				out.append(["新纪录：" + text, true])
			data.best[k] = v
	for k: String in ["shots", "hits", "dmg"]:
		t[k] += r.get(k)
	t.kills += me.kills
	t.deaths += me.deaths
	t.assists += me.assists
	t.heads += r.head_kills
	t.secs += secs
	if g.dm:
		t.dm_matches += 1
		t.dm_kills += me.kills
		t.dm_secs += secs
		t.dm_first += int(win)
		best.call("dm_kills", me.kills, "死亡竞赛击杀 %d 人" % me.kills)
	else:
		t.matches += 1
		t.wins += int(win)
		t.hard_wins += int(win and diff >= 2)
		t.rounds += g.history.size()
		t.plants += r.plants
		t.defuses += r.defuses
		t.mvps += me.mvps
		t.multi3 += r.multi[3] + r.multi[4] + r.multi[5]
		t.multi5 += r.multi[5]
		data.streak = data.streak + 1 if win else 0
		best.call("streak", data.streak, "连赢 %d 场" % data.streak)
		best.call("kills", me.kills, "单场击杀 %d 人" % me.kills)
		best.call("rating", snappedf(score, 0.01), "综合评分 %.2f" % score)
		for n in range(5, 0, -1):
			if r.multi[n] > 0:
				best.call("multi", n, "一回合击杀 %d 人" % n)
				break
		var m: Dictionary = data.maps.get_or_add(g.map_id, {n = 0, w = 0})
		m.n += 1
		m.w += int(win)
	best.call("longest", snappedf(r.longest, 0.1), "最远击杀 %.0f 米" % r.longest)
	for id: String in r.guns:
		var x: Dictionary = data.guns.get_or_add(id, {k = 0, s = 0, h = 0})
		x.k += r.guns[id].kills
		x.s += r.guns[id].shots
		x.h += r.guns[id].hits
	data.last.append({map = g.map_id, dm = g.dm, win = win, k = me.kills, d = me.deaths, r = snappedf(score, 0.01)})
	if data.last.size() > KEEP:
		data.last.pop_front()
	var after := _done()
	for i in after.size():
		if after[i] > before[i]:
			out.push_front(["完成挑战：%s · %s" % [CHALLENGES[i][0], TIERS[after[i] - 1]], true])
	if not save():
		out.append(["没能保存生涯数据", false])
	return out.slice(0, 5)

# ---------- 小队远征 ----------

## 打完（或输掉）一轮远征。kills 是自己打倒的人数。返回要显示的几行，格式同上
static func record_exp(run: Expedition, kills: int) -> Array:
	if data.is_empty():
		load_file()
	if locked:
		return [[note, false]]
	if run.practice:
		return [["这一轮是练习，不计成绩", false]]
	var before := _done()
	var out := []
	var r := run.result()
	data.total.exp_runs += 1
	data.total.exp_wins += int(run.won)
	data.total.exp_stages += r.stages
	data.total.exp_kills += kills
	if run.won and run.diff >= 1 and run.daily == "" and run.ladder >= data.best.exp_ladder and data.best.exp_ladder < Expedition.LADDER.size():
		data.best.exp_ladder = run.ladder + 1
		out.append(["解锁加码第 %d 级：%s" % [run.ladder + 1, Expedition.LADDER[run.ladder]], true])
	if run.daily != "":
		data.daily[run.daily] = r
		data.total.exp_days += 1
		if r.score > data.best.exp_score:
			if data.best.exp_score > 0:
				out.append(["新纪录：每日远征 %d 分" % r.score, true])
			data.best.exp_score = r.score
	var after := _done()
	for i in after.size():
		if after[i] > before[i]:
			out.push_front(["完成挑战：%s · %s" % [CHALLENGES[i][0], TIERS[after[i] - 1]], true])
	if not save():
		out.append(["没能保存生涯数据", false])
	return out.slice(0, 4)

## 今天的每日远征：空为还没打，score 为 -1 是打了一半
static func daily(day: String) -> Dictionary:
	if data.is_empty():
		load_file()
	return data.daily.get(day, {})

## 一开打就记下，之后重开只能算练习
static func daily_begun(day: String) -> void:
	if not data.daily.has(day) and not locked:
		data.daily[day] = {day = day, score = -1, stages = 0, left = 0, kills = 0, secs = 0}
		save()

## 到今天为止连着打了几天
static func daily_streak(day: String) -> int:
	var t := int(Time.get_unix_time_from_datetime_string(day))
	var n := 0
	if daily(day).get("score", -1) < 0:         # 今天还没打完，从昨天数起
		t -= 86400
	while daily(Time.get_date_string_from_unix_time(t)).get("score", -1) >= 0:
		n += 1
		t -= 86400
	return n

# ---------- 存档码：换浏览器、换电脑、网页版和 Windows 版互转 ----------

static func export_code() -> String:
	var b := Marshalls.raw_to_base64(JSON.stringify(data).to_utf8_buffer().compress(FileAccess.COMPRESSION_DEFLATE))
	return HEAD + b.md5_text().substr(0, 8) + "." + b

## 返回 {data} 或 {why}
static func parse_code(text: String) -> Dictionary:
	var t := "".join(text.split("\n")).replace(" ", "").strip_edges()
	if not t.begins_with(HEAD) or t.length() > 60000:
		return {why = "这不是生涯存档码，请完整复制后再粘贴。"}
	var body := t.substr(HEAD.length() + 9)
	if body == "" or t.substr(HEAD.length(), 9) != body.md5_text().substr(0, 8) + ".":
		return {why = "存档码不完整，请重新复制。"}
	var raw := Marshalls.base64_to_raw(body)
	var txt := raw.decompress_dynamic(400000, FileAccess.COMPRESSION_DEFLATE).get_string_from_utf8() if not raw.is_empty() else ""
	var j := JSON.new()
	if txt == "" or j.parse(txt) != OK:
		return {why = "存档码不完整，请重新复制。"}
	var d := clean(j.data)
	if d.is_empty():
		return {why = "存档码不完整，请重新复制。"}
	if j.data.v > VER:
		return {why = "这个存档来自更新的版本，请先更新游戏。"}
	return {data = d}

static func replace(d: Dictionary) -> bool:
	locked = false
	note = ""
	data = d
	return save()
