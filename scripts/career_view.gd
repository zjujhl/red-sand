class_name CareerView
extends Control
## 生涯页的图形部分：总览（数字、走势、地图与武器）和挑战卡片。

var page := 0
var font: Font

func setup(p: int) -> void:
	page = p
	font = get_theme_default_font()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(900, 552 if p == 0 else 604)

func _t(x: float, y: float, s: String, sz: int, col := UiKit.TEXT, align := 0) -> void:
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
	draw_string(font, Vector2(x - w * 0.5 * align, y), s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, col)

func _draw() -> void:
	if Career.data.is_empty():
		return
	if page == 0:
		_overview()
	else:
		_challenges()

func _overview() -> void:
	var t: Dictionary = Career.data.total
	var b: Dictionary = Career.data.best
	var w := size.x
	var tiles := [["爆破胜率", "%.0f%%" % (100.0 * t.wins / maxi(t.matches, 1)) if t.matches > 0 else "—", "%d 场 %d 胜" % [t.matches, t.wins]],
		["击杀 / 死亡", "%.2f" % (float(t.kills) / maxi(t.deaths, 1)) if t.kills + t.deaths > 0 else "—", "%d / %d" % [t.kills, t.deaths]],
		["爆头击杀", "%.0f%%" % (100.0 * t.heads / maxi(t.kills, 1)) if t.kills > 0 else "—", "%d 次" % t.heads],
		["命中率", "%.0f%%" % (100.0 * t.hits / maxi(t.shots, 1)) if t.shots > 0 else "—", "开火 %d 发" % t.shots]]
	var tw := (w - 42.0) / 4.0
	for i in 4:
		var q := Rect2(i * (tw + 14.0), 0, tw, 128)
		draw_rect(q, Color(1, 1, 1, 0.045))
		draw_rect(Rect2(q.position, Vector2(tw, 3)), UiKit.ACC if i == 0 else Color(1, 1, 1, 0.14))
		_t(q.position.x + 18, 32, tiles[i][0], 17, UiKit.DIM)
		_t(q.position.x + 18, 82, tiles[i][1], 42, UiKit.ACC if i == 0 else UiKit.TEXT)
		_t(q.position.x + 18, 112, tiles[i][2], 16, UiKit.DIM)
	var small := [["单场最多击杀", str(int(b.kills))], ["最高评分", "%.2f" % b.rating], ["最长连胜", str(int(b.streak))], ["最远击杀", "%.0f 米" % b.longest], ["MVP", str(t.mvps)], ["安放 / 拆除", "%d / %d" % [t.plants, t.defuses]], ["游戏时间", "%.1f 小时" % (t.secs / 3600.0)]]
	var sw := w / small.size()
	for i in small.size():
		_t(sw * (i + 0.5), 172, small[i][1], 24, UiKit.TEXT, 1)
		_t(sw * (i + 0.5), 196, small[i][0], 15, UiKit.DIM, 1)
	# 最近爆破对局的评分走势
	var last: Array = Career.data.last.filter(func(x: Dictionary) -> bool: return not x.dm).slice(-20)
	_t(4, 244, "最近的爆破对局", 19)
	_t(w, 244, "柱高为综合评分，横线是 1.00；绿色为获胜", 15, UiKit.DIM, 2)
	var box := Rect2(0, 256, w, 92)
	draw_rect(box, Color(1, 1, 1, 0.03))
	if last.is_empty():
		_t(w * 0.5, 308, "打完一场爆破就会出现在这里", 18, UiKit.DIM, 1)
	var bw := w / 20.0
	for i in last.size():
		var h := clampf(last[i].r / 2.0, 0.03, 1.0) * 84.0
		draw_rect(Rect2(i * bw + 5, box.end.y - h, bw - 10, h), Color(UiKit.GOOD if last[i].win else UiKit.BAD, 0.75))
	draw_line(Vector2(0, box.end.y - 42), Vector2(w, box.end.y - 42), Color(1, 1, 1, 0.22), 1.0)
	# 地图与武器
	_t(4, 390, "地图", 19)
	var y := 400.0
	for m: Dictionary in GameMap.LIST:
		var x: Dictionary = Career.data.maps.get(m.id, {n = 0, w = 0})
		_t(4, y + 24, m.name, 18)
		_t(w * 0.42, y + 24, "%d 场，胜 %d" % [x.n, x.w] if x.n > 0 else "还没打过", 17, UiKit.DIM, 2)
		y += 34
	_t(w * 0.5, 390, "常用武器", 19)
	var ids: Array = Career.data.guns.keys().filter(func(k: String) -> bool: return Career.data.guns[k].k > 0 and WeaponModel.GUNS.has(k))
	ids.sort_custom(func(a: String, c: String) -> bool: return Career.data.guns[a].k > Career.data.guns[c].k)
	if ids.is_empty():
		_t(w * 0.5, 424, "还没有击杀记录", 17, UiKit.DIM)
	y = 400.0
	for id: String in ids.slice(0, 3):
		var x: Dictionary = Career.data.guns[id]
		WeaponModel.draw_icon(self, id, Rect2(w * 0.5, y + 5, 86, 24), Color(UiKit.TEXT, 0.9))
		_t(w * 0.5 + 104, y + 24, Weapons.d(id).name, 18)
		_t(w, y + 24, "击杀 %d" % x.k + ("，命中 %.0f%%" % (100.0 * x.h / x.s) if x.s > 0 else ""), 17, UiKit.DIM, 2)
		y += 34
	var e := "还没打完过小队远征" if t.exp_runs == 0 else "小队远征：打了 %d 轮，打赢 %d 轮，过了 %d 关，打倒 %d 人" % [t.exp_runs, t.exp_wins, t.exp_stages, t.exp_kills]
	if t.exp_days > 0:
		e += "；每日远征 %d 天，最高 %d 分" % [t.exp_days, b.exp_score]
	_t(4, 534, e, 17, UiKit.DIM)

const MEDAL := [Color(1, 1, 1, 0.14), Color(0.78, 0.50, 0.30), Color(0.78, 0.80, 0.84), Color(0.98, 0.78, 0.30)]

func _challenges() -> void:
	var cw := (size.x - 16.0) / 2.0
	for i in Career.CHALLENGES.size():
		var c: Array = Career.CHALLENGES[i]
		var o := Vector2((i % 2) * (cw + 16.0), (i / 2) * 50.0)
		var n := Career.tier(c)
		var v: float = c[3].call()
		var goal: int = c[2][mini(n, 2)]
		draw_rect(Rect2(o, Vector2(cw, 45)), Color(1, 1, 1, 0.04 if n < 3 else 0.075))
		for k in 3:
			draw_circle(o + Vector2(20 + k * 17, 23), 6.5, MEDAL[k + 1] if k < n else MEDAL[0], true, -1.0, true)
		_t(o.x + 74, o.y + 20, c[0], 17, UiKit.TEXT)
		_t(o.x + 74, o.y + 38, c[1] % goal, 15, UiKit.DIM)
		if n < 3:
			_t(o.x + cw - 12, o.y + 21, "%d / %d" % [int(v), goal], 16, UiKit.DIM, 2)
			draw_rect(Rect2(o.x + cw - 112, o.y + 31, 100, 5), Color(1, 1, 1, 0.10))
			draw_rect(Rect2(o.x + cw - 112, o.y + 31, 100.0 * clampf(v / goal, 0.0, 1.0), 5), UiKit.ACC)
		else:
			_t(o.x + cw - 12, o.y + 29, "全部完成", 16, MEDAL[3], 2)
