class_name ExpPick
extends BuyMenu
## 一镇一夜：打到一半挑强化。单机时世界停住，联机时照常进行。点一张，或者按 1 到 3。

var _box: VBoxContainer
var _shown_for: Array = []

func setup(g: Game, p: PlayerControl) -> void:
	game = g
	pc = p
	theme = UiKit.theme()
	process_mode = Node.PROCESS_MODE_ALWAYS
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
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 12)
	panel.add_child(_box)

func open() -> void:
	if game.xs.offer.is_empty():
		game.notice.emit("做完一处就能挑一样强化" if game.xs.kind == "town" else "远征里不买枪，出发前就选好了")
		return
	visible = true
	pc.ui_block = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if not game.net:
		get_tree().paused = true
	_fill()

func close() -> void:
	if not visible:
		return
	super()
	if not game.net:
		get_tree().paused = false

func _fill() -> void:
	_shown_for = game.xs.offer.duplicate()
	for n in _box.get_children():
		_box.remove_child(n)
		n.queue_free()
	_box.add_child(UiKit.label("挑一样强化", 28))
	var have := game.xs.perks
	for i in _shown_for.size():
		var p: String = _shown_for[i]
		var d: Dictionary = Expedition.PERKS[p]
		var b := UiKit.button("", take.bind(i), 19)
		b.custom_minimum_size = Vector2(640, 84)
		var v := VBoxContainer.new()
		v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 12)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_theme_constant_override("separation", 3)
		b.add_child(v)
		var n := Expedition.style_n(have, d.style) + 1
		var top := HBoxContainer.new()
		top.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(top)
		var nm := UiKit.label("%d  %s" % [i + 1, d.name], 22, UiKit.ACC)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(nm)
		top.add_child(UiKit.label(Expedition.STYLES[d.style] + ("  凑齐 %d 样：%s" % [n, Expedition.SETS[d.style][n - 2]] if n in [2, 3] else ""), 15, UiKit.GOOD if n in [2, 3] else UiKit.DIM))
		var t := UiKit.label(Expedition.perk_text(p), 16)
		t.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
		v.add_child(t)
		_box.add_child(b)
	_box.add_child(UiKit.label("按 1 到 %d 或者点一下。%s 或 Esc 先不挑，之后随时能再打开。" % [_shown_for.size(), Settings.key("buy")], 16, UiKit.DIM))

func take(i: int) -> void:
	if i >= _shown_for.size():
		return
	Sfx.ui("buy", -4.0)
	game.order(pc.c, ExpGame.PICK + i)
	game.notice.emit("得到强化：%s" % Expedition.PERKS[_shown_for[i]].name)
	close()

func _process(_dt: float) -> void:
	if visible and (game.xs.offer.is_empty() or game.state != Game.State.LIVE):
		close()
	elif visible and game.xs.offer != _shown_for:
		_fill()

func _input(ev: InputEvent) -> void:
	if visible and ev is InputEventKey and ev.pressed and not ev.echo:
		var k: int = ev.physical_keycode - KEY_1
		if k >= 0 and k < _shown_for.size():
			get_viewport().set_input_as_handled()
			take(k)
