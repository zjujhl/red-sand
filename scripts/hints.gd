class_name Hints
extends Control
## 新手试玩的操作提示：一次只显示一条，做到了就换下一条。

var game: Game
var pc: PlayerControl
var font: Font
var cur := {}
var _t := 0.0            # 这一条已显示多久
var _ok := 0.0           # 做到之后的打勾动画
var _gap := 0.0
var _seen := {}
var _from := Vector3.INF
var _steps: Array

func setup(g: Game, p: PlayerControl) -> void:
	game = g
	pc = p
	font = get_theme_default_font()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var k := func(a: String) -> String: return "[" + Settings.key(a) + "]"
	var c := func() -> Character: return pc.c
	var live := func() -> bool: return game.state == Game.State.LIVE and pc.c.alive
	# [编号, 文字, 何时出现, 何时算完成, 最多显示几秒]
	_steps = [
		["dead", "你倒下了。看着队友时按 %s 可以接管他，继续打这一回合" % k.call("use"), func() -> bool: return not c.call().alive and game.state == Game.State.LIVE and game.team_chars(c.call().team).size() > 0, func() -> bool: return c.call().alive or game.state != Game.State.LIVE, 12.0],
		["planted_t", "炸药包装好了。守在旁边，别让对方拆掉", func() -> bool: return live.call() and c.call().team == 0 and game.bomb.get("state", "") == "planted", func() -> bool: return game.state != Game.State.LIVE, 9.0],
		["planted_ct", "顺着滴滴声找到炸药包，对着它按住 %s 拆除" % k.call("use"), func() -> bool: return live.call() and c.call().team == 1 and game.bomb.get("state", "") == "planted", func() -> bool: return c.call().defuse_t > 0.3 or game.state != Game.State.LIVE, 14.0],
		["buy", "按 %s 打开购买菜单，再按 [R] 一键配齐武器和护甲" % k.call("buy"), func() -> bool: return c.call().alive and game.can_buy(c.call()) and c.call().weapons[0] == null, func() -> bool: return c.call().weapons[0] != null, 40.0],
		["wait", "倒计时结束后才能走动。先用鼠标看看四周", func() -> bool: return game.state == Game.State.FREEZE, func() -> bool: return game.state != Game.State.FREEZE, 9.0],
		["move", "%s %s %s %s 移动。跟着队友一起走" % [k.call("fwd"), k.call("left"), k.call("back"), k.call("right")], live, func() -> bool: return _from != Vector3.INF and c.call().global_position.distance_to(_from) > 8.0, 15.0],
		["reload", "子弹不多了，按 %s 换弹" % k.call("reload"), func() -> bool: return live.call() and c.call().inst() != null and int(Weapons.d(c.call().cur).slot) < 2 and c.call().inst().ammo < c.call().inst().data().mag * 0.45 and c.call().inst().reserve > 0, func() -> bool: return c.call().reload_t > 0.0, 8.0],
		["shoot", "停下脚步再按 %s 开火，瞄胸口，一次两三发最准" % k.call("fire"), func() -> bool: return live.call() and game.spotted.values().any(func(t: float) -> bool: return t > game.clock), func() -> bool: return c.call().rec.hits > 1, 12.0],
		["bomb", "炸药包在你身上。走进 A 或 B 点，按 %s 拿出来，再按住 %s 安放" % [k.call("slot5"), k.call("fire")], func() -> bool: return live.call() and c.call().has_bomb, func() -> bool: return not c.call().has_bomb, 20.0],
		["ct", "攻守互换：现在由你们守住 A、B 两点", func() -> bool: return c.call().team == 1 and game.state == Game.State.FREEZE, func() -> bool: return game.state != Game.State.FREEZE, 8.0],
		["nade", "按 %s 拿出投掷物，%s 投出。烟雾挡视线，闪光能晃瞎对面" % [k.call("slot4"), k.call("fire")], func() -> bool: return live.call() and game.round_no > 1 and not c.call().nades.is_empty(), func() -> bool: return c.call().cur in Weapons.NADES, 10.0],
		["order", "按 %s 叫队友跟着你，%s 和 %s 让他们去 A 点或 B 点" % [k.call("cmd1"), k.call("cmd2"), k.call("cmd3")], func() -> bool: return live.call() and game.round_no > 1, func() -> bool: return c.call().has_meta("order_cd"), 10.0],
		["walk", "按住 %s 静步走，对面听不到你的脚步声" % k.call("walk"), func() -> bool: return live.call() and game.round_no > 1, func() -> bool: return c.call().cmd.walk, 10.0],
		["score", "按住 %s 看计分板" % k.call("score"), func() -> bool: return game.state == Game.State.POST, func() -> bool: return Input.is_action_pressed("score"), 5.0],
	]
	game.round_began.connect(func() -> void: _from = Vector3.INF)

func _process(dt: float) -> void:
	if game == null or not is_instance_valid(pc.c):
		return
	if game.state == Game.State.LIVE and _from == Vector3.INF:
		_from = pc.c.global_position
	if cur.is_empty():
		_gap -= dt
		if _gap <= 0.0:
			for s: Array in _steps:
				if not _seen.has(s[0]) and s[2].call():
					cur = {s = s}
					_t = 0.0
					_ok = 0.0
					break
	else:
		_t += dt
		if _ok > 0.0:
			_ok += dt
			if _ok > 0.9:
				cur = {}
				_gap = 0.6
		elif cur.s[3].call() and _t > 0.4:
			_seen[cur.s[0]] = true
			_ok = 0.01
			if _t > 1.0:
				Sfx.ui("ui_click", -10.0)
		elif _t > cur.s[4]:
			_seen[cur.s[0]] = true
			cur = {}
			_gap = 1.0
	queue_redraw()

func _draw() -> void:
	if cur.is_empty() or pc.ui_block and cur.s[0] != "buy":
		return
	var a := minf(_t * 5.0, 1.0) * (1.0 if _ok <= 0.0 else clampf((0.9 - _ok) * 4.0, 0.0, 1.0))
	var sz := 22
	# 拆成普通文字和 [按键]
	var parts := []
	var w := 0.0
	for x: String in cur.s[1].replace("[", "\u0001[").replace("]", "]\u0001").split("\u0001", false):
		var key := x.begins_with("[") and x.ends_with("]")
		var s := x.substr(1, x.length() - 2) if key else x
		var l := font.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 20 if key else sz).x + (18.0 if key else 0.0)
		parts.append([s, key, l])
		w += l
	var o := Vector2(size.x * 0.5 - w * 0.5, size.y * (0.735 if not pc.ui_block else 0.955))
	draw_rect(Rect2(o.x - 26, o.y - 32, w + 52, 50), Color(0.04, 0.04, 0.04, 0.82 * a))
	draw_rect(Rect2(o.x - 26, o.y - 32, 4, 50), Color(UiKit.GOOD if _ok > 0.0 else UiKit.ACC, a))
	for p: Array in parts:
		if p[1]:
			draw_rect(Rect2(o.x + 2, o.y - 23, p[2] - 4, 32), Color(UiKit.ACC, 0.25 * a))
			draw_rect(Rect2(o.x + 2, o.y - 23, p[2] - 4, 32), Color(UiKit.ACC, 0.9 * a), false, 1.0)
			draw_string(font, o + Vector2(9, 0), p[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(1, 1, 1, a))
		else:
			draw_string(font, o, p[0], HORIZONTAL_ALIGNMENT_LEFT, -1, sz, Color(UiKit.TEXT, a))
		o.x += p[2]
