class_name Nade
extends Node3D
## 投掷物：自己积分弹道，机器人用同一套公式预测落点。

const G := 9.0
const BOUNCE := 0.42
const FUSE_AIR := 2.4       # 燃烧弹在空中飞这么久仍未落地就自行引燃

var id := "he"
var vel := Vector3.ZERO
var thrower: Character
var game: Game
var t := 0.0
var uid := 0
var _rest := false
var _spin := Vector3(7, 3, 5)

func _ready() -> void:
	add_child(WeaponModel.create(id))
	if id == "molly":
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.52, 0.18)
		l.light_energy = 0.9
		l.omni_range = 4.0
		add_child(l)

static func step(space: PhysicsDirectSpaceState3D, pos: Vector3, v: Vector3, dt: float) -> Array:
	v.y -= G * dt
	var to := pos + v * dt
	var q := PhysicsRayQueryParameters3D.create(pos, to + v.normalized() * 0.05, 1)
	var h := space.intersect_ray(q)
	if h.is_empty():
		return [to, v, false, Vector3.ZERO]
	var n: Vector3 = h.normal
	v = v.bounce(n) * BOUNCE
	return [h.position + n * 0.055, v, true, n]

func _physics_process(dt: float) -> void:
	t += dt
	if not _rest:
		var r := step(get_world_3d().direct_space_state, global_position, vel, dt)
		global_position = r[0]
		vel = r[1]
		rotation += _spin * dt
		if r[2]:
			if vel.length() > 0.8:
				Sfx.play("nade_bounce", global_position, 24.0, -2.0)
			_spin *= 0.6
			if r[3].y > 0.7 and Weapons.d(id).has("fire"):       # 落地即碎
				_pop()
				return
			if r[3].y > 0.7 and vel.length() < 0.7:
				_rest = true
				rotation = Vector3(0, rotation.y, PI / 2)
	match id:
		"he", "flash":
			if t > 1.6:
				_pop()
		"smoke":
			if (_rest and t > 1.0) or t > 4.0:
				_pop()
		"molly", "inc":
			if t > FUSE_AIR:
				_pop()

func _pop() -> void:
	if game.mirror:             # 爆炸由房主通知；轨迹两边各算各的
		if t > 6.0:
			queue_free()
		return
	game.nade_pop(self)
	queue_free()
