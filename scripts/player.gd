class_name PlayerControl
extends Node
## 真人玩家：鼠标键盘 -> Cmd，第一人称相机、观战相机。

var c: Character
var game: Game
var cam := Camera3D.new()
var vm := ViewModel.new()
var look := Vector2.ZERO          # yaw, pitch
var ui_block := false             # 购买菜单打开
var _fire_q := false
var _fire2_q := false
var _jump_q := false
var _reload_q := 0.0              # 按过换弹：拉枪栓、掏枪时按的也算数，等能换的时候再换
var _sel := ""
var vm_id := ""                    # 第一人称手里的武器
var _eye_h := 1.63
var _punch := Vector2.ZERO
var _hurt_kick := Vector2.ZERO
var spec: Character
var _dead_t := 0.0
var _spec_yaw := 0.0
var _spec_pitch := 0.0
var _killer: Character            # 阵亡后镜头转向他
var _cam_vis := false
var _fov := 74.0

signal hurt(amount: int, from: Vector3)

var lamp := true                 # 手电开着（夜间行动）

func setup(ch: Character, g: Game) -> void:
	c = ch
	game = g
	c.controller = self
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cam.near = 0.05
	cam.far = 500.0
	add_child(cam)
	cam.add_child(vm)
	cam.make_current()
	vm.setup_light(game.map.sun)
	c.fired.connect(_on_fired)
	c.weapon_changed.connect(_on_weapon)
	c.reload_started.connect(func(_i: String, t: float) -> void: vm.on_reload(t))
	c.knife_swung.connect(vm.on_knife)
	c.hurt.connect(_on_hurt)
	game.died.connect(func(r: Dictionary) -> void: _killer = game.chars[r.by] if r.by >= 0 else null)

func on_spawn() -> void:
	look = Vector2(c.yaw, 0)
	_sel = ""
	_reload_q = 0.0
	spec = null
	_killer = null
	_dead_t = 0.0
	vm.build_arms(c.team)
	vm.set_weapon(c.cur)
	vm_id = c.cur
	_eye_h = Character.EYE_STAND
	_punch = Vector2.ZERO
	_model_visible(false)

func _model_visible(on: bool) -> void:
	_cam_vis = on
	var mode := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if on else GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	for n in c.model.find_children("*", "GeometryInstance3D", true, false):
		n.cast_shadow = mode

func _on_weapon(id: String) -> void:
	vm.set_weapon(id)
	vm_id = id
	_model_visible(false)

func _on_fired(id: String) -> void:
	vm.on_fire(id)
	if id in Weapons.NADES:
		return
	# 抛壳
	if id != "n96":
		var b := cam.global_basis
		game.fx.shell(cam.global_transform * (Vector3(0.16, -0.09, -0.42)), b * Vector3(randf_range(1.4, 2.2), randf_range(1.0, 1.6), randf_range(-0.2, 0.3)) + c.velocity, 0.6)

func _on_hurt(n: int, from: Vector3) -> void:
	_hurt_kick += Vector2(randf_range(-1, 1), randf_range(0.4, 1.0)) * minf(n * 0.055, 2.6)
	hurt.emit(n, from)

func on_noise(_p: Vector3, _s: Character) -> void:
	pass

func on_threat(_p: Vector3, _s: Character) -> void:
	pass

func muzzle_world() -> Vector3:
	# 武器用固定视角渲染，换算到主相机视角，曳光才会从枪口出来
	if c.zoom > 0:
		return cam.global_transform * Vector3(0, -0.12, -0.6)
	var p := vm.transform * vm.muzzle_local()
	var k := tan(deg_to_rad(cam.fov * 0.5)) / tan(deg_to_rad(WeaponModel.FP_FOV * 0.5))
	return cam.global_transform * Vector3(p.x * k, p.y * k, p.z)

static var force_captured := false   # 仅供无头测试

func captured() -> bool:
	if force_captured:
		return not ui_block and not get_tree().paused
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED

func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventMouseMotion and captured():
		var s := 0.022 * Settings.sensitivity
		if c.alive and c.zoom > 0:
			s *= cam.fov / Settings.fov * Settings.zoom_sens
		var r: Vector2 = ev.screen_relative
		look.x = wrapf(look.x - deg_to_rad(r.x * s), -PI, PI)
		look.y = clampf(look.y - deg_to_rad(r.y * s), -1.55, 1.55)
		vm.add_sway(r)
		return
	if not captured():
		return
	if ev.is_action_pressed("fire"):
		_fire_q = true
		if not c.alive:
			_next_spec(1)
	elif ev.is_action_pressed("fire2"):
		_fire2_q = true
		if not c.alive:
			_next_spec(-1)
	elif ev.is_action_pressed("jump"):
		_jump_q = true
	if game.practice and ev.is_action_pressed("cmd1"):
		Dummy.mode = (Dummy.mode + 1) % 3
		game.notice.emit("靶子：" + ["静止", "移动", "混合"][Dummy.mode])
		for o in game.chars:
			if o != c:
				o.controller.respawn()
	elif game.practice and ev.is_action_pressed("cmd2"):
		Dummy.armored = not Dummy.armored
		game.notice.emit("靶子护甲：" + ("有甲有头盔" if Dummy.armored else "无"))
		for o in game.chars:
			if o != c:
				o.controller.respawn()
	elif game.practice and ev.is_action_pressed("cmd3"):
		for k: String in ["shots", "hits", "heads"]:
			game.stats[k] = 0
		c.kills = 0
	elif not game.free_buy() and c.alive:
		for i in 5:
			if ev.is_action_pressed("cmd%d" % (i + 1)):
				if not game.xs or i != 2:
					game.order(c, i)
				elif not game.xs.tools.is_empty():
					game.notice.emit("道具各有各的键，看左边队员下面")
		if game.xs:
			for t: String in Expedition.TOOLS:
				if ev.is_action_pressed("tool_" + t):
					_tool(t)
			if ev.is_action_pressed("lamp") and (game.xs.intel == "night" or game.xs.kind == "town"):
				lamp = not lamp
				Sfx.ui("ui_click", -6.0)
	if not c.alive:
		if game.war:
			for i in 4:
				if ev.is_action_pressed("slot%d" % (i + 1)):
					game.role = WarGame.CLASSES.keys()[i]
					Settings.war_role = game.role
					Sfx.ui("ui_click", -10.0)
		if ev.is_action_pressed("use") and spec and _dead_t > 0.8 and game.take_over(c, spec):
			on_spawn()
			look = Vector2(c.yaw, c.pitch)
		return
	for i in 5:
		if ev.is_action_pressed("slot%d" % (i + 1)):
			_pick(c.slot_id(i, _held()))
	if ev.is_action_pressed("next"):
		_pick(c.cycle_id(1, _held()))
	elif ev.is_action_pressed("prev"):
		_pick(c.cycle_id(-1, _held()))
	elif ev.is_action_pressed("lastweapon"):
		_pick(c.last_cur)
	elif ev.is_action_pressed("drop"):
		game.drop_held(c)
	elif ev.is_action_pressed("use"):
		var it := game.nearest_item(c)
		if not it.is_empty() and not game.use_taken(c):
			game.take_item(c, it)

## 换武器排进下一个 Cmd；连滚多格时从已排队的那把继续数
func _held() -> String:
	return _sel if _sel != "" else c.cur

## 远征：每样道具有自己的键
func _tool(id: String) -> void:
	if game.xs.tools.any(func(t: Array) -> bool: return t[0] == id):
		game.order(c, 10 + Expedition.TOOLS.find(id))
	else:
		game.notice.emit("还没有%s，挑强化时可以拿" % Expedition.PERKS[id].name)

func _pick(id: String) -> void:
	if id != "" and (id != c.cur or _sel != ""):
		_sel = id

func think(dt: float) -> void:
	var m := c.cmd
	m.sel = Weapons.IDS.find(_sel) + 1 if _sel != "" and _sel != c.cur else 0
	_sel = ""
	m.yaw = look.x
	m.pitch = look.y
	if not captured():
		m.move = Vector2.ZERO
		m.jump = false
		m.fire = false
		m.fire2 = false
		m.reload = false
		m.use = false
		m.walk = false
		_fire_q = false
		_fire2_q = false
		_jump_q = false
		_reload_q = 0.0
		# 购买菜单打开时仍可走动
		if ui_block:
			m.move = Input.get_vector("left", "right", "back", "fwd")
		return
	m.move = Vector2(Input.get_axis("left", "right"), Input.get_axis("back", "fwd"))
	m.jump = Input.is_action_pressed("jump") or _jump_q
	m.crouch = Input.is_action_pressed("crouch")
	m.walk = Input.is_action_pressed("walk")
	m.fire = Input.is_action_pressed("fire") or _fire_q
	m.fire2 = Input.is_action_pressed("fire2") or _fire2_q
	var it := c.inst()
	if Input.is_action_pressed("reload"):
		_reload_q = 1.6
	elif _fire_q or m.sel > 0 or c.reload_t > 0.0 or it == null or it.ammo >= it.data().get("mag", 0):
		_reload_q = 0.0
	m.reload = _reload_q > 0.0
	_reload_q -= dt
	m.use = Input.is_action_pressed("use")
	m.lamp = lamp
	_fire_q = false
	_fire2_q = false
	_jump_q = false

func _next_spec(dir: int) -> void:
	var list := game.team_chars(c.team)
	if game.war:                     # 大战役只看自己班的，班里没人了再看别人
		var own := list.filter(func(o: Character) -> bool: return o.squad == c.squad)
		list = own if not own.is_empty() else list
	if list.is_empty():
		spec = null
		return
	var i := list.find(spec)
	spec = list[posmod(i + dir, list.size())]

func _process(dt: float) -> void:
	if c == null or not is_instance_valid(c):
		return
	var sh := game.fx.shake
	var shake := Vector3(sin(game.clock * 71.0), sin(game.clock * 83.0 + 1.0), sin(game.clock * 63.0 + 2.0)) * sh * sh * 0.035
	if c.alive:
		if _cam_vis:
			_model_visible(false)
		var base := c.get_global_transform_interpolated().origin
		_eye_h = lerpf(_eye_h, c.eye_height(), 1.0 - exp(-dt * 30.0))
		c.smooth *= exp(-dt * 14.0)
		cam.global_position = base + c.smooth + Vector3(0, _eye_h, 0)
		_punch = _punch.lerp(c.recoil * 0.5, 1.0 - exp(-dt * 26.0))
		_hurt_kick = _hurt_kick.lerp(Vector2.ZERO, 1.0 - exp(-dt * 9.0))
		cam.rotation = Vector3(look.y + deg_to_rad(_punch.y + _hurt_kick.y), look.x - deg_to_rad(_punch.x + _hurt_kick.x), 0) + shake
		var want := Settings.fov
		if c.zoom > 0:
			want = Weapons.d(c.cur).zoom[c.zoom - 1]
		_fov = lerpf(_fov, want, 1.0 - exp(-dt * 30.0))
		cam.fov = _fov
		vm.visible = c.zoom == 0
		vm.update(c, dt)
		vm.update_light(cam.global_position, dt)
		return
	# 死亡与观战
	vm.visible = false
	cam.fov = Settings.fov
	if not _cam_vis:
		_model_visible(true)
		_spec_yaw = look.x
		_spec_pitch = -0.35
	_dead_t += dt
	var focus: Vector3
	if _dead_t < 2.2:
		focus = c.global_position + Vector3(0, 0.6, 0)
		if _killer and is_instance_valid(_killer) and _killer.alive:
			var to := _killer.global_position - c.global_position
			if Vector2(to.x, to.z).length() > 1.0:
				_spec_yaw = lerp_angle(_spec_yaw, atan2(-to.x, -to.z), 1.0 - exp(-dt * 5.0))
				_spec_pitch = lerpf(_spec_pitch, -0.22, 1.0 - exp(-dt * 5.0))
	else:
		if spec == null or not is_instance_valid(spec) or not spec.alive:
			_next_spec(1)
		if spec:
			focus = spec.get_global_transform_interpolated().origin + Vector3(0, spec.eye_height() + 0.12, 0)
			var k := 1.0 - exp(-dt * 8.0)
			_spec_yaw = lerp_angle(_spec_yaw, spec.yaw, k)
			_spec_pitch = lerpf(_spec_pitch, spec.pitch - 0.12, k)
		else:
			focus = c.global_position + Vector3(0, 1.2, 0)
	var rot := Basis.from_euler(Vector3(_spec_pitch, _spec_yaw, 0))
	var side := rot * Vector3(0.45, 0.1, 0) if spec and _dead_t >= 2.2 else Vector3.ZERO
	var back := focus + side + rot * Vector3(0, 0, 2.4)
	var h := game._world_ray(focus, back)
	if not h.is_empty():
		back = focus.lerp(h.position, 0.88)
	cam.global_position = back
	cam.basis = rot
	cam.rotation += shake
