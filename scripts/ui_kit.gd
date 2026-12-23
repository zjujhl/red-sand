class_name UiKit
## 界面配色与控件样式

const BG := Color(0.055, 0.052, 0.050, 0.86)
const BG2 := Color(0.10, 0.095, 0.09, 0.92)
const LINE := Color(1, 1, 1, 0.09)
const TEXT := Color(0.94, 0.92, 0.88)
const DIM := Color(0.94, 0.92, 0.88, 0.58)
const ACC := Color(0.95, 0.58, 0.24)
const BAD := Color(0.95, 0.30, 0.22)
const GOOD := Color(0.55, 0.85, 0.42)

static var _theme: Theme

static func box(bg: Color, border := Color.TRANSPARENT, w := 0, radius := 3, pad := 12) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(w)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = pad * 0.6
	s.content_margin_bottom = pad * 0.6
	return s

static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font_size = 20
	t.set_color("font_color", "Label", TEXT)
	var n := box(Color(1, 1, 1, 0.055), LINE, 1, 3, 18)
	var h := box(Color(ACC, 0.22), Color(ACC, 0.9), 1, 3, 18)
	var p := box(Color(ACC, 0.42), ACC, 1, 3, 18)
	var d := box(Color(1, 1, 1, 0.02), Color(1, 1, 1, 0.04), 1, 3, 18)
	for cls in ["Button", "OptionButton", "CheckButton"]:
		t.set_stylebox("normal", cls, n)
		t.set_stylebox("hover", cls, h)
		t.set_stylebox("pressed", cls, p)
		t.set_stylebox("hover_pressed", cls, p)
		t.set_stylebox("disabled", cls, d)
		t.set_stylebox("focus", cls, StyleBoxEmpty.new())
		t.set_color("font_color", cls, TEXT)
		t.set_color("font_hover_color", cls, Color.WHITE)
		t.set_color("font_pressed_color", cls, Color.WHITE)
		t.set_color("font_hover_pressed_color", cls, Color.WHITE)
		t.set_color("font_disabled_color", cls, Color(TEXT, 0.28))
	t.set_stylebox("normal", "LineEdit", box(Color(0, 0, 0, 0.35), LINE, 1, 3, 12))
	t.set_stylebox("focus", "LineEdit", box(Color(0, 0, 0, 0.0), Color(ACC, 0.9), 1, 3, 12))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", Color(TEXT, 0.35))
	t.set_color("caret_color", "LineEdit", ACC)
	t.set_stylebox("panel", "PanelContainer", box(BG, LINE, 1, 4, 22))
	var track := box(Color(1, 1, 1, 0.13), Color.TRANSPARENT, 0, 3, 0)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	var fill := box(ACC, Color.TRANSPARENT, 0, 3, 0)
	fill.content_margin_top = 3
	fill.content_margin_bottom = 3
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)
	var pm := box(BG2, LINE, 1, 3, 10)
	t.set_stylebox("panel", "PopupMenu", pm)
	t.set_stylebox("hover", "PopupMenu", box(Color(ACC, 0.35), Color.TRANSPARENT, 0, 2, 6))
	_theme = t
	return t

static func label(text: String, size := 20, color := TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l

static func button(text: String, cb: Callable, size := 22) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_size_override("font_size", size)
	b.custom_minimum_size = Vector2(0, size * 2.3)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(func() -> void:
		Sfx.ui("ui_click", -8.0)
		cb.call())
	return b
