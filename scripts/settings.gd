extends Node
## 用户设置与按键绑定。保存在 user://settings.cfg。

signal changed

const PATH := "user://settings.cfg"

var sensitivity := 1.6      # 与 CS 相同的换算：每个鼠标计数 0.022 度 * 灵敏度
var zoom_sens := 1.0
var volume := 0.8
var fov := 74.0             # 垂直视角
var quality := 1            # 0 低 1 中 2 高
var fullscreen := true
var vsync := false
var crosshair_color := 0
var crosshair_dynamic := true
var show_fps := true
var difficulty := 1
var team := 2               # 0 T 1 CT 2 随机
var bots_per_team := 5
var map_id := "town"
var practice_mode := 2      # 靶子 0 静止 1 移动 2 混合
var practice_count := 4
var practice_armor := false

const CROSS_COLORS: Array[Color] = [Color(0.35, 1.0, 0.45), Color(0.3, 0.95, 1.0), Color(1.0, 0.95, 0.35), Color(1.0, 0.45, 0.9), Color.WHITE]
const _KEYS := ["sensitivity", "zoom_sens", "volume", "fov", "quality", "fullscreen", "vsync", "crosshair_color", "crosshair_dynamic", "show_fps", "difficulty", "team", "bots_per_team", "map_id", "practice_mode", "practice_count", "practice_armor"]

func _ready() -> void:
	_bind_inputs()
	var cf := ConfigFile.new()
	if cf.load(PATH) == OK:
		for k: String in _KEYS:
			var v: Variant = cf.get_value("s", k, get(k))
			if typeof(v) == typeof(get(k)):
				set(k, v)
	apply()

func save() -> void:
	var cf := ConfigFile.new()
	for k: String in _KEYS:
		cf.set_value("s", k, get(k))
	cf.save(PATH)

func apply() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(volume, 0.0001)))
	if DisplayServer.get_name() != "headless":
		var want := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
		if OS.get_cmdline_user_args().has("--windowed"):
			want = DisplayServer.WINDOW_MODE_WINDOWED
		if DisplayServer.window_get_mode() != want:
			DisplayServer.window_set_mode(want)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	changed.emit()

func _key(action: String, codes: Array) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	for c: int in codes:
		var e := InputEventKey.new()
		e.physical_keycode = c as Key
		InputMap.action_add_event(action, e)

func _mouse(action: String, button: int) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	var e := InputEventMouseButton.new()
	e.button_index = button as MouseButton
	InputMap.action_add_event(action, e)

func _bind_inputs() -> void:
	_key("fwd", [KEY_W]); _key("back", [KEY_S]); _key("left", [KEY_A]); _key("right", [KEY_D])
	_key("jump", [KEY_SPACE]); _key("crouch", [KEY_CTRL, KEY_C]); _key("walk", [KEY_SHIFT])
	_key("reload", [KEY_R]); _key("use", [KEY_E]); _key("drop", [KEY_G]); _key("buy", [KEY_B])
	_key("lastweapon", [KEY_Q]); _key("score", [KEY_TAB])
	_key("slot1", [KEY_1]); _key("slot2", [KEY_2]); _key("slot3", [KEY_3]); _key("slot4", [KEY_4]); _key("slot5", [KEY_5])
	_key("pause", [KEY_ESCAPE])
	_key("cmd1", [KEY_F1]); _key("cmd2", [KEY_F2]); _key("cmd3", [KEY_F3]); _key("cmd4", [KEY_F4]); _key("cmd5", [KEY_F5])
	_mouse("fire", MOUSE_BUTTON_LEFT); _mouse("fire2", MOUSE_BUTTON_RIGHT)
	_mouse("next", MOUSE_BUTTON_WHEEL_DOWN); _mouse("prev", MOUSE_BUTTON_WHEEL_UP)
