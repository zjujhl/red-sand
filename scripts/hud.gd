class_name Hud
extends Control
## 比赛中的全部 HUD，自绘。

var game: Game
var pc: PlayerControl
var font: Font
var feed: Array = []          # {info 快照, t}
var hits: Array = []          # {from, t}
var note := ""
var note_t := 0.0
var ban := {}                 # {title, sub, team, t}
var show_score := false
var board := true             # 结算时是否显示计分板（另一页是个人数据）
var radar_tex: Texture2D
var _hp_lag := 100.0
var _dyn := 0.0
var _money_shown := 0.0
var _white := 0.0
var _vignette: GradientTexture2D
var nums: Array = []          # 训练场伤害数字 {pos, n, head, t, off}
var _got := {}                # 这一帧打中的结果，多颗弹丸合并 {n, head, kill}
var mark := {}                # 命中标记 {head, kill, t}
var rep := {}                 # 阵亡信息
var _rep_t := 0.0
var _blind := 0.0
var chat: Array = []          # 无线电 {who, team, text, t}

func setup(g: Game, p: PlayerControl) -> void:
	game = g
	pc = p
	font = get_theme_default_font()
	radar_tex = game.map.radar_texture()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	game.killed.connect(_on_kill)
	game.notice.connect(func(t: String) -> void:
		note = t
		note_t = 4.0)
	game.banner.connect(func(a: String, b: String, t: int) -> void: ban = {title = a, sub = b, team = t, t = 0.0})
	game.round_began.connect(func() -> void:
		ban = {}
		hits.clear()
		_white = 0.0)
	game.radio.connect(func(who: Character, text: String) -> void:
		if who.team == pc.c.team:
			chat.append({who = who.display_name, team = who.team, text = text, t = 6.0})
			if chat.size() > 4:
				chat.pop_front())
	if game.net:
		Net.chat.connect(_on_chat)
	if game.practice:
		game.damaged.connect(func(v: Character, a: Character, n: int, head: bool) -> void:
			if a == pc.c:
				for q: Dictionary in nums:         # 同一瞬间多发弹丸合并
					if q.v == v and q.t > 1.08:
						q.n += n
						q.head = q.head or head
						return
				nums.append({v = v, pos = v.head_pos() + Vector3.UP * 0.25, n = n, head = head, t = 1.1, off = randf_range(-14, 14)}))
	game.dealt.connect(func(n: int, head: bool, kill: bool) -> void:
		_got = {n = _got.get("n", 0) + n, head = _got.get("head", false) or head, kill = _got.get("kill", false) or kill})
	game.died.connect(func(r: Dictionary) -> void:
		rep = r
		_rep_t = 0.0)
	pc.hurt.connect(func(_n: int, from: Vector3) -> void: hits.append({from = from, t = 1.4}))
	var gr := Gradient.new()
	gr.set_color(0, Color(1, 1, 1, 0))
	gr.set_color(1, Color(1, 1, 1, 1))
	gr.add_point(0.62, Color(1, 1, 1, 0.0))
	_vignette = GradientTexture2D.new()
	_vignette.gradient = gr
	_vignette.fill = GradientTexture2D.FILL_RADIAL
	_vignette.fill_from = Vector2(0.5, 0.5)
	_vignette.fill_to = Vector2(1.05, 1.05)

func _on_chat(who: String, team: int, text: String) -> void:
	var first := true
	while text != "":                # 话太长就折成几行，别横穿整个屏幕
		var n := text.length()
		while n > 1 and _w(text.left(n), 19) > 560.0 - (_w(who, 19) if first else 0.0):
			n -= 1
		chat.append({who = who if first else "", team = team, text = text.left(n), t = 9.0, said = true, more = not first})
		text = text.substr(n)
		first = false
	while chat.size() > 6:
		chat.pop_front()

func _on_kill(i: Dictionary) -> void:
	var a: Character = i.attacker
	var v: Character = i.victim
	if game.war and not (_ours(a) or _ours(v)):      # 人太多，只报自己班的
		return
	feed.append({an = a.display_name if a else "", at = a.team if a else -1, vn = v.display_name, vt = v.team, w = i.weapon, head = i.head, wall = i.wall, asn = i.assist.display_name if i.assist else "", me = a == pc.c or v == pc.c, mine = a == pc.c, t = 6.0})
	if feed.size() > 6:
		feed.pop_front()

func _ours(c: Character) -> bool:
	return c != null and c.team == pc.c.team and c.squad == pc.c.squad

func _process(dt: float) -> void:
	if game == null:
		return
	note_t -= dt
	for f: Dictionary in feed:
		f.t -= dt
	feed = feed.filter(func(f: Dictionary) -> bool: return f.t > 0.0)
	for h: Dictionary in hits:
		h.t -= dt
	hits = hits.filter(func(h: Dictionary) -> bool: return h.t > 0.0)
	for q: Dictionary in nums + chat:
		q.t -= dt
	nums = nums.filter(func(q: Dictionary) -> bool: return q.t > 0.0)
	chat = chat.filter(func(q: Dictionary) -> bool: return q.t > 0.0)
	if not ban.is_empty():
		ban.t += dt
		if ban.t > 5.0 and game.state == Game.State.LIVE:     # 远征打到一半的横幅；一局打完的那条等下一回合再收
			ban = {}
	_feedback(dt)
	show_score = board if game.state == Game.State.OVER else Input.is_action_pressed("score")
	var c := pc.c
	_hp_lag = maxf(float(c.hp), move_toward(_hp_lag, c.hp, dt * 60.0))
	_dyn = lerpf(_dyn, c.spread(), 1.0 - exp(-dt * 22.0))
	_money_shown = lerpf(_money_shown, c.money, 1.0 - exp(-dt * 12.0))
	queue_redraw()

## 命中提示：同一帧只响一次，取最重要的一种
func _feedback(dt: float) -> void:
	if not mark.is_empty():
		mark.t -= dt
		if mark.t <= 0.0:
			mark = {}
	if not _got.is_empty():
		if Settings.hit_marker and (mark.is_empty() or not mark.kill or _got.kill or mark.t < 0.25):
			mark = {head = _got.head, kill = _got.kill, t = 0.5 if _got.kill else 0.22}
		if Settings.hit_sound:
			Sfx.ui("mark_head" if _got.head else "mark_hit", -5.0 if _got.head else -8.0, 0.03)
			if _got.kill:
				Sfx.ui("mark_kill", -6.0)
		_got = {}
	var b := pc.c.blind_t
	if b > _blind + 0.8 and pc.c.alive:
		Sfx.daze(b / 3.5)
		Sfx.ui("ear_ring", lerpf(-16.0, -6.0, clampf(b / 4.0, 0.0, 1.0)))
	_blind = b
	if not rep.is_empty():
		_rep_t += dt
		if pc.c.alive and _rep_t > (3.5 if game.dm else 0.3):
			rep = {}

# ---------- 绘制工具 ----------

func _text(p: Vector2, s: String, size_: int, col: Color, align := 0, shadow := true) -> float:
	var w := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size_).x
	if align == 1:
		p.x -= w * 0.5
	elif align == 2:
		p.x -= w
	if shadow:
		draw_string(font, p + Vector2(1, 1.5), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size_, Color(0, 0, 0, 0.6 * col.a))
	draw_string(font, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size_, col)
	return w

## 名字太长就截短
func _fit(s: String, size_: int, w: float) -> String:
	if _w(s, size_) <= w:
		return s
	while s.length() > 1 and _w(s + "…", size_) > w:
		s = s.left(-1)
	return s + "…"

func _w(s: String, size_: int) -> float:
	return font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, size_).x

func _panel(r: Rect2, col := UiKit.BG, cut := 8.0) -> void:
	var a := r.position
	var b := r.end
	draw_colored_polygon(PackedVector2Array([a, Vector2(b.x - cut, a.y), Vector2(b.x, a.y + cut), b, Vector2(a.x + cut, b.y), Vector2(a.x, b.y - cut)]), col)

func _team_col(t: int) -> Color:
	return Game.TEAM_COLORS[t] if t >= 0 else UiKit.TEXT

func _draw() -> void:
	if game == null or pc == null:
		return
	var c := pc.c
	var s := size
	if game.state == Game.State.OVER:          # 结算：只留画面与计分板
		draw_rect(Rect2(Vector2.ZERO, s), Color(0.02, 0.02, 0.02, 0.45))
		if show_score and not game.exped and not game.war:
			if game.dm:
				_dm_board(s)
			else:
				_scoreboard(s)
		return
	_overlays(c, s)
	if c.alive and c.zoom > 0:
		_scope(c, s)
	if c.alive:
		_crosshair(c, s)
		_marker(s)
		_ally_name(c, s)
		_damage_dirs(c, s)
		_status(c, s)
		_weapons(c, s)
		_progress(c, s)
	else:
		_spectate(c, s)
	_death(c, s)
	_radar(c)
	_chat(s)
	if game.practice:
		_practice(s)
	elif game.dm:
		_dm_bar(s)
	elif not game.exped and not game.war:    # 远征的目标栏由 ExpHud 画
		_topbar(s)
	_feed(s)
	_messages(c, s)
	if Settings.show_fps:
		_text(Vector2(246, 32), "%d FPS" % Engine.get_frames_per_second(), 14, UiKit.DIM)
	if game.net:
		_net_state(s)
	if show_score and not game.exped and not game.war:
		if game.dm:
			_dm_board(s)
		else:
			_scoreboard(s)

## 联机：延迟与断线提示
func _net_state(s: Vector2) -> void:
	if not game is NetGame:
		return
	var ms := pc.c.ping
	_text(Vector2(246, 52), "延迟 %d 毫秒" % ms, 14, UiKit.DIM if ms < 80 else UiKit.BAD)
	var gone: int = Time.get_ticks_msec() - game.last_rx
	if gone > 1000:
		_panel(Rect2(s.x * 0.5 - 210, s.y * 0.40, 420, 58), Color(0.05, 0.05, 0.05, 0.86))
		_text(Vector2(s.x * 0.5, s.y * 0.40 + 37), "与房主的连接中断  %d 秒" % (gone / 1000), 23, UiKit.BAD, 1)

## 计分板：真人名字后面标出延迟
func _tag(c: Character, x: float, y: float, w: float) -> void:
	if game.net and c.is_player:
		_text(Vector2(x + w + 10, y), "房主" if c.peer == 1 else "%d ms" % c.ping, 13, UiKit.ACC if c.peer == 1 else UiKit.DIM)

func _overlays(c: Character, s: Vector2) -> void:
	var cam := pc.cam
	var sm := game.in_smoke(cam.global_position)
	if sm > 0.0:
		draw_rect(Rect2(Vector2.ZERO, s), Color(0.66, 0.65, 0.63, 0.97 * sm))
	if c.alive:
		var low := clampf((35.0 - c.hp) / 35.0, 0.0, 1.0)
		var h := 0.0
		for d: Dictionary in hits:
			h = maxf(h, d.t / 1.4)
		var a := maxf(low * (0.32 + 0.08 * sin(game.clock * 4.0)), h * 0.42)
		if a > 0.01:
			draw_texture_rect(_vignette, Rect2(Vector2.ZERO, s), false, Color(0.65, 0.04, 0.02, a))
		if c.blind_t > 0.0:
			_white = clampf(c.blind_t / minf(c.blind_total, 2.2) * 1.35, 0.0, 1.0)
			draw_rect(Rect2(Vector2.ZERO, s), Color(1, 1, 1, _white))

func _scope(c: Character, s: Vector2) -> void:
	var m := s * 0.5
	if c.cur != "n96":
		_optic(m, s)
		return
	var r := s.y * 0.46
	var pts := PackedVector2Array()
	for i in 65:
		var a := TAU * i / 64.0
		pts.append(m + Vector2(cos(a), sin(a)) * r)
	# 遮罩：左右矩形 + 上下弧形填充
	var blk := Color(0.012, 0.012, 0.014, 1)
	draw_rect(Rect2(0, 0, m.x - r, s.y), blk)
	draw_rect(Rect2(m.x + r, 0, m.x - r, s.y), blk)
	for i in 32:
		var p0 := pts[i]
		var p1 := pts[i + 1]
		if absf(p0.x - p1.x) > 0.01:
			draw_colored_polygon(PackedVector2Array([p0, p1, Vector2(p1.x, s.y), Vector2(p0.x, s.y)]), blk)
		var q0 := pts[i + 32]
		var q1 := pts[i + 33]
		if absf(q0.x - q1.x) > 0.01:
			draw_colored_polygon(PackedVector2Array([q0, q1, Vector2(q1.x, 0), Vector2(q0.x, 0)]), blk)
	draw_arc(m, r, 0, TAU, 96, Color(0, 0, 0, 0.9), 5.0, true)
	for i in 10:
		draw_arc(m, r - 3 - i * 3.0, 0, TAU, 96, Color(0, 0, 0, 0.30 * (1.0 - i / 10.0)), 4.0)
	var blur := clampf(_dyn * 4.0, 0.0, 26.0)
	var lc := Color(0, 0, 0, 0.92 if blur < 3.0 else 0.35)
	var lw := 1.4 + blur * 0.35
	draw_line(Vector2(m.x - r, m.y), Vector2(m.x + r, m.y), lc, lw)
	draw_line(Vector2(m.x, m.y - r), Vector2(m.x, m.y + r), lc, lw)
	for d in [Vector2.LEFT, Vector2.RIGHT, Vector2.DOWN]:
		draw_line(m + d * r * 0.42, m + d * r, Color(0, 0, 0, 0.95), 4.0)
	if blur < 3.0:
		draw_circle(m, 1.6, Color(0.9, 0.12, 0.08))

## 低倍瞄准镜：四周只压暗，不完全遮住余光
func _optic(m: Vector2, s: Vector2) -> void:
	var r := s.y * 0.40
	var far := s.length()
	for i in 7:                             # 由内到外逐层变暗
		var a := r + 9.0 + i * i * 2.2
		draw_arc(m, (a + far) * 0.5, 0, TAU, 96, Color(0.01, 0.012, 0.016, 0.30), far - a)
	draw_arc(m, r + 7.0, 0, TAU, 128, Color(0.015, 0.016, 0.018, 1.0), 19.0, true)
	draw_arc(m, r + 15.5, 0, TAU, 128, Color(0.17, 0.18, 0.20, 0.9), 1.6, true)
	for i in 8:
		draw_arc(m, r - 3.0 - i * 3.0, 0, TAU, 96, Color(0, 0, 0, 0.26 * (1.0 - i / 8.0)), 4.0)
	var blur := clampf(_dyn * 3.0, 0.0, 18.0)
	var red := Color(1.0, 0.16, 0.08, 0.95 - blur * 0.025)
	draw_arc(m, 26.0 + blur, 0, TAU, 64, Color(red, red.a * 0.75), 1.6, true)
	for d: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.DOWN]:
		draw_line(m + d * (26.0 + blur), m + d * (46.0 + blur), Color(red, red.a * 0.75), 1.6)
	draw_circle(m, 5.0, Color(red, 0.20))
	draw_circle(m, 2.3, red)

func _crosshair(c: Character, s: Vector2) -> void:
	if c.cur == "n96" or c.zoom > 0:      # 狙击枪不开镜没有准星
		return
	var m := s * 0.5
	var col: Color = Settings.CROSS_COLORS[Settings.crosshair_color]
	var gap := 4.0
	if Settings.crosshair_dynamic and Weapons.d(c.cur).has("spread"):
		gap = 3.0 + tan(deg_to_rad(_dyn)) / tan(deg_to_rad(pc.cam.fov * 0.5)) * s.y * 0.5
		gap = minf(gap, 90.0)
	var ln := 7.0
	for d in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		var a: Vector2 = m + d * gap
		var b: Vector2 = m + d * (gap + ln)
		draw_line(a - d, b + d, Color(0, 0, 0, 0.55), 4.0)
		draw_line(a, b, col, 2.0)

## 命中标记：白色为命中，橙色为爆头，红色为击杀
func _marker(s: Vector2) -> void:
	if mark.is_empty():
		return
	var m := s * 0.5
	var k: float = mark.t / (0.5 if mark.kill else 0.22)
	var col := Color(1.0, 0.27, 0.18) if mark.kill else (Color(1.0, 0.72, 0.25) if mark.head else Color.WHITE)
	var gap := 7.0 + (6.0 * (1.0 - k) if mark.kill else 0.0)
	var ln := 10.0 if mark.kill else 7.0
	for d in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
		var n: Vector2 = d.normalized()
		draw_line(m + n * (gap - 1.0), m + n * (gap + ln + 1.0), Color(0, 0, 0, 0.5 * minf(k * 2.0, 1.0)), 4.5)
		draw_line(m + n * gap, m + n * (gap + ln), Color(col, minf(k * 2.0, 1.0)), 2.2)

## 阵亡信息
func _death(c: Character, s: Vector2) -> void:
	if rep.is_empty() or game.state == Game.State.OVER:
		return
	var al := 1.0
	if c.alive:
		al = clampf(3.5 - _rep_t, 0.0, 1.0)
	var rows: Array = rep.rows.filter(func(r: Array) -> bool: return r[0] < game.chars.size()).slice(0, 5)
	var w := 600.0
	var h := 74.0 + (42.0 + rows.size() * 27.0 if not rows.is_empty() else 0.0)
	var o := Vector2(s.x * 0.5 - w * 0.5, s.y - 126 - h)
	var by: Character = game.chars[rep.by] if rep.by >= 0 and rep.by < game.chars.size() else null
	var col := _team_col(by.team) if by else UiKit.BAD
	_panel(Rect2(o, Vector2(w, h)), Color(0.04, 0.04, 0.04, 0.84 * al))
	draw_rect(Rect2(o, Vector2(4, h)), Color(col, al))
	var tc := Color(UiKit.TEXT, al)
	var dc := Color(UiKit.DIM, al)
	if by:
		var x := o.x + 20
		x += _text(Vector2(x, o.y + 32), by.display_name, 23, Color(col, al)) + 10
		x += _text(Vector2(x, o.y + 32), "击倒了你", 19, tc) + 16
		if WeaponModel.GUNS.has(rep.w):
			var len: float = WeaponModel.GUNS[rep.w].len
			WeaponModel.draw_icon(self, rep.w, Rect2(o.x + w - 96, o.y + 13, 78, 26) if len > 0.4 else Rect2(o.x + w - 62, o.y + 13, 44, 26), Color(1, 1, 1, 0.92 * al))
		var how: String = Weapons.d(rep.w).name + ("  ·  爆头" if rep.head else "") + ("  ·  穿墙" if rep.wall else "") + "  ·  %.0f 米" % rep.dist
		_text(Vector2(o.x + 20, o.y + 60), how, 17, dc)
		_text(Vector2(o.x + w - 18, o.y + 60), "对方剩余 生命 %d  护甲 %d" % [rep.hp, rep.armor] if rep.hp > 0 else "对方也已阵亡", 17, dc, 2)
	else:
		_text(Vector2(o.x + 20, o.y + 32), "你倒下了" if game.exped else "你已阵亡", 23, Color(col, al))
		_text(Vector2(o.x + 20, o.y + 60), "被自己的手雷炸到" if rep.own else {"bomb": "被炸药包炸到", "fall": "从高处坠落"}.get(rep.w, "阵亡"), 17, dc)
	if rows.is_empty():
		return
	var y := o.y + 76
	draw_line(Vector2(o.x + 20, y), Vector2(o.x + w - 18, y), Color(1, 1, 1, 0.12 * al))
	_text(Vector2(o.x + 300, y + 23), "你造成", 15, dc, 1)
	_text(Vector2(o.x + 440, y + 23), "你受到", 15, dc, 1)
	for r: Array in rows:
		y += 27
		var e: Character = game.chars[r[0]]
		_text(Vector2(o.x + 20, y + 25), e.display_name, 18, Color(_team_col(e.team), al))
		for k in 2:
			var n: int = r[1 + k * 2]
			_text(Vector2(o.x + 300 + k * 140, y + 25), "%d（%d 次）" % [n, r[2 + k * 2]] if n > 0 else "—", 18, tc if n > 0 else Color(tc, 0.35 * al), 1)

## 准星指向队友时显示名字
func _ally_name(c: Character, s: Vector2) -> void:
	if game is ExpGame and game.state == Game.State.FREEZE:       # 开场说明正占着屏幕中间
		return
	var a := c.eye()
	var d := c.aim_dir()
	for o in game.chars:
		if o == c or not o.alive or o.team != c.team:
			continue
		var to := o.chest_pos() - a
		var l := to.length()
		if l < 45.0 and to.dot(d) > 0.0 and (to - d * to.dot(d)).length() < 0.7 and game._clear(a, o.chest_pos()):
			_text(Vector2(s.x * 0.5, s.y * 0.5 + 62), "%s  %d" % [o.display_name, o.hp], 18, _team_col(o.team), 1)
			return

func _damage_dirs(c: Character, s: Vector2) -> void:
	var m := s * 0.5
	for h: Dictionary in hits:
		var to: Vector3 = h.from - c.global_position
		var a := atan2(-to.x, -to.z) - pc.look.x
		var dir := Vector2(-sin(a), -cos(a))
		var al := clampf(h.t, 0.0, 1.0)
		var base := m + dir * 120.0
		var t := dir.orthogonal()
		draw_colored_polygon(PackedVector2Array([base + dir * 20.0, base + t * 34.0 - dir * 4.0, base + dir * 6.0, base - t * 34.0 - dir * 4.0]), Color(0.92, 0.16, 0.10, 0.85 * al))

func _status(c: Character, s: Vector2) -> void:
	var y := s.y - 74.0
	_panel(Rect2(24, y, 356, 50))
	var hc := UiKit.TEXT if c.hp > 30 else UiKit.BAD
	# 十字图标
	draw_rect(Rect2(43, y + 17, 6, 18), hc)
	draw_rect(Rect2(37, y + 23, 18, 6), hc)
	_text(Vector2(66, y + 37), str(c.hp), 33, hc)
	var bar := Rect2(128, y + 22, 74, 7)
	draw_rect(bar, Color(1, 1, 1, 0.12))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * _hp_lag / 100.0, 7)), Color(0.9, 0.25, 0.15, 0.7))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * c.hp / 100.0, 7)), hc)
	# 护甲图标
	var o := Vector2(222, y + 16)
	var ac := UiKit.TEXT if c.armor > 0 else Color(UiKit.TEXT, 0.3)
	draw_colored_polygon(PackedVector2Array([o, o + Vector2(9, -3), o + Vector2(18, 0), o + Vector2(17, 11), o + Vector2(9, 20), o + Vector2(1, 11)]), ac)
	if c.helmet:
		draw_arc(o + Vector2(9, 5), 13.0, PI * 1.08, TAU * 0.96, 16, UiKit.ACC, 2.5, true)
	_text(Vector2(250, y + 37), str(c.armor), 33, ac)
	draw_rect(Rect2(312, y + 22, 52, 7), Color(1, 1, 1, 0.12))
	draw_rect(Rect2(312, y + 22, 52.0 * c.armor / 100.0, 7), ac)
	# 金钱
	var ib := game.can_buy(c)
	var bk := "[%s] " % Settings.key("buy")
	if game.dm:
		_text(Vector2(28, y - 15), bk + "换枪", 17, UiKit.DIM)
		if c.spawn_protect > 0.0:
			_text(Vector2(s.x * 0.5, minf(s.y * 0.70, _note_y(c, s) - 14.0)), "重生保护  %.1f" % c.spawn_protect, 21, UiKit.GOOD, 1)
	elif not game.exped and not game.war:
		_text(Vector2(28, y - 14), "$ %d" % roundi(_money_shown), 25, UiKit.GOOD if ib else Color(UiKit.GOOD, 0.72))
		if ib:
			_text(Vector2(136, y - 15), bk + "购买" if game.practice else bk + "购买  %d" % ceili(game.buy_left), 17, UiKit.DIM)
	var x := 388.0
	if c.kit:
		_panel(Rect2(x, y + 9, 74, 32), UiKit.BG, 5)
		_text(Vector2(x + 37, y + 31), "拆弹器", 17, Game.TEAM_COLORS[1], 1)
	if c.has_bomb:
		var at := game.map.site_at(c.global_position) >= 0
		var bl := at and fmod(game.clock, 0.7) < 0.42
		_panel(Rect2(x, y + 9, 82, 32), Color(UiKit.ACC, 0.9) if bl else UiKit.BG, 5)
		_text(Vector2(x + 41, y + 31), "炸药包", 17, Color.WHITE if bl else UiKit.ACC, 1)

func _weapons(c: Character, s: Vector2) -> void:
	var it := c.inst()
	var y := s.y - 74.0
	if it and it.id != "knife":
		_panel(Rect2(s.x - 24 - 236, y, 236, 50))
		var low: bool = it.ammo <= it.data().mag * 0.25
		_text(Vector2(s.x - 128, y + 38), str(it.ammo), 37, UiKit.BAD if low else UiKit.TEXT, 2)
		_text(Vector2(s.x - 118, y + 37), "/ %d" % it.reserve, 21, UiKit.DIM)
		if c.reload_t > 0.0:
			var k: float = 1.0 - c.reload_t / (it.data().reload * game.reload_k(c))
			draw_rect(Rect2(s.x - 252, y + 44, 220.0 * k, 3), UiKit.ACC)
	# 武器列表
	var rows: Array = []
	for i in 3:
		if c.weapons[i]:
			rows.append([Settings.key("slot%d" % (i + 1)), c.weapons[i].id, c.cur == c.weapons[i].id])
	var yy := y - 18.0
	if c.has_bomb:
		yy -= 40
		_slot_row(s, yy, Settings.key("slot5"), "bomb", c.cur == "bomb")
	if not c.nades.is_empty():
		yy -= 40
		var x := s.x - 34.0
		for n: String in Weapons.NADES:
			for k in c.nades.count(n):
				x -= 30
				WeaponModel.draw_icon(self, n, Rect2(x, yy + 2, 24, 30), Color(0, 0, 0, 0.5))
				WeaponModel.draw_icon(self, n, Rect2(x, yy, 24, 30), UiKit.ACC if c.cur == n else Color(UiKit.TEXT, 0.62))
		_text(Vector2(x - 12, yy + 22), Settings.key("slot4"), 15, UiKit.DIM, 2)
	for i in range(rows.size() - 1, -1, -1):
		yy -= 44
		_slot_row(s, yy, rows[i][0], rows[i][1], rows[i][2])
	# 换枪时显示名称
	if c.draw_t > 0.0 or c.next_fire > 1.0 and c.cur != "n96":
		_text(Vector2(s.x - 272, y + 34), Weapons.d(c.cur).name, 20, UiKit.TEXT, 2)
	var near := game.nearest_item(c)
	if not near.is_empty() and not game.use_taken(c):
		_text(Vector2(s.x * 0.5, s.y * 0.66), "[%s] 捡起 %s" % [Settings.key("use"), near.inst.data().name], 20, UiKit.TEXT, 1)

func _slot_row(s: Vector2, y: float, key: String, id: String, on: bool) -> void:
	var len: float = WeaponModel.GUNS[id].len
	var w := clampf(len * 122.0, 42.0, 132.0)
	var r := Rect2(s.x - 38 - w, y, w, 36)
	WeaponModel.draw_icon(self, id, Rect2(r.position + Vector2(1, 2), r.size), Color(0, 0, 0, 0.5))
	WeaponModel.draw_icon(self, id, r, UiKit.TEXT if on else Color(UiKit.TEXT, 0.42))
	_text(Vector2(r.position.x - 12, y + 24), key, 15, UiKit.ACC if on else UiKit.DIM, 2)
	if on:
		draw_rect(Rect2(s.x - 28, y + 4, 3, 28), UiKit.ACC)

func _progress(c: Character, s: Vector2) -> void:
	var k := 0.0
	var label := ""
	if c.plant_t > 0.0:
		k = c.plant_t / Game.PLANT_TIME
		label = "正在安放炸药包"
	elif c.defuse_t > 0.0:
		k = c.defuse_t / c.defuse_need()
		label = "正在拆除炸药包  %.1f" % (c.defuse_need() - c.defuse_t)
	elif c.team == 1 and game.can_defuse(c):
		_text(Vector2(s.x * 0.5, s.y * 0.66), "按住 [%s] 拆除炸药包" % Settings.key("use"), 21, UiKit.TEXT, 1)
		return
	elif c.cur == "bomb" and game.state == Game.State.LIVE:
		_text(Vector2(s.x * 0.5, s.y * 0.66), "按住 [%s] 安放" % Settings.key("fire") if game.can_plant(c) else "必须在 A 或 B 包点内安放", 21, UiKit.TEXT, 1)
		return
	else:
		return
	var r := Rect2(s.x * 0.5 - 150, s.y * 0.66, 300, 9)
	_text(Vector2(s.x * 0.5, r.position.y - 12), label, 20, UiKit.TEXT, 1)
	draw_rect(r.grow(2), Color(0, 0, 0, 0.55))
	draw_rect(Rect2(r.position, Vector2(300.0 * k, 9)), UiKit.ACC)

func _chat(s: Vector2) -> void:
	var y := s.y * 0.60
	if game.war:                     # 让开左边一班的人
		y = maxf(y, 292.0 + 7 * 36.0 + 34.0)
	if game.xs:                      # 队员和道具多的时候往下让
		y = maxf(y, 340.0 + game.xs.squad.size() * 44 + game.xs.tools.size() * 29)
	var room := maxi(1, int((s.y - (130.0 if game.net else 88.0) - y) / 28.0) + 1)       # 别压到血量和聊天框，放不下就只留最近几句
	for q: Dictionary in chat.slice(-room):
		var a := clampf(q.t, 0.0, 1.0)
		var w := _text(Vector2(30, y), q.who, 19, Color(_team_col(q.team), a))
		var pre := "（无线电）："
		if q.has("said"):
			pre = "：" if q.who != "" else ("　" if q.more else "")
		_text(Vector2(30 + w, y), pre + q.text, 19, Color(UiKit.TEXT if pre != "" else UiKit.DIM, a))
		y += 28

func _practice(s: Vector2) -> void:
	var st: Dictionary = game.stats
	var r := Rect2(s.x * 0.5 - 230, 14, 460, 50)
	_panel(r, UiKit.BG, 6)
	var acc: float = 100.0 * minf(st.hits, st.shots) / maxf(st.shots, 1)
	var hs: float = 100.0 * st.heads / maxf(st.hits, 1)
	var vals := [["击倒", str(pc.c.kills)], ["开火", str(st.shots)], ["命中", "%.0f%%" % acc], ["爆头", "%.0f%%" % hs]]
	for i in 4:
		var x := r.position.x + 58 + i * 115
		_text(Vector2(x - 6, 46), vals[i][0], 16, UiKit.DIM, 2)
		_text(Vector2(x + 2, 48), vals[i][1], 25, UiKit.TEXT)
	_text(Vector2(s.x * 0.5, 88), "[%s] 靶子动作   [%s] 靶子护甲   [%s] 清零统计   [%s] 换枪" % [Settings.key("cmd1"), Settings.key("cmd2"), Settings.key("cmd3"), Settings.key("buy")], 16, UiKit.DIM, 1)
	var cam := pc.cam
	for q: Dictionary in nums:
		if cam.is_position_behind(q.pos):
			continue
		var p := cam.unproject_position(q.pos) + Vector2(q.off, -70.0 * (1.1 - q.t))
		_text(p, str(q.n), 34 if q.head else 26, Color(Color(1.0, 0.35, 0.22) if q.head else Color(1.0, 0.92, 0.75), clampf(q.t * 2.0, 0.0, 1.0)), 1)

func _spectate(c: Character, s: Vector2) -> void:
	if game.dm:
		if game.state == Game.State.LIVE:
			_text(Vector2(s.x * 0.5, s.y - 84), "你已阵亡", 28, UiKit.BAD, 1)
			_text(Vector2(s.x * 0.5, s.y - 54), "%.1f 秒后重生" % maxf(0.0, Game.DM_RESPAWN - c.death_t), 19, UiKit.TEXT, 1)
		return
	var sp := pc.spec
	if game.war and (sp == null or not sp.alive):
		return
	if sp and pc._dead_t >= 2.2 and is_instance_valid(sp) and sp.alive:
		var r := Rect2(s.x * 0.5 - 190, s.y - 104, 380, 72)
		_panel(r)
		draw_rect(Rect2(r.position, Vector2(4, 72)), _team_col(sp.team))
		_text(r.position + Vector2(20, 31), "观战  " + sp.display_name, 23, _team_col(sp.team))
		_text(r.position + Vector2(20, 58), "生命 %d   护甲 %d   %s" % [sp.hp, sp.armor, Weapons.d(sp.cur).name], 18, UiKit.DIM)
		var tip := "%s / %s 切换" % [Settings.key("fire"), Settings.key("fire2")]
		if game.can_take_over(c, sp):
			tip += "      [%s] 接管这名队友" % Settings.key("use")
			if game.xs and not game.xs.down_of(c).is_empty():
				tip += "，不等人来救了"
		_text(Vector2(s.x * 0.5, s.y - 12), tip, 16, UiKit.TEXT, 1)
	elif game.state == Game.State.LIVE and (game.xs == null or game.xs.down_of(c).is_empty()):
		_text(Vector2(s.x * 0.5, s.y - 60), "你已阵亡", 26, UiKit.BAD, 1)

func _radar(c: Character) -> void:
	var r := 104.0
	var m := Vector2(24 + r, 24 + r)
	var focus: Character = c
	if not c.alive and pc.spec and is_instance_valid(pc.spec) and pc.spec.alive:
		focus = pc.spec
	draw_circle(m, r + 3, Color(0, 0, 0, 0.55))
	draw_circle(m, r, Color(0.09, 0.09, 0.09, 0.80))
	var ppm := 1.55 if game.war else 2.35      # 像素每米
	var yaw := pc.look.x if c.alive else focus.yaw
	var pos := focus.global_position
	# 圆形裁剪的雷达底图：多边形 + UV
	var pts := PackedVector2Array()
	var uvs := PackedVector2Array()
	var world := game.map.size_m()
	for i in 48:
		var a := TAU * i / 48.0
		var d := Vector2(cos(a), sin(a)) * r
		pts.append(m + d)
		var wd := d.rotated(-yaw) / ppm
		uvs.append((Vector2(pos.x, pos.z) + wd) / world)
	draw_polygon(pts, PackedColorArray([Color(1, 1, 1, 0.92)]), uvs, radar_tex)
	var to_r := func(p: Vector3) -> Vector2:
		var d := (Vector2(p.x - pos.x, p.z - pos.z) * ppm).rotated(yaw)
		return m + d.limit_length(r - 6)
	if game.war:
		_war_marks(game, m, r, pos, yaw, ppm)
	elif not game.exped:
		for i in 2:
			var sp: Vector2 = to_r.call(game.map.site_center(i))
			_text(sp + Vector2(0, 8), ["A", "B"][i], 22, Color(1.0, 0.78, 0.4), 1)
	for b: Dictionary in game.map.breaches:      # 能炸开的墙：没炸时一道橙色短杠，炸开就没了
		var bp := (Vector2(b.pos.x - pos.x, b.pos.z - pos.z) * ppm).rotated(yaw)
		if not b.open and bp.length() < r - 5:
			var along := (Vector2(b.normal.z, -b.normal.x) * ppm * 1.3).rotated(yaw)
			draw_line(m + bp - along, m + bp + along, Color(0, 0, 0, 0.8), 6.0)
			draw_line(m + bp - along, m + bp + along, Color(1.0, 0.50, 0.10), 3.5)
	for q: Array in game.radar_marks():
		_text(to_r.call(q[0]) + Vector2(0, 7), q[1], 19, q[2], 1)
	var st: String = game.bomb.get("state", "")
	if st != "" and not game.exped and (st == "planted" or focus.team == 0):       # 远征里已经标了“包”
		var bp: Vector2 = to_r.call(game.bomb.pos)
		var on := fmod(game.clock, 0.8) < 0.5 or st == "dropped"
		draw_rect(Rect2(bp - Vector2(5, 4), Vector2(10, 8)), Color(1.0, 0.25, 0.12) if on else Color(0.5, 0.1, 0.05))
	for o in game.chars:
		if not o.alive or o == focus:
			continue
		var ally := o.team == focus.team
		if not ally and game.spotted.get(o, 0.0) < game.clock:
			continue
		var p: Vector2 = to_r.call(o.global_position)
		if ally:
			_arrow(p, yaw - o.yaw, Game.TEAM_COLORS[o.team], 6.0)
			if game.war and o.squad == focus.squad:
				draw_arc(p, 8.0, 0, TAU, 14, Color(1, 1, 1, 0.8), 1.5)
			if o.has_bomb:
				draw_arc(p, 9.0, 0, TAU, 16, Color(1.0, 0.45, 0.15), 2.0)
		else:
			draw_circle(p, 5.0, Color(0.95, 0.16, 0.10))
	_arrow(m, 0.0, Color.WHITE, 8.0)
	draw_arc(m, r + 1.5, 0, TAU, 64, Color(1, 1, 1, 0.16), 1.5, true)
	_text(Vector2(m.x, m.y + r + 26), Expedition.place(game.map.area_name(pos)) if game.exped else game.map.area_name(pos), 18, UiKit.TEXT, 1)

## 大战役的雷达：战线、各处的旗
func _war_marks(g: WarGame, m: Vector2, r: float, pos: Vector3, yaw: float, ppm: float) -> void:
	var at := Vector2(pos.x, pos.z)
	for i in range(0, g.front.size(), 2):
		var a := ((g.front[i] - at) * ppm).rotated(yaw)
		var b := ((g.front[i + 1] - at) * ppm).rotated(yaw)
		var k0 := Geometry2D.segment_intersects_circle(a, b, Vector2.ZERO, r - 4.0)
		var k1 := Geometry2D.segment_intersects_circle(b, a, Vector2.ZERO, r - 4.0)
		if a.length() > r - 4.0 and b.length() > r - 4.0 and (k0 < 0.0 or k1 < 0.0):
			continue
		var p := a if a.length() <= r - 4.0 else a.lerp(b, k0)
		var q := b if b.length() <= r - 4.0 else b.lerp(a, k1)
		draw_line(m + p, m + q, Color(0, 0, 0, 0.6), 6.0)
		draw_line(m + p, m + q, Color(1.0, 0.86, 0.3), 3.0)
	for s in g.sectors:
		var d := ((Vector2(s.pos.x, s.pos.z) - at) * ppm).rotated(yaw)
		var near := d.length() < r - 9.0
		if not near and s.id != g.brain[pc.c.team].goal:
			continue
		var p := m + d.limit_length(r - 9.0)
		draw_circle(p, 6.5, Color(0, 0, 0, 0.75))
		draw_circle(p, 5.0, Game.TEAM_COLORS[s.own])
		if s.id == g.brain[pc.c.team].goal:
			draw_arc(p, 9.0, 0, TAU, 20, UiKit.ACC, 2.0, true)

func _arrow(p: Vector2, a: float, col: Color, k: float) -> void:
	var pts := PackedVector2Array([Vector2(0, -k * 1.15), Vector2(k * 0.8, k * 0.8), Vector2(0, k * 0.35), Vector2(-k * 0.8, k * 0.8)])
	var o := PackedVector2Array()
	for v in pts:
		o.append(p + v.rotated(a))
	draw_colored_polygon(o, col)
	o.append(o[0])
	draw_polyline(o, Color(0, 0, 0, 0.7), 1.0)

func _topbar(s: Vector2) -> void:
	var x := s.x * 0.5
	_panel(Rect2(x - 62, 14, 124, 50), UiKit.BG, 6)
	var planted: bool = game.bomb.get("state", "") == "planted"
	if planted:
		var k := 0.5 + 0.5 * sin(game.clock * lerpf(14.0, 4.0, game.bomb.t / Game.BOMB_TIME))
		WeaponModel.draw_icon(self, "bomb", Rect2(x - 26, 24, 52, 30), Color(1.0, 0.25, 0.12, 0.45 + 0.55 * k))
	else:
		var t := maxi(0, ceili(game.time_left))
		var tc := UiKit.TEXT
		if game.state == Game.State.LIVE and t <= 10:
			tc = UiKit.BAD
		elif game.state == Game.State.FREEZE:
			tc = UiKit.ACC
		if game.state == Game.State.POST:
			t = 0
		_text(Vector2(x, 50), "%d:%02d" % [t / 60, t % 60], 31, tc, 1)
	for t in 2:
		var d := -1.0 if t == 0 else 1.0
		var bx := x + d * 62.0 + (-60.0 if t == 0 else 4.0)
		_panel(Rect2(bx, 14, 56, 50), Color(_team_col(t), 0.28).blend(Color(0, 0, 0, 0.45)), 6)
		_text(Vector2(bx + 28, 51), str(game.side_score(t)), 33, _team_col(t), 1)
		# 存活指示
		var list := game.team_chars(t, false)
		for i in list.size():
			var px := bx + (28.0 + d * (52.0 + i * 32.0))
			var c := list[i]
			var r := Rect2(px - 14, 16, 28, 30)
			var col := _team_col(t)
			if c.alive:
				draw_rect(r, Color(col, 0.30))
				draw_circle(Vector2(px, 26), 5.5, col)
				draw_colored_polygon(PackedVector2Array([Vector2(px - 9, 45), Vector2(px - 7, 35), Vector2(px + 7, 35), Vector2(px + 9, 45)]), col)
				draw_rect(Rect2(px - 14, 48, 28.0 * c.hp / 100.0, 3), col if c.team == pc.c.team else Color(col, 0.0))
			else:
				draw_rect(r, Color(0, 0, 0, 0.35))
				draw_line(Vector2(px - 6, 25), Vector2(px + 6, 37), Color(1, 1, 1, 0.25), 2.0)
				draw_line(Vector2(px + 6, 25), Vector2(px - 6, 37), Color(1, 1, 1, 0.25), 2.0)
			if c == pc.c:
				draw_rect(r, Color(1, 1, 1, 0.75), false, 1.5)
	_text(Vector2(x, 84), "第 %d 回合 · 先赢 %d" % [game.round_no, game.target], 15, UiKit.DIM, 1)

func _feed(s: Vector2) -> void:
	var y := 24.0
	for f: Dictionary in feed:
		var a := clampf(f.t, 0.0, 1.0)
		var sz := 19
		var an: String = _fit(f.an, sz, 142.0) if f.asn == "" else _fit(f.an, sz, 104.0) + " + " + _fit(f.asn, sz, 104.0)
		var vn := _fit(f.vn, sz, 142.0)
		var icon: bool = WeaponModel.GUNS.has(f.w)
		var iw := 58.0 if icon else _w("坠落", sz)
		var w := 24.0 + iw + 14.0 + _w(vn, sz)
		if an != "":
			w += _w(an, sz) + 12.0
		if f.head:
			w += 26.0
		if f.wall:
			w += 22.0
		var r := Rect2(s.x - 24 - w, y, w, 32)
		_panel(r, Color(0.05, 0.05, 0.05, 0.78 * a), 5)
		if f.me:
			draw_rect(r, Color(UiKit.ACC if f.mine else UiKit.BAD, 0.9 * a), false, 1.8)
		var x := r.position.x + 12
		if an != "":
			x += _text(Vector2(x, y + 23), an, sz, Color(_team_col(f.at), a), 0, false) + 12
		if icon:
			var len: float = WeaponModel.GUNS[f.w].len
			WeaponModel.draw_icon(self, f.w, Rect2(x, y + 6, iw - 4, 20) if len > 0.4 else Rect2(x + 10, y + 5, 36, 22), Color(1, 1, 1, 0.92 * a))
		else:
			_text(Vector2(x, y + 23), "坠落", sz, Color(1, 1, 1, a), 0, false)
		x += iw + 4
		if f.wall:
			draw_rect(Rect2(x + 6, y + 7, 4, 18), Color(1, 1, 1, 0.8 * a))
			draw_line(Vector2(x, y + 16), Vector2(x + 16, y + 16), Color(1, 1, 1, 0.8 * a), 2)
			x += 22
		if f.head:
			var hp := Vector2(x + 10, y + 16)
			draw_arc(hp, 7.0, 0, TAU, 20, Color(1, 0.35, 0.25, a), 2.0, true)
			for d in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
				draw_line(hp + d * 4, hp + d * 11, Color(1, 0.35, 0.25, a), 2.0)
			x += 26
		_text(Vector2(x + 6, y + 23), vn, sz, Color(_team_col(f.vt), a), 0, false)
		y += 37

## 一行提示的高度：平时在准星下面；阵亡报告还在时挪到它上面，别叠在一起
func _note_y(c: Character, s: Vector2) -> float:
	if c.alive and (rep.is_empty() or _rep_t > 3.5):
		return s.y * 0.76
	var n := mini(rep.rows.size(), 5) if rep.has("rows") else 0
	return minf(s.y * 0.56, s.y - 252.0 - (42.0 + n * 27.0 if n > 0 else 0.0))

func _messages(c: Character, s: Vector2) -> void:
	if note_t > 0.0:
		var a := clampf(note_t, 0, 1)
		var w := _w(note, 21) + 48
		var ny := _note_y(c, s)
		_panel(Rect2(s.x * 0.5 - w * 0.5, ny, w, 40), Color(0.05, 0.05, 0.05, 0.7 * a), 6)
		_text(Vector2(s.x * 0.5, ny + 28), note, 21, Color(UiKit.TEXT, a), 1)
	if game.state == Game.State.FREEZE and not game.exped:
		var side := "进攻方 · 赤砂武装" if c.team == 0 else "防守方 · 蓝盾特勤"
		var goal := "在 A 或 B 包点安放炸药包，或消灭全部敌人" if c.team == 0 else "守住 A、B 两个包点，或消灭全部敌人"
		_panel(Rect2(s.x * 0.5 - 250, 112, 500, 82), Color(0.05, 0.05, 0.05, 0.62), 8)
		_text(Vector2(s.x * 0.5, 150), side, 30, _team_col(c.team), 1)
		_text(Vector2(s.x * 0.5, 180), goal, 18, UiKit.DIM, 1)
	if not ban.is_empty() and game.state != Game.State.OVER and not (game.exped and pc.ui_block):
		var k := clampf(ban.t / 0.25, 0, 1)
		k = 1.0 - pow(1.0 - k, 3)
		var h := 96.0
		var y := s.y * 0.20
		var hw := 380.0 * k
		var col := _team_col(ban.team)
		draw_rect(Rect2(s.x * 0.5 - hw, y, hw * 2, h), Color(0.05, 0.05, 0.05, 0.86))
		draw_rect(Rect2(s.x * 0.5 - hw, y, hw * 2, 4), col)
		if k > 0.7:
			_text(Vector2(s.x * 0.5, y + 48), ban.title, 36, col, 1)
			_text(Vector2(s.x * 0.5, y + 80), ban.sub, 19, UiKit.TEXT, 1)

## 死亡竞赛顶栏：名次 | 剩余时间 | 领先者
func _dm_bar(s: Vector2) -> void:
	var x := s.x * 0.5
	var t := ceili(game.time_left)
	var rank := game.ranking()
	var me := pc.c
	_panel(Rect2(x - 62, 14, 124, 50), UiKit.BG, 6)
	_text(Vector2(x, 50), "%d:%02d" % [t / 60, t % 60], 31, UiKit.BAD if t <= 10 else UiKit.TEXT, 1)
	_panel(Rect2(x - 262, 14, 192, 50), Color(_team_col(me.team), 0.28).blend(Color(0, 0, 0, 0.45)), 6)
	_text(Vector2(x - 248, 47), "第 %d 名" % (rank.find(me) + 1), 20, UiKit.TEXT)
	_text(Vector2(x - 86, 51), str(me.kills), 33, _team_col(me.team), 2)
	var top := rank[1] if rank[0] == me and rank.size() > 1 else rank[0]
	_panel(Rect2(x + 70, 14, 192, 50), Color(_team_col(top.team), 0.28).blend(Color(0, 0, 0, 0.45)), 6)
	_text(Vector2(x + 86, 51), str(top.kills), 33, _team_col(top.team))
	_text(Vector2(x + 248, 47), _fit(top.display_name, 20, 100.0), 20, UiKit.TEXT, 2)
	_text(Vector2(x - 166, 84), "你的击杀", 15, UiKit.DIM, 1)
	_text(Vector2(x + 166, 84), "第二名" if top != rank[0] else "领先者", 15, UiKit.DIM, 1)

## 结算时让出左侧菜单的位置
func _board_x(s: Vector2, w: float) -> float:
	var x := s.x * 0.5 - w * 0.5
	return maxf(x, 478.0) if game.state == Game.State.OVER else x

func _dm_board(s: Vector2) -> void:
	var w := 900.0
	var rh := 44.0
	var list := game.ranking()
	var th := 50.0 + list.size() * rh
	var o := Vector2(_board_x(s, w), s.y * 0.5 - th * 0.5 + 10)
	draw_rect(Rect2(o - Vector2(24, 24), Vector2(w + 48, th + 48)), Color(0.04, 0.04, 0.04, 0.93))
	_text(Vector2(o.x + 8, o.y + 30), "死亡竞赛", 25, UiKit.ACC)
	var cols := [["击杀", 440], ["死亡", 530], ["助攻", 620], ["伤害", 720], ["命中率", 825]]
	for c: Array in cols:
		_text(Vector2(o.x + c[1], o.y + 30), c[0], 16, UiKit.DIM, 1)
	for i in list.size():
		var c := list[i]
		var y := o.y + 50 + i * rh
		draw_rect(Rect2(o.x, y, w, rh - 3), Color(1, 1, 1, 0.13 if c == pc.c else (0.035 if i % 2 == 0 else 0.0)))
		draw_rect(Rect2(o.x, y, 4, rh - 3), _team_col(c.team))
		_text(Vector2(o.x + 36, y + 29), str(i + 1), 21, UiKit.ACC if i < 3 else UiKit.DIM, 1)
		var nw := _text(Vector2(o.x + 72, y + 29), _fit(c.display_name, 21, 138.0 if game.net and c.is_player else 190.0), 21, UiKit.TEXT if c == pc.c else _team_col(c.team))
		_tag(c, o.x + 72, y + 28, nw)
		if c.alive and c.weapons[0]:
			WeaponModel.draw_icon(self, c.weapons[0].id, Rect2(o.x + 270, y + 9, 90, 24), Color(UiKit.TEXT, 0.6))
		var vals := [str(c.kills), str(c.deaths), str(c.assists), str(c.rec.dmg), "%.0f%%" % c.rec.accuracy()]
		for k in 5:
			_text(Vector2(o.x + cols[k][1], y + 30), vals[k], 22 if k == 0 else 20, UiKit.TEXT, 1)

func _scoreboard(s: Vector2) -> void:
	var w := 900.0
	var rows := maxi(game.team_chars(0, false).size(), game.team_chars(1, false).size())
	var rh := 36.0
	var th := 58.0 + rows * rh
	var tot := th * 2 + 40
	var o := Vector2(_board_x(s, w), s.y * 0.5 - tot * 0.5 + 20)
	var rn := maxi(game.history.size() + int(game.state == Game.State.LIVE), 1)
	draw_rect(Rect2(o - Vector2(24, 24), Vector2(w + 48, tot + 48)), Color(0.04, 0.04, 0.04, 0.93))
	var my := pc.c.team
	for n in 2:
		var t := my if n == 0 else 1 - my
		var y := o.y + n * (th + 40)
		var col := _team_col(t)
		draw_rect(Rect2(o.x, y, w, 46), Color(col, 0.20))
		draw_rect(Rect2(o.x, y, 5, 46), col)
		_text(Vector2(o.x + 20, y + 33), Game.TEAM_NAMES[t], 25, col)
		_text(Vector2(o.x + 200, y + 34), str(game.side_score(t)), 31, UiKit.TEXT)
		var cols := [["金钱", 440], ["击杀", 530], ["助攻", 605], ["死亡", 680], ["回合伤害", 768], ["MVP", 850]]
		for c: Array in cols:
			_text(Vector2(o.x + c[1], y + 31), c[0], 16, UiKit.DIM, 1)
		var list := game.team_chars(t, false)
		list.sort_custom(func(a: Character, b: Character) -> bool: return a.kills > b.kills if a.kills != b.kills else a.deaths < b.deaths)
		for i in list.size():
			var c := list[i]
			var ry := y + 50 + i * rh
			if c == pc.c:
				draw_rect(Rect2(o.x, ry, w, rh - 2), Color(1, 1, 1, 0.10))
			elif i % 2 == 0:
				draw_rect(Rect2(o.x, ry, w, rh - 2), Color(1, 1, 1, 0.03))
			var tc := UiKit.TEXT if c.alive else Color(UiKit.TEXT, 0.38)
			var carry: bool = c.alive and t == my and c.has_bomb
			var nw := _text(Vector2(o.x + 20, ry + 25), _fit(c.display_name, 20, (200.0 if carry else 252.0) - (52.0 if game.net and c.is_player else 0.0)), 20, tc)
			_tag(c, o.x + 20, ry + 24, nw)
			if not c.alive:
				_text(Vector2(o.x + 306, ry + 24), "阵亡", 15, Color(UiKit.BAD, 0.75))
			elif carry:
				_text(Vector2(o.x + 226, ry + 24), "炸药包", 15, UiKit.ACC)
			if c.alive and t == my and c.weapons[0]:
				WeaponModel.draw_icon(self, c.weapons[0].id, Rect2(o.x + 280, ry + 6, 84, 22), Color(tc, 0.7))
			_text(Vector2(o.x + 440, ry + 25), "$%d" % c.money if t == my else "—", 19, Color(UiKit.GOOD, tc.a), 1)
			_text(Vector2(o.x + 530, ry + 25), str(c.kills), 20, tc, 1)
			_text(Vector2(o.x + 605, ry + 25), str(c.assists), 20, tc, 1)
			_text(Vector2(o.x + 680, ry + 25), str(c.deaths), 20, tc, 1)
			_text(Vector2(o.x + 768, ry + 25), "%.0f" % (c.rec.dmg / float(rn)), 20, tc, 1)
			_text(Vector2(o.x + 850, ry + 25), str(c.mvps), 20, UiKit.ACC if c.mvps > 0 else Color(tc, 0.4), 1)
