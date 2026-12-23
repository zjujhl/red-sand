class_name Menu
extends Control
## 主菜单、开局设置、选项、暂停菜单、结算按钮。

signal start_requested
signal practice_requested
signal dm_requested
signal rematch_requested
signal page_changed(board: bool)
signal resume_requested
signal quit_to_menu

var mode := "main"       # main / pause / over
var _left: VBoxContainer
var _right: PanelContainer
var _shade: TextureRect
var _dim: ColorRect
var _title_box: VBoxContainer
var over_text := ""
var _wait := {}          # 正在等待按键 {action, slot}
var _view: StatsView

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
	_left.add_theme_constant_override("separation", 10)
	h.add_child(_left)
	_right = PanelContainer.new()
	_right.custom_minimum_size.x = 640
	_right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(_right)
	_right.visible = false
	show_main()

func _clear(n: Node) -> void:
	for ch in n.get_children():
		n.remove_child(ch)
		ch.queue_free()

func _spacer(px: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = px
	return c

func _heading(t: String, sub: String) -> void:
	_left.add_child(UiKit.label(t, 68 if mode == "main" else 46))
	var l := UiKit.label(sub, 19, UiKit.ACC)
	_left.add_child(l)
	_left.add_child(_spacer(46))

func _drop_view() -> void:
	if _view:
		_view.queue_free()
		_view = null

func show_main() -> void:
	_drop_view()
	mode = "main"
	visible = true
	_dim.visible = false
	_clear(_left)
	_right.visible = false
	_heading("赤砂行动", "RED SAND  ·  5 对 5 爆破")
	_left.add_child(UiKit.button("开始对局", _show_setup, 25))
	_left.add_child(UiKit.button("死亡竞赛", _show_dm))
	_left.add_child(UiKit.button("训练场", _show_practice))
	_left.add_child(UiKit.button("操作说明", _show_help))
	_left.add_child(UiKit.button("设置", _show_settings))
	_left.add_child(UiKit.button("素材致谢", _show_credits))
	_left.add_child(UiKit.button("退出游戏", func() -> void:
		Settings.save()
		get_tree().quit()))
	var f := Control.new()
	f.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left.add_child(f)
	_left.add_child(UiKit.label("版本 " + str(ProjectSettings.get_setting("application/config/version")), 15, UiKit.DIM))

func show_pause() -> void:
	mode = "pause"
	visible = true
	_dim.visible = true
	_clear(_left)
	_right.visible = false
	_heading("已暂停", "比赛时间已停止")
	_left.add_child(UiKit.button("继续", func() -> void: resume_requested.emit(), 25))
	_left.add_child(UiKit.button("操作说明", _show_help))
	_left.add_child(UiKit.button("设置", _show_settings))
	_left.add_child(UiKit.button("返回主菜单", func() -> void: quit_to_menu.emit()))

func show_over(title: String, win: bool, draw_text: String, game: Game) -> void:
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
	_left.add_child(_spacer(20))
	_left.add_child(_choice(["计分板", "我的数据"], 0, func(i: int) -> void:
		_view.visible = i == 1
		page_changed.emit(i == 0)))
	_left.add_child(_spacer(20))
	_left.add_child(UiKit.button("再来一局", func() -> void: rematch_requested.emit(), 24))
	_left.add_child(UiKit.button("返回主菜单", func() -> void: quit_to_menu.emit()))

func hide_menu() -> void:
	_drop_view()
	_wait = {}
	visible = false
	_shade.visible = true
	Settings.save()

func _panel(title: String) -> VBoxContainer:
	_wait = {}
	_clear(_right)
	_right.visible = true
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 13)
	_right.add_child(v)
	v.add_child(UiKit.label(title, 27))
	v.add_child(_spacer(2))
	return v

func _row(v: VBoxContainer, name_: String, ctl: Control) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	var l := UiKit.label(name_, 19, UiKit.TEXT)
	l.custom_minimum_size.x = 170
	h.add_child(l)
	ctl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(ctl)
	v.add_child(h)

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

func _start_button(v: VBoxContainer, text: String, cb: Callable) -> void:
	v.add_child(_spacer(6))
	var b := UiKit.button(text, cb, 25)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.add_theme_stylebox_override("normal", UiKit.box(Color(UiKit.ACC, 0.85), UiKit.ACC, 1, 3, 18))
	b.add_theme_stylebox_override("hover", UiKit.box(UiKit.ACC.lightened(0.12), Color.WHITE, 1, 3, 18))
	v.add_child(b)

func _map_row(v: VBoxContainer) -> void:
	var ids := GameMap.LIST.map(func(m: Dictionary) -> String: return m.id)
	var cur := maxi(ids.find(Settings.map_id), 0)
	var d := UiKit.label(GameMap.LIST[cur].desc, 16, UiKit.DIM)
	_row(v, "地图", _choice(GameMap.LIST.map(func(m: Dictionary) -> String: return m.name), cur, func(i: int) -> void:
		Settings.map_id = ids[i]
		d.text = GameMap.LIST[i].desc))
	v.add_child(d)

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

func _show_setup() -> void:
	var v := _panel("开始对局")
	_map_row(v)
	_row(v, "阵营", _choice(["进攻方", "防守方", "随机"], Settings.team, func(i: int) -> void: Settings.team = i))
	_row(v, "机器人难度", _choice(["简单", "普通", "困难"], Settings.difficulty, func(i: int) -> void: Settings.difficulty = i))
	_row(v, "每队人数", _choice(["1", "2", "3", "4", "5"], Settings.bots_per_team - 1, func(i: int) -> void: Settings.bots_per_team = i + 1))
	v.add_child(UiKit.label("先赢 13 回合获胜，第 12 回合后攻守互换，12:12 进入加时。", 17, UiKit.DIM))
	_start_button(v, "进入比赛", func() -> void: start_requested.emit())

func _settings_tabs(v: VBoxContainer, cur: int) -> void:
	v.add_child(_choice(["常规", "按键"], cur, func(i: int) -> void:
		if i == 0:
			_show_settings.call_deferred()
		else:
			_show_keys.call_deferred()))
	v.add_child(_spacer(2))

func _show_keys(msg := "点击要改的按键，再按下新的键或鼠标键。Esc 取消，Delete 清空。", bad := false) -> void:
	var v := _panel("设置")
	_settings_tabs(v, 1)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 36)
	v.add_child(h)
	for half in 2:
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 3)
		h.add_child(col)
		for gi in [half * 2, half * 2 + 1]:
			var g: Array = Settings.ACTIONS[gi]
			if gi % 2 == 1:
				col.add_child(_spacer(4))
			col.add_child(UiKit.label(g[0], 17, UiKit.ACC))
			for a: Array in g[1]:
				var r := HBoxContainer.new()
				r.add_theme_constant_override("separation", 6)
				var l := UiKit.label(a[1], 17)
				l.custom_minimum_size.x = 124
				r.add_child(l)
				for slot in 2:
					r.add_child(_key_button(a[0], slot))
				col.add_child(r)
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
	b.custom_minimum_size = Vector2(104, 29)
	b.clip_text = true
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 16)
	var st := UiKit.box(Color(1, 1, 1, 0.055), UiKit.LINE, 1, 3, 4)
	b.add_theme_stylebox_override("normal", st)
	b.pressed.connect(func() -> void:
		Sfx.ui("ui_click", -10.0)
		_wait = {action = action, slot = slot}
		b.text = "请按键…"
		b.add_theme_stylebox_override("normal", UiKit.box(Color(UiKit.ACC, 0.45), UiKit.ACC, 1, 3, 4)))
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
	_settings_tabs(v, 0)
	_row(v, "鼠标灵敏度", _slider(0.1, 8.0, 0.05, Settings.sensitivity, "%.2f", func(x: float) -> void: Settings.sensitivity = x))
	_row(v, "开镜灵敏度", _slider(0.2, 2.0, 0.05, Settings.zoom_sens, "%.2f", func(x: float) -> void: Settings.zoom_sens = x))
	_row(v, "视野", _slider(60, 90, 1, Settings.fov, "%.0f°", func(x: float) -> void: Settings.fov = x))
	_row(v, "音量", _slider(0, 1, 0.01, Settings.volume, "%.2f", func(x: float) -> void:
		Settings.volume = x
		Settings.apply()))
	_row(v, "画质", _choice(["低", "中", "高"], Settings.quality, func(i: int) -> void:
		Settings.quality = i
		Settings.apply()))
	_row(v, "显示", _choice(["窗口", "全屏"], int(Settings.fullscreen), func(i: int) -> void:
		Settings.fullscreen = i == 1
		Settings.apply()))
	_row(v, "垂直同步", _choice(["关", "开"], int(Settings.vsync), func(i: int) -> void:
		Settings.vsync = i == 1
		Settings.apply()))
	_row(v, "显示帧率", _choice(["关", "开"], int(Settings.show_fps), func(i: int) -> void: Settings.show_fps = i == 1))
	_row(v, "准星颜色", _choice(["绿", "青", "黄", "粉", "白"], Settings.crosshair_color, func(i: int) -> void: Settings.crosshair_color = i))
	_row(v, "动态准星", _choice(["关", "开"], int(Settings.crosshair_dynamic), func(i: int) -> void: Settings.crosshair_dynamic = i == 1))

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
	r.text = t
	v.add_child(r)

func _show_help() -> void:
	var v := _panel("操作说明")
	var g := GridContainer.new()
	g.columns = 4
	g.add_theme_constant_override("h_separation", 22)
	g.add_theme_constant_override("v_separation", 11)
	v.add_child(g)
	var k := Settings.key
	var two := func(a: String, b: String) -> String: return k.call(a) + " / " + k.call(b)
	var move := " ".join(["fwd", "left", "back", "right"].map(k))
	for p: Array in [[move, "移动"], [k.call("jump"), "跳跃"], [k.call("walk"), "静步"], [k.call("crouch"), "蹲下"], [k.call("fire"), "开火 / 投掷 / 安放"], [k.call("fire2"), "开镜 / 重击 / 轻抛"], [k.call("reload"), "换弹"], [k.call("use"), "拆包 / 捡枪"], [k.call("buy"), "购买菜单"], [k.call("drop"), "丢弃"], [k.call("slot1") + " - " + k.call("slot5"), "切换武器"], [two.call("prev", "next"), "切换武器"], [k.call("lastweapon"), "上一把武器"], [k.call("score"), "计分板"], [k.call("cmd1"), "队友跟我来"], [two.call("cmd2", "cmd3"), "队友去 A / B 点"], [two.call("cmd4", "cmd5"), "原地防守 / 自由行动"], ["阵亡后 " + k.call("use"), "接管正在观看的队友"], ["Esc", "暂停"]]:
		g.add_child(UiKit.label(p[0], 18, UiKit.ACC))
		g.add_child(UiKit.label(p[1], 18))
	v.add_child(_spacer(4))
	for t in ["跑动时射击很不准，松开方向键停稳后再开枪。", "长按扫射时枪口会按固定轨迹上抬，向下拉鼠标压枪。", "跑动有脚步声，按住 %s 静步可以不被听见。" % Settings.key("walk"), "木箱和木门可以打穿。", "霰弹枪逐发装填，装到一半也能直接开火。"]:
		v.add_child(UiKit.label("·  " + t, 17, UiKit.DIM))
