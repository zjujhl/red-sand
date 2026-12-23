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
	_msg = UiKit.label("", 17, UiKit.DIM)
	v.add_child(_msg)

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
