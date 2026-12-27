class_name ReplayView
extends Control
## 播放精彩一击：黑边、标题、几个词；按任意常用键跳过。放完自己收拾干净。

signal over()

const NAMES := {"he": "手雷", "molly": "燃烧瓶", "inc": "燃烧弹", "knife": "刀", "bomb": "炸药"}

var clip := {}
var rp: Replay
var cam: Camera3D
var plan: ReplayCam
var t := 0.0
var _out := -1.0
var _lit := [0.0, false]         # 机位的曝光按哪种天色调的

func setup(map: GameMap, parent: Node, c: Dictionary) -> void:
	clip = c
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	rp = Replay.new()
	rp.process_mode = Node.PROCESS_MODE_ALWAYS
	parent.add_child(rp)
	rp.setup(map)
	rp.map_id = clip.map
	rp.play(clip)
	plan = ReplayCam.new(map.get_world_3d(), clip, rp._snaps)
	cam = Camera3D.new()
	cam.near = 0.05
	cam.far = 900.0
	parent.add_child(cam)
	_aim()
	cam.make_current()
	if rp.xs and (rp.xs.intel == "night" or rp.xs.kind == "town"):
		var n := Night.new()
		rp.add_child(n)
		n.start(rp, null, cam)

## 夜里给镜头亮一点，看得清是谁；天色跟着录下来的那一刻走
func _bright() -> void:
	var m := rp.map
	var k := [m.get_meta("dark", 0.0), m.has_meta("black")]
	if k == _lit:
		return
	_lit = k
	var e: Environment = m.environment.duplicate()
	e.tonemap_exposure *= lerpf(1.0, 1.6 if k[1] else 1.4, k[0])
	cam.environment = e

func _aim() -> void:
	var s := plan.shot(rp.view)
	cam.global_position = s[0]
	if (s[1] as Vector3).distance_to(s[0]) > 0.05:
		cam.look_at(s[1])
	cam.fov = s[3]
	cam.reset_physics_interpolation()
	for c in rp.chars:                            # 贴到镜头跟前的人先不画，免得一个后脑勺占掉半个画面
		var off: bool = s[2] if c.cid == clip.by else c.alive and Vector2(c.global_position.x - s[0].x, c.global_position.z - s[0].z).length() < 1.15 and absf(c.global_position.y + 0.9 - s[0].y) < 1.3
		if c.model.visible == off:
			c.model.visible = not off
	rp.rate = plan.speed(rp.view)

func _process(dt: float) -> void:
	if rp == null:
		return
	t += dt
	_aim()
	_bright()
	if rp.done and _out < 0.0:
		_out = 0.0
	if _out >= 0.0:
		_out += dt
		if _out > 0.35:
			finish()
			return
	queue_redraw()

func _input(ev: InputEvent) -> void:
	if rp == null or t < 0.25 or _out >= 0.0:
		return
	if ev.is_action_pressed("jump") or ev.is_action_pressed("fire") or ev.is_action_pressed("use") or ev.is_action_pressed("pause") or ev.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		_out = 0.0

func finish() -> void:
	if rp == null:
		return
	rp.queue_free()
	cam.queue_free()
	rp = null
	over.emit()
	queue_free()

func _draw() -> void:
	if rp == null:
		return
	var f := get_theme_default_font()
	var bar := size.y * 0.095 * clampf(t / 0.3, 0.0, 1.0)
	draw_rect(Rect2(0, 0, size.x, bar), Color.BLACK)
	draw_rect(Rect2(0, size.y - bar, size.x, bar), Color.BLACK)
	var a := clampf(t / 0.4, 0.0, 1.0)
	_shade(Rect2(0, bar + 22, 520, 68), a)
	draw_rect(Rect2(64, bar + 34, 5, 44), Color(UiKit.ACC, a))
	draw_string(f, Vector2(84, bar + 68), "精彩一击", HORIZONTAL_ALIGNMENT_LEFT, -1, 34, Color(UiKit.TEXT, a))
	if rp.view >= clip.at:
		var k := clampf((rp.view - clip.at) / 14.0, 0.0, 1.0)
		var gun: String = Weapons.d(clip.weapon).name if Weapons.DATA.has(clip.weapon) else NAMES.get(clip.weapon, "")
		var y := size.y - bar - 34.0
		_shade(Rect2(0, y - 78, 900, 98) if not clip.tags.is_empty() else Rect2(0, y - 78, 900, 58), k)
		_line(f, Vector2(64 - 20 * (1.0 - k), y - 40), [[clip.name, UiKit.TEXT], [gun, UiKit.ACC], [clip.loser, UiKit.TEXT]], 26, k)
		if not clip.tags.is_empty():
			_line(f, Vector2(64 - 20 * (1.0 - k), y), clip.tags.map(func(s: String) -> Array: return [s, UiKit.GOOD]), 22, k)
	draw_string(f, Vector2(0, size.y - bar * 0.4), "按 [%s] 跳过" % Settings.key("jump"), HORIZONTAL_ALIGNMENT_RIGHT, size.x - 64, 18, Color(UiKit.TEXT, 0.6 * a))
	var dark := maxf(1.0 - t / 0.25, clampf(_out / 0.3, 0.0, 1.0))
	if plan.fixed != Vector3.INF:                              # 切镜头那一下闪一下黑，看着不突兀
		dark = maxf(dark, 0.55 * (1.0 - clampf(absf(rp.view - (clip.at - ReplayCam.CUT)) / 4.0, 0.0, 1.0)))
	if dark > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, dark))

## 字底下从左往右淡掉的暗色，雪地、白墙上也看得清
func _shade(r: Rect2, a: float) -> void:
	var c := Color(0, 0, 0, 0.62 * a)
	draw_polygon([r.position, r.position + Vector2(r.size.x, 0), r.end, r.position + Vector2(0, r.size.y)], [c, Color(c, 0), Color(c, 0), c])

func _line(f: Font, p: Vector2, l: Array, px: int, a: float) -> void:
	for q: Array in l:
		if q[0] == "":
			continue
		draw_string_outline(f, p, q[0], HORIZONTAL_ALIGNMENT_LEFT, -1, px, 6, Color(0, 0, 0, 0.6 * a))
		draw_string(f, p, q[0], HORIZONTAL_ALIGNMENT_LEFT, -1, px, Color(q[1], a))
		p.x += f.get_string_size(q[0], HORIZONTAL_ALIGNMENT_LEFT, -1, px).x + 18.0
