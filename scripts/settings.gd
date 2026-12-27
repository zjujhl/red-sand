extends Node
## 用户设置与按键绑定。保存在 user://settings.cfg。

signal changed

const PATH := "user://settings.cfg"

var sensitivity := 1.6      # 与 CS 相同的换算：每个鼠标计数 0.022 度 * 灵敏度
var zoom_sens := 1.0
var volume := 0.8
var voice := 1.0            # 人声音量，乘在总音量上；0 为关
var fov := 74.0             # 垂直视角
var quality := 1            # 0 低 1 中 2 高
var render_scale := 100     # 3D 画面分辨率占屏幕的百分比；界面始终为原生分辨率
var fps_cap := 0            # 0 不限
var fullscreen := true
var vsync := false
var crosshair_color := 0
var crosshair_dynamic := true
var show_fps := true
var hit_marker := true     # 打中敌人时准星处的标记
var headphones := true     # 双耳立体声（耳机）；关掉则按音箱做左右声像
var hit_sound := true      # 打中、爆头、击杀的提示音
var key_tips := true         # 远征里一直显示按键
var captions := true         # 远征里给敌人的喊话配字幕
var difficulty := 1
var team := 2               # 0 T 1 CT 2 随机
var bots_per_team := 5
var map_id := "town"
var practice_mode := 2      # 靶子 0 静止 1 移动 2 混合
var practice_count := 4
var practice_armor := false
var dm_minutes := 10
var first_to := 13         # 爆破：先赢几回合
var player_name := ""      # 联机时显示的名字
var net_token := ""        # 随机生成的身份，只发给所在房间的房主：断线后凭它回到原位
var net_dm := false
var net_bots := true
var net_exp := false
var exp_gun := "r4"          # 远征里自己挑的枪和专长
var exp_spec := "assault"
var replay := true           # 打完放一段精彩回放
var exp_mode := "town"       # 小队远征打哪一种：town 一镇一夜，空的是五关远征
var last_ip := ""
var war_role := "rifle"      # 大战役：玩家的兵种
var war_size := 0            # 每边多少人，0 为自动
var intro_done := false    # 打过新手试玩，或者早就在玩了

const CROSS_COLORS: Array[Color] = [Color(0.35, 1.0, 0.45), Color(0.3, 0.95, 1.0), Color(1.0, 0.95, 0.35), Color(1.0, 0.45, 0.9), Color.WHITE]
const SCALES: Array[int] = [50, 60, 75, 85, 100]
const WAR_SIZES: Array[int] = [20, 30, 40, 50]
const LENGTHS: Array[int] = [5, 7, 9, 13]
const CAPS: Array[int] = [60, 120, 144, 240, 0]
const _KEYS := ["sensitivity", "zoom_sens", "volume", "voice", "fov", "quality", "render_scale", "fps_cap", "fullscreen", "vsync", "crosshair_color", "crosshair_dynamic", "show_fps", "hit_marker", "hit_sound", "key_tips", "captions", "replay", "headphones", "first_to", "difficulty", "team", "bots_per_team", "map_id", "practice_mode", "practice_count", "practice_armor", "dm_minutes", "player_name", "net_token", "net_dm", "net_bots", "net_exp", "exp_gun", "exp_spec", "exp_mode", "war_role", "war_size", "last_ip", "intro_done"]

func _ready() -> void:
	binds = default_binds()
	var cf := ConfigFile.new()
	if cf.load(PATH) == OK:
		for k: String in _KEYS:
			var v: Variant = cf.get_value("s", k, get(k))
			if typeof(v) == typeof(get(k)):
				set(k, v)
		_load_binds(cf)
		if not cf.has_section_key("s", "intro_done"):
			intro_done = true         # 从旧版本更新上来的
	_check()
	if player_name == "":
		player_name = "玩家%d" % randi_range(10, 99)
	if net_token.length() != 32:
		net_token = Crypto.new().generate_random_bytes(16).hex_encode()
		save()
	apply_binds()
	apply()
	if Web.on:
		_autosave()

## 设置文件损坏或被改过时，把越界的值拉回来
func _check() -> void:
	var lim := {sensitivity = [0.1, 8.0], zoom_sens = [0.2, 2.0], volume = [0.0, 1.0], voice = [0.0, 1.0], fov = [60.0, 90.0], quality = [0, 2], crosshair_color = [0, CROSS_COLORS.size() - 1], difficulty = [0, 2], team = [0, 2], bots_per_team = [1, 5], practice_mode = [0, 2], practice_count = [1, 8]}
	for k: String in lim:
		var v: Variant = get(k)
		if v is float and not is_finite(v):
			v = lim[k][0]
		set(k, clamp(v, lim[k][0], lim[k][1]))
	if render_scale not in SCALES:
		render_scale = 100
	if fps_cap not in CAPS:
		fps_cap = 0
	if first_to not in LENGTHS:
		first_to = 13
	if dm_minutes not in [5, 10, 15]:
		dm_minutes = 10
	if not GameMap.LIST.any(func(m: Dictionary) -> bool: return m.id == map_id):
		map_id = "town"
	player_name = player_name.substr(0, 12)
	if not WarGame.CLASSES.has(war_role):
		war_role = "rifle"
	if war_size not in [0] + WAR_SIZES:
		war_size = 0

## 网页没有“退出游戏”，随时会被直接关掉：每秒看一眼，变了就存
func _autosave() -> void:
	var t := Timer.new()
	t.process_mode = Node.PROCESS_MODE_ALWAYS
	t.autostart = true
	add_child(t)
	var state := func() -> int: return hash([_KEYS.map(func(k: String) -> Variant: return get(k)), binds])
	var last := [state.call()]
	t.timeout.connect(func() -> void:
		var now: int = state.call()
		if now != last[0]:
			last[0] = now
			save())

func save() -> void:
	var cf := ConfigFile.new()
	for k: String in _KEYS:
		cf.set_value("s", k, get(k))
	for a: String in binds:
		cf.set_value("keys", a, binds[a])
	cf.save(PATH)

## 直接关窗口（右上角的叉、Alt+F4）时也要存
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save()

func apply() -> void:
	Sfx.spatial = headphones
	Sfx.volume(volume)
	if Web.on:
		Web.js.setFull(fullscreen)
	elif DisplayServer.get_name() != "headless":
		var want := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
		if OS.get_cmdline_user_args().has("--windowed"):
			want = DisplayServer.WINDOW_MODE_WINDOWED
		if DisplayServer.window_get_mode() != want:
			DisplayServer.window_set_mode(want)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = fps_cap
	var v := get_tree().root
	v.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR if render_scale >= 100 else Viewport.SCALING_3D_MODE_FSR
	v.scaling_3d_scale = render_scale / 100.0
	v.fsr_sharpness = 0.6
	# 低画质用 FXAA 代替 2 倍多重采样，省显存带宽
	v.msaa_3d = Viewport.MSAA_DISABLED if quality == 0 else Viewport.MSAA_2X
	v.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if quality == 0 else Viewport.SCREEN_SPACE_AA_DISABLED
	changed.emit()

# ---------- 按键 ----------

## [动作, 名称, 主键, 副键]。编码：正数为物理键码，负数为鼠标键
const ACTIONS := [
	["移动", [["fwd", "前进", KEY_W, 0], ["back", "后退", KEY_S, 0], ["left", "左移", KEY_A, 0], ["right", "右移", KEY_D, 0],
		["jump", "跳跃", KEY_SPACE, 0], ["crouch", "蹲下", KEY_CTRL, KEY_C], ["walk", "静步", KEY_SHIFT, 0]]],
	["战斗", [["fire", "开火", -MOUSE_BUTTON_LEFT, 0], ["fire2", "开镜 / 重击", -MOUSE_BUTTON_RIGHT, 0], ["reload", "换弹", KEY_R, 0],
		["use", "使用 / 拆包", KEY_E, 0], ["drop", "丢弃", KEY_G, 0], ["buy", "购买菜单", KEY_B, 0], ["score", "计分板", KEY_TAB, 0]]],
	["武器", [["slot1", "主武器", KEY_1, 0], ["slot2", "手枪", KEY_2, 0], ["slot3", "匕首", KEY_3, 0], ["slot4", "投掷物", KEY_4, 0], ["slot5", "炸药包", KEY_5, 0],
		["next", "下一把", -MOUSE_BUTTON_WHEEL_DOWN, 0], ["prev", "上一把", -MOUSE_BUTTON_WHEEL_UP, 0], ["lastweapon", "切回上次武器", KEY_Q, 0]]],
	["指挥", [["cmd1", "跟我来", KEY_F1, 0], ["cmd2", "去 A 点", KEY_F2, 0], ["cmd3", "去 B 点", KEY_F3, 0], ["cmd4", "原地防守", KEY_F4, 0], ["cmd5", "自由行动", KEY_F5, 0], ["chat", "联机聊天", KEY_Y, 0]]],
	["远征道具", [["tool_charge", "遥控炸药", KEY_F, 0], ["tool_drone", "侦察无人机", KEY_V, 0], ["tool_mortar", "迫击炮", KEY_X, 0], ["tool_sync", "同步开火", KEY_Z, 0], ["tool_decoy", "诱饵", KEY_T, 0], ["lamp", "手电（夜间行动）", KEY_L, 0]]],
]
const _SPARE := [KEY_F, KEY_V, KEY_X, KEY_Z, KEY_T, KEY_H, KEY_J, KEY_K, KEY_N, KEY_M]
const _MOUSE_NAMES := {1: "左键", 2: "右键", 3: "中键", 4: "滚轮上", 5: "滚轮下", 8: "侧键 1", 9: "侧键 2"}
const _KEY_NAMES := {KEY_SPACE: "空格", KEY_SHIFT: "Shift", KEY_CTRL: "Ctrl", KEY_ALT: "Alt", KEY_TAB: "Tab", KEY_ENTER: "回车", KEY_BACKSPACE: "退格", KEY_CAPSLOCK: "Caps",
	KEY_UP: "↑", KEY_DOWN: "↓", KEY_LEFT: "←", KEY_RIGHT: "→"}

var binds := {}            # 动作 -> [主键, 副键]

func default_binds() -> Dictionary:
	var d := {}
	for g: Array in ACTIONS:
		for a: Array in g[1]:
			d[a[0]] = [int(a[2]), int(a[3])]
	if Web.on:                    # 网页里窗口模式下 Ctrl+W 会关掉标签页，先用 C
		d.crouch = [KEY_C, KEY_CTRL]
	return d

func action_name(id: String) -> String:
	for g: Array in ACTIONS:
		for a: Array in g[1]:
			if a[0] == id:
				return a[1]
	return id

## 事件 -> 编码；不可绑定的返回 0
func code_of(ev: InputEvent) -> int:
	if ev is InputEventKey:
		var k: int = ev.physical_keycode if ev.physical_keycode != 0 else ev.keycode
		return 0 if k == KEY_ESCAPE or k == KEY_META else k
	if ev is InputEventMouseButton and _MOUSE_NAMES.has(int(ev.button_index)):
		return -int(ev.button_index)
	return 0

func code_name(code: int) -> String:
	if code == 0:
		return ""
	if code < 0:
		return _MOUSE_NAMES.get(-code, "鼠标 %d" % -code)
	if _KEY_NAMES.has(code):
		return _KEY_NAMES[code]
	var k := code
	if DisplayServer.get_name() != "headless" and not OS.has_feature("web"):      # 按用户的键盘布局显示
		var m := int(DisplayServer.keyboard_get_keycode_from_physical(code as Key))
		k = m if m != 0 else code
	return OS.get_keycode_string(k)

## 界面提示里用的按键名
func key(action: String) -> String:
	for c: int in binds.get(action, []):
		if c != 0:
			return code_name(c)
	return "未设置"

## 绑定；若该键已被占用则从原动作移除，返回原动作 id
func bind(action: String, slot: int, code: int) -> String:
	var from := ""
	if code != 0:
		for a: String in binds:
			for i in 2:
				if binds[a][i] == code and not (a == action and i == slot):
					binds[a][i] = 0
					if a != action:
						from = a
	binds[action][slot] = code
	apply_binds()
	return from

func reset_binds() -> void:
	binds = default_binds()
	apply_binds()

func apply_binds() -> void:
	for a: String in binds:
		if InputMap.has_action(a):
			Input.action_release(a)
			InputMap.action_erase_events(a)
		else:
			InputMap.add_action(a)
		for c: int in binds[a]:
			if c > 0:
				var e := InputEventKey.new()
				e.physical_keycode = c as Key
				InputMap.action_add_event(a, e)
			elif c < 0:
				var e := InputEventMouseButton.new()
				e.button_index = -c as MouseButton
				InputMap.action_add_event(a, e)
	if not InputMap.has_action("pause"):
		InputMap.add_action("pause")
		var e := InputEventKey.new()
		e.physical_keycode = KEY_ESCAPE
		InputMap.action_add_event("pause", e)

func _load_binds(cf: ConfigFile) -> void:
	for a: String in binds:
		var v: Variant = cf.get_value("keys", a, binds[a])
		if v is Array and v.size() == 2 and v[0] is int and v[1] is int:
			binds[a] = [v[0], v[1]]
	# 新版本多出来的动作：默认的键要是已经被玩家改作别的用途，就换一个空着的
	for a: String in binds:
		if cf.has_section_key("keys", a):
			continue
		var used := {}
		for o: String in binds:
			if o != a:
				used[binds[o][0]] = true
				used[binds[o][1]] = true
		if binds[a][0] != 0 and used.has(binds[a][0]):
			var free := _SPARE.filter(func(k: int) -> bool: return not used.has(k))
			binds[a] = [free[0] if not free.is_empty() else 0, 0]
