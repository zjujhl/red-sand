class_name BuyMenu
extends Control
## 购买菜单：鼠标点击，或按 1-4 选分类再按数字选物品。

const COLS := [
	["手枪", ["g9", "u45", "hawk"]],
	["长枪", ["v10", "k47", "r4", "n96", "s12", "c9"]],
	["投掷物", ["flash", "smoke", "he", "molly", "inc"]],
	["装备", ["kevlar", "helmet", "kit"]],
]

var game: Game
var pc: PlayerControl
var _cards := {}
var _money: Label
var _msg: Label
var _cat := -1
var _heads: Array = []
var _cols: Array = []
var _title: Label
var _seen := []

class Card extends Button:
	var id := ""
	var price := 0
	var item := ""
	var key := ""
	var free := false
	var state := 0    # 0 可买 1 买不起 2 已有
	func _draw() -> void:
		var f := get_theme_default_font()
		var a := 1.0 if state == 0 else 0.35
		var col := Color(UiKit.TEXT, a)
		draw_string(f, Vector2(12, 24), key, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(UiKit.ACC, a))
		draw_string(f, Vector2(28, 25), item, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, col)
		draw_string(f, Vector2(12, size.y - 12), "" if free else "$%d" % price, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(UiKit.GOOD if state != 1 else UiKit.BAD, 1.0 if state == 0 else 0.6))
		if state == 2:
			draw_string(f, Vector2(size.x - 60, size.y - 12), "已拥有", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, UiKit.ACC)
		var r := Rect2(size.x - 152, 32, 138, 44)
		if WeaponModel.GUNS.has(id):
			if id in Weapons.NADES:
				r = Rect2(size.x - 60, 22, 40, 52)
			elif id in ["g9", "u45", "hawk"]:
				r = Rect2(size.x - 100, 34, 82, 42)
			WeaponModel.draw_icon(self, id, r, col)
		else:
			var o := Vector2(size.x - 62, 34)
			if id == "kit":
				draw_line(o + Vector2(4, 4), o + Vector2(34, 34), col, 6)
				draw_line(o + Vector2(34, 4), o + Vector2(4, 34), col, 6)
				draw_circle(o + Vector2(19, 19), 6, col)
			else:
				draw_colored_polygon(PackedVector2Array([o + Vector2(2, 4), o + Vector2(12, 0), o + Vector2(19, 6), o + Vector2(26, 0), o + Vector2(36, 4), o + Vector2(33, 38), o + Vector2(5, 38)]), col)
				if id == "helmet":
					draw_colored_polygon(PackedVector2Array([o + Vector2(-30, 20), o + Vector2(-28, 8), o + Vector2(-18, 2), o + Vector2(-8, 8), o + Vector2(-6, 20)]), col)

var _again: Button
var _now: Array = []         # 这一回合买的
var _last: Array = []        # 最近一次买过东西的回合买的

func setup(g: Game, p: PlayerControl) -> void:
	game = g
	pc = p
	theme = UiKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = false
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.35)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(cc)
	var panel := PanelContainer.new()
	cc.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	panel.add_child(v)
	var top := HBoxContainer.new()
	v.add_child(top)
	_title = UiKit.label("购买装备", 28)
	top.add_child(_title)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(sp)
	_money = UiKit.label("", 28, UiKit.GOOD)
	top.add_child(_money)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	v.add_child(h)
	for ci in COLS.size():
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 8)
		col.custom_minimum_size.x = 232
		h.add_child(col)
		_cols.append(col)
		var hd := UiKit.label("%d  %s" % [ci + 1, COLS[ci][0]], 18, UiKit.DIM)
		col.add_child(hd)
		_heads.append(hd)
		for id: String in COLS[ci][1]:
			var b := Card.new()
			b.id = id
			b.item = Weapons.GEAR[id].name if Weapons.GEAR.has(id) else Weapons.d(id).name
			b.custom_minimum_size = Vector2(232, 96)
			b.focus_mode = Control.FOCUS_NONE
			b.pressed.connect(_buy.bind(id))
			col.add_child(b)
			_cards[id] = b
	var foot := HBoxContainer.new()
	v.add_child(foot)
	_msg = UiKit.label("", 17, UiKit.DIM)
	_msg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(_msg)
	_again = UiKit.button("", rebuy, 19)
	foot.add_child(_again)
	game.round_began.connect(func() -> void:
		if _now.any(_is_primary):        # 只记住配齐过的一套；只补了护甲或手雷的回合不算
			_last = _now
		_now = [])

func open() -> void:
	if not game.can_buy(pc.c):
		Sfx.ui("buy_fail", -6.0)
		return
	visible = true
	_cat = -1
	_msg.text = "%s 或 Esc 关闭" % Settings.key("buy")
	if game.dm:
		_title.text = "选择武器"
		_msg.text = "立即换上，之后每次重生都用这套武器。" + _msg.text
	_again.visible = not game.free_buy()
	_again.text = "[R]  " + ("重复上次购买" if not _last.is_empty() else "一键配装")
	pc.ui_block = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_refresh()

func close() -> void:
	if not visible:
		return
	visible = false
	pc.ui_block = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _buy(id: String) -> void:
	var r := game.buy(pc.c, id)
	if r == "":
		Sfx.ui("buy", -4.0)
		_now.append(id)
		_msg.text = ("已换上 " if game.dm else "已购买 ") + _cards[id].item
		_msg.add_theme_color_override("font_color", UiKit.GOOD)
		if game.dm:
			close()
			return
	else:
		Sfx.ui("buy_fail", -6.0)
		_msg.text = r
		_msg.add_theme_color_override("font_color", UiKit.BAD)
	_refresh()

func _owned(id: String) -> bool:
	return _cards[id].state == 2

## 没有买过东西时，按手头的钱给一套合适的
func _suggest() -> Array:
	var c := pc.c
	var rifle := "k47" if c.team == 0 else "r4"
	var out := []
	var m := c.money
	if c.weapons[0] == null:
		for id: String in [rifle, "c9", "v10"]:
			if m >= Weapons.d(id).price + 650:
				out.append(id)
				m -= Weapons.d(id).price
				break
	out.append_array(["helmet", "kevlar"])
	if c.team == 1:
		out.append("kit")
	return out + ["smoke", "flash", "he", "molly" if c.team == 0 else "inc"] if m > 800 else out

func _is_primary(id: String) -> bool:
	return Weapons.DATA.has(id) and int(Weapons.d(id).slot) == Weapons.Slot.PRIMARY

## 一键把上次配齐的一套再买一遍；已有的跳过，钱不够的跳过。
## 联机时钱和东西要等房主答复才变，所以自己记着花了多少、买了什么
func rebuy() -> void:
	if game.free_buy() or not game.can_buy(pc.c):
		return
	var c := pc.c
	var want := _last.duplicate() if not _last.is_empty() else _suggest()
	var got := []
	var short := []
	var left := c.money
	var had := c.nades.duplicate()
	var armed := c.weapons[0] != null
	if not armed and not _last.is_empty() and want.filter(_is_primary).all(func(id: String) -> bool: return game.price_of(c, id) > left):
		want = _suggest().filter(_is_primary) + want       # 上次那把买不起，换一把买得起的
	_refresh()
	for item: String in want:
		var id := item
		var w: String = {"k47": "r4", "r4": "k47", "molly": "inc", "inc": "molly", "g9": "u45", "u45": "g9"}.get(id, id)
		if not _cards[id].visible and w != id and _cards[w].visible:      # 换边后买对应的那一件
			id = w
		if not _cards[id].visible or _owned(id) or id == "kevlar" and "helmet" in got or not id in Weapons.NADES and id in got:
			continue
		if id in Weapons.NADES and (had.count(id) + got.count(id) >= want.count(item) or had.size() + got.filter(func(x: String) -> bool: return x in Weapons.NADES).size() >= 4):
			continue
		if _is_primary(id) and armed:
			continue
		if id == "helmet" and game.price_of(c, id) > left and not "kevlar" in want:
			id = "kevlar"                      # 买不起整套时至少买防弹衣
			if c.armor >= 100:
				continue
		var price := game.price_of(c, id)
		if price <= left and game.buy(c, id) == "":
			left -= price
			armed = armed or _is_primary(id)
			got.append(id)
			_now.append(id)
		elif id != "helmet" and not id in short:
			short.append(id)
		_refresh()
	short = short.filter(func(id: String) -> bool: return not (_is_primary(id) and armed))
	Sfx.ui("buy" if not got.is_empty() else "buy_fail", -4.0)
	var names := func(a: Array) -> String: return "、".join(a.map(func(x: String) -> String: return _cards[x].item))
	_msg.text = ("已购买 " + names.call(got) if not got.is_empty() else "没有买到新东西") + ("；钱不够买 " + names.call(short) if not short.is_empty() else "")
	_msg.add_theme_color_override("font_color", UiKit.GOOD if not got.is_empty() else UiKit.BAD)

func _shown(ci: int) -> Array:
	return COLS[ci][1].filter(func(id: String) -> bool: return _cards[id].visible)

func _refresh() -> void:
	var c := pc.c
	_money.text = "免费" if game.dm else "$ %d" % c.money
	for ci in COLS.size():
		_cols[ci].visible = not game.dm or ci < 2
	for id: String in _cards:
		var b: Card = _cards[id]
		var t := -1
		if id == "kit":
			t = 1
		elif Weapons.DATA.has(id):
			t = Weapons.d(id).team
		b.visible = t < 0 or t == c.team or game.free_buy()
		b.price = game.price_of(c, id)
		b.free = game.dm
		var own := false
		match id:
			"kevlar": own = c.armor >= 100
			"helmet": own = c.armor >= 100 and c.helmet
			"kit": own = c.kit
			_:
				own = c.nades.count(id) >= Weapons.d(id).max if id in Weapons.NADES else c.has_item(id)
		b.state = 2 if own else (1 if c.money < b.price else 0)
		b.disabled = b.state != 0
	for ci in COLS.size():
		var n := 1
		for id: String in _shown(ci):
			_cards[id].key = str(n) if _cat == ci else ""
			n += 1
		_heads[ci].add_theme_color_override("font_color", UiKit.ACC if _cat == ci else UiKit.DIM)
	for id: String in _cards:
		_cards[id].queue_redraw()

func _process(_dt: float) -> void:
	if not visible:
		return
	if not game.can_buy(pc.c):
		close()
		return
	var c := pc.c
	var now := [c.money, c.armor, c.helmet, c.kit, c.nades.size(), c.weapons[0].id if c.weapons[0] else "", c.weapons[1].id if c.weapons[1] else ""]
	if now != _seen:            # 联机时买到的东西稍后才到
		_seen = now
		_refresh()

func _input(ev: InputEvent) -> void:
	if not visible or not (ev is InputEventKey) or not ev.pressed or ev.echo:
		return
	if ev.physical_keycode == KEY_R and not game.free_buy():
		get_viewport().set_input_as_handled()
		rebuy()
		return
	var k: int = ev.physical_keycode - KEY_1
	if k >= 0 and k < 9:
		get_viewport().set_input_as_handled()
		if _cat < 0:
			if k < (2 if game.dm else COLS.size()):
				_cat = k
				_refresh()
		else:
			var list := _shown(_cat)
			_cat = -1
			if k < list.size():
				_buy(list[k])
			else:
				_refresh()
