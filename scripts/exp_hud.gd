class_name ExpHud
extends Control
## 远征的局内界面：目标、队员状态、救人、撤离与各种标记。

var g: ExpGame
var pc: PlayerControl
var font: Font
var _ban := {}               # 队员阵亡的大字 {t, name, how}

func setup(game: ExpGame, p: PlayerControl) -> void:
	g = game
	pc = p
	font = get_theme_default_font()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	g.lost.connect(func(m: Dictionary) -> void:
		_ban = {t = 5.0, m = m}
		Sfx.ui("round_lose", -14.0))
	g.revived.connect(func(c: Character) -> void:
		if c == pc.c:
			pc.on_spawn())

func _process(dt: float) -> void:
	if g == null:
		return
	if not _ban.is_empty():
		_ban.t -= dt
		if _ban.t <= 0.0:
			_ban = {}
	queue_redraw()

func _w(s: String, sz: int) -> float:
	return font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x

func _text(p: Vector2, s: String, sz: int, col: Color, align := 0) -> float:
	var w := _w(s, sz)
	p.x -= w * [0.0, 0.5, 1.0][align]
	draw_string(font, p + Vector2(1, 1.5), s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, Color(0, 0, 0, 0.65 * col.a))
	draw_string(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, col)
	return w

func _bar(p: Vector2, w: float, h: float, k: float, col: Color) -> void:
	draw_rect(Rect2(p, Vector2(w, h)).grow(2), Color(0, 0, 0, 0.55))
	draw_rect(Rect2(p, Vector2(w * clampf(k, 0.0, 1.0), h)), col)

func _clock(t: float) -> String:
	var s := maxi(0, ceili(t))
	return "%d:%02d" % [s / 60, s % 60]

func _draw() -> void:
	if g == null or g.state == Game.State.OVER or not is_instance_valid(pc.c):
		return
	_marks()
	_top()
	_squad()
	if g.state == Game.State.FREEZE:
		_brief()
	_use()
	if not _ban.is_empty() and g.state == Game.State.LIVE:
		var a := minf(_ban.t, 1.0)
		var y := size.y * 0.30
		_text(Vector2(size.x * 0.5, y), "%s 牺牲了" % _ban.m.name, 34, Color(UiKit.BAD, a), 1)
		_text(Vector2(size.x * 0.5, y + 32), Expedition.fate(_ban.m), 18, Color(UiKit.TEXT, a), 1)

## 目标与时间
func _top() -> void:
	var x := size.x * 0.5
	var d: Dictionary = Expedition.KINDS[g.kind]
	var goal: String = d.goal
	var sub := ""
	var t := g.time_left
	var hot := false
	match g.kind:
		"raid":
			sub = "头目在 A 点或 B 点" if not g.chief_known else "头目在 %s 点一带" % "AB"[g.zone]
			hot = t < 40.0
		"hold":
			goal = "守住据点"
			sub = "第 %d / %d 波" % [g.wave, g.waves.size()] if g.wave > 0 else "敌人马上就到"
			if g.wave >= g.waves.size():
				sub = "最后一波，还剩 %d 人" % g.alive_foes()
		"bomb":
			if g.phase == 0:
				goal = "拆掉 %s 点的炸药包" % "AB"[g.zone]
				sub = "爆炸前拆完"
				hot = t < 45.0
			else:
				goal = "赶到撤离点"
				sub = "到时间就不等了"
				hot = t < 30.0
	if g.state == Game.State.FREEZE:
		hot = false
	draw_rect(Rect2(x - 180, 14, 360, 62), Color(0.05, 0.05, 0.05, 0.74))
	draw_rect(Rect2(x - 180, 14, 4, 62), UiKit.ACC)
	_text(Vector2(x - 162, 40), goal, 21, UiKit.TEXT)
	_text(Vector2(x - 162, 65), sub, 16, UiKit.DIM)
	if not (g.kind == "hold" and g.wave >= g.waves.size()):
		_text(Vector2(x + 166, 54), _clock(t), 29, UiKit.BAD if hot else UiKit.TEXT, 2)
	var y := 98.0
	if g.kind != "hold" and g.state == Game.State.LIVE:
		_text(Vector2(x, y), "还没被发现" if g.alarm < 0.0 else "已经暴露", 16, UiKit.GOOD if g.alarm < 0.0 else UiKit.BAD, 1)
	if g.cap > 0.0:
		_text(Vector2(x, y + 22), "据点正在被占领，快回去", 19, UiKit.BAD, 1)
		_bar(Vector2(x - 130, y + 32), 260, 8, g.cap / ExpGame.CAP_TIME, UiKit.BAD)

func _squad() -> void:
	var y := 292.0
	for r: Array in g.roster:
		var c: Character = r[0]
		var m: Dictionary = r[1]
		var mine: bool = not g.body.is_empty() and m.name == g.body.name         # 你正在用他的身子
		var dn := g.downed.filter(func(d: Dictionary) -> bool: return d.c == (g.lead if mine else c))
		var hp := g.lead.hp if mine else c.hp
		var up: bool = m.alive and (g.lead.alive if mine else c.alive)
		draw_rect(Rect2(24, y, 208, 38), Color(0.05, 0.05, 0.05, 0.62))
		draw_rect(Rect2(24, y, 3, 38), Game.TEAM_COLORS[1] if up else UiKit.BAD)
		var col := UiKit.TEXT if up else Color(UiKit.TEXT, 0.4)
		var w := _text(Vector2(36, y + 21), m.name, 18, col)
		_text(Vector2(42 + w, y + 21), "（你）" if mine else Expedition.ROLES[m.role].name, 14, Color(col, col.a * 0.6))
		if up:
			_text(Vector2(224, y + 21), str(hp), 17, UiKit.TEXT if hp > 35 else UiKit.BAD, 2)
			draw_rect(Rect2(36, y + 29, 188, 4), Color(1, 1, 1, 0.12))
			draw_rect(Rect2(36, y + 29, 188.0 * hp / 100.0, 4), Game.TEAM_COLORS[1] if hp > 35 else UiKit.BAD)
		elif not dn.is_empty():
			_text(Vector2(224, y + 21), "待救 %d 秒" % ceili(dn[0].t), 15, UiKit.BAD, 2)
			_bar(Vector2(36, y + 29), 188, 4, dn[0].t / ExpGame.DOWN_TIME, UiKit.BAD)
		else:
			_text(Vector2(224, y + 21), "牺牲", 15, UiKit.BAD, 2)
		y += 44
	if g.run.has("mortar"):
		_text(Vector2(28, y + 18), "[%s] 迫击炮  还有 %d 次" % [Settings.key("cmd3"), g.shells], 16, UiKit.TEXT if g.shells > 0 else UiKit.DIM)

## 地图上的目标：离得远也看得见，出了画面就贴在边上
func _marks() -> void:
	var cam := pc.cam
	var smoke := g.in_smoke(cam.global_position) > 0.5
	for e: Character in g.scans:
		if e.alive and g.scans[e] > g.clock and not cam.is_position_behind(e.chest_pos()):
			var p := cam.unproject_position(e.chest_pos())
			var a := clampf(g.scans[e] - g.clock, 0.0, 1.0) * 0.9
			draw_colored_polygon(PackedVector2Array([p + Vector2(0, -8), p + Vector2(7, 0), p + Vector2(0, 8), p + Vector2(-7, 0)]), Color(1.0, 0.25, 0.15, a * 0.8))
			if e == g.chief:
				_text(p + Vector2(0, -14), "头目", 16, Color(UiKit.BAD, a), 1)
	if g.chief and g.chief.alive and g.chief_known and g.spotted.get(g.chief, 0.0) > g.clock and not smoke and g.scans.get(g.chief, 0.0) < g.clock:
		_mark(g.chief.head_pos() + Vector3.UP * 0.35, "头目", UiKit.BAD, false)
	match g.kind:
		"raid":
			if not g.chief_known:
				for z in 2:
					_mark(g.map.site_center(z) + Vector3.UP * 2.0, "AB"[z], UiKit.ACC)
			else:
				_mark(g.point + Vector3.UP * 2.0, "AB"[g.zone], UiKit.ACC)
		"hold":
			_mark(g.point + Vector3.UP * 2.0, "据点", UiKit.BAD if g.cap > 0.0 else UiKit.ACC)
		"bomb":
			if g.phase == 0 and g.bomb.has("pos"):
				_mark(g.bomb.pos + Vector3.UP * 1.0, "炸药包", UiKit.ACC)
			elif g.phase == 1:
				_mark(g.exit_pos + Vector3.UP * 1.6, "撤离点", UiKit.GOOD)
	for d: Dictionary in g.downed:
		if d.c != pc.c:
			_mark(d.pos + Vector3.UP * 0.6, "救 %s  %d 秒" % [d.c.display_name, ceili(d.t)], UiKit.BAD)

func _mark(at: Vector3, s: String, col: Color, edge := true) -> void:
	var cam := pc.cam
	var d := cam.global_position.distance_to(at)
	if d < 3.0:
		return
	var p := cam.unproject_position(at)
	var r := Rect2(Vector2(270, 130), size - Vector2(540, 330))
	var out := cam.is_position_behind(at) or not r.has_point(p)
	if out:
		if not edge:
			return
		var m := r.get_center()
		var dir := p - m
		if cam.is_position_behind(at):
			dir = -dir
			if absf(dir.y) < 40.0:
				dir.y = r.size.y
		var k := minf(r.size.x * 0.5 / maxf(absf(dir.x), 0.01), r.size.y * 0.5 / maxf(absf(dir.y), 0.01))
		p = m + dir * k
	var a := 0.55 if (p - size * 0.5).length() < 110.0 else 0.95      # 别挡住准星
	draw_circle(p, 5.0, Color(0, 0, 0, 0.6 * a))
	draw_circle(p, 3.6, Color(col, a))
	_text(p + Vector2(0, -12), s, 17, Color(col, a), 1)
	_text(p + Vector2(0, 22), "%d 米" % roundi(d), 14, Color(UiKit.TEXT, a * 0.8), 1)

## 救人、等撤离时屏幕中下方的提示
func _use() -> void:
	var x := size.x * 0.5
	var y := size.y * 0.66
	var c := pc.c
	if g.state != Game.State.LIVE:
		return
	if not c.alive:
		for d: Dictionary in g.downed:
			if d.c == c:
				_text(Vector2(x, size.y * 0.40), "你倒下了，等队员来救  %d 秒" % ceili(d.t), 25, UiKit.BAD, 1)
				if d.by:
					_bar(Vector2(x - 150, size.y * 0.40 + 16), 300, 9, d.k / ExpGame.SAVE_TIME, UiKit.GOOD)
		return
	for d: Dictionary in g.downed:
		if d.pos.distance_to(c.global_position) < 1.9:
			_text(Vector2(x, y), "按住 [%s] 救 %s" % [Settings.key("use"), d.c.display_name], 21, UiKit.TEXT, 1)
			_bar(Vector2(x - 150, y + 12), 300, 9, d.k / ExpGame.SAVE_TIME, UiKit.GOOD)
			return
	if g.phase == 1 and c.global_position.distance_to(g.exit_pos) < ExpGame.EXIT_R:
		var far := 0
		for o in g.team_chars(1):
			if o.global_position.distance_to(g.exit_pos) >= ExpGame.EXIT_R + 2.0:
				far += 1
		_text(Vector2(x, y), "%.1f 秒后出发" % g.exit_t, 25, UiKit.GOOD, 1)
		_text(Vector2(x, y + 28), "还有 %d 人没到。走出圈子可以等他们" % far if far > 0 else "人齐了，守住", 18, UiKit.BAD if far > 0 else UiKit.TEXT, 1)

func _brief() -> void:
	var d: Dictionary = Expedition.KINDS[g.kind]
	var w := 760.0
	var o := Vector2(size.x * 0.5 - w * 0.5, size.y * 0.20)
	draw_rect(Rect2(o, Vector2(w, 158)), Color(0.05, 0.05, 0.05, 0.82))
	draw_rect(Rect2(o, Vector2(w, 4)), UiKit.ACC)
	_text(o + Vector2(24, 44), "第 %d 关  %s" % [g.run.stage + 1, d.name], 29, UiKit.TEXT)
	draw_multiline_string(font, o + Vector2(24, 76), d.text, HORIZONTAL_ALIGNMENT_LEFT, w - 48, 18, 2, UiKit.DIM)
	var k := func(a: String) -> String: return "[" + Settings.key(a) + "]"
	_text(o + Vector2(24, 140), "指挥：%s 跟我来   %s 守准星指的地方   %s 原地防守   %s 自由行动" % [k.call("cmd1"), k.call("cmd2"), k.call("cmd4"), k.call("cmd5")], 17, UiKit.TEXT)
