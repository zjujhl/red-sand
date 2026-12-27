class_name ExpPage
extends RefCounted
## 远征的菜单页：组队出发、每关之间挑强化、最后的总结。

var m: Menu
var run: Expedition
var _pick := ""
var _have: Array = []            # 自己已经有的强化
var _go: Button
var _cards := {}
var _roads: Array = []            # 路线卡的按钮
var _road := 0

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
	var town := Settings.exp_mode == "town"
	if not keep or run == null or run.stage > 0 or run.cards.size() < 2 and run.mode == "" or run.daily != "" or run.over or run.mode != Settings.exp_mode or run.now.has("town"):     # 打过的那一队不能接着用
		run = Expedition.night(m.exp_map.call()) if town else Expedition.new(m.exp_map.call())
		run.diff = old.diff if old and old.daily == "" else Settings.difficulty
		run.ladder = old.ladder if old else 0
		run.gun = Settings.exp_gun
		run.captain.spec = Settings.exp_spec
	net = false
	var v := m._panel("小队远征（测试中）")
	v.add_theme_constant_override("separation", 5)
	if Career.data.is_empty():
		Career.load_file()
	var old_run := Expedition.saved("solo")
	if Career.data.best.exp_ladder == 0 and old_run == null:       # 打过的人不用再看
		_line(v, "你带三名队员，在一座大镇子里打一整夜。倒下的人 25 秒内能救，没救回来就没了。" if town else "你带三名队员连打五关，以少打多。倒下的人 25 秒内能救，每关一次，没救回来就没了。")
	_mode_row(v, Settings.exp_mode, func() -> void: show_start.call_deferred(true))
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 8)
	v.add_child(top)
	if old_run:
		var ob := UiKit.button("接着上次：" + old_run.progress(), func() -> void: _resume(old_run), 18)
		ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(ob)
	top.add_child(UiKit.button("换一队人", func() -> void: show_start.call_deferred(), 17))
	var team := HBoxContainer.new()
	team.add_theme_constant_override("separation", 14)
	for x: Dictionary in run.members:
		var c := VBoxContainer.new()
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.add_theme_constant_override("separation", 0)
		c.add_child(UiKit.label("%s  %s" % [x.name, Expedition.ROLES[x.role].name], 18, UiKit.ACC))
		var t := UiKit.label(Expedition.ROLES[x.role].text, 14, UiKit.DIM)
		t.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
		t.custom_minimum_size.x = 180
		c.add_child(t)
		team.add_child(c)
	v.add_child(team)
	loadout_rows(v)
	_diff_rows(v, run, func() -> void: show_start.call_deferred(true))
	_boss_line(v)
	m.tighten(v)
	if town:
		_town_card(v, run)
		m._start_button(v, "出发", func() -> void: m.exp_requested.emit(run))
		return
	_line(v, "第 1 关  挑一条路", 21, UiKit.TEXT)
	v.add_child(_road_row(run.cards, func(i: int) -> void: run.choose(i, true), run.cards.find(run.cards.filter(func(c: Dictionary) -> bool: return c.kind == run.now.kind)[0])))
	m._start_button(v, "出发", func() -> void: m.exp_requested.emit(run))

func _mode_row(v: VBoxContainer, cur: String, again: Callable) -> void:
	var keys := Expedition.MODES.keys()
	m._row(v, "打哪一种", m._choice(Expedition.MODES.values(), keys.find(cur), func(i: int) -> void:
		Settings.exp_mode = keys[i]
		Settings.save()
		again.call()))

## 这一夜在哪、五处地方各有什么好处
func _town_card(v: VBoxContainer, r: Expedition, long := true) -> void:
	if long:
		_line(v, "%s：%s" % [Towns.title(r.map_id()), Towns.note(r.map_id())], 17, UiKit.TEXT)
	if not net:
		_line(v, "从黄昏打到天亮，最多 15 分钟，中间不读图。先打哪处你来定，每做完一处就治好伤、补满子弹，再挑一样强化。", 15)
	var done: Array = r.now.get("town", {}).get("done", [])
	var h := GridContainer.new()
	h.columns = 4 if net else 2
	h.add_theme_constant_override("h_separation", 14)
	h.add_theme_constant_override("v_separation", 2)
	for k: String in ExpTown.ORDER:
		var c := VBoxContainer.new()
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.add_theme_constant_override("separation", 0)
		var on: bool = k in done
		c.add_child(UiKit.label(ExpTown.SITES[k].name + ("（做完了）" if on else ""), 17, UiKit.GOOD if on else UiKit.ACC))
		var t := UiKit.label(ExpTown.SITES[k].gain, 14, UiKit.DIM)
		t.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
		t.custom_minimum_size.x = 190 if net else 290
		c.add_child(t)
		h.add_child(c)
	v.add_child(h)

## 上次停在两关之间就回到那一页，打到一半就从那一关开头来
func _resume(r: Expedition) -> void:
	run = r
	if r.daily == "":
		Settings.exp_mode = r.mode
	if r.cards.is_empty() or r.mode != "":
		if r.daily != "":
			r.retries += 1
		m.exp_requested.emit(r)
	else:
		show_result(r)

## 自己的专长和枪，联机时每个人各选各的
func loadout_rows(v: VBoxContainer) -> void:
	var keys := Expedition.SPECS.keys()
	var tip: Label = UiKit.label("", 16, UiKit.DIM)
	var say := func() -> void: tip.text = "%s：%s" % [Expedition.SPECS[Settings.exp_spec].name, Expedition.SPECS[Settings.exp_spec].text]
	var on := Net.active()
	if not on or Net.lobby.exp.get("stage", 0) == 0:
		m._row(v, "你的专长", m._choice(keys.map(func(k: String) -> String: return Expedition.SPECS[k].name), keys.find(Settings.exp_spec), func(i: int) -> void:
			Settings.exp_spec = keys[i]
			say.call()
			if on:
				Net.set_loadout.call_deferred(Settings.exp_gun, keys[i])
			else:
				run.captain.spec = keys[i]
				Settings.save()))
		say.call()
		v.add_child(tip)
	_gun_row(v)

func _gun_row(v: VBoxContainer) -> void:
	m._row(v, "你的武器", m._choice(Expedition.GUNS.map(func(g: String) -> String: return Weapons.d(g).name.get_slice(" ", 0)), Expedition.GUNS.find(Settings.exp_gun), func(i: int) -> void:
		if Net.active():
			Net.set_loadout.call_deferred(Expedition.GUNS[i], Settings.exp_spec)
		else:
			run.gun = Expedition.GUNS[i]
			Settings.exp_gun = run.gun
			Settings.save()))

## 难度，和打赢过之后解锁的加码
func _diff_rows(v: VBoxContainer, r: Expedition, again: Callable) -> void:
	if Career.data.is_empty():
		Career.load_file()
	var top: int = Career.data.best.exp_ladder
	if r.stage == 0:                       # 接着上次的，加码不变
		r.ladder = mini(r.ladder, top) if r.diff > 0 else 0
	var step := func(n: int) -> void:
		r.ladder = n
		if r.mode != "":
			return
		r.deal(r.now.map)                    # 路线卡上的敌人跟着变
		r.choose(0 if Expedition.INTEL[r.cards[0].intel].risk == 0 else 1, true)
	var h := m._choice(Expedition.DIFFS, r.diff, func(i: int) -> void:
		var was := r.diff
		r.diff = i
		if i == 0 and r.ladder > 0 and r.stage == 0:        # 简单不能加码
			step.call(0)
		if net or top > 0 and (i == 0) != (was == 0):       # 联机时要告诉所有人
			again.call())
	if top > 0 and r.diff > 0 and r.stage == 0:
		var b := UiKit.button("加码 %d / %d" % [r.ladder, top], func() -> void:
			step.call((r.ladder + 1) % (top + 1))
			again.call(), 17)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(b)
	m._row(v, "难度", h)
	if r.ladder > 0:
		_line(v, "加码：" + "；".join(Expedition.LADDER.slice(0, r.ladder)) + "。", 14, UiKit.BAD)
	elif top > 0 and r.diff > 0 and not net and r.stage == 0:
		_line(v, "点“加码”逐级变难；打赢最高一级，再解锁下一级。" if top < Expedition.LADDER.size() else "点“加码”逐级变难，五级都已解锁。", 14)

# ---------- 每日远征 ----------

func show_daily(paste := "") -> void:
	var day := Expedition.today()
	var got := Career.daily(day)
	net = false
	var v := m._panel("每日远征  " + _day(day))
	v.add_theme_constant_override("separation", 4)
	_line(v, "同一天里，每个人碰到的队员、路线、敌情和指挥官都一样，难度固定为普通。每天第一次的成绩算数，之后再打是练习。")
	_line(v, "过一关 1000 分，过得快最多再加 240；活着的队员每人 150，每打倒一人 10。打到一半退出、那一关再来一次，扣 200。", 16)
	run = Expedition.new("", day)
	run.captain.spec = Settings.exp_spec
	run.gun = Settings.exp_gun
	_boss_line(v)
	_line(v, "队员：" + "、".join(run.members.map(func(x: Dictionary) -> String: return x.name + " " + Expedition.ROLES[x.role].name)), 17)
	var old := Expedition.saved("daily")
	if old and old.daily != day:                 # 昨天没打完的不再算
		Expedition.forget("daily")
		old = null
	var streak := Career.daily_streak(day)
	if streak > 1:
		_line(v, "已经连着打了 %d 天" % streak, 17, UiKit.GOOD)
	if old:
		m._start_button(v, "接着打：" + old.progress(), func() -> void: _resume(old))
	else:
		loadout_rows(v)
		if got.is_empty():
			_line(v, "第 1 关  挑一条路", 19, UiKit.TEXT)
			v.add_child(_road_row(run.cards, func(i: int) -> void: run.choose(i, true), run.cards.find(run.cards.filter(func(c: Dictionary) -> bool: return c.kind == run.now.kind)[0])))
			m._start_button(v, "开始今天的远征", func() -> void: m.exp_requested.emit(run))
		else:
			_line(v, "你今天的成绩：" + (Expedition.result_text(got) if got.score >= 0 else "打到一半没打完"), 18, UiKit.ACC)
			if got.score >= 0:
				v.add_child(share_button(got))
			run.practice = true
			v.add_child(UiKit.button("再练一次（不计成绩）", func() -> void: m.exp_requested.emit(run), 19))
	var e := m._edit("", "粘贴朋友的成绩码，和自己比一比", 400, func(_t: String) -> void: pass)
	v.add_child(e)
	var tip := _line(v, "", 17)
	e.text_changed.connect(func(t: String) -> void: _compare(tip, t))
	if paste != "":
		e.text = paste
		_compare(tip, paste)

static func _day(day: String) -> String:
	return "%d 月 %d 日" % [int(day.get_slice("-", 1)), int(day.get_slice("-", 2))]

func _compare(tip: Label, text: String) -> void:
	var col := UiKit.DIM
	var r := Expedition.read_code(text)
	if text.strip_edges() == "":
		tip.text = ""
	elif r.is_empty():
		tip.text = "这里面没有完整的成绩码（形如 RSD-XXXXX-XXXXX-XXX）。"
		col = UiKit.BAD
	else:
		var mine := Career.daily(r.day)
		tip.text = "朋友 %s：%s。" % [_day(r.day), Expedition.result_text(r)]
		if mine.get("score", -1) < 0:
			tip.text += "你那天还没有成绩。"
		else:
			var d: int = mine.score - r.score
			tip.text += "你那天 %d 分，%s。" % [mine.score, "高 %d 分" % d if d > 0 else ("低 %d 分" % -d if d < 0 else "一样多")]
			col = UiKit.GOOD if d > 0 else UiKit.ACC
	tip.add_theme_color_override("font_color", col)

func share_button(r: Dictionary) -> Button:
	var b := UiKit.button("复制成绩，发给朋友", func() -> void: pass, 19)
	b.pressed.connect(func() -> void:
		Web.copy("赤砂行动 每日远征 %s：%s。成绩码 %s（在主菜单“每日远征”里粘贴可以比分）" % [_day(r.day), Expedition.result_text(r), Expedition.code(r)])
		b.text = "已复制")
	return b

## 最后要对付谁、已经怎么削弱了他
func _boss_line(v: Container) -> void:
	var b: Dictionary = Expedition.BOSSES[run.boss]
	_line(v, ("指挥官：" if run.mode != "" else "最后一关的指挥官：") + "%s，%s" % [b.name, b.short], 17, UiKit.BAD)
	if not run.cuts.is_empty():
		_line(v, "已经做到：" + run.cuts_text(), 17, UiKit.GOOD)

func _foe_lines(c: Dictionary) -> Array:
	var out := []
	if not c.get("foes", []).is_empty():
		out.append(["特殊敌人：" + "、".join(c.foes.map(func(f: String) -> String: return Expedition.FOES[f].name)), UiKit.BAD])
	if c.get("cut", "") != "":
		out.append(["打赢后%s：%s" % [Expedition.BOSSES[run.boss].name, run.cut_text(c.cut)], UiKit.ACC])
	return out

## 路线卡，左右两张
func _road_row(cards: Array, picked: Callable, cur := 0) -> Control:
	_roads = []
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	for i in cards.size():
		var c: Dictionary = cards[i]
		var k: Dictionary = Expedition.KINDS[c.kind]
		var tip: Dictionary = Expedition.INTEL[c.intel]
		var b := Button.new()
		b.toggle_mode = true
		b.button_pressed = i == cur
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, (214 if net and Net.lobby.get("started", false) else 188) if cards.size() > 1 else 118)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.clip_contents = true
		var box := VBoxContainer.new()
		box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 10)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_theme_constant_override("separation", 3)
		b.add_child(box)
		var top := HBoxContainer.new()
		top.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(top)
		var nm := UiKit.label(k.name, 21, UiKit.ACC)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(nm)
		if Towns.is_town(c.map):
			top.add_child(UiKit.label(Towns.look_name(c.map), 15, UiKit.DIM))
		top.add_child(UiKit.label(Towns.title(c.map), 17, UiKit.TEXT))
		var goal: String = k.goal if c.get("who", "") == "" else "把 %s 救回来" % c.who
		for l: Array in [[goal, UiKit.TEXT], [("情报：" + tip.name + ("。" + tip.text if cards.size() < 2 else "")) if c.intel != "" else "情报：没有异常", UiKit.BAD if tip.risk else (UiKit.GOOD if c.intel != "" else UiKit.DIM)], ["奖励：" + Expedition.gift_text(c.gifts) if not c.gifts.is_empty() else k.text, UiKit.GOOD if not c.gifts.is_empty() else UiKit.DIM]] + _foe_lines(c):
			var t := UiKit.label(l[0], 16, l[1])
			t.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
			box.add_child(t)
		var who := UiKit.label("", 15, UiKit.GOOD)
		who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		box.add_child(who)
		b.set_meta("who", who)
		b.tooltip_text = k.text + "".join(c.get("foes", []).map(func(f: String) -> String: return "\n%s：%s" % [Expedition.FOES[f].name, Expedition.FOES[f].text])) + ("\n情报：" + tip.text if tip.text != "" else "") + "".join(c.gifts.filter(func(q: String) -> bool: return q != "").map(func(q: String) -> String: return "\n%s：%s" % [Expedition.GIFTS[q].name, Expedition.GIFTS[q].text]))
		b.pressed.connect(func() -> void:
			Sfx.ui("ui_click", -8.0)
			for q: Button in _roads:
				q.button_pressed = q == b
			picked.call(i))
		_roads.append(b)
		h.add_child(b)
	return h

# ---------- 联机房间 ----------

## 房主的选项
func room_rows(v: VBoxContainer) -> void:
	run = Net.run
	net = true
	_mode_row(v, run.mode, func() -> void:
		Net.new_run()
		Net.lobby.map = Net.run.map_id()
		Net.push_lobby.call_deferred())
	run = Net.run
	_diff_rows(v, run, func() -> void:
		Net.share_run()
		Net.push_lobby.call_deferred())
	var old := Expedition.saved("room")
	var fresh := run.stage == 0 and not run.now.has("town")
	if old and fresh:
		v.add_child(UiKit.button("接着上次：" + old.progress(), Net.resume_run, 14))
	if run.mode != "":
		_town_card(v, run, old == null or not fresh)
		return
	if run.cards.is_empty():
		return
	if run.stage > 0:
		m._row(v, "第 %d 关" % (run.stage + 1), m._choice(run.cards.map(func(c: Dictionary) -> String: return "%s·%s" % [Expedition.KINDS[c.kind].name, Towns.title(c.map)]), clampi(int(Net.winner("road").trim_prefix("road")), 0, run.cards.size() - 1), func(i: int) -> void: Net.vote("road%d" % i)))
		return
	m._row(v, "第一关", m._choice(run.cards.map(func(c: Dictionary) -> String: return "%s（%s）" % [Expedition.KINDS[c.kind].name, "稳" if Expedition.INTEL[c.intel].risk == 0 else "险，奖励多一样"]), maxi(run.cards.map(func(c: Dictionary) -> String: return c.kind).find(run.now.kind), 0), func(i: int) -> void:
		Net.run.choose(i, true)
		Net.share_run()
		Net.push_lobby.call_deferred()))

## 四个位置：队长是房主，其余由朋友或机器人扮演
func room_slots(v: VBoxContainer) -> void:
	var lb := Net.lobby
	var r := Expedition.from(lb.exp)
	var me := Net.mine()
	if me.get("due", false) and not lb.started and r.mode == "":       # 接着上次的：还有一样强化没挑
		m._row(v, "挑一样强化", m._choice(me.offer.map(func(p: String) -> String: return Expedition.PERKS[p].name), me.offer.find(lb.votes.get(Net.my_id(), {}).get("perk", "")), func(i: int) -> void: Net.vote.call_deferred(me.offer[i])))
	if r.mode != "":
		if not Net.is_host():
			net = true
			_town_card(v, r)
		if Career.data.get("best", {}).get("exp_ladder", 0) == 0:
			_line(v, "空位由机器人补上。倒下的人 %d 秒内能救；没救回来，等队友做完下一处就能归队。" % int(r.down_time()), 15)
	elif r.stage > 0:
		_line(v, "接着上次：已经打完 %d 关。倒下的人 %d 秒内能救，救不回来下一关只能当补充兵。" % [r.stage, int(r.down_time())], 17)
	elif Career.data.get("best", {}).get("exp_ladder", 0) > 0:      # 打赢过的人只看这一关的情报
		_line(v, "第一关 %s：%s。%s" % [Expedition.KINDS[r.kind()].name, Expedition.KINDS[r.kind()].goal, "情报：%s，%s" % [Expedition.INTEL[r.now.intel].name, Expedition.INTEL[r.now.intel].text] if r.now.intel != "" else ""], 17)
	else:
		_line(v, "第一关 %s：%s。%s没人的位置由机器人补上；倒下的人 %d 秒内能救，救不回来下一关只能当补充兵。" % [Expedition.KINDS[r.kind()].name, Expedition.KINDS[r.kind()].goal, "情报：%s，%s" % [Expedition.INTEL[r.now.intel].name, Expedition.INTEL[r.now.intel].text] if r.now.intel != "" else "", int(r.down_time())], 17)
	for i in 4:
		var x: Dictionary = r.captain if i == 0 else r.members[i - 1]
		if not x.alive and i > 0:
			continue
		var l: Array = lb.players.filter(func(p: Dictionary) -> bool: return p.get("slot", 0) == i)
		var p: Dictionary = l[0] if not l.is_empty() else {}
		var pc := PanelContainer.new()
		pc.add_theme_stylebox_override("panel", m._tight(UiKit.box(Color(1, 1, 1, 0.06 if not p.is_empty() else 0.02), Color.TRANSPARENT, 0, 3, 12)))
		pc.custom_minimum_size.y = 44
		v.add_child(pc)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 14)
		pc.add_child(h)
		var job: Dictionary = Expedition.ROLES[x.role]
		if not p.is_empty():
			job = Expedition.SPECS[p.get("spec", x.spec if i == 0 else x.role) if r.stage == 0 else Expedition.spec(x)]
		var ro := UiKit.label(job.name, 18, UiKit.ACC)
		ro.custom_minimum_size.x = 64
		h.add_child(ro)
		var n := UiKit.label(p.name if not p.is_empty() else "机器人 %s" % x.name, 19, (UiKit.ACC if p.peer == Net.my_id() else UiKit.TEXT) if not p.is_empty() else Color(UiKit.TEXT, 0.35))
		n.custom_minimum_size.x = 170
		h.add_child(n)
		var t := UiKit.label(job.text, 15, UiKit.DIM)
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

func show_result(r: Expedition, online := false, news := []) -> void:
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
		all += l.kills
	_progress()
	var lost: String = "没有损失" if last.lost.is_empty() else "失去 " + "、".join(last.lost)
	var sl := m._para("%d 分 %02d 秒，打倒 %d 人，%s" % [int(last.secs) / 60, int(last.secs) % 60, last.kills, lost], 16)
	sl.custom_minimum_size.x = 330
	m._left.add_child(sl)
	if not run.over and not last.gifts.is_empty():
		var gl := m._para("得到：%s%s" % [Expedition.gift_text(last.gifts), "（%s 加入）" % last.new if last.has("new") else ("（%s）" % Expedition.GIFTS.supply.text if "supply" in last.gifts else "")], 17, UiKit.GOOD)
		gl.custom_minimum_size.x = 330
		m._left.add_child(gl)
	if not run.over:
		for x: Dictionary in run.members:
			if Expedition.label(x) in last.lost:
				var fl := m._para(x.name + " " + Expedition.fate(x) + ("。下一关%s以补充兵上场。" % x.by if x.by != "" else "。"), 16, UiKit.BAD)
				fl.custom_minimum_size.x = 330
				m._left.add_child(fl)
			elif x.alive and x.hurt:
				m._left.add_child(UiKit.label("%s 带伤，下一关最多 %d 点生命" % [x.name, ExpGame.HURT_HP], 16, UiKit.ACC))
		if run.captain.alive and run.captain.hurt:
			m._left.add_child(UiKit.label("%s带伤，下一关最多 %d 点生命" % ["你" if not net else run.captain.by + " ", ExpGame.HURT_HP], 16, UiKit.ACC))
		if net and not run.captain.alive:
			var cl := m._para("队长 %s 没被救回来，下一关只有基本的枪。" % run.captain.by, 16, UiKit.BAD)
			cl.custom_minimum_size.x = 330
			m._left.add_child(cl)
	if run.over:
		m._left.add_child(m._spacer(20))
		for l: Array in news:
			var nl := m._para(l[0], 17, UiKit.GOOD if l[1] else UiKit.DIM)
			nl.custom_minimum_size.x = 330
			m._left.add_child(nl)
		_summary(all)
		return
	_have = (Net.mine() if net else run.captain).get("perks", [])
	if not _have.is_empty():
		m._left.add_child(m._spacer(6))
		for t: Array in [["你的强化：" + "、".join(_have.map(func(p: String) -> String: return Expedition.PERKS[p].name)), UiKit.TEXT]] + Expedition.sets_of(_have).map(func(q: Array) -> Array: return ["%s %d 样：%s" % [Expedition.STYLES[q[0]], q[1] + 2, q[2]], UiKit.GOOD]):
			var hl := m._para(t[0], 16, t[1])
			hl.custom_minimum_size.x = 330
			m._left.add_child(hl)
	m._left.add_child(m._spacer(14))
	if not net:
		m._left.add_child(UiKit.button("返回主菜单（下次接着打）", func() -> void: m.quit_to_menu.emit(), 19))
	else:
		if own:
			m._left.add_child(UiKit.button("结束远征，回到房间", Net.end_match, 19))
		m._left.add_child(UiKit.button(m._leave_text(), func() -> void: m.quit_to_menu.emit(), 19))
	_pick = ""
	_road = 0
	var me: Dictionary = Net.mine() if net else run.captain
	var offers: Array = me.offer if me.get("due", false) else []
	var v := m._panel("准备第 %d 关" % (run.stage + 1))
	v.add_theme_constant_override("separation", 8)
	if net:
		_wait = _line(v, "", 18, UiKit.ACC)
	if not offers.is_empty():
		_line(v, "给自己挑一样强化", 19, UiKit.TEXT)
	for p: String in offers:
		v.add_child(_card(p))
	_boss_line(v)
	_line(v, ("最后一关" if run.cards.size() < 2 else ("挑一条路" if not net else "投票选一条路")), 19, UiKit.TEXT)
	v.add_child(_road_row(run.cards, func(i: int) -> void:
		if net:
			Net.vote("road%d" % i)
			refresh()
		else:
			_road = i
			_ready_go(), -1 if run.cards.size() > 1 else 0))
	if run.cards.size() > 1:
		_road = -1
	var left := run.alive()
	_line(v, "只剩你们自己了。" if left.is_empty() and net else ("还剩你一个人。" if left.is_empty() else "还在队里：%s" % "、".join(left.map(func(x: Dictionary) -> String: return Expedition.label(x) + " " + Expedition.ROLES[x.role].name))), 16)
	_gun_row(v)
	if own:
		_go = m._start_button(v, "先挑好再出发", func() -> void:
			if net:
				Net.start_match()
			else:
				run.take(_pick)
				run.choose(_road)
				m.exp_requested.emit(run))
		_go.disabled = true
	refresh()
	if not net:
		_ready_go()

func _ready_go() -> void:
	_go.disabled = run.due and _pick == "" or _road < 0
	_go.text = "先挑一样强化" if run.due and _pick == "" else ("再挑一条路" if _road < 0 else "出发：" + Expedition.KINDS[run.cards[_road].kind].name)

## 五格进度
func _progress() -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	if run.mode != "":
		var done: Array = run.now.get("town", {}).get("done", [])
		for k: String in ExpTown.ORDER + ["hq"]:
			var on: bool = k in done or k == "hq" and run.won
			var c := VBoxContainer.new()
			c.add_theme_constant_override("separation", 3)
			var bar := ColorRect.new()
			bar.color = UiKit.GOOD if on else Color(1, 1, 1, 0.16)
			bar.custom_minimum_size = Vector2(61, 6)
			c.add_child(bar)
			c.add_child(UiKit.label("指挥官" if k == "hq" else ExpTown.SITES[k].name, 14, UiKit.TEXT if on else UiKit.DIM))
			h.add_child(c)
		m._left.add_child(h)
		return
	for i in Expedition.LENGTH:
		var c := VBoxContainer.new()
		c.add_theme_constant_override("separation", 3)
		var done: bool = i < run.log.size()
		var col: Color = (UiKit.GOOD if run.log[i].win else UiKit.BAD) if done else (UiKit.ACC if i == run.log.size() and not run.over else Color(1, 1, 1, 0.16))
		var bar := ColorRect.new()
		bar.color = col
		bar.custom_minimum_size = Vector2(61, 6)
		c.add_child(bar)
		var t := UiKit.label({"bomb": "拆弹", "hq": "指挥部"}.get(run.log[i].kind, Expedition.KINDS[run.log[i].kind].name) if done else ("指挥部" if i == Expedition.LENGTH - 1 else "第 %d 关" % (i + 1)), 14, UiKit.TEXT if done else UiKit.DIM)
		c.add_child(t)
		h.add_child(c)
	m._left.add_child(h)

## 联机：谁投了什么、还在等谁
func refresh() -> void:
	if not net or _wait == null or not is_instance_valid(_wait) or not Net.active() or run.cards.is_empty():
		return
	var votes: Dictionary = Net.lobby.get("votes", {})
	var who := func(kind: String, what: String) -> String:
		var names := []
		for id: int in votes:
			if votes[id].get(kind, "") == what:
				names.append(Net.player(id).get("name", ""))
		return "、".join(names)
	var mine: Dictionary = votes.get(Net.my_id(), {})
	for p: String in _cards:
		_cards[p].get_meta("who").text = who.call("perk", p)
		_cards[p].button_pressed = mine.get("perk", "") == p
	if _roads.size() > 1:
		for i in _roads.size():
			_roads[i].get_meta("who").text = who.call("road", "road%d" % i)
			_roads[i].button_pressed = mine.get("road", "") == "road%d" % i
	var left: Array = Net.lobby.players.filter(func(p: Dictionary) -> bool: return not Net.voted(p.peer)).map(func(p: Dictionary) -> String: return p.name)
	if Net.is_host():
		_go.disabled = not Net.voted(1)
		_go.text = "出发：%s" % Expedition.KINDS[run.cards[maxi(0, int(Net.winner("road").trim_prefix("road")))].kind].name if Net.voted(1) else "先挑好再出发"
		_wait.text = "还没选好：%s" % "、".join(left) if not left.is_empty() else "都选好了。票数一样时听你的"
	else:
		_wait.text = "先投你的票" if not Net.voted(Net.my_id()) else "等队长出发"

func _card(p: String) -> Button:
	var b := Button.new()
	b.toggle_mode = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(596, 74)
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
	var st: String = Expedition.PERKS[p].style
	var n := Expedition.style_n(_have, st) + 1
	top.add_child(UiKit.label("  " + Expedition.STYLES[st] + ("  凑齐 %d 样：%s" % [n, Expedition.SETS[st][n - 2]] if n in [2, 3] else ""), 15, UiKit.GOOD if n in [2, 3] else UiKit.DIM))
	var l := UiKit.label(Expedition.perk_text(p), 15, UiKit.TEXT)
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
		_ready_go())
	_cards[p] = b
	return b

# ---------- 总结 ----------

func _summary(kills: int) -> void:
	if run.daily != "":
		if not run.practice:
			m._left.add_child(share_button(run.result()))
		m._left.add_child(UiKit.button("回到每日远征", func() -> void:
			m.quit_to_menu.emit()
			show_daily.call_deferred()))
		m._left.add_child(UiKit.button("返回主菜单", func() -> void: m.quit_to_menu.emit()))
	elif not net:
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
	v.add_theme_constant_override("separation", 7)
	var home := run.alive().size()
	if run.daily != "":
		_line(v, "%s：%s" % [_day(run.daily), Expedition.result_text(run.result())], 18, UiKit.ACC)
	if not net:
		_line(v, "队里 %d 人，%d 人活着回来。全队打倒 %d 人，其中你 %d 人。" % [run.members.size(), home, kills, run.captain.kills])
	else:
		_line(v, "队员 %d 人，%d 人活着回来。全队打倒 %d 人。" % [run.members.size(), home, kills])
		_member(v, run.captain.merged({alive = true}, true), "%s，打倒 %d 人" % [run.captain.by, run.captain.kills])
	v.add_child(m._spacer(4))
	for x: Dictionary in run.members:
		_member(v, x, ("%s 扮演，" % x.by if x.by != "" else "") + ("打倒 %d 人，" % x.kills if x.kills > 0 else "") + (Expedition.fate(x) if run.won or not x.alive else "没能撤出来"))
	for x: Dictionary in run.recruits:
		_member(v, x, "%s，打倒 %d 人" % [x.by, x.kills])
	var had: Array = Net.mine().get("perks", []) if net else run.perks
	if not had.is_empty():
		v.add_child(m._spacer(4))
		_line(v, "你用过的强化：" + "、".join(had.map(func(p: String) -> String: return Expedition.PERKS[p].name)))
