class_name Menu
extends Control
## 主菜单、开局设置、选项、暂停菜单、结算按钮。

signal start_requested
signal practice_requested
signal dm_requested
signal intro_requested
signal exp_requested(run: Expedition)
signal war_requested()
signal hints_off
signal rematch_requested
signal page_changed(board: bool)
signal resume_requested
signal quit_to_menu

var _kick_ask := 0             # 等待确认移出的玩家编号
var _players_open := false
var mode := "main"       # main / pause / over
var _left: VBoxContainer
var _right: PanelContainer
var _shade: TextureRect
var _dim: ColorRect
var _title_box: VBoxContainer
var over_text := ""
var _wait := {}          # 正在等待按键 {action, slot}
var _view: StatsView
var _rooms: VBoxContainer        # 联机：搜到的房间
var _room_box: VBoxContainer     # 联机：房间设置与名单
var _room_left: VBoxContainer
var _log: RichTextLabel
var _lines: Array = []           # 房间聊天记录 [名字, 阵营, 内容]

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = UiKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim = ColorRect.new()
	_dim.color = Color(0, 0, 0, 0.55)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_dim)
	_shade = TextureRect.new()
	var g := Gradient.new()
	g.set_color(0, Color(0.05, 0.04, 0.035, 0.94))
	g.set_color(1, Color(0.05, 0.04, 0.035, 0.0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	_shade.texture = gt
	_shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shade.set_anchor(SIDE_RIGHT, 0.72, false, false)
	_shade.offset_right = 0
	add_child(_shade)
	var m := MarginContainer.new()
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	m.add_theme_constant_override("margin_left", 96)
	m.add_theme_constant_override("margin_top", 84)
	m.add_theme_constant_override("margin_bottom", 64)
	m.add_theme_constant_override("margin_right", 96)
	add_child(m)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 56)
	m.add_child(h)
	_left = VBoxContainer.new()
	_left.custom_minimum_size.x = 330
	_left.add_theme_constant_override("separation", 8)
	h.add_child(_left)
	_right = PanelContainer.new()
	_right.custom_minimum_size.x = 640
	_right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(_right)
	_right.visible = false
	Net.rooms_changed.connect(_fill_rooms)
	Net.connected.connect(show_room)
	Net.lobby_changed.connect(func() -> void:
		_fill_room()
		if _players_open and mode == "pause":
			_fill_players()
		if mode == "over":
			exp.refresh())
	Net.chat.connect(func(who: String, team: int, text: String) -> void:
		_lines.append([who, team, text])
		if _lines.size() > 60:
			_lines.pop_front()
		_fill_log())
	exp = ExpPage.new(self)
	show_main()

func _clear(n: Node) -> void:
	for ch in n.get_children():
		n.remove_child(ch)
		ch.queue_free()

func _spacer(px: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = px
	return c

func _heading(t: String, sub: String, gap := 46.0) -> void:
	_left.add_child(UiKit.label(t, 68 if mode == "main" else 46))
	var l := UiKit.label(sub, 19, UiKit.ACC)
	_left.add_child(l)
	_left.add_child(_spacer(gap))

func _drop_view() -> void:
	if _view:
		_view.queue_free()
		_view = null

## 远征从哪张地图开始：用已经载入的，点了就走
var exp_map := func() -> String: return Settings.map_id
var exp: ExpPage

func show_main() -> void:
	_drop_view()
	mode = "main"
	visible = true
	_dim.visible = false
	_clear(_left)
	_right.visible = false
	_heading("赤砂行动", "RED SAND  ·  5 对 5 爆破", 26)
	if not Settings.intro_done:
		_left.get_child(-1).custom_minimum_size.y = 2
		_start_button(_left, "新手试玩  ·  边玩边学", func() -> void: intro_requested.emit()).alignment = HORIZONTAL_ALIGNMENT_LEFT
	_left.add_child(UiKit.button("开始对局", _show_setup, 25))
	var expd := HBoxContainer.new()
	expd.add_theme_constant_override("separation", 8)
	_left.add_child(expd)
	for b: Button in [UiKit.button("小队远征", func() -> void: exp.show_start(true), 20), UiKit.button("每日远征", exp.show_daily, 20)]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		expd.add_child(b)
	_left.add_child(UiKit.button("大战役  ·  50 对 50" if not Web.on else "大战役", _show_war, 20))
	var small := HBoxContainer.new()
	small.add_theme_constant_override("separation", 8)
	for b: Button in [UiKit.button("死亡竞赛", _show_dm, 20), UiKit.button("训练场", _show_practice, 20)]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		small.add_child(b)
	_left.add_child(small)
	_left.add_child(UiKit.button("联机对战" if Web.on else "局域网联机", show_lan, 20))
	_left.add_child(UiKit.button("生涯与挑战", _show_career, 20))
	var pair := HBoxContainer.new()        # 并排放，矮屏幕也放得下
	pair.add_theme_constant_override("separation", 8)
	_left.add_child(pair)
	for b: Button in [UiKit.button("操作说明", _show_help, 20), UiKit.button("设置", _show_settings, 20)]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pair.add_child(b)
	if not Web.on:
		_left.add_child(UiKit.button("退出游戏", func() -> void:
			Settings.save()
			get_tree().quit(), 20))
	var f := Control.new()
	f.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left.add_child(f)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 18)
	_left.add_child(foot)
	foot.add_child(UiKit.label(("网页版 " if Web.on else "版本 ") + str(ProjectSettings.get_setting("application/config/version")), 15, UiKit.DIM))
	var cb := UiKit.button("素材致谢", _show_credits, 15)
	cb.flat = true
	cb.custom_minimum_size.y = 0
	cb.add_theme_color_override("font_color", UiKit.DIM)
	for k in ["normal", "hover", "pressed"]:
		cb.add_theme_stylebox_override(k, StyleBoxEmpty.new())
	foot.add_child(cb)

func show_pause(net := false, hints := false, exped := false, war := false) -> void:
	mode = "pause"
	_help_tab = 5 if war else int(exped)
	visible = true
	_dim.visible = true
	_clear(_left)
	_right.visible = false
	_heading("菜单" if net else "已暂停", "联机比赛不会暂停" if net else "比赛时间已停止")
	_left.add_child(UiKit.button("继续", func() -> void: resume_requested.emit(), 25))
	_left.add_child(UiKit.button("操作说明", _show_help))
	_left.add_child(UiKit.button("设置", _show_settings))
	if hints:
		_left.add_child(UiKit.button("关闭新手提示", func() -> void:
			hints_off.emit()
			resume_requested.emit()))
	if net and Net.is_host():
		if Web.on:                      # 没有自动搜房，掉线或晚来的朋友要靠新的邀请码进来
			_left.add_child(UiKit.button("邀请朋友", _show_invite))
		_left.add_child(UiKit.button("管理玩家", _show_players))
		_left.add_child(UiKit.button("结束比赛，回到房间", Net.end_match))
	_left.add_child(UiKit.button(_leave_text() if net else (("返回主菜单（下次从最近做完的地方接着打）" if exp.run and exp.run.mode != "" else "返回主菜单（下次从这一关开头接着打）") if exped else "返回主菜单"), func() -> void: quit_to_menu.emit()))

## 房主：比赛中查看和移出玩家
func _show_players() -> void:
	_kick_ask = 0
	_fill_players()

func _fill_players() -> void:
	var v := _panel("管理玩家")
	_players_open = true
	var n := 0
	for p: Dictionary in Net.lobby.get("players", []):
		if p.peer == 1:
			continue
		n += 1
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 16)
		var l := UiKit.label(p.name, 20)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(l)
		h.add_child(UiKit.label("%d 毫秒" % p.get("ping", 0), 17, UiKit.DIM))
		h.add_child(_kick_button(p.peer, _fill_players))
		v.add_child(h)
	v.add_child(UiKit.label("移出后由机器人接替，房间关闭前他不能再进来。" if n > 0 else "房间里没有其他玩家。", 17, UiKit.DIM))

## 点两次才会移出
func _kick_button(id: int, redraw: Callable) -> Button:
	var ask := _kick_ask == id
	var b := UiKit.button("确定移出？" if ask else "移出", func() -> void:
		if ask:
			_kick_ask = 0
			Net.kick(id)
		else:
			_kick_ask = id
		redraw.call_deferred(), 15)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.custom_minimum_size = Vector2(64, 26)
	for k in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(k, UiKit.box(Color(UiKit.BAD, {"normal": 0.55 if ask else 0.12, "hover": 0.7 if ask else 0.35, "pressed": 0.8}[k]), Color.TRANSPARENT, 0, 3, 8))
	return b

func _leave_text() -> String:
	return "关闭房间" if Net.is_host() else "离开房间"

func show_over(title: String, win: bool, draw_text: String, game: Game, lines := []) -> void:
	mode = "over"
	visible = true
	_dim.visible = false
	_shade.visible = false
	_clear(_left)
	_right.visible = false
	_drop_view()
	_view = StatsView.new()
	_view.theme = theme
	add_child(_view)
	_view.setup(game)
	_view.visible = false
	_left.add_child(UiKit.label(title, 64, UiKit.GOOD if win else UiKit.BAD))
	_left.add_child(UiKit.label(draw_text, 24))
	for x: Array in lines:
		var l := _para(x[0], 17, UiKit.GOOD if x[1] else UiKit.DIM)
		l.custom_minimum_size.x = 330
		_left.add_child(l)
	_left.add_child(_spacer(20))
	_left.add_child(_choice(["计分板", "我的数据"], 0, func(i: int) -> void:
		_view.visible = i == 1
		page_changed.emit(i == 0)))
	_left.add_child(_spacer(20))
	if not game.net:
		_left.add_child(UiKit.button("再来一局" if not game.intro else "再试一次", func() -> void: rematch_requested.emit(), 24))
	elif Net.is_host():
		_left.add_child(UiKit.button("再来一局", Net.start_match, 24))
		_left.add_child(UiKit.button("回到房间", Net.end_match))
	else:
		_left.add_child(UiKit.label("等待房主开始下一局…", 19, UiKit.DIM))
	_left.add_child(UiKit.button(_leave_text() if game.net else "返回主菜单", func() -> void: quit_to_menu.emit()))

## 大战役打完
func show_war(g: WarGame, lines: Array) -> void:
	mode = "over"
	visible = true
	_dim.visible = true
	_clear(_left)
	_drop_view()
	var me := g.player
	var win := g.win == me.team
	_left.add_child(UiKit.label("胜利" if win else "失败", 64, UiKit.GOOD if win else UiKit.BAD))
	_left.add_child(UiKit.label({"hq": "%s拿下了" % g.sectors[0].name, "men": "敌军打光了" if win else "我军兵力打光了", "time": "天黑前没能拿下%s" % g.sectors[0].name}[g.why], 24))
	for x: Array in lines:
		_left.add_child(_para(x[0], 17, UiKit.GOOD if x[1] else UiKit.DIM))
	_left.add_child(_spacer(24))
	_left.add_child(UiKit.button("再来一局", func() -> void: rematch_requested.emit(), 24))
	_left.add_child(UiKit.button("返回主菜单", func() -> void: quit_to_menu.emit()))
	var v := _panel("战报")
	var k: Callable = func(a: String, b: String) -> void: _row(v, a, UiKit.label(b, 20))
	k.call("用时", "%d 分 %02d 秒" % [int(g.clock) / 60, int(g.clock) % 60])
	k.call("剩下兵力", "我军 %d / %d      敌军 %d / %d" % [g.men[me.team], g.full[me.team], g.men[1 - me.team], g.full[1 - me.team]])
	k.call("拿下阵地", "%d 次，被夺回 %d 次" % [g.taken[me.team], g.taken[1 - me.team]])
	k.call("你", "击倒 %d    阵亡 %d    助攻 %d    命中率 %.0f%%" % [me.kills, me.deaths, me.assists, me.rec.accuracy()])
	var l := g.team_chars(me.team, false)
	l.sort_custom(func(a: Character, b: Character) -> bool: return a.kills > b.kills)
	k.call("名次", "全军击倒第 %d 名，共 %d 人" % [l.find(me) + 1, l.size()])
	v.add_child(_spacer(4))
	v.add_child(UiKit.label("各班", 20, UiKit.ACC))
	for q: WarBrain.Squad in g.brain[me.team].squads:
		var n := 0
		var top: Character = q.men[0]
		for c in q.men:
			n += c.kills
			if c.kills > top.kills:
				top = c
		_row(v, "%s  %s" % [q.name, WarGame.ROLE_NAMES[q.kind]], UiKit.label("击倒 %d    最多的是%s，%d 个" % [n, top.display_name, top.kills] if n else "还没有击倒", 18, UiKit.DIM))

func hide_menu() -> void:
	Net.stop_find()
	_drop_view()
	_wait = {}
	visible = false
	_shade.visible = true
	Settings.save()

func _panel(title: String) -> VBoxContainer:
	_wait = {}
	_players_open = false
	Net.stop_find()
	_rooms = null
	_room_box = null
	_right.custom_minimum_size.x = 640
	_clear(_right)
	_right.visible = true
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 13)
	_right.add_child(v)
	v.add_child(UiKit.label(title, 27))
	v.add_child(_spacer(2))
	return v

func _tight(s: StyleBox) -> StyleBox:
	s.content_margin_top = 2
	s.content_margin_bottom = 2
	return s

func _row(v: VBoxContainer, name_: String, ctl: Control) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	var l := UiKit.label(name_, 19, UiKit.TEXT)
	l.custom_minimum_size.x = 170
	h.add_child(l)
	ctl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(ctl)
	v.add_child(h)

## 一行行的选项压矮一点
func tighten(v: Control) -> void:
	for r in v.get_children():
		if r is HBoxContainer and r.get_child_count() > 1 and r.get_child(1) is HBoxContainer:
			for b: Node in r.get_child(1).get_children():
				if b is Button:
					b.custom_minimum_size.y = 36
					for k in ["normal", "hover", "pressed", "hover_pressed"]:
						b.add_theme_stylebox_override(k, _tight(theme.get_stylebox(k, "Button").duplicate()))

func _choice(opts: Array, cur: int, cb: Callable) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	var g := ButtonGroup.new()
	for i in opts.size():
		var b := Button.new()
		b.text = opts[i]
		b.toggle_mode = true
		b.button_group = g
		b.button_pressed = i == cur
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 42
		b.pressed.connect(func() -> void:
			Sfx.ui("ui_click", -10.0)
			cb.call(i))
		h.add_child(b)
	return h

func _slider(mn: float, mx: float, st: float, cur: float, fmt: String, cb: Callable) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	var s := HSlider.new()
	s.min_value = mn
	s.max_value = mx
	s.step = st
	s.value = cur
	s.focus_mode = Control.FOCUS_NONE
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.custom_minimum_size.y = 28
	var l := UiKit.label(fmt % cur, 19, UiKit.ACC)
	l.custom_minimum_size.x = 64
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	s.value_changed.connect(func(x: float) -> void:
		l.text = fmt % x
		cb.call(x))
	h.add_child(s)
	h.add_child(l)
	return h

func _start_button(v: VBoxContainer, text: String, cb: Callable) -> Button:
	v.add_child(_spacer(6))
	var b := UiKit.button(text, cb, 25)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.add_theme_stylebox_override("normal", UiKit.box(Color(UiKit.ACC, 0.85), UiKit.ACC, 1, 3, 18))
	b.add_theme_stylebox_override("hover", UiKit.box(UiKit.ACC.lightened(0.12), Color.WHITE, 1, 3, 18))
	v.add_child(b)
	return b

func _map_row(v: VBoxContainer) -> void:
	var ids := GameMap.LIST.map(func(m: Dictionary) -> String: return m.id)
	var cur := maxi(ids.find(Settings.map_id), 0)
	var d := UiKit.label(GameMap.LIST[cur].desc, 16, UiKit.DIM)
	_row(v, "地图", _choice(GameMap.LIST.map(func(m: Dictionary) -> String: return m.name), cur, func(i: int) -> void:
		Settings.map_id = ids[i]
		Web.want(ids[i])
		d.text = GameMap.LIST[i].desc))
	v.add_child(d)

# ---------- 局域网联机 ----------

func _edit(text: String, hint: String, n: int, cb: Callable) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.placeholder_text = hint
	e.max_length = n
	e.custom_minimum_size.y = 42
	e.text_changed.connect(cb)
	return e

## 出错时在主菜单上说明原因
func show_error(why: String, again := Callable()) -> void:
	var v := _panel("没能载入")
	var l := UiKit.label(why, 19, UiKit.BAD)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 600
	v.add_child(l)
	if again.is_valid():
		v.add_child(UiKit.button("再试一次，接着打这一轮远征", again, 21))

# ---------- 网页版联机：邀请码 ----------

func _show_web_net(msg: String, bad: bool) -> void:
	var v := _panel("联机对战")
	_row(v, "你的名字", _edit(Settings.player_name, "最多 12 个字", 12, func(t: String) -> void: Settings.player_name = t))
	v.add_child(_para("开房间的人把邀请码发给朋友，朋友把回应码发回来，两台电脑就直接连上了，不经过服务器。" , 17))
	v.add_child(UiKit.label("我有朋友发来的邀请码", 18, UiKit.ACC))
	var rtc := JavaScriptBridge.get_interface("RS_RTC")
	var e := _edit("", "在这里粘贴邀请码或邀请链接（Ctrl+V）", 4000, func(_t: String) -> void: pass)
	v.add_child(e)
	e.text_submitted.connect(func(t: String) -> void: join_code.call_deferred(t))
	e.text_changed.connect(func(t: String) -> void:       # 粘贴了完整的邀请码就直接进入下一步
		if bool(rtc.isInvite(t)):
			join_code.call_deferred(t))
	v.add_child(UiKit.button("加入朋友的房间", func() -> void: join_code.call_deferred(e.text), 20))
	if msg != "":
		v.add_child(_para(msg, 17, UiKit.BAD if bad else UiKit.DIM))
	_start_button(v, "创建房间", func() -> void:
		Settings.save()
		var why := Net.open_room()
		if why != "":
			_show_web_net.call_deferred(why, true)
		else:
			_lines.clear()
			show_room.call_deferred())
	v.add_child(_para("网页版只能和网页版一起玩。邀请码里有你的网络地址，请只发给认识的人。少数网络（如部分公司网、手机热点）之间无法直接连接。", 16))

## 用邀请码加入：直接给出要发回去的回应码
func join_code(text: String) -> void:
	Settings.save()
	var why := Net.join_room(text)
	if why != "":
		show_lan(why, true)
	else:
		_show_answer()

func _para(t: String, size: int, col := UiKit.DIM) -> Label:
	var l := UiKit.label(t, size, col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 600
	return l

## 加入者：显示回应码，等房主填入
func _show_answer() -> void:
	var v := _panel("加入朋友的房间")
	var rtc := JavaScriptBridge.get_interface("RS_RTC")
	_row(v, "你的名字", _edit(Settings.player_name, "最多 12 个字", 12, func(t: String) -> void: Settings.player_name = t))
	v.add_child(UiKit.label("只差一步：把下面的回应码发回给房主", 18, UiKit.ACC))
	var st := _para("正在生成回应码…", 19, UiKit.ACC)
	v.add_child(st)
	var code := _edit("", "", 4000, func(_t: String) -> void: pass)
	code.editable = false
	v.add_child(code)
	var b := _start_button(v, "复制回应码", func() -> void:
		Web.copy(code.text)
		Settings.save()
		st.text = "已复制。用微信、QQ 等发给房主，他填入后你会自动进入房间。")
	b.disabled = true
	v.add_child(_para("不用着急，但在进入房间之前，请不要关闭或刷新这个网页。", 17))
	var tip := _para("", 17)
	v.add_child(tip)
	v.add_child(UiKit.button("取消", func() -> void:
		Net.close()
		show_lan.call_deferred(), 20))
	_lines.clear()
	while is_instance_valid(st) and Net.mode == Net.Mode.CLIENT:
		if str(rtc.err) != "":
			var why := str(rtc.err)
			Net.close()
			show_lan(why, true)
			return
		if code.text == "" and str(rtc.code) != "":
			code.text = str(rtc.code)
			b.disabled = false
			st.text = "刚才已经复制过回应码，发给房主了就等着，他填入后你会自动进入房间。" if bool(rtc.copied) else "回应码已经生成："
		if tip.text == "" and float(rtc.trying()) > 60.0:
			tip.text = "如果房主填入后你一直没有进去：" + str(rtc.why())
		await get_tree().process_frame

## 房主：邀请一位朋友
func _show_invite() -> void:
	var v := _panel("邀请朋友")
	_right.custom_minimum_size.x = 860
	var back := show_pause.bind(true) if mode == "pause" else show_room
	var rtc := JavaScriptBridge.get_interface("RS_RTC")
	var had := int(rtc.waiting())
	rtc.invite(false)
	var st := _para("", 19, UiKit.ACC)
	var say := func(t: String, bad := false) -> void:
		st.text = t
		st.add_theme_color_override("font_color", UiKit.BAD if bad else UiKit.ACC)
	v.add_child(UiKit.label("第一步：把邀请发给一位朋友", 18, UiKit.ACC))
	var code := _edit("", "正在生成邀请码…", 4000, func(_t: String) -> void: pass)
	code.editable = false
	v.add_child(code)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	v.add_child(h)
	var b := UiKit.button("复制邀请", func() -> void:
		Web.copy(code.text)
		say.call("已复制，发给朋友吧。对方打开后会得到一段回应码，请他发回给你。"), 22)
	b.disabled = true
	h.add_child(b)
	h.add_child(UiKit.button("再邀请一位（换一张新的）", func() -> void:
		code.text = ""
		b.disabled = true
		rtc.invite(true)
		say.call("新的邀请给另一位朋友用。之前发出去的邀请仍然有效。"), 22))
	v.add_child(_spacer(6))
	v.add_child(UiKit.label("第二步：填入朋友发回的回应码", 18, UiKit.ACC))
	var e := _edit("", "在这里粘贴回应码（Ctrl+V），会自动连接", 4000, func(_t: String) -> void: pass)
	v.add_child(e)
	var n0: int = Net.lobby.players.size()
	var busy := [false]
	var go := func() -> void:
		var why := str(rtc.accept(e.text))
		busy[0] = why == ""
		say.call(why if why != "" else "正在连接…", why != "")
		if why == "":
			e.clear.call_deferred()
	e.text_submitted.connect(func(_t: String) -> void: go.call())
	e.text_changed.connect(func(t: String) -> void:
		if bool(rtc.isAnswer(t)):
			go.call())
	v.add_child(UiKit.button("连接", go, 22))
	v.add_child(st)
	v.add_child(_para("每张邀请给一位朋友用，可以同时发出好几张，谁先回应都行。离开这一页也不会作废；关闭房间或刷新网页后才会失效。", 17))
	v.add_child(UiKit.button("返回" if mode == "pause" else "回到房间", back, 20))
	if had > 0:
		say.call("还有 %d 张邀请在等回应，收到回应码后直接粘贴就行。" % had)
	while is_instance_valid(st) and Net.is_host():
		if Net.lobby.players.size() > n0:
			if visible:
				back.call()
			return
		n0 = Net.lobby.players.size()       # 等待时有人离开，就从新的人数算起
		if str(rtc.err) != "":
			say.call(str(rtc.err), true)
			rtc.err = ""
			busy[0] = false
		if code.text == "" and str(rtc.code) != "":
			code.text = str(rtc.link(rtc.code))
			b.disabled = false
		var got := int(rtc.loading())
		if got >= 0:                          # 朋友先回了码，游戏还没下载完
			busy[0] = false
			say.call("已经连上！朋友的游戏还在载入（%d%%），好了会自动进来，不用守在这一页。" % got)
		if busy[0]:
			var t := float(rtc.trying())
			if t >= 40.0:
				busy[0] = false
				say.call("没能连上。" + str(rtc.why()) + "换好以后，请重新发一张邀请。", true)
				rtc.give()
			elif t >= 1.0:
				say.call("正在连接… %d 秒" % int(t))
		await get_tree().process_frame

func show_lan(msg := "", bad := false) -> void:
	if Web.on:
		_show_web_net(msg, bad)
		return
	var v := _panel("局域网联机")
	_row(v, "你的名字", _edit(Settings.player_name, "最多 12 个字", 12, func(t: String) -> void: Settings.player_name = t))
	var tip := UiKit.label(msg, 17, UiKit.BAD if bad else UiKit.DIM)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.custom_minimum_size.x = 600
	tip.visible = msg != ""
	var join := func(a: String) -> void:
		Settings.save()
		var why := Net.join_room(a)
		if why != "":
			show_lan.call_deferred(why, true)
		else:
			_show_joining.call_deferred(a)
	v.add_child(UiKit.label("找到的房间", 18, UiKit.ACC))
	var sc := ScrollContainer.new()
	sc.custom_minimum_size.y = 232
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	_rooms = VBoxContainer.new()
	_rooms.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rooms.set_meta("join", join)
	sc.add_child(_rooms)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	var ip := _edit(Settings.last_ip, "房主的 IP，例如 192.168.1.5", 40, func(t: String) -> void: Settings.last_ip = t.strip_edges())
	ip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ip.text_submitted.connect(func(_t: String) -> void: join.call(Settings.last_ip))
	h.add_child(ip)
	h.add_child(UiKit.button("加入", func() -> void: join.call(Settings.last_ip), 18))
	_row(v, "搜不到时", h)
	v.add_child(tip)
	_start_button(v, "创建房间", func() -> void:
		Settings.save()
		var why := Net.open_room()
		if why != "":
			show_lan.call_deferred(why, true)
		else:
			_lines.clear()
			show_room.call_deferred())
	Net.start_find()
	_fill_rooms()

func _show_joining(a: String) -> void:
	var v := _panel("正在连接")
	v.add_child(UiKit.label("房主  " + a, 19, UiKit.DIM))
	v.add_child(UiKit.button("取消", func() -> void:
		Net.close()
		show_lan.call_deferred(), 20))
	_lines.clear()

func _fill_rooms() -> void:
	if _rooms == null:
		return
	_clear(_rooms)
	if Net.rooms.is_empty():
		_rooms.add_child(UiKit.label("正在搜索同一网络内的房间…", 18, UiKit.DIM))
	for r: Dictionary in Net.rooms.values():
		var same: bool = r.v == Net.version
		var name_ := Towns.title(r.map) if Towns.known(r.map) else "未知地图"
		var b := UiKit.button("", func() -> void: _rooms.get_meta("join").call("%s:%d" % [r.ip, r.port]), 19)
		b.custom_minimum_size.y = 58
		b.disabled = not same or r.n >= (Net.MAX_PARTY if r.exp else Net.MAX_PLAYERS)
		var a := UiKit.label(r.room, 20, UiKit.TEXT if not b.disabled else UiKit.DIM)
		a.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		a.offset_left = 18
		a.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		b.add_child(a)
		var st := "%s · %s · %d/%d 人" % [name_, "小队远征" if r.exp else ("死亡竞赛" if r.dm else "爆破"), r.n, Net.MAX_PARTY if r.exp else Net.MAX_PLAYERS]
		if r.started:
			st += " · 比赛中"
		if not same:
			st = "版本不同（%s）" % r.v
		var d := UiKit.label(st, 17, UiKit.DIM)
		d.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		d.offset_right = -18
		d.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		d.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		b.add_child(d)
		_rooms.add_child(b)

func show_room() -> void:
	_drop_view()
	mode = "room"
	visible = true
	_dim.visible = false
	_shade.visible = true
	_clear(_left)
	var v := _panel("房间")
	_right.custom_minimum_size.x = 860
	_room_left = VBoxContainer.new()
	_room_left.add_theme_constant_override("separation", 10)
	_left.add_child(_room_left)
	_room_box = VBoxContainer.new()
	_room_box.add_theme_constant_override("separation", 6)
	v.add_child(_room_box)
	_log = RichTextLabel.new()
	_log.custom_minimum_size.y = 100
	_log.scroll_following = true
	_log.focus_mode = Control.FOCUS_NONE
	_log.add_theme_font_size_override("normal_font_size", 17)
	v.add_child(_log)
	var e := _edit("", "聊天，回车发送", 80, func(_t: String) -> void: pass)
	e.text_submitted.connect(func(t: String) -> void:
		Net.say(t)
		e.clear()
		e.grab_focus.call_deferred())
	v.add_child(e)
	_fill_room()
	_fill_log()

func _fill_log() -> void:
	if mode != "room" or _log == null or not is_instance_valid(_log):
		return
	_log.clear()
	for l: Array in _lines:
		if l[0] != "":
			_log.push_color(Game.TEAM_COLORS[l[1]] if l[1] >= 0 else UiKit.TEXT)
			_log.add_text(l[0] + "：")
			_log.pop()
		_log.push_color(UiKit.TEXT if l[0] != "" else UiKit.DIM)
		_log.add_text(l[2] + "\n")
		_log.pop()

func _fill_room() -> void:
	if mode != "room" or _room_box == null or Net.lobby.is_empty():
		return
	var lb := Net.lobby
	var own := Net.is_host()
	_clear(_room_left)
	_room_left.add_child(UiKit.label(lb.room, 36))
	if own and Web.on:
		var ib := UiKit.button("邀请朋友", _show_invite, 22)
		_room_left.add_child(ib)
	elif own:
		var ips := Net.addresses().slice(0, 3)
		var port := "" if Net.port == Net.PORT else ":%d" % Net.port
		_room_left.add_child(UiKit.label("本机地址  " + (("\n" + " ".repeat(16)).join(ips.map(func(i: String) -> String: return i + port)) if not ips.is_empty() else "未连接网络"), 18, UiKit.ACC))
		var t := UiKit.label("同一网络的朋友打开“局域网联机”就能看到这个房间；看不到时让对方输入上面的地址。\n\n如果 Windows 弹出防火墙提示，请允许访问。", 16, UiKit.DIM)
		t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_room_left.add_child(t)
	else:
		_room_left.add_child(UiKit.label("等待房主开始" if not lb.started else ("远征进行中" if lb.exped else "比赛进行中"), 19, UiKit.ACC))
	_room_left.add_child(_spacer(24))
	var me := Net.me()
	if own:
		var wait: int = lb.players.filter(func(p: Dictionary) -> bool: return not p.ready).size()
		_room_left.add_child(UiKit.button(("出发" if lb.exped else "开始对局") + ("（%d 人未准备）" % wait if wait > 0 else ""), Net.start_match, 24))
	elif not me.is_empty():
		_room_left.add_child(UiKit.button("取消准备" if me.ready else "准备", func() -> void: Net.set_ready(not me.ready), 24))
	_room_left.add_child(UiKit.button("设置", _show_settings))
	_room_left.add_child(UiKit.button(_leave_text(), func() -> void: quit_to_menu.emit()))
	# --- 右侧：设置与名单 ---
	_clear(_room_box)
	_room_box.add_theme_constant_override("separation", 4 if lb.exped else 6)
	_log.custom_minimum_size.y = 74 if lb.exped else 100
	var ids := GameMap.LIST.map(func(m: Dictionary) -> String: return m.id)
	var maps := GameMap.LIST.map(func(m: Dictionary) -> String: return m.name)
	var mins := [5, 10, 15]
	if own:
		if not lb.exped:
			_row(_room_box, "地图", _choice(maps, maxi(ids.find(lb.map), 0), func(i: int) -> void:
				Settings.map_id = ids[i]
				Web.want(ids[i])
				Net.set_option.call_deferred("map", ids[i])))
		var mode_i := maxi(mins.find(lb.minutes), 0) + 1 if lb.dm else 0
		_row(_room_box, "模式", _choice(["爆破", "死亡竞赛 5 分", "10 分", "15 分", "小队远征"], 4 if lb.exped else mode_i, func(i: int) -> void:
			if i == 4 or lb.exped:
				var why := Net.set_exped(i == 4)
				if why != "":
					Net.say_system(why)
					_fill_room.call_deferred()
					return
			if i == 4:
				return
			Settings.net_dm = i > 0
			Net.lobby.dm = i > 0
			if i > 0:
				Settings.dm_minutes = mins[i - 1]
				Net.lobby.minutes = mins[i - 1]
			Net.push_lobby.call_deferred()))
		if lb.exped:
			exp.room_rows(_room_box)
		else:
			_row(_room_box, "机器人", _choice(["不补", "简单", "普通", "困难"], lb.diff + 1 if lb.bots else 0, func(i: int) -> void:
				Settings.net_bots = i > 0
				Net.lobby.bots = i > 0
				if i > 0:
					Settings.difficulty = i - 1
					Net.lobby.diff = i - 1
				Net.push_lobby.call_deferred()))
		if not lb.dm and not lb.exped:
			_row(_room_box, "先赢几回合", _choice(Settings.LENGTHS.map(func(x: int) -> String: return str(x)), Settings.LENGTHS.find(lb.first_to), func(i: int) -> void:
				Settings.first_to = Settings.LENGTHS[i]
				Net.set_option.call_deferred("first_to", Settings.LENGTHS[i])))
		if lb.bots and not lb.exped:
			_row(_room_box, "每队补到", _choice(["1 人", "2 人", "3 人", "4 人", "5 人"], lb.per_team - 1, func(i: int) -> void:
				Settings.bots_per_team = i + 1
				Net.set_option.call_deferred("per_team", i + 1)))
	elif lb.exped:
		_room_box.add_child(UiKit.label("小队远征   ·   从%s开始   ·   %s" % [Towns.title(lb.map), Expedition.DIFFS[clampi(lb.exp.get("diff", 1), 0, 2)] + (" 加码 %d" % lb.exp.ladder if lb.exp.get("ladder", 0) > 0 else "")], 19, UiKit.ACC))
	else:
		var s := "%s   ·   %s" % [maps[maxi(ids.find(lb.map), 0)], "死亡竞赛 %d 分钟" % lb.minutes if lb.dm else "爆破，先赢 %d 回合" % lb.first_to]
		s += "   ·   每队 %d 人，空位由%s机器人补上" % [lb.per_team, ["简单", "普通", "困难"][clampi(lb.diff, 0, 2)]] if lb.bots else "   ·   不补机器人"
		_room_box.add_child(UiKit.label(s, 19, UiKit.ACC))
	if lb.exped:
		exp.loadout_rows(_room_box)
	if own or lb.exped:         # 选项多，行压紧些，聊天框才不会被挤出屏幕
		tighten(_room_box)
	if lb.exped:
		exp.room_slots(_room_box)
		return
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 20)
	_room_box.add_child(h)
	for t in 2:
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 4)
		h.add_child(col)
		var top := HBoxContainer.new()
		top.custom_minimum_size.y = 40
		col.add_child(top)
		var hd := UiKit.label("%s  %d/5" % [["进攻方", "防守方"][t], Net.count(t)], 20, Game.TEAM_COLORS[t])
		hd.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(hd)
		if not me.is_empty() and me.team != t and Net.count(t) < 5 and not lb.started:
			var jb := UiKit.button("换到这边", Net.set_team.bind(t), 16)
			top.add_child(jb)
		var list: Array = lb.players.filter(func(p: Dictionary) -> bool: return p.team == t)
		for i in 5:
			var pc := PanelContainer.new()
			pc.add_theme_stylebox_override("panel", _tight(UiKit.box(Color(1, 1, 1, 0.06 if i < list.size() else 0.02), Color.TRANSPARENT, 0, 3, 12)))
			pc.custom_minimum_size.y = 33
			col.add_child(pc)
			var r := HBoxContainer.new()
			pc.add_child(r)
			if i >= list.size():
				r.add_child(UiKit.label("机器人" if lb.bots and i < lb.per_team else "空位", 17, Color(UiKit.TEXT, 0.25)))
				continue
			var p: Dictionary = list[i]
			var n := UiKit.label(p.name, 19, UiKit.ACC if p.peer == Net.my_id() else UiKit.TEXT)
			n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			r.add_child(n)
			r.add_child(UiKit.label("房主" if p.peer == 1 else ("已准备" if p.ready else "未准备"), 16, UiKit.GOOD if p.ready else UiKit.DIM))
			if own and p.peer != 1:
				r.add_child(_kick_button(p.peer, _fill_room))

func _show_practice() -> void:
	var v := _panel("训练场")
	_map_row(v)
	_row(v, "阵营", _choice(["进攻方", "防守方"], mini(Settings.team, 1), func(i: int) -> void: Settings.team = i))
	_row(v, "靶子数量", _choice(["1", "2", "4", "6", "8"], maxi([1, 2, 4, 6, 8].find(Settings.practice_count), 0), func(i: int) -> void: Settings.practice_count = [1, 2, 4, 6, 8][i]))
	_row(v, "靶子动作", _choice(["静止", "移动", "混合"], Settings.practice_mode, func(i: int) -> void: Settings.practice_mode = i))
	_row(v, "靶子护甲", _choice(["无", "有甲有头盔"], int(Settings.practice_armor), func(i: int) -> void: Settings.practice_armor = i == 1))
	v.add_child(UiKit.label("弹药和资金无限，全部武器可买，命中会显示伤害数字。靶子不还手。", 17, UiKit.DIM))
	_start_button(v, "进入训练", func() -> void: practice_requested.emit())

func _show_dm() -> void:
	var v := _panel("死亡竞赛")
	_map_row(v)
	_row(v, "阵营", _choice(["进攻方", "防守方", "随机"], Settings.team, func(i: int) -> void: Settings.team = i))
	_row(v, "机器人难度", _choice(["简单", "普通", "困难"], Settings.difficulty, func(i: int) -> void: Settings.difficulty = i))
	_row(v, "每队人数", _choice(["1", "2", "3", "4", "5"], Settings.bots_per_team - 1, func(i: int) -> void: Settings.bots_per_team = i + 1))
	var opts := [5, 10, 15]
	_row(v, "时长（分钟）", _choice(["5", "10", "15"], maxi(opts.find(Settings.dm_minutes), 0), func(i: int) -> void: Settings.dm_minutes = opts[i]))
	v.add_child(UiKit.label("阵亡 2 秒后重生，武器免费且随时可换，时间到时击杀最多的人获胜。", 17, UiKit.DIM))
	_start_button(v, "开始", func() -> void: dm_requested.emit())

func _show_war() -> void:
	var v := _panel("大战役")
	v.add_child(_para("两边各几十人，围着一道战线打。你是一班班长，带七个人；别的班有人指挥，会自己打。\n先穿过田野和战壕，再一块一块拿下街区，最后攻进敌人的指挥部。", 18, UiKit.TEXT))
	var l := WarGame.CLASSES.keys()
	var note := UiKit.label(WarGame.CLASSES[Settings.war_role].note, 16, UiKit.DIM)
	_row(v, "你的兵种", _choice(l.map(func(k: String) -> String: return WarGame.CLASSES[k].name), l.find(Settings.war_role), func(i: int) -> void:
		Settings.war_role = l[i]
		note.text = WarGame.CLASSES[l[i]].note))
	v.add_child(note)
	_row(v, "难度", _choice(["简单", "普通", "困难"], Settings.difficulty, func(i: int) -> void: Settings.difficulty = i))
	var n := Settings.WAR_SIZES
	var cur := 25 if Web.on else 50
	_row(v, "每边人数", _choice(["自动"] + n.map(func(x: int) -> String: return str(x)), n.find(Settings.war_size) + 1, func(i: int) -> void: Settings.war_size = n[i - 1] if i > 0 else 0))
	v.add_child(UiKit.label("自动是 %d 人。人越多越吃处理器，画面卡就调少一点。" % cur, 16, UiKit.DIM))
	for t: String in ["阵地一排三块，拿下两块才能往下一排打；站进场子里，人比对面多就能占。", "阵亡后随下一批援兵从后方上来，也可以马上接管一班的队友。", "兵力打光就输。拿下指挥部，或者打光敌人的兵力就赢。"]:
		v.add_child(UiKit.label("·  " + t, 17, UiKit.DIM))
	_start_button(v, "开始进攻", func() -> void: war_requested.emit())

func _show_setup() -> void:
	var v := _panel("开始对局")
	_map_row(v)
	_row(v, "阵营", _choice(["进攻方", "防守方", "随机"], Settings.team, func(i: int) -> void: Settings.team = i))
	_row(v, "机器人难度", _choice(["简单", "普通", "困难"], Settings.difficulty, func(i: int) -> void: Settings.difficulty = i))
	_row(v, "每队人数", _choice(["1", "2", "3", "4", "5"], Settings.bots_per_team - 1, func(i: int) -> void: Settings.bots_per_team = i + 1))
	var tip := UiKit.label(_length_tip(Settings.first_to), 17, UiKit.DIM)
	_row(v, "先赢几回合", _choice(Settings.LENGTHS.map(func(x: int) -> String: return str(x)), Settings.LENGTHS.find(Settings.first_to), func(i: int) -> void:
		Settings.first_to = Settings.LENGTHS[i]
		tip.text = _length_tip(Settings.first_to)))
	v.add_child(tip)
	_start_button(v, "进入比赛", func() -> void: start_requested.emit())

func _length_tip(n: int) -> String:
	return "先赢 %d 回合获胜，第 %d 回合后攻守互换，%d:%d 进入加时。" % [n, n - 1, n - 1, n - 1]

func _settings_tabs(v: VBoxContainer, cur: int) -> void:
	if mode == "room":
		v.add_child(UiKit.button("←  回到房间", func() -> void: show_room.call_deferred(), 18))
	v.add_child(_choice(["常规", "画面", "按键"], cur, func(i: int) -> void: [_show_settings, _show_video, _show_keys][i].call_deferred()))
	v.add_child(_spacer(2))

func _show_keys(msg := "点击要改的按键，再按下新的键或鼠标键。Esc 取消，Delete 清空。", bad := false) -> void:
	var v := _panel("设置")
	_settings_tabs(v, 2)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 20)
	v.add_child(h)
	for half in 3:
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 3)
		h.add_child(col)
		for gi: int in [half * 2, half * 2 + 1] if half < 2 else [4]:
			var g: Array = Settings.ACTIONS[gi]
			if gi % 2 == 1:
				col.add_child(_spacer(4))
			col.add_child(UiKit.label(g[0], 17, UiKit.ACC))
			for a: Array in g[1]:
				var r := HBoxContainer.new()
				r.add_theme_constant_override("separation", 6)
				var l := UiKit.label(a[1], 17)
				l.custom_minimum_size.x = 104
				r.add_child(l)
				for slot in 2:
					r.add_child(_key_button(a[0], slot))
				col.add_child(r)
		if half == 2:
			col.add_child(_spacer(4))
			for t: String in ["小队远征里", "“去 A 点”是去准星指的地方", "“去 B 点”用不到"]:
				col.add_child(UiKit.label(t, 16, UiKit.DIM))
	var foot := HBoxContainer.new()
	v.add_child(foot)
	var m := UiKit.label(msg, 16, UiKit.ACC if bad else UiKit.DIM)
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(m)
	var rb := UiKit.button("恢复默认", func() -> void:
		Settings.reset_binds()
		Settings.save()
		_show_keys.call_deferred("已恢复默认按键。"), 17)
	foot.add_child(rb)

func _key_button(action: String, slot: int) -> Button:
	var b := Button.new()
	var t := Settings.code_name(Settings.binds[action][slot])
	b.text = t if t != "" else "—"
	b.custom_minimum_size = Vector2(74, 29)
	b.clip_text = true
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 16)
	var st := UiKit.box(Color(1, 1, 1, 0.055), UiKit.LINE, 1, 3, 4)
	b.add_theme_stylebox_override("normal", st)
	b.pressed.connect(func() -> void:
		Sfx.ui("ui_click", -10.0)
		_wait = {action = action, slot = slot}
		b.text = "请按键"
		for k: String in ["normal", "hover", "pressed"]:
			b.add_theme_stylebox_override(k, UiKit.box(Color(UiKit.ACC, 0.45), UiKit.ACC, 1, 3, 4)))
	return b

func _input(ev: InputEvent) -> void:
	if _wait.is_empty() or not visible or not (ev is InputEventKey or ev is InputEventMouseButton):
		return
	get_viewport().set_input_as_handled()
	if not ev.is_pressed() or ev.is_echo():
		return
	var w := _wait
	_wait = {}
	if ev is InputEventKey and ev.physical_keycode == KEY_ESCAPE:
		_show_keys()
		return
	var code := Settings.code_of(ev)
	var del: bool = ev is InputEventKey and ev.physical_keycode == KEY_DELETE
	if code == 0 and not del:
		_show_keys("这个键不能使用，请换一个。", true)
		return
	var from := Settings.bind(w.action, w.slot, 0 if del else code)
	Settings.save()
	if from != "":
		_show_keys("“%s”原来用于“%s”，已改给“%s”。" % [Settings.code_name(code), Settings.action_name(from), Settings.action_name(w.action)], true)
	else:
		_show_keys()

func _show_settings() -> void:
	var v := _panel("设置")
	v.add_theme_constant_override("separation", 7)
	_settings_tabs(v, 0)
	_row(v, "鼠标灵敏度", _slider(0.1, 8.0, 0.05, Settings.sensitivity, "%.2f", func(x: float) -> void: Settings.sensitivity = x))
	_row(v, "开镜灵敏度", _slider(0.2, 2.0, 0.05, Settings.zoom_sens, "%.2f", func(x: float) -> void: Settings.zoom_sens = x))
	_row(v, "视野", _slider(60, 90, 1, Settings.fov, "%.0f°", func(x: float) -> void: Settings.fov = x))
	_row(v, "音量", _slider(0, 1, 0.01, Settings.volume, "%.2f", func(x: float) -> void:
		Settings.volume = x
		Settings.apply()))
	_row(v, "语音", _slider(0, 1, 0.05, Settings.voice, "%.2f", func(x: float) -> void: Settings.voice = x))
	_row(v, "声音输出", _choice(["音箱", "耳机"], int(Settings.headphones), func(i: int) -> void:
		Settings.headphones = i == 1
		Settings.apply()))
	_row(v, "显示帧率", _choice(["关", "开"], int(Settings.show_fps), func(i: int) -> void: Settings.show_fps = i == 1))
	_row(v, "命中标记", _choice(["关", "开"], int(Settings.hit_marker), func(i: int) -> void: Settings.hit_marker = i == 1))
	_row(v, "命中提示音", _choice(["关", "开"], int(Settings.hit_sound), func(i: int) -> void: Settings.hit_sound = i == 1))
	_row(v, "远征按键提示", _choice(["关", "开"], int(Settings.key_tips), func(i: int) -> void: Settings.key_tips = i == 1))
	_row(v, "敌人喊话字幕", _choice(["关", "开"], int(Settings.captions), func(i: int) -> void: Settings.captions = i == 1))
	_row(v, "准星颜色", _choice(["绿", "青", "黄", "粉", "白"], Settings.crosshair_color, func(i: int) -> void: Settings.crosshair_color = i))
	_row(v, "动态准星", _choice(["关", "开"], int(Settings.crosshair_dynamic), func(i: int) -> void: Settings.crosshair_dynamic = i == 1))

func _show_video() -> void:
	var v := _panel("设置")
	_settings_tabs(v, 1)
	_row(v, "打完放精彩回放", _choice(["关", "开"], int(Settings.replay), func(i: int) -> void: Settings.replay = i == 1))
	_row(v, "画质", _choice(["低", "中", "高"], Settings.quality, func(i: int) -> void:
		Settings.quality = i
		Settings.apply()))
	_row(v, "渲染分辨率", _choice(Settings.SCALES.map(func(x: int) -> String: return "%d%%" % x), Settings.SCALES.find(Settings.render_scale), func(i: int) -> void:
		Settings.render_scale = Settings.SCALES[i]
		Settings.apply()))
	_row(v, "帧率上限", _choice(Settings.CAPS.map(func(x: int) -> String: return "不限" if x == 0 else str(x)), Settings.CAPS.find(Settings.fps_cap), func(i: int) -> void:
		Settings.fps_cap = Settings.CAPS[i]
		Settings.apply()))
	_row(v, "显示", _choice(["窗口", "全屏"], int(Settings.fullscreen), func(i: int) -> void:
		Settings.fullscreen = i == 1
		Settings.apply()))
	if not Web.on:                  # 浏览器总是按屏幕刷新率出画面
		_row(v, "垂直同步", _choice(["关", "开"], int(Settings.vsync), func(i: int) -> void:
			Settings.vsync = i == 1
			Settings.apply()))
	var tip := _para("帧率低时，先把渲染分辨率降到 75%，再降画质。", 17)
	v.add_child(tip)
	v.add_child(_spacer(4))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	v.add_child(h)
	if mode != "pause":
		h.add_child(UiKit.button("画面测试（15 秒）", func() -> void:
			Perf.bench(func(t: String) -> void:
				if is_instance_valid(tip):
					tip.text = t), 20))
	h.add_child(UiKit.button("复制性能报告", func() -> void:
		Web.copy(Perf.report())
		tip.text = "已复制，可以直接粘贴发给别人。里面没有名字和 IP。" if Perf.enough() or not Perf.test.is_empty() else "已复制，但还没有对局数据。先玩一分钟再复制更有用。", 20))

func _show_credits() -> void:
	var v := _panel("素材致谢")
	var r := RichTextLabel.new()
	r.custom_minimum_size = Vector2(760, 520)
	r.focus_mode = Control.FOCUS_NONE
	r.add_theme_font_size_override("normal_font_size", 16)
	var t := ""
	for f in ["res://CREDITS.md", "res://assets/CREDITS_maps.md"]:
		for l in FileAccess.get_file_as_string(f).split("\n"):
			if l.begins_with("|---"):
				continue
			if l.begins_with("|"):
				l = "  ·  ".join(Array(l.trim_prefix("|").trim_suffix("|").split("|")).map(func(x: String) -> String: return x.strip_edges()))
			t += l.replace("#", "").replace("`", "").strip_edges() + "\n"
	t += "\nGodot Engine\n\n" + Engine.get_license_text() + "\n\n引擎内含的组件\n\n"
	for c: Dictionary in Engine.get_copyright_info():
		t += "%s  ·  %s\n" % [c.name, c.parts[0].license]
	r.text = t
	v.add_child(r)

# ---------- 生涯 ----------

func _show_career(tab := 0, msg := "", bad := false) -> void:
	if Career.data.is_empty():
		Career.load_file()
	var v := _panel("生涯与挑战")
	_right.custom_minimum_size.x = 944
	v.add_child(_choice(["总览", "挑战", "存档"], tab, func(i: int) -> void: _show_career.call_deferred(i)))
	if tab < 2:
		if Career.note != "":
			v.add_child(_para(Career.note, 17, UiKit.ACC))
		var view := CareerView.new()
		v.add_child(view)
		view.setup(tab)
		v.add_child(UiKit.label("单机和联机的正式对局都会记录，训练场和新手试玩不算。数据只存在这台电脑上。" if tab == 0 else "三个圆点依次是铜、银、金。", 16, UiKit.DIM))
		return
	v.add_child(_para(("数据存在这个浏览器里，清除浏览数据就会丢失。" if Web.on else "数据存在这台电脑上，更新和重装游戏不会丢。") + "把存档码复制下来保存好，就能恢复，也能搬到别的电脑、别的浏览器，网页版和 Windows 版通用。", 18))
	v.add_child(UiKit.button("复制存档码", func() -> void:
		Web.copy(Career.export_code())
		_show_career.call_deferred(2, "已复制。请粘贴到备忘录之类的地方保存。"), 20))
	v.add_child(_spacer(8))
	var e := _edit("", "在这里粘贴存档码（Ctrl+V）", 60000, func(_t: String) -> void: pass)
	v.add_child(e)
	var ask := [false]
	var tip := _para(msg, 18, UiKit.BAD if bad else UiKit.GOOD)
	var b := UiKit.button("恢复存档", func() -> void: pass, 20)
	b.pressed.connect(func() -> void:
		var r := Career.parse_code(e.text)
		if r.has("why"):
			ask[0] = false
			tip.text = r.why
			tip.add_theme_color_override("font_color", UiKit.BAD)
		elif not ask[0] and Career.data.total.matches + Career.data.total.dm_matches > 0:
			ask[0] = true
			b.text = "确定恢复"
			tip.text = "存档里有 %d 场对局，会替换掉现在的 %d 场。再点一次确定。" % [r.data.total.matches + r.data.total.dm_matches, Career.data.total.matches + Career.data.total.dm_matches]
			tip.add_theme_color_override("font_color", UiKit.ACC)
		else:
			var fine := Career.replace(r.data)
			_show_career.call_deferred(2, "已恢复。" if fine else "没能写入存档。", not fine))
	v.add_child(b)
	v.add_child(tip)

var _help_tab := 0                # 操作说明先翻到哪一页：通用、小队远征、一镇一夜、敌人的打法、特殊敌人
func _show_help() -> void:
	var v := _panel("操作说明")
	v.add_child(_choice(["通用", "小队远征", "一镇一夜", "敌人的打法", "特殊敌人", "大战役"], _help_tab, func(i: int) -> void:
		_help_tab = i
		_show_help.call_deferred()))
	var g := GridContainer.new()
	g.columns = 4
	g.add_theme_constant_override("h_separation", 22)
	g.add_theme_constant_override("v_separation", 11)
	v.add_child(g)
	var k := Settings.key
	var two := func(a: String, b: String) -> String: return k.call(a) + " / " + k.call(b)
	var move := " ".join(["fwd", "left", "back", "right"].map(k))
	if _help_tab == 2:
		_town_page(v)
		return
	if _help_tab == 3:
		_ways_page(v)
		return
	if _help_tab == 4:
		_foe_page(v)
		return
	if _help_tab == 1:
		_exp_page(v, g)
		return
	if _help_tab == 5:
		_war_page(v, g)
		return
	for p: Array in [[move, "移动"], [k.call("jump"), "跳跃"], [k.call("walk"), "静步"], [k.call("crouch"), "蹲下"], [k.call("fire"), "开火 / 投掷 / 安放"], [k.call("fire2"), "开镜 / 重击 / 轻抛"], [k.call("reload"), "换弹"], [k.call("use"), "拆包 / 捡枪"], [k.call("buy"), "购买菜单"], [k.call("drop"), "丢弃"], [k.call("slot1") + " - " + k.call("slot5"), "切换武器"], [two.call("prev", "next"), "切换武器"], [k.call("lastweapon"), "上一把武器"], [k.call("score"), "计分板"], [k.call("cmd1"), "队友跟我来"], [two.call("cmd2", "cmd3"), "队友去 A / B 点（远征里不同）"], [two.call("cmd4", "cmd5"), "原地防守 / 自由行动"], [k.call("chat"), "联机聊天"], ["阵亡后 " + k.call("use"), "接管正在观看的队友"], ["Esc", "暂停"]]:
		g.add_child(UiKit.label(p[0], 18, UiKit.ACC))
		g.add_child(UiKit.label(p[1], 18))
	v.add_child(_spacer(4))
	for t in ["跑动时射击很不准，松开方向键停稳后再开枪。", "长按扫射时枪口会按固定轨迹上抬，向下拉鼠标压枪。", "跑动有脚步声，按住 %s 静步可以不被听见。" % Settings.key("walk"), "木箱和木门可以打穿。", "霰弹枪逐发装填，装到一半也能直接开火。"]:
		v.add_child(UiKit.label("·  " + t, 17, UiKit.DIM))
	if mode == "main":
		v.add_child(_spacer(2))
		v.add_child(UiKit.button("再玩一次新手试玩" if Settings.intro_done else "新手试玩", func() -> void: intro_requested.emit(), 19))

func _town_page(v: VBoxContainer) -> void:
	v.add_child(UiKit.label("一整夜都在同一座镇子里打，中间不读图。先打哪处，你来定：", 17, UiKit.DIM))
	for s: Dictionary in ExpTown.SITES.values():
		var h := HBoxContainer.new()
		var n := UiKit.label(s.name, 20, UiKit.ACC)
		n.custom_minimum_size.x = 96
		h.add_child(n)
		h.add_child(UiKit.label(s.gain, 18))
		v.add_child(h)
	v.add_child(_spacer(4))
	for t: String in ["在那里按住 %s 动手。电台和军火库要装炸药，装好以后离远点。" % Settings.key("use"),
		"每做完一处就算过一关：伤治好，子弹、投掷物和道具补满，还能按 %s 挑一样强化。" % Settings.key("buy"),
		"指挥官随时可以去找，但每少做一处，他就多一名护卫，也更难打倒。",
		"被发现之后，甩开追兵十几秒，警报就会解除，又能摸着走。",
		"天会越来越黑，敌人越来越看不远。按 %s 开关手电，亮着容易被看见。" % Settings.key("lamp"),
		"半路会出意外：停电、搜索队、指挥官转移、撤离点被堵。",
		"击毙指挥官之后赶去撤离。天亮之前没走掉就输了。",
		"中途退出没关系，下次从最近做完的地方接着打。"]:
		var l := UiKit.label("·  " + t, 17, UiKit.DIM)
		l.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
		l.custom_minimum_size.x = 660
		v.add_child(l)

func _war_page(v: VBoxContainer, g: GridContainer) -> void:
	var k := Settings.key
	for p: Array in [[k.call("cmd1"), "一班跟我来"], [k.call("cmd2"), "去准星指的地方守着"], [k.call("cmd3"), "朝准星指的地方压制"], [k.call("cmd4"), "原地守住"], [k.call("cmd5"), "自由行动：一班和别的班一起听指挥"], ["按住 " + k.call("score"), "战场地图、各班情况、战况"], ["阵亡后 " + k.call("use"), "马上接管正在看的一班队友"], ["阵亡后 %s - %s" % [k.call("slot1"), k.call("slot4")], "换兵种，下次上来就用新的"]]:
		g.add_child(UiKit.label(p[0], 18, UiKit.ACC))
		g.add_child(UiKit.label(p[1], 18))
	v.add_child(_spacer(4))
	for t: String in ["地图上的黄线是战线，只能打紧挨着它的阵地。每一排三块，拿下两块才能往下一排打。",
		"站进阵地中间的场子，人比对面多就开始占；人越多占得越快，最快 10 秒。",
		"阵亡一个，兵力少一个。援兵每 %d 秒一批，从战线后面走上来。" % int(WarGame.WAVE),
		"被机枪扫到会抬不起头、打不准，敌人也一样：先让一班压制，自己从侧面绕过去。",
		"战壕里蹲下就打不到，站起来能朝外开枪。冲过田野要一段一段跑，靠掩体歇脚。",
		"站在自己的旗帜旁边会包扎伤口、补弹药和手雷。",
		"敌人会反扑刚丢的阵地，拿下以后先站稳。",
		"%d 分钟内没拿下指挥部就算输。" % int(WarGame.LIMIT / 60)]:
		var l := UiKit.label("·  " + t, 17, UiKit.DIM)
		l.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
		l.custom_minimum_size.x = 660
		v.add_child(l)

## 普通敌人怎么配合，听见喊话该怎么办
func _ways_page(v: VBoxContainer) -> void:
	v.add_child(UiKit.label("普通敌人会互相配合，听他们喊什么就知道要干什么：", 17, UiKit.DIM))
	for t: String in ["中了枪就找掩体，躲一下再探头。一个人躲，另一个人就朝你开枪。",
		"喊“我从侧面绕”“包抄他们”：有人绕到你旁边来了，派队员盯住侧面，或者换个地方。",
		"喊“压上去”：几个人凑齐了，先扔雷再一起冲。趁他们集合时先打，或者往后退。",
		"喊“炸墙”：两秒后那面墙会开个口子，他们从那里进来。先把枪口对过去。",
		"喊“我中弹了”“往后撤”：受了重伤的在逃，追上去就能解决。"]:
		var t5 := UiKit.label("·  " + t, 18)
		t5.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
		t5.custom_minimum_size.x = 640
		v.add_child(t5)

## 特殊敌人和指挥官怎么对付
func _foe_page(v: VBoxContainer) -> void:
	for q: Array in [["每关会有一两名特殊敌人，路线卡和简报上写着是谁。", Expedition.FOES], ["最后一关的指挥官，出发时就定了。前几关打赢都会削弱他。", Expedition.BOSSES]]:
		v.add_child(UiKit.label(q[0], 17, UiKit.DIM))
		for d: Dictionary in q[1].values():
			var h := HBoxContainer.new()
			var t4 := UiKit.label(d.name, 21, UiKit.ACC)
			t4.custom_minimum_size.x = 96
			t4.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			var t3 := UiKit.label(d.text, 18)
			t3.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
			t3.custom_minimum_size.x = 540
			h.add_child(t4)
			h.add_child(t3)
			v.add_child(h)
		v.add_child(_spacer(6))

func _exp_page(v: VBoxContainer, g: GridContainer) -> void:
	var k := Settings.key
	var l := [[k.call("cmd1"), "队员跟我来"], [k.call("cmd2"), "队员去准星指的地方守着"], [k.call("cmd4"), "队员原地守住"], [k.call("cmd5"), "队员自由行动：见敌就打，自己去做任务"],
		["按住 " + k.call("use"), "救人、拆弹、开箱、松绑"], ["倒下后 " + k.call("use"), "接管正在观看的队员"]]
	for t: String in ["charge", "drone", "mortar", "sync", "decoy"]:
		l.append([k.call("tool_" + t), Expedition.PERKS[t].name + ("（再按一次引爆）" if t == "charge" else "")])
	l.append([k.call("lamp"), "开关手电（只在夜间行动里有）"])
	l.append([k.call("score"), "计分板"])
	for p: Array in l:
		g.add_child(UiKit.label(p[0], 18, UiKit.ACC))
		g.add_child(UiKit.label(p[1], 18))
	v.add_child(_spacer(4))
	for t: String in ["移动、开枪、换弹和对战时一样。远征里不买枪，武器在出发前选。",
		"道具要在过关后挑到强化才有，有几次写在左边队员下面。",
		"同一种打法的强化凑够两样、三样，各多一个好处；按住 %s 看自己有哪些。" % k.call("score"),
		"强化、专长和枪都是各人挑各人的；机器人队员的强化跟队长一样。",
		"没被发现时队员不会先开枪，等你开第一枪。",
		"队员倒下后，走到旁边按住 %s 救他，超过 %d 秒就救不回来了。" % [k.call("use"), int(ExpGame.DOWN_TIME)],
		"拆弹：爆破手 5 秒，别人 10 秒。撤离时进圈等倒数，没赶上的队员会被俘。",
		"小地图上的橙色短杠是能炸开的墙，手雷扔到墙根就能开出近路。敌人也会这么干。",
		"走到医护兵身边会慢慢回血。用普通或困难打赢一轮，会解锁更难的“加码”。"]:
		var t2 := UiKit.label("·  " + t, 17, UiKit.DIM)
		v.add_child(t2)
