class_name StatsView
extends Control
## 赛后“我的数据”页：关键指标、各武器表现、对局进程。

var game: Game
var me: Character
var font: Font

const W := 1040.0

func setup(g: Game) -> void:
	game = g
	me = g.player
	font = get_theme_default_font()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	queue_redraw()

func _t(x: float, y: float, s: String, sz: int, col := UiKit.TEXT, align := 0) -> void:
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
	draw_string(font, Vector2(x - w * 0.5 * align, y), s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, col)

## 综合评分：参照通行的击杀、存活、多杀加权，1.00 为平均水平
static func rating(c: Character, rounds: int) -> float:
	var n := maxf(rounds, 1.0)
	var multi := 0.0
	for k in range(1, 6):
		multi += k * k * c.rec.multi[k]
	return (c.kills / n / 0.679 + 0.7 * clampf(1.0 - c.deaths / n, 0.0, 1.0) / 0.317 + multi / n / 1.277) / 2.7

func _draw() -> void:
	if game == null or me == null:
		return
	var r := me.rec
	var rounds := maxi(game.history.size(), 1)
	var guns := r.guns.keys().filter(func(k: String) -> bool: return WeaponModel.GUNS.has(k))
	guns.sort_custom(func(a: String, b: String) -> bool: return r.guns[a].kills > r.guns[b].kills if r.guns[a].kills != r.guns[b].kills else r.guns[a].dmg > r.guns[b].dmg)
	guns = guns.slice(0, 6)
	var h := 262.0 + 46.0 + maxi(guns.size(), 1) * 46.0 + (124.0 if not game.dm else 18.0)
	var o := Vector2(maxf(size.x * 0.5 - W * 0.5, 478.0), size.y * 0.5 - h * 0.5)
	var w := minf(W, size.x - o.x - 48.0)
	draw_rect(Rect2(o - Vector2(28, 24), Vector2(w + 56, h + 48)), Color(0.04, 0.04, 0.04, 0.93))
	draw_rect(Rect2(o - Vector2(28, 24), Vector2(5, h + 48)), Game.TEAM_COLORS[me.team])
	# --- 关键指标 ---
	var tiles: Array = []
	if game.dm:
		var mins := maxf(game.clock / 60.0, 0.1)
		tiles.append(["名次", "%d / %d" % [game.ranking().find(me) + 1, game.chars.size()]])
		tiles.append(["每分钟击杀", "%.1f" % (me.kills / mins)])
	else:
		tiles.append(["综合评分", "%.2f" % rating(me, rounds)])
		tiles.append(["每回合伤害", "%.0f" % (r.dmg / float(rounds))])
	tiles.append(["命中率", "%.0f%%" % r.accuracy()])
	tiles.append(["爆头击杀", "%.0f%%" % (100.0 * r.head_kills / maxi(me.kills, 1))])
	var tw := (w - 3 * 14.0) / 4.0
	for i in 4:
		var q := Rect2(o.x + i * (tw + 14.0), o.y, tw, 112)
		draw_rect(q, Color(1, 1, 1, 0.045))
		draw_rect(Rect2(q.position, Vector2(tw, 3)), UiKit.ACC if i == 0 else Color(1, 1, 1, 0.14))
		_t(q.position.x + 20, q.position.y + 36, tiles[i][0], 18, UiKit.DIM)
		_t(q.position.x + 20, q.position.y + 90, tiles[i][1], 44, UiKit.ACC if i == 0 else UiKit.TEXT)
	# --- 次要数字 ---
	var small := [["击杀", me.kills], ["死亡", me.deaths], ["助攻", me.assists], ["总伤害", r.dmg], ["最高连杀", r.best_streak], ["最远击杀", "%.0f 米" % r.longest]]
	if not game.dm:
		small.append(["安放 / 拆除", "%d / %d" % [r.plants, r.defuses]])
		small.append(["MVP", me.mvps])
	var sw := w / small.size()
	for i in small.size():
		var x := o.x + sw * (i + 0.5)
		_t(x, o.y + 168, str(small[i][1]), 27, UiKit.TEXT, 1)
		_t(x, o.y + 194, small[i][0], 16, UiKit.DIM, 1)
		if i > 0:
			draw_line(Vector2(o.x + sw * i, o.y + 146), Vector2(o.x + sw * i, o.y + 194), Color(1, 1, 1, 0.09), 1.0)
	# --- 武器 ---
	var y := o.y + 232
	var cx := [0.40, 0.53, 0.66, 0.80, 0.94]
	_t(o.x + 4, y, "武器表现", 20)
	for i in 5:
		_t(o.x + w * cx[i], y, ["击杀", "伤害", "开火", "命中率", "爆头率"][i], 16, UiKit.DIM, 1)
	y += 14
	if guns.is_empty():
		_t(o.x + w * 0.5, y + 32, "这一局还没有开过枪", 18, UiKit.DIM, 1)
	for i in guns.size():
		var id: String = guns[i]
		var g: Dictionary = r.guns[id]
		if i % 2 == 0:
			draw_rect(Rect2(o.x, y, w, 44), Color(1, 1, 1, 0.03))
		WeaponModel.draw_icon(self, id, Rect2(o.x + 10, y + 8, 104, 28), Color(UiKit.TEXT, 0.9))
		_t(o.x + 130, y + 30, Weapons.d(id).name, 19)
		var melee: bool = g.shots == 0
		var vals := [str(g.kills), str(g.dmg), "—" if melee else str(g.shots), "—" if melee else "%.0f%%" % (100.0 * g.hits / g.shots), "—" if melee else "%.0f%%" % (100.0 * g.heads / maxi(g.hits, 1))]
		for k in 5:
			_t(o.x + w * cx[k], y + 30, vals[k], 20, UiKit.ACC if k == 0 and g.kills > 0 else UiKit.TEXT, 1)
		y += 46
	if game.dm:
		return
	# --- 对局进程 ---
	y = o.y + h - 96
	_t(o.x + 4, y, "对局进程", 20)
	_t(o.x + w, y, "每格一回合：颜色为胜负，数字为你的击杀", 15, UiKit.DIM, 2)
	var mine := game.group(me)
	var n := game.history.size()
	var bw := minf((w - (n - 1) * 4.0) / maxi(n, 1), 52.0)
	for i in n:
		var e: Dictionary = game.history[i]
		var win: bool = e.group == mine
		var q := Rect2(o.x + i * (bw + 4.0), y + 16, bw, 52)
		draw_rect(q, Color(UiKit.GOOD if win else UiKit.BAD, 0.30 if win else 0.20))
		draw_rect(Rect2(q.position.x, q.end.y - 4, bw, 4), UiKit.GOOD if win else UiKit.BAD)
		_t(q.position.x + bw * 0.5, q.position.y + 32, str(e.kills), 21, UiKit.TEXT if e.kills > 0 else Color(UiKit.TEXT, 0.3), 1)
		if i % 2 == 0 or bw > 30.0:
			_t(q.position.x + bw * 0.5, q.end.y + 18, str(e.round), 13, UiKit.DIM, 1)
