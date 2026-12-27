class_name WarHud
extends ExpHud
## 大战役的局内界面：双方兵力、占领进度、一班的人、战况、目标标记、压制感；按住计分板键看整个战场。

var w: WarGame
var _news: Array = []             # {t, text, team}
var _map: Texture2D
var _supp := 0.0
var _edge: GradientTexture2D


func setup(game: Game, p: PlayerControl) -> void:
	super(game, p)
	w = game as WarGame
	side_gap = 305.0
	_map = w.map.radar_texture()
	w.news.connect(func(text: String, team: int) -> void:
		_news.append({t = 9.0, text = text, team = team})
		_news = _news.slice(-4))
	w.player_back.connect(pc.on_spawn)
	var gr := Gradient.new()
	gr.set_color(0, Color(1, 1, 1, 0))
	gr.set_color(1, Color(1, 1, 1, 1))
	gr.add_point(0.45, Color(1, 1, 1, 0.0))
	_edge = GradientTexture2D.new()
	_edge.gradient = gr
	_edge.fill = GradientTexture2D.FILL_RADIAL
	_edge.fill_from = Vector2(0.5, 0.5)
	_edge.fill_to = Vector2(1.0, 1.0)


func _process(dt: float) -> void:
	if g == null:
		return
	for q: Dictionary in _news:
		q.t -= dt
	_news = _news.filter(func(q: Dictionary) -> bool: return q.t > 0.0)
	_supp = lerpf(_supp, pc.c.supp if pc.c.alive else 0.0, 1.0 - exp(-dt * 7.0))
	if pc.c.alive and pc.c.supp > 0.3:       # 子弹贴着头飞：手抖
		w.fx.shake = maxf(w.fx.shake, pc.c.supp * 0.42)
	super(dt)


func _draw() -> void:
	if g == null or g.state == Game.State.OVER:
		return
	_put.clear()
	if _supp > 0.05:
		draw_texture_rect(_edge, Rect2(Vector2.ZERO, size), false, Color(0.02, 0.02, 0.02, 0.85 * _supp))
	_goals()
	_top()
	_squad()
	_reports()
	if not pc.c.alive:
		_waiting()
	elif Settings.key_tips and not Input.is_action_pressed("score"):
		_keys()
	if Input.is_action_pressed("score"):
		_field()


## 双方兵力、时间、正在争夺的阵地
func _top() -> void:
	var cx := size.x * 0.5
	draw_rect(Rect2(cx - 52, 14, 104, 46), Color(0.05, 0.05, 0.05, 0.8))
	_text(Vector2(cx, 47), _clock(w.time_left), 27, UiKit.BAD if w.time_left < 120.0 else UiKit.TEXT, 1)
	for t in 2:
		var col: Color = Game.TEAM_COLORS[t]
		var d := -1.0 if t == 0 else 1.0
		var x := cx + d * 58.0 - (250.0 if t == 0 else 0.0)
		draw_rect(Rect2(x, 14, 250, 46), Color(col, 0.26).blend(Color(0, 0, 0, 0.45)))
		var k := float(w.men[t]) / maxf(w.full[t], 1.0)
		draw_rect(Rect2(x + 12, 46, 226, 6), Color(1, 1, 1, 0.12))
		var bw := 226.0 * k
		draw_rect(Rect2(x + 12 + (226.0 - bw if t == 0 else 0.0), 46, bw, 6), col)
		_text(Vector2(x + (238 if t == 0 else 12), 39), str(w.men[t]), 25, col, 2 if t == 0 else 0)
		_text(Vector2(x + (12 if t == 0 else 238), 37), "敌军兵力" if t != pc.c.team else "我军兵力", 15, UiKit.DIM, 0 if t == 0 else 2)
	# 脚下这块阵地
	var z := w.zone_at(pc.c.global_position) if pc.c.alive else 255
	if z < 255:
		var s := w.sectors[z]
		var mine := s.own == pc.c.team
		var n: Array = s.n
		var line := ""
		var col := UiKit.TEXT
		if not mine and not w.can_take(s, pc.c.team):
			line = "先拿下前一排的两块阵地，才能占%s" % s.name if w.touches(s, pc.c.team) else "%s离战线太远，现在还占不下来" % s.name
			col = UiKit.DIM
		elif not mine:
			line = "正在占领 %s" % s.name if n[pc.c.team] > n[1 - pc.c.team] else "%s里还有 %d 个敌人" % [s.name, n[1 - pc.c.team]]
			col = UiKit.GOOD if n[pc.c.team] > n[1 - pc.c.team] else UiKit.BAD
		elif s.cap > 0.0:
			line = "守住 %s" % s.name
			col = UiKit.BAD
		elif w.at_flag(pc.c):
			line = "旗帜旁边：正在包扎、补弹药" if pc.c.hp < 100 or pc.c.weapons[0] and pc.c.weapons[0].reserve < w._reserve(pc.c.weapons[0]) else ""
			col = UiKit.GOOD
		if line != "":
			draw_rect(Rect2(cx - 170, 72, 340, 44 if s.cap > 0.0 else 30), Color(0, 0, 0, 0.55))
			_text(Vector2(cx, 93), line, 18, col, 1)
			if s.cap > 0.0:
				_bar(Vector2(cx - 150, 103), 300, 7, s.cap, Game.TEAM_COLORS[1 - s.own])


func _squad() -> void:
	var y := 292.0
	for c: Character in w.brain[pc.c.team].squads[0].men:
		if c == pc.c:
			continue
		draw_rect(Rect2(24, y, 208, 32), Color(0.05, 0.05, 0.05, 0.58))
		draw_rect(Rect2(24, y, 3, 32), Game.TEAM_COLORS[c.team] if c.alive else UiKit.BAD)
		var col := UiKit.TEXT if c.alive else Color(UiKit.TEXT, 0.35)
		var nw := _text(Vector2(36, y + 19), c.display_name, 17, col)
		_text(Vector2(42 + nw, y + 19), WarGame.role_name(c.role), 13, Color(col, col.a * 0.6))
		if c.alive:
			_text(Vector2(224, y + 19), str(c.hp), 15, UiKit.TEXT if c.hp > 35 else UiKit.BAD, 2)
			draw_rect(Rect2(36, y + 25, 188, 3), Color(1, 1, 1, 0.12))
			draw_rect(Rect2(36, y + 25, 188.0 * c.hp / 100.0, 3), Game.TEAM_COLORS[c.team] if c.hp > 35 else UiKit.BAD)
		else:
			_text(Vector2(224, y + 19), "等援兵", 14, UiKit.BAD, 2)
		y += 36


## 战况：右上角击杀信息下面
func _reports() -> void:
	var y := 262.0
	for q: Dictionary in _news:
		var a := clampf(q.t, 0.0, 1.0)
		var tw := _w(q.text, 17) + 26.0
		draw_rect(Rect2(size.x - 24 - tw, y, tw, 28), Color(0.05, 0.05, 0.05, 0.66 * a))
		draw_rect(Rect2(size.x - 27, y, 3, 28), Color(Game.TEAM_COLORS[q.team], a))
		_text(Vector2(size.x - 38, y + 20), q.text, 17, Color(UiKit.TEXT, a), 2)
		y += 32


## 目标：主攻的那块、快丢的那块、命令指着的地方
func _goals() -> void:
	var b: WarBrain = w.brain[pc.c.team]
	for s in w.sectors:
		if s.id == b.goal:
			_mark(s.pos + Vector3.UP * 2.6, "主攻  " + s.name, UiKit.ACC)
		elif s.own == pc.c.team and s.cap > 0.05:
			_mark(s.pos + Vector3.UP * 2.6, "告急  " + s.name, UiKit.BAD)
	var k: String = b.order.get("kind", "")
	if k in ["go", "fire"] and pc.c.alive:
		_mark(b.order.pos + Vector3.UP * 0.4, "压制" if k == "fire" else "守在这里", UiKit.GOOD, false)


func _waiting() -> void:
	var cx := size.x * 0.5
	var y := size.y * 0.375
	draw_rect(Rect2(cx - 330, y - 34, 660, 118), Color(0.05, 0.05, 0.05, 0.72))
	var more: bool = w.men[pc.c.team] > w.alive_count(pc.c.team)
	_text(Vector2(cx, y), "下一批援兵 %d 秒后上来" % ceili(maxf(w.wave[pc.c.team], 3.0 - pc.c.death_t)) if more else "没有援兵了，接管一名队友接着打", 24, UiKit.TEXT, 1)
	var l := WarGame.CLASSES.keys()
	var x := cx - 300.0
	for i in l.size():
		var on: bool = w.role == l[i]
		draw_rect(Rect2(x, y + 16, 144, 32), Color(UiKit.ACC, 0.35) if on else Color(1, 1, 1, 0.06))
		_text(Vector2(x + 72, y + 38), "[%s] %s" % [Settings.key("slot%d" % (i + 1)), WarGame.CLASSES[l[i]].name], 17, UiKit.TEXT if on else UiKit.DIM, 1)
		x += 152
	_text(Vector2(cx, y + 70), "换一个兵种：%s" % WarGame.CLASSES[w.role].note, 15, UiKit.DIM, 1)


func _keys() -> void:
	var l := []
	for i in WarGame.RADIO.size():
		l.append(["cmd%d" % (i + 1), WarGame.RADIO[i][1] + ["", "（准星处）", "（准星处）", "", ""][i]])
	l.append(["score", "按住看战场地图"])
	var tw := 0.0
	for q: Array in l:
		tw = maxf(tw, _w(q[1], 16) + _w("[%s]" % Settings.key(q[0]), 16) + 8.0)
	var y := size.y * 0.5 + 10.0
	draw_rect(Rect2(size.x - 48 - tw, y - 22, tw + 24, l.size() * 24.0 + 10), Color(0.05, 0.05, 0.05, 0.5))
	for i in l.size():
		var q: Array = l[i]
		var on: bool = i < WarGame.RADIO.size() and w.brain[pc.c.team].order.get("kind", "follow") == WarGame.RADIO[i][0]
		_text(Vector2(size.x - 36, y), q[1], 16, UiKit.ACC if on else Color(UiKit.TEXT, 0.9), 2)
		_text(Vector2(size.x - 44 - _w(q[1], 16), y), "[%s]" % Settings.key(q[0]), 16, UiKit.ACC, 2)
		y += 24


## 整个战场：谁占着哪块、战线在哪、各班在干什么
func _field() -> void:
	var world := w.map.size_m()
	var h := size.y - 130.0
	var k := h / world.y
	var mw := world.x * k
	var o := Vector2(size.x * 0.5 - mw - 10.0, 84.0)
	draw_rect(Rect2(o - Vector2(20, 14), Vector2(mw + 480, h + 28)), Color(0.04, 0.04, 0.04, 0.95))
	draw_rect(Rect2(o, Vector2(mw, h)), Color(0.12, 0.115, 0.10))
	draw_texture_rect(_map, Rect2(o, Vector2(mw, h)), false, Color(1, 1, 1, 0.8))
	var me := pc.c.team
	for s in w.sectors:
		draw_rect(Rect2(o + s.area.position * k, s.area.size * k), Color(Game.TEAM_COLORS[s.own], 0.2))
	for i in range(0, w.front.size(), 2):
		draw_line(o + w.front[i] * k, o + w.front[i + 1] * k, Color(0, 0, 0, 0.7), 7.0)
		draw_line(o + w.front[i] * k, o + w.front[i + 1] * k, Color(1.0, 0.86, 0.3), 3.5)
	for c in w.chars:
		if c.alive and (c.team == me or w.spotted.get(c, 0.0) > w.clock):
			var p := o + Vector2(c.global_position.x, c.global_position.z) * k
			draw_circle(p, 3.6 if c.squad == 0 and c.team == me else 2.4, Color.WHITE if c == pc.c else (Game.TEAM_COLORS[me].lightened(0.35) if c.squad == 0 and c.team == me else Game.TEAM_COLORS[c.team]))
	var b: WarBrain = w.brain[me]
	for s in w.sectors:
		var p := o + Vector2(s.pos.x, s.pos.z) * k
		var col: Color = Game.TEAM_COLORS[s.own]
		draw_circle(p, 9.0, Color(0, 0, 0, 0.75))
		draw_circle(p, 7.0, col)
		if s.cap > 0.0:
			draw_arc(p, 11.0, -PI / 2, -PI / 2 + TAU * s.cap, 24, Game.TEAM_COLORS[1 - s.own], 3.5)
		if s.id == b.goal:
			draw_arc(p, 15.0, 0, TAU, 28, UiKit.ACC, 2.5, true)
		_text(p + Vector2(0, 26), s.name, 15, UiKit.TEXT, 1)
	if pc.c.alive:
		draw_arc(o + Vector2(pc.c.global_position.x, pc.c.global_position.z) * k, 7.0, 0, TAU, 20, Color.WHITE, 2.0, true)
	# 右边：各班
	var x := o.x + mw + 26.0
	var y := o.y + 26.0
	_text(Vector2(x, y), "我军各班", 21, UiKit.ACC)
	y += 34
	for q in b.squads:
		var led: bool = b._led(q)
		_text(Vector2(x, y), q.name + ("（你）" if q.id == 0 else ""), 18, UiKit.TEXT)
		_text(Vector2(x + 96, y), WarGame.ROLE_NAMES[q.kind], 15, UiKit.DIM)
		_text(Vector2(x + 196, y), "%d / %d" % [b.up(q), q.men.size()], 16, UiKit.TEXT if b.up(q) > 2 else UiKit.BAD, 2)
		_text(Vector2(x + 212, y), "跟着你" if led else {"hold": "守 ", "attack": "攻 " if q.going else "集合，准备攻 ", "cover": "掩护，压制 "}[q.k] + w.sectors[q.sec].name, 16, UiKit.TEXT)
		y += 29
	y += 14
	_text(Vector2(x, y), "战况", 21, UiKit.ACC)
	y += 32
	for q: Dictionary in w.log.slice(-9):
		_text(Vector2(x, y), "%d:%02d" % [int(q.t) / 60, int(q.t) % 60], 15, UiKit.DIM)
		_text(Vector2(x + 52, y), q.text, 16, Game.TEAM_COLORS[q.team].lightened(0.25))
		y += 26
	y = maxf(y + 14, o.y + h - 92.0)
	_text(Vector2(x, y), "你：击倒 %d，阵亡 %d，助攻 %d" % [pc.c.kills, pc.c.deaths, pc.c.assists], 17, UiKit.TEXT)
	_text(Vector2(x, y + 28), "每一排拿下两块，才能往下一排打。站进场子里，人比对面多就能占。", 14, UiKit.DIM)
	_text(Vector2(x, y + 50), "拿下%s，或者打光敌军兵力就赢。" % w.sectors[WarGame.HQ].name, 14, UiKit.DIM)
