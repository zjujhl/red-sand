class_name ExpHud
extends Control
## 远征的局内界面：目标、队员状态、救人、撤离与各种标记。

var g: Game
var x: ExpState
var pc: PlayerControl
var font: Font
var _put: Array = []         # 这一帧贴在画面边上的标记
var _heard: Array = []       # 刚听见敌人喊的话 {t, text, pos}
var _ban := {}               # 队员阵亡的大字 {t, name, how}

func setup(game: Game, p: PlayerControl) -> void:
	g = game
	x = game.xs
	pc = p
	font = get_theme_default_font()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	g.lost.connect(func(m: Dictionary) -> void:
		if m.by == g.player.display_name and g.net:          # 说的是自己，画面中央已经有提示
			return
		_ban = {t = 5.0, m = m}
		Sfx.ui("round_lose", -14.0))
	Sfx.voiced.connect(func(n: String, pos: Vector3) -> void:
		var t := Voice.text(n)
		if t != "":
			_heard = _heard.slice(-1) + [{t = 2.6, text = t, pos = pos}])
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
	for q: Dictionary in _heard:
		q.t -= dt
	_heard = _heard.filter(func(q: Dictionary) -> bool: return q.t > 0.0)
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
	if Input.is_action_pressed("score"):
		_board()
		return
	if not pc.ui_block:                  # 挑强化时别从面板底下透出来
		_marks()
	_top()
	_squad()
	if g.state == Game.State.FREEZE:
		_brief()
	elif Settings.key_tips and g.state == Game.State.LIVE:
		_keys()
	_use()
	if Settings.captions and g.state == Game.State.LIVE:
		_captions()
	if not _ban.is_empty() and g.state == Game.State.LIVE:
		var a := minf(_ban.t, 1.0)
		var y := size.y * 0.35             # 让开上面的横幅
		_text(Vector2(size.x * 0.5, y), "%s 牺牲了" % Expedition.label(_ban.m), 34, Color(UiKit.BAD, a), 1)
		_text(Vector2(size.x * 0.5, y + 32), Expedition.fate(_ban.m), 18, Color(UiKit.TEXT, a), 1)

## 目标与时间
func _top() -> void:
	var cx := size.x * 0.5
	var goal: String = Expedition.KINDS[x.kind].goal
	var sub := ""
	var t := g.time_left
	var hot := false
	match x.kind:
		"raid":
			sub = "头目在 A 点或 B 点" if not x.chief_known else "头目在 %s 点一带" % "AB"[x.zone]
			hot = t < 40.0
		"hold":
			goal = "守住据点"
			sub = "第 %d / %d 波" % [x.wave, x.waves] if x.wave > 0 else "趁现在布置"
			if x.wave >= x.waves:
				sub = "最后一波，还剩 %d 人" % g.alive_count(0)
		"bomb":
			goal = "拆掉 %s 点的炸药包" % "AB"[x.zone]
			sub = "爆破手拆 5 秒，别人要 10 秒"
			hot = t < 45.0
		"ambush":
			sub = "他马上就出发" if not x.gone else ("他在跑，快追" if x.alarmed else "他正在路上")
			hot = x.gone and t < 12.0
		"loot":
			sub = "拿到一箱就能走"
			hot = t < 40.0
		"rescue":
			goal = "救出 %s" % _who(x.captive) if x.captive >= 0 else goal
			sub = "人关在 %s 点" % "AB"[x.zone]
			hot = t < 40.0
		"hq":
			var bn: String = Expedition.BOSSES[x.boss].name if x.boss != "" else "指挥官"
			goal = "击毙%s" % bn
			sub = "%s在 A 点或 B 点" % bn if not x.chief_known else "%s在 %s 点一带" % [bn, "AB"[x.zone]]
			hot = t < 40.0
		"town":
			var n := x.sites.filter(func(s: Array) -> bool: return s[2] == 1).size()
			goal = "先打哪处，你来定" if n < 4 else goal
			sub = "做完 %d / 4 处，离天亮" % n if g.state != Game.State.FREEZE else "马上开始"
			hot = t < 120.0
	if x.phase == 1:
		goal = "赶到撤离点"
		sub = "到时间就不等了" if x.kind != "loot" else ("已拿 %d 箱，还能再拿" % x.got if x.got < 3 else "三箱都到手了")
		hot = t < 30.0
	if g.state == Game.State.FREEZE:
		hot = false
	draw_rect(Rect2(cx - 180, 14, 360, 62), Color(0.05, 0.05, 0.05, 0.74))
	draw_rect(Rect2(cx - 180, 14, 4, 62), UiKit.ACC)
	_text(Vector2(cx - 162, 40), goal, 21, UiKit.TEXT)
	_text(Vector2(cx - 162, 65), sub, 16, UiKit.DIM)
	if g.state != Game.State.POST and not (x.kind == "hold" and x.wave >= x.waves):       # 打完后剩下的几秒不是任务时间
		_text(Vector2(cx + 166, 54), _clock(t), 29, UiKit.BAD if hot else UiKit.TEXT, 2)
	if x.kind != "hold" and g.state == Game.State.LIVE:
		draw_rect(Rect2(cx - 82, 81, 164, 24), Color(0.05, 0.05, 0.05, 0.55))
		_text(Vector2(cx, 98), "已经暴露" if x.alarmed else ("没人知道你们在哪" if x.kind == "town" else "还没被发现"), 16, UiKit.BAD if x.alarmed else UiKit.GOOD, 1)
	if g.state != Game.State.LIVE:
		return
	# 警告从上往下排，不会叠在一起
	var y := 131.0
	if not x.offer.is_empty():
		draw_rect(Rect2(cx - 144, y - 21, 288, 30), Color(0, 0, 0, 0.55))
		_text(Vector2(cx, y), "按 [%s] 挑一样强化" % Settings.key("buy"), 19, Color(UiKit.GOOD, 0.7 + 0.3 * sin(g.clock * 4.0)), 1)
		y += 36
	if x.black:
		_text(Vector2(cx, y), "全镇停电，敌人看不远", 16, UiKit.GOOD, 1)
		y += 26
	var ch := x.the_chief()
	if x.boss != "" and x.phase == 0 and x.chief_known and ch and ch.alive and (x.boss_k < 1.0 or g.spotted.get(ch, 0.0) > g.clock):
		draw_rect(Rect2(cx - 184, y - 20, 368, 44), Color(0, 0, 0, 0.55))
		_text(Vector2(cx - 170, y), ch.display_name, 18, UiKit.BAD)
		_text(Vector2(cx + 170, y), "" if x.boss != "tu" else ("重甲碎了" if x.bare else "正面有重甲"), 15, UiKit.DIM, 2)
		_bar(Vector2(cx - 170, y + 9), 340, 9, x.boss_k, UiKit.BAD)
		y += 48
	if x.cap > 0.0:
		draw_rect(Rect2(cx - 144, y - 21, 288, 45), Color(0, 0, 0, 0.55))
		_text(Vector2(cx, y), "据点正在被占领，快回去", 19, UiKit.BAD, 1)
		_bar(Vector2(cx - 130, y + 10), 260, 8, x.cap / ExpGame.CAP_TIME, UiKit.BAD)
		y += 49
	if not x.call.is_empty():
		draw_rect(Rect2(cx - 144, y - 21, 288, 45), Color(0, 0, 0, 0.55))
		_text(Vector2(cx, y), "通讯兵在呼叫增援，打掉他", 19, UiKit.BAD, 1)
		_bar(Vector2(cx - 130, y + 10), 260, 8, x.call[1] / ExpFoes.CALL_T, UiKit.BAD)
		y += 49
	if pc.c.alive and x.aimed_at(pc.c.cid):
		draw_rect(Rect2(cx - 144, y - 22, 288, 32), Color(0, 0, 0, 0.6))
		_text(Vector2(cx, y), "%s瞄着你，快躲" % x.aimed_at(pc.c.cid).display_name, 21, Color(UiKit.BAD, 0.65 + 0.35 * sin(g.clock * 14.0)), 1)

func _squad() -> void:
	var y := 292.0
	for q: Array in x.squad:
		var c := x.who(q[2])
		var mine: bool = c == pc.c
		if q[1] == "lead" and (mine or c == null) or mine and q[1] == "recruit":        # 自己的血量在左下角，不用再列一遍
			continue
		var up: bool = q[3] == 0 and c != null
		var hp: int = c.hp if up else 0
		draw_rect(Rect2(24, y, 208, 38), Color(0.05, 0.05, 0.05, 0.62))
		draw_rect(Rect2(24, y, 3, 38), Game.TEAM_COLORS[1] if up else UiKit.BAD)
		var col := UiKit.TEXT if up else Color(UiKit.TEXT, 0.4)
		var human: bool = q[4] != ""
		var nm := _fit(q[4] if human and not mine else q[0], 18, 118.0)
		var w := _text(Vector2(36, y + 21), nm, 18, col if not human or mine else Color(UiKit.ACC, col.a))
		if w < 84.0:
			_text(Vector2(42 + w, y + 21), "（你）" if mine else Expedition.ROLES[q[1]].name + (" 带伤" if q[5] and up else ""), 14, Color(UiKit.BAD if q[5] else col, col.a * (0.9 if q[5] else 0.6)))
		if up:
			_text(Vector2(224, y + 21), str(hp), 17, UiKit.TEXT if hp > 35 else UiKit.BAD, 2)
			draw_rect(Rect2(36, y + 29, 188, 4), Color(1, 1, 1, 0.12))
			draw_rect(Rect2(36, y + 29, 188.0 * hp / 100.0, 4), Game.TEAM_COLORS[1] if hp > 35 else UiKit.BAD)
		elif q[3] == 1:
			var left := 0.0
			for d: Array in x.downed:
				if d[0] == q[2]:
					left = d[2]
			_text(Vector2(224, y + 21), "待救 %d 秒" % ceili(left), 15, UiKit.BAD, 2)
			_bar(Vector2(36, y + 29), 188, 4, left / x.down_max, UiKit.BAD)
		elif q[3] == 3:
			_text(Vector2(224, y + 21), "已救回", 15, UiKit.GOOD, 2)
		else:
			_text(Vector2(224, y + 21), "牺牲" if q[1] not in ["lead", "recruit"] else "倒下", 15, UiKit.BAD, 2)
		y += 44
	for i in x.tools.size():
		var t: Array = x.tools[i]
		var put := x.my_charges(pc.c.cid) if t[0] == "charge" else 0
		var on: bool = t[1] > 0 or put > 0
		var s := "引爆放好的炸药" if put > 0 else "%s  ×%d" % [Expedition.PERKS[t[0]].name, t[1]]      # 放好了：同一个键这时是引爆
		draw_rect(Rect2(24, y, 208, 26), Color(0.05, 0.05, 0.05, 0.62 if on else 0.35))
		if on:
			draw_rect(Rect2(24, y, 3, 26), UiKit.BAD if put > 0 else UiKit.ACC)
		_text(Vector2(36, y + 19), s, 16, UiKit.TEXT if on else Color(UiKit.TEXT, 0.3))
		_text(Vector2(224, y + 19), "[%s]" % Settings.key("tool_" + t[0]), 15, UiKit.ACC if on else Color(UiKit.TEXT, 0.3), 2)
		y += 29
	if (x.intel == "night" or x.dark > 0.3) and pc.c.alive:
		draw_rect(Rect2(24, y, 208, 26), Color(0.05, 0.05, 0.05, 0.62))
		draw_rect(Rect2(24, y, 3, 26), Color(1.0, 0.9, 0.6) if pc.lamp else Color(1, 1, 1, 0.2))
		_text(Vector2(36, y + 19), "手电开着" if pc.lamp else "手电关着", 16, UiKit.TEXT)
		_text(Vector2(224, y + 19), "[%s]" % Settings.key("lamp"), 15, UiKit.ACC, 2)

## 按住计分板键：小队每个人的情况，和手里的强化各是什么用
func _board() -> void:
	var w := 860.0
	var spec: String = x.kit(pc.c)[1]
	var sets := Expedition.sets_of(x.perks)
	var h := 118.0 + x.squad.size() * 38.0 + (40.0 if spec != "" else 0.0) + (50.0 + (x.perks.size() + sets.size()) * 30.0 if not x.perks.is_empty() else 0.0)
	var o := Vector2(size.x * 0.5 - w * 0.5, size.y * 0.5 - h * 0.5)
	draw_rect(Rect2(o, Vector2(w, h)), Color(0.04, 0.04, 0.04, 0.93))
	draw_rect(Rect2(o, Vector2(w, 4)), UiKit.ACC)
	_text(o + Vector2(24, 44), Expedition.KINDS[x.kind].name if x.kind == "town" else "第 %d / %d 关  %s" % [x.stage + 1, Expedition.LENGTH, Expedition.KINDS[x.kind].name], 25, UiKit.TEXT)
	var y := o.y + 84
	for q: Array in [["职业", 290.0], ["状态", 440.0], ["这一关打倒", 610.0]] + ([["延迟", 770.0]] if g.net else []):
		_text(Vector2(o.x + q[1], y), q[0], 16, UiKit.DIM, 1)
	for q: Array in x.squad:
		var c := x.who(q[2])
		var up: bool = q[3] == 0 and c != null
		var col := UiKit.TEXT if up else Color(UiKit.TEXT, 0.45)
		if c == pc.c:
			draw_rect(Rect2(o.x + 12, y + 10, w - 24, 36), Color(1, 1, 1, 0.09))
		y += 38
		_text(Vector2(o.x + 24, y - 4), _fit(q[4] if q[4] != "" else q[0], 20, 200.0), 20, col)
		_text(Vector2(o.x + 290, y - 4), Expedition.ROLES[q[1]].name + ("·" + Expedition.SPECS[q[6]].name if q[6] != "" else ""), 18, col, 1)
		_text(Vector2(o.x + 440, y - 4), ("生命 %d%s" % [c.hp, "，带伤" if q[5] else ""]) if up else ["", "等着救", "牺牲" if q[1] not in ["lead", "recruit"] else "倒下", "已救回"][q[3]], 18, col if up else UiKit.BAD, 1)
		_text(Vector2(o.x + 610, y - 4), str(c.kills) if c else "—", 20, col, 1)
		if g.net and q[4] != "":
			_text(Vector2(o.x + 770, y - 4), "房主" if c.peer == 1 else "%d 毫秒" % c.ping, 17, UiKit.DIM, 1)
	if spec != "":
		y += 44
		_text(Vector2(o.x + 24, y), "你的专长：%s，%s" % [Expedition.SPECS[spec].name, Expedition.SPECS[spec].text], 17, UiKit.ACC)
	if x.perks.is_empty():
		return
	y += 44
	_text(Vector2(o.x + 24, y), "你的强化", 18, UiKit.ACC)
	for q: Array in sets:
		y += 30
		_text(Vector2(o.x + 24, y), "%s凑齐 %d 样：%s" % [Expedition.STYLES[q[0]], q[1] + 2, q[2]], 16, UiKit.GOOD)
	for p: String in x.perks:
		y += 30
		var n := _text(Vector2(o.x + 24, y), Expedition.PERKS[p].name, 17, UiKit.TEXT)
		_text(Vector2(o.x + 24 + maxf(n + 14, 100.0), y), Expedition.perk_text(p), 15, UiKit.DIM)

## 名字太长就截短
func _fit(s: String, sz: int, w: float) -> String:
	while s.length() > 1 and _w(s, sz) > w:
		s = s.left(-1)
	return s

## 地图上的目标：离得远也看得见，出了画面就贴在边上
func _marks() -> void:
	_put.clear()
	var cam := pc.cam
	var smoke := g.in_smoke(cam.global_position) > 0.5
	var ch := x.the_chief()
	for id: int in x.scans:
		var e := x.who(id)
		if e and e.alive and x.scanned(e) > 0.0 and not cam.is_position_behind(e.chest_pos()):
			var p := cam.unproject_position(e.chest_pos())
			if not Rect2(Vector2.ZERO, size).has_point(p):
				continue
			var a := clampf(x.scanned(e), 0.0, 1.0) * 0.9
			draw_colored_polygon(PackedVector2Array([p + Vector2(0, -8), p + Vector2(7, 0), p + Vector2(0, 8), p + Vector2(-7, 0)]), Color(1.0, 0.25, 0.15, a * 0.8))
			if e == ch:
				_text(p + Vector2(0, -14), ch.display_name, 16, Color(UiKit.BAD, a), 1)
	if ch and ch.alive and x.chief_known and g.spotted.get(ch, 0.0) > g.clock and not smoke and x.scanned(ch) < 0.0:
		_mark(ch.head_pos() + Vector3.UP * 0.35, ch.display_name, UiKit.BAD, false)
	if not x.call.is_empty() and x.who(x.call[0]):
		_mark(x.who(x.call[0]).head_pos() + Vector3.UP * 0.45, "通讯兵  %d 秒" % ceili(ExpFoes.CALL_T - x.call[1]), UiKit.BAD)
	for q: Array in x.goals():
		_mark(q[0] + Vector3.UP * q[3], q[1], q[2])
	for d: Array in x.downed:
		if d[0] != pc.c.cid and pc.c.alive:
			_mark(d[1] + Vector3.UP * 0.6, "救 %s  %d 秒" % [_fit(_who(d[0]), 17, 110.0), ceili(d[2])], UiKit.BAD)

func _who(cid: int) -> String:
	var c := x.who(cid)
	return c.display_name if c else ""

var side_gap := 270.0             # 目标的字离左右边至少多远

func _mark(at: Vector3, s: String, col: Color, edge := true) -> void:
	var cam := pc.cam
	var d := cam.global_position.distance_to(at)
	if d < 3.0:
		return
	var z := -(cam.global_transform.affine_inverse() * at).z
	if absf(z) < 0.05:                      # 正好在镜头平面上，投影没有意义
		at += cam.global_basis.z * 0.1
	var p := cam.unproject_position(at)
	var r := Rect2(Vector2(side_gap, 130), size - Vector2(side_gap * 2.0, 395))      # 下面留给提示文字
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
	# 几个目标在同一个方向上：字错开，谁也别压着谁。贴着上下边的左右挪，其余的上下挪
	var side := out and (p.y < r.position.y + 2.0 or p.y > r.end.y - 2.0)
	var spot := p
	for i in 13:
		var o := (i + 1) / 2 * (1.0 if i % 2 else -1.0)
		var q := p + (Vector2(o * 40.0, 0) if side else Vector2(0, o * 23.0))
		if (r.grow(1.0).has_point(q) or i == 0) and not _put.any(func(h: Vector2) -> bool: return absf(h.x - q.x) < 78.0 and absf(h.y - q.y) < 45.0):
			spot = q
			break
	if not pc.c.alive and Rect2(size.x * 0.5 - 280.0, size.y * 0.40 - 52.0, 560.0, 136.0).has_point(spot):       # 别压着“你倒下了”
		return
	_put.append(spot)
	if not out and spot != p:                # 字挪开了，原处还留一个点
		draw_circle(p, 3.0, Color(col, 0.8))
	p = spot
	var a := 0.55 if (p - size * 0.5).length() < 110.0 else 0.95      # 别挡住准星
	draw_circle(p, 5.0, Color(0, 0, 0, 0.6 * a))
	draw_circle(p, 3.6, Color(col, a))
	_text(p + Vector2(0, -12), s, 17, Color(col, a), 1)
	_text(p + Vector2(0, 22), "%d 米" % roundi(d), 14, Color(UiKit.TEXT, a * 0.8), 1)

## 救人、等撤离时屏幕中下方的提示
func _use() -> void:
	var cx := size.x * 0.5
	var y := size.y * 0.66
	var c := pc.c
	if g.state != Game.State.LIVE:
		return
	if not c.alive:
		var d := x.down_of(c)
		if not d.is_empty():
			var yy := size.y * 0.40
			_text(Vector2(cx, yy), "你倒下了，等队员来救  %d 秒" % ceili(d[2]), 25, UiKit.BAD, 1)
			if d[4] >= 0:
				_text(Vector2(cx, yy + 28), "%s 正在救你" % _who(d[4]), 18, UiKit.GOOD, 1)
				_bar(Vector2(cx - 150, yy + 40), 300, 9, d[3] / ExpGame.SAVE_TIME, UiKit.GOOD)
		return
	var n := x.near_down(c.global_position)
	if c.defuse_t > 0.0 or g.can_defuse(c):         # 对着炸药包：按下去是拆弹，看向别处才是救人
		return
	if not n.is_empty():
		_text(Vector2(cx, y), "按住 [%s] 救 %s" % [Settings.key("use"), _who(n[0])], 21, UiKit.TEXT, 1)
		_bar(Vector2(cx - 150, y + 12), 300, 9, n[3] / ExpGame.SAVE_TIME, UiKit.GOOD)
		return
	var q := x.near_use(c.global_position)
	if not q.is_empty():
		_text(Vector2(cx, y), "按住 [%s] %s" % [Settings.key("use"), q[1]], 21, UiKit.TEXT, 1)
		_bar(Vector2(cx - 150, y + 12), 300, 9, q[3] / q[2], UiKit.GOOD)
		return
	y -= 58.0                               # 下面那一行留给“捡起”
	if x.sync_t > 0.0:
		_text(Vector2(cx, y), "都瞄好了，你一开枪大家同时动手  %d" % ceili(x.sync_t), 21, UiKit.ACC, 1)
		return
	if x.phase == 1 and c.global_position.distance_to(x.exit_pos) < ExpGame.EXIT_R:
		var far := g.team_chars(1).filter(func(o: Character) -> bool: return o.global_position.distance_to(x.exit_pos) >= ExpGame.EXIT_R + 2.0).size()
		_text(Vector2(cx, y), "%.1f 秒后出发" % x.exit_t if x.leaving else ("等更多人到了再出发" if x.kind != "rescue" else "人到齐了再出发"), 25, UiKit.GOOD, 1)
		_text(Vector2(cx, y + 28), "还有 %d 人没到。走出圈子可以等他们" % far if far > 0 else "人齐了，守住", 18, UiKit.BAD if far > 0 else UiKit.TEXT, 1)
		return
	for b: Dictionary in g.map.breaches:
		var to: Vector3 = b.pos - c.global_position
		if not b.open and to.length() < 6.0 and c.aim_dir().dot((to + Vector3.DOWN * 0.2).normalized()) > 0.7:
			_text(Vector2(cx, y), "这面墙能炸开", 21, UiKit.ACC, 1)
			_text(Vector2(cx, y + 27), "手雷扔到墙根就行，遥控炸药和迫击炮也可以", 18, UiKit.TEXT, 1)
			return

## 听见敌人喊话：写出喊的是什么、在哪一边
func _captions() -> void:
	var y := size.y * (0.885 if pc.c.alive else 0.80)
	for h: Node in get_parent().get_children():
		if h is Hud and not h.is_queued_for_deletion() and not pc.c.alive and not h.rep.is_empty():
			y = h._note_y(pc.c, size) - 16.0 - 29.0 * (_heard.size() - 1)      # 阵亡面板占着下面，挪到它和那行提示的上头
	for q: Dictionary in _heard:
		var to: Vector3 = q.pos - pc.cam.global_position
		var a := wrapf(atan2(-to.x, -to.z) - pc.cam.global_rotation.y, -PI, PI)
		var where := "前面" if absf(a) < 0.6 else ("后面" if absf(a) > 2.3 else ("左边" if a > 0.0 else "右边"))
		var k := minf(q.t * 2.0, 1.0)
		var s: String = "敌人（%s）：%s" % [where, q.text]
		var w := _w(s, 18)
		draw_rect(Rect2(size.x * 0.5 - w * 0.5 - 10, y - 19, w + 20, 27), Color(0.05, 0.05, 0.05, 0.6 * k))
		_text(Vector2(size.x * 0.5, y), s, 18, Color(1.0, 0.72, 0.6, k), 1)
		y += 29

## 右边一直列着指挥队员的键，设置里可以关
func _keys() -> void:
	var l := []
	if pc.c.alive:
		if g.team_chars(1).any(func(c: Character) -> bool: return not c.is_player):
			l = [["cmd1", "跟我来"], ["cmd2", "去准星那里守着"], ["cmd4", "原地守住"], ["cmd5", "自由行动，自己去做任务"]]
		l.append(["use", "救人、拆弹、拿东西"])
	if l.is_empty():
		return
	var w := 0.0
	for q: Array in l:
		w = maxf(w, _w(q[1], 16) + _w("[%s]" % Settings.key(q[0]), 16) + 8.0)
	var y := size.y * 0.5 - l.size() * 12.0
	draw_rect(Rect2(size.x - 48 - w, y - 22, w + 24, l.size() * 24.0 + 10), Color(0.05, 0.05, 0.05, 0.55))
	for q: Array in l:
		_text(Vector2(size.x - 36, y), q[1], 16, Color(UiKit.TEXT, 0.9), 2)
		_text(Vector2(size.x - 44 - _w(q[1], 16), y), "[%s]" % Settings.key(q[0]), 16, UiKit.ACC, 2)
		y += 24

func _brief() -> void:
	var d: Dictionary = Expedition.KINDS[x.kind]
	var w := 760.0
	var o := Vector2(size.x * 0.5 - w * 0.5, size.y * 0.20)
	var tip: Dictionary = Expedition.INTEL[x.intel]
	var lines := []
	if tip.text != "":
		lines.append(["情报：%s。%s" % [tip.name, tip.text], UiKit.BAD if tip.risk else UiKit.GOOD])
	if x.kind == "town":
		for s: Array in x.sites:
			if s[0] != "hq":
				lines.append(["%s：%s%s" % [ExpTown.SITES[s[0]].name, ExpTown.SITES[s[0]].gain, "（做完了）" if s[2] == 1 else ""], UiKit.GOOD if s[2] == 1 else UiKit.ACC])
	if x.kind in ["hq", "town"] and x.boss != "":
		var b: Dictionary = Expedition.BOSSES[x.boss]
		lines.append(["%s：%s" % [b.name, b.text], UiKit.BAD])
		if x.cuts != "" and x.kind != "town":
			lines.append(["前几关的成果：%s" % x.cuts, UiKit.GOOD])
	for f: String in x.foes:
		lines.append(["%s：%s" % [Expedition.FOES[f].name, Expedition.FOES[f].text], UiKit.BAD])
	if x.ladder > 0:
		var l := Expedition.LADDER.slice(0, x.ladder)
		for i in range(0, l.size(), 3):        # 一行放不下五条
			lines.append([("加码 %d 级：" % x.ladder if i == 0 else "") + "，".join(l.slice(i, i + 3)), UiKit.ACC])
	if x.kind != "hold":
		lines.append(["没被发现时队员不会先开枪，等你开第一枪；叫他们自由行动就不等了，装炸药、救人也会自己去。", UiKit.DIM])
	if not x.tools.is_empty():
		lines.append(["道具：" + "   ".join(x.tools.map(func(t: Array) -> String: return "[%s] %s" % [Settings.key("tool_" + t[0]), Expedition.PERKS[t[0]].name])), UiKit.ACC])
	draw_rect(Rect2(o, Vector2(w, 158 + lines.size() * 28)), Color(0.05, 0.05, 0.05, 0.82))
	draw_rect(Rect2(o, Vector2(w, 4)), UiKit.ACC)
	_text(o + Vector2(24, 44), d.name if x.kind == "town" else "第 %d / %d 关  %s" % [x.stage + 1, Expedition.LENGTH, d.name], 29, UiKit.TEXT)
	if x.from != Vector3.INF and g.map.area_name(x.from) != "":
		_text(o + Vector2(w - 24, 42), "从%s进入" % Expedition.place(g.map.area_name(x.from)), 18, UiKit.ACC, 2)
	draw_multiline_string(font, o + Vector2(24, 76), d.text, HORIZONTAL_ALIGNMENT_LEFT, w - 48, 18, 2, UiKit.DIM)
	var k := func(a: String) -> String: return "[" + Settings.key(a) + "]"
	for i in lines.size():
		_text(o + Vector2(24, 140 + i * 28), lines[i][0], 17, lines[i][1])
	_text(o + Vector2(24, 140 + lines.size() * 28), "指挥：%s 跟我来   %s 守准星指的地方   %s 原地防守   %s 自由行动" % [k.call("cmd1"), k.call("cmd2"), k.call("cmd4"), k.call("cmd5")], 17, UiKit.TEXT)
