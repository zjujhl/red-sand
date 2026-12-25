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
	net = false
	var v := m._panel("小队远征（测试中）")
	_line(v, "你带三名队员，连打三关，以少打多。倒下的人 25 秒内能救，没救回来就不会再回来。每打完一关，从三样强化里挑一样。中途退出不保存。")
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
	m._row(v, "你的武器" if not Net.active() else "队长的武器", m._choice(Expedition.GUNS.map(func(g: String) -> String: return Weapons.d(g).name.get_slice(" ", 0)), Expedition.GUNS.find(run.gun), func(i: int) -> void: run.gun = Expedition.GUNS[i]))

func _next(v: Container) -> void:
	var k: Dictionary = Expedition.KINDS[run.kind()]
	_line(v, "第 %d 关  %s  ·  %s" % [run.stage + 1, k.name, Expedition.map_name(run.map_id())], 21, UiKit.TEXT)
	_line(v, k.text)

# ---------- 联机房间 ----------

## 房主的选项
func room_rows(v: VBoxContainer) -> void:
	run = Net.run
	m._row(v, "难度", m._choice(Expedition.DIFFS, run.diff, func(i: int) -> void:
		Net.run.diff = i
		Net.share_run()
		Net.push_lobby.call_deferred()))
	_gun_row(v)

## 四个位置：队长是房主，其余由朋友或机器人扮演
func room_slots(v: VBoxContainer) -> void:
	var lb := Net.lobby
	var r := Expedition.from(lb.exp)
	_line(v, "一起连打三关，没人的位置由机器人补上。倒下的人 25 秒内能救；队员死了就不会再回来，下一关只能当补充兵。", 17)
	for i in 4:
		var x: Dictionary = r.captain if i == 0 else r.members[i - 1]
		var l: Array = lb.players.filter(func(p: Dictionary) -> bool: return p.get("slot", 0) == i)
		var p: Dictionary = l[0] if not l.is_empty() else {}
		var pc := PanelContainer.new()
		pc.add_theme_stylebox_override("panel", m._tight(UiKit.box(Color(1, 1, 1, 0.06 if not p.is_empty() else 0.02), Color.TRANSPARENT, 0, 3, 12)))
		pc.custom_minimum_size.y = 44
		v.add_child(pc)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 14)
		pc.add_child(h)
		var ro := UiKit.label(Expedition.ROLES[x.role].name, 18, UiKit.ACC)
		ro.custom_minimum_size.x = 64
		h.add_child(ro)
		var n := UiKit.label(p.name if not p.is_empty() else "机器人 %s" % x.name, 19, (UiKit.ACC if p.peer == Net.my_id() else UiKit.TEXT) if not p.is_empty() else Color(UiKit.TEXT, 0.35))
		n.custom_minimum_size.x = 170
		h.add_child(n)
		var t := UiKit.label(Expedition.ROLES[x.role].text, 15, UiKit.DIM)
		t.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(t)
		if p.is_empty():
			if not Net.is_host() and not lb.started:
				h.add_child(UiKit.button("我来当", Net.set_slot.bind(i), 16))
			continue
		h.add_child(UiKit.label("房主" if p.peer == 1 else ("已准备" if p.ready else "未准备"), 16, UiKit.GOOD if p.ready else UiKit.DIM))
		if Net.is_host() and p.peer != 1:
			h.add_child(m._kick_button(p.peer, m._fill_room))

# ---------- 两关之间 ----------

var net := false
var _wait: Label                  # 联机：还在等谁

func show_result(r: Expedition, online := false) -> void:
	run = r
	net = online
	var own := not net or Net.is_host()
	var last: Dictionary = run.log[-1]
	m.mode = "over"
	m.visible = true
	m._dim.visible = false
	m._shade.visible = true
	m._drop_view()
	m._clear(m._left)
	_wait = null
	_go = null
	_cards.clear()
	var title := "任务完成"
	if run.over:
		title = "远征成功" if run.won else "远征失败"
	m._left.add_child(UiKit.label(title, 54, UiKit.GOOD if last.win else UiKit.BAD))
	m._left.add_child(UiKit.label(last.why, 22))
	m._left.add_child(m._spacer(16))
	var all := 0
	for l: Dictionary in run.log:
		m._left.add_child(UiKit.label("第 %d 关  %s" % [run.log.find(l) + 1, Expedition.KINDS[l.kind].name], 19, UiKit.TEXT))
		var lost: String = "没有损失" if l.lost.is_empty() else "失去 " + "、".join(l.lost)
		m._left.add_child(UiKit.label("%d 分 %02d 秒，打倒 %d 人，%s" % [int(l.secs) / 60, int(l.secs) % 60, l.kills, lost], 16, UiKit.DIM))
		all += l.kills
	if not run.over:
		for x: Dictionary in run.members:
			if Expedition.label(x) in last.lost:
				var fl := m._para(x.name + " " + Expedition.fate(x) + ("。下一关%s以补充兵上场。" % x.by if x.by != "" else "。"), 16, UiKit.BAD)
				fl.custom_minimum_size.x = 330
				m._left.add_child(fl)
		if net and not run.captain.alive:
			var cl := m._para("队长 %s 没被救回来，下一关只有基本的枪。" % run.captain.by, 16, UiKit.BAD)
			cl.custom_minimum_size.x = 330
			m._left.add_child(cl)
	m._left.add_child(m._spacer(20))
	if run.over:
		_summary(all)
		return
	if not net:
		m._left.add_child(UiKit.button("放弃远征，返回主菜单", func() -> void: m.quit_to_menu.emit(), 19))
	else:
		if own:
			m._left.add_child(UiKit.button("结束远征，回到房间", Net.end_match, 19))
		m._left.add_child(UiKit.button(m._leave_text(), func() -> void: m.quit_to_menu.emit(), 19))
	_pick = ""
	var v := m._panel("挑一样强化" if not net else "投票挑一样强化")
	if net:
		_wait = _line(v, "", 18, UiKit.ACC)
	for p: String in (Net.lobby.exp.get("offers", []) if net else run.offers()):
		v.add_child(_card(p))
	v.add_child(m._spacer(4))
	var left := run.alive()
	_line(v, "只剩你们自己了。" if left.is_empty() and net else ("还剩你一个人。" if left.is_empty() else "还在队里：%s。打过一关，枪法更准了。" % "、".join(left.map(func(x: Dictionary) -> String: return Expedition.label(x) + " " + Expedition.ROLES[x.role].name))), 17, UiKit.TEXT)
	v.add_child(m._spacer(4))
	_next(v)
	if own:
		_gun_row(v)
		_go = m._start_button(v, "先挑一样强化", func() -> void:
			if net:
				Net.run.take(Net.winner())
				Net.start_match()
			else:
				run.take(_pick)
				m.exp_requested.emit(run))
		_go.disabled = true
	refresh()

## 联机：谁投了什么、还在等谁
func refresh() -> void:
	if not net or _wait == null or not is_instance_valid(_wait) or not Net.active():
		return
	var votes: Dictionary = Net.lobby.get("votes", {})
	for p: String in _cards:
		var names := []
		for id: int in votes:
			if votes[id] == p:
				names.append(Net.player(id).get("name", ""))
		_cards[p].get_meta("who").text = "、".join(names)
		_cards[p].button_pressed = votes.get(Net.my_id(), "") == p
	var left: Array = Net.lobby.players.filter(func(p: Dictionary) -> bool: return not votes.has(p.peer)).map(func(p: Dictionary) -> String: return p.name)
	var top := Net.winner()
	if Net.is_host():
		_go.disabled = not votes.has(1)
		_go.text = "带上%s，出发" % _bring(top) if votes.has(1) else "先挑一样强化"
		_wait.text = "还没选：%s" % "、".join(left) if not left.is_empty() else "都选好了。票数一样时听你的"
	else:
		_wait.text = "先投你的一票" if not votes.has(Net.my_id()) else "等队长出发"

func _bring(p: String) -> String:
	return Expedition.PERKS[p].name if p != "medic" else "医护兵"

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
	var top := HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(top)
	var nm := UiKit.label(Expedition.PERKS[p].name, 21, UiKit.ACC)
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(nm)
	var who := UiKit.label("", 16, UiKit.GOOD)
	top.add_child(who)
	b.set_meta("who", who)
	var l := UiKit.label(Expedition.perk_text(p), 16, UiKit.TEXT)
	l.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	box.add_child(l)
	b.pressed.connect(func() -> void:
		Sfx.ui("ui_click", -8.0)
		if net:
			Net.vote(p)
			refresh()
			return
		_pick = p
		for q: String in _cards:
			_cards[q].button_pressed = q == p
		_go.disabled = false
		_go.text = "带上%s，出发" % _bring(p))
	_cards[p] = b
	return b

# ---------- 总结 ----------

func _summary(kills: int) -> void:
	if not net:
		m._left.add_child(UiKit.button("再来一次", func() -> void:
			show_start()
			m.exp_requested.emit(run), 24))
		m._left.add_child(UiKit.button("换人换武器", func() -> void:
			m.quit_to_menu.emit()
			show_start.call_deferred()))
		m._left.add_child(UiKit.button("返回主菜单", func() -> void: m.quit_to_menu.emit()))
	else:
		if Net.is_host():
			m._left.add_child(UiKit.button("再来一次", Net.start_match, 24))
			m._left.add_child(UiKit.button("回到房间", Net.end_match))
		else:
			m._left.add_child(UiKit.label("等房主决定要不要再来一次…", 19, UiKit.DIM))
		m._left.add_child(UiKit.button(m._leave_text(), func() -> void: m.quit_to_menu.emit()))
	var v := m._panel("这一队人")
	var home := run.alive().size()
	if not net:
		_line(v, "%d 人出发，%d 人活着回来。全队打倒 %d 人，其中你 %d 人。" % [run.members.size(), home, kills, run.captain.kills])
	else:
		_line(v, "%d 名队员出发，%d 人活着回来。全队打倒 %d 人。" % [run.members.size(), home, kills])
		_member(v, run.captain.merged({alive = true}, true), "%s，打倒 %d 人" % [run.captain.by, run.captain.kills])
	v.add_child(m._spacer(4))
	for x: Dictionary in run.members:
		_member(v, x, ("%s 扮演，" % x.by if x.by != "" else "") + ("打倒 %d 人，" % x.kills if x.kills > 0 else "") + (Expedition.fate(x) if run.won or not x.alive else "没能撤出来"))
	for x: Dictionary in run.recruits:
		_member(v, x, "%s，打倒 %d 人" % [x.by, x.kills])
	if not run.perks.is_empty():
		v.add_child(m._spacer(4))
		_line(v, "用过的强化：" + "、".join(run.perks.map(func(p: String) -> String: return Expedition.PERKS[p].name)))
