class_name ExpPage
extends RefCounted
## 远征的菜单页：组队出发、每关之间挑强化、最后的总结。

var m: Menu
var run: Expedition
var _pick := ""
var _go: Button
var _cards := {}

func _init(menu: Menu) -> void:
	m = menu

func _line(v: Container, text: String, size := 17, col := UiKit.DIM) -> Label:
	var l := UiKit.label(text, size, col)
	l.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	l.custom_minimum_size.x = 580
	v.add_child(l)
	return l

func _member(v: Container, x: Dictionary, text: String) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	var up: bool = x.alive
	var n := UiKit.label(x.name, 21, UiKit.TEXT if up else UiKit.BAD)
	n.custom_minimum_size.x = 64
	h.add_child(n)
	var r := UiKit.label(Expedition.ROLES[x.role].name, 17, UiKit.ACC if up else UiKit.DIM)
	r.custom_minimum_size.x = 64
	h.add_child(r)
	var l := UiKit.label(text, 17, UiKit.DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.custom_minimum_size.x = 440
	h.add_child(l)
	v.add_child(h)

# ---------- 出发前 ----------

func show_start(keep := false) -> void:
	var old := run
	if not keep or run == null:
		run = Expedition.new(m.exp_map.call())
		run.diff = old.diff if old else Settings.difficulty
		run.gun = old.gun if old else "r4"
	var v := m._panel("小队远征（测试中）")
	_line(v, "你带三名队员，连打三关，以少打多。队员死了就不会再回来。每打完一关，从三样强化里挑一样。中途退出不保存。")
	v.add_child(m._spacer(2))
	for x: Dictionary in run.members:
		_member(v, x, Expedition.ROLES[x.role].text)
	v.add_child(m._spacer(2))
	_gun_row(v)
	m._row(v, "难度", m._choice(Expedition.DIFFS, run.diff, func(i: int) -> void: run.diff = i))
	_next(v)
	m._start_button(v, "出发", func() -> void: m.exp_requested.emit(run))
	v.add_child(UiKit.button("换一队人", func() -> void: show_start.call_deferred(), 17))

func _gun_row(v: VBoxContainer) -> void:
	m._row(v, "你的武器", m._choice(Expedition.GUNS.map(func(g: String) -> String: return Weapons.d(g).name.get_slice(" ", 0)), Expedition.GUNS.find(run.gun), func(i: int) -> void: run.gun = Expedition.GUNS[i]))

func _next(v: Container) -> void:
	var k: Dictionary = Expedition.KINDS[run.kind()]
	_line(v, "第 %d 关  %s  ·  %s" % [run.stage + 1, k.name, Expedition.map_name(run.map_id())], 21, UiKit.TEXT)
	_line(v, k.text)

# ---------- 两关之间 ----------

func show_result(g: ExpGame) -> void:
	run = g.run
	var last: Dictionary = run.log[-1]
	m.mode = "over"
	m.visible = true
	m._dim.visible = false
	m._shade.visible = true
	m._drop_view()
	m._clear(m._left)
	var title := "任务完成"
	if run.over:
		title = "远征成功" if run.won else "远征失败"
	m._left.add_child(UiKit.label(title, 54, UiKit.GOOD if last.win else UiKit.BAD))
	m._left.add_child(UiKit.label(last.why, 22))
	m._left.add_child(m._spacer(16))
	var mine := 0
	for l: Dictionary in run.log:
		m._left.add_child(UiKit.label("第 %d 关  %s" % [run.log.find(l) + 1, Expedition.KINDS[l.kind].name], 19, UiKit.TEXT))
		var lost: String = "没有损失" if l.lost.is_empty() else "失去 " + "、".join(l.lost)
		m._left.add_child(UiKit.label("%d 分 %02d 秒，打倒 %d 人，%s" % [int(l.secs) / 60, int(l.secs) % 60, l.kills, lost], 16, UiKit.DIM))
		mine += l.kills
	m._left.add_child(m._spacer(20))
	if run.over:
		_summary(mine)
		return
	m._left.add_child(UiKit.button("放弃远征，返回主菜单", func() -> void: m.quit_to_menu.emit(), 19))
	_pick = ""
	_cards.clear()
	var v := m._panel("挑一样强化")
	for p: String in run.offers():
		v.add_child(_card(p))
	v.add_child(m._spacer(4))
	for x: Dictionary in run.members:
		if x.name in last.lost:
			_member(v, x, Expedition.fate(x))
	var left := run.alive()
	_line(v, "还剩你一个人。" if left.is_empty() else "还在队里：%s。打过一关，枪法更准了。" % "、".join(left.map(func(x: Dictionary) -> String: return x.name + "（" + Expedition.ROLES[x.role].name + "）")), 17, UiKit.TEXT)
	v.add_child(m._spacer(4))
	_next(v)
	_gun_row(v)
	_go = m._start_button(v, "先挑一样强化", func() -> void:
		run.take(_pick)
		m.exp_requested.emit(run))
	_go.disabled = true

func _card(p: String) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(596, 78)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 10)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 2)
	b.add_child(box)
	box.add_child(UiKit.label(Expedition.PERKS[p].name, 21, UiKit.ACC))
	var l := UiKit.label(Expedition.perk_text(p), 16, UiKit.TEXT)
	l.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	box.add_child(l)
	b.pressed.connect(func() -> void:
		Sfx.ui("ui_click", -8.0)
		_pick = p
		for q: String in _cards:
			_cards[q].button_pressed = q == p
		_go.disabled = false
		_go.text = "带上%s，出发" % Expedition.PERKS[p].name if p != "medic" else "带上医护兵，出发")
	_cards[p] = b
	return b

# ---------- 总结 ----------

func _summary(kills: int) -> void:
	var btn := UiKit.button("再来一次", func() -> void:
		show_start()
		m.exp_requested.emit(run), 24)
	m._left.add_child(btn)
	m._left.add_child(UiKit.button("换人换武器", func() -> void:
		m.quit_to_menu.emit()
		show_start.call_deferred()))
	m._left.add_child(UiKit.button("返回主菜单", func() -> void: m.quit_to_menu.emit()))
	var v := m._panel("这一队人")
	var home := run.alive().size()
	_line(v, "%d 人出发，%d 人活着回来。全队打倒 %d 人，其中你 %d 人。" % [run.members.size(), home, kills, run.leader_kills])
	v.add_child(m._spacer(4))
	for x: Dictionary in run.members:
		_member(v, x, ("打倒 %d 人，" % x.kills if x.kills > 0 else "") + (Expedition.fate(x) if run.won or not x.alive else "没能撤出来"))
	if not run.perks.is_empty():
		v.add_child(m._spacer(4))
		_line(v, "用过的强化：" + "、".join(run.perks.map(func(p: String) -> String: return Expedition.PERKS[p].name)))
