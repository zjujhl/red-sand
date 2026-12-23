class_name Dummy
extends Node
## 训练场靶子：站立、横移或蹲起，被击倒后换个位置重生。

static var mode := 2          # 0 静止 1 移动 2 混合
static var armored := false

var c: Character
var game: Game
var _dead := 0.0
var _dir := 1.0
var _t := 0.0
var _move := false
var _pin := Vector3.ZERO

func on_spawn() -> void:
	pass

func on_noise(_p: Vector3, _s: Character) -> void:
	pass

func on_threat(_p: Vector3, _s: Character) -> void:
	pass

func respawn() -> void:
	_dead = 0.0
	c.reset_gear()
	var p := _spot()
	c.spawn(p, 0.0)
	c.give(["k47", "r4", "v10", "n96", "s12", "c9"][c.bot_index % 6] if c.weapons[0] == null else "v10")
	c.armor = 100 if armored else 0
	c.helmet = armored
	_move = mode == 1 or mode == 2 and c.bot_index % 2 == 1
	_pin = p
	_t = 0.0

## 优先放在玩家看得见、距离 9–45 米的地方
func _spot() -> Vector3:
	var pl := game.player
	var all: Array[Vector3] = []
	for z in 3:
		for s: Dictionary in game.map.hold_spots(z):
			all.append(s.pos)
			all.append((s.look as Vector3) * Vector3(1, 0, 1))
	for t in 2:
		for s: int in 2:
			for r: Array in game.map.routes(s):
				all.append_array(r)
	all.shuffle()
	var nav := c.get_world_3d().navigation_map
	var best := all[0]
	var bs := -INF
	for q in all.slice(0, 60):
		var p := NavigationServer3D.map_get_closest_point(nav, q)
		p.y = game.map.floor_height(p)
		var d := p.distance_to(pl.global_position)
		var sc := -absf(d - 22.0) * 0.08 + randf()
		if d < 9.0:
			sc -= 6.0
		if d < 45.0 and game._clear(pl.eye(), p + Vector3.UP * 1.5):
			sc += 4.0
		for o in game.chars:
			if o != c and o != pl and o.alive and o.global_position.distance_to(p) < 3.0:
				sc -= 3.0
		if sc > bs:
			bs = sc
			best = p
	return best

func think(dt: float) -> void:
	var m := c.cmd
	var to := game.player.global_position - c.global_position
	m.yaw = atan2(-to.x, -to.z)
	m.pitch = 0.0
	m.fire = false
	m.move = Vector2.ZERO
	m.crouch = false
	if not _move:
		return
	_t -= dt
	if _t <= 0.0:
		_t = randf_range(0.5, 1.3)
		_dir = -_dir
		if randf() < 0.25:
			_dir *= 0.0001
	if absf(_dir) < 0.5:
		m.crouch = true
		if _t < 0.05:
			_dir = signf(_dir)
		return
	var side := Basis(Vector3.UP, m.yaw) * Vector3(_dir, 0, 0)
	if (c.global_position + side - _pin).length() > 3.2 or not game._clear(c.global_position + Vector3.UP * 0.7, c.global_position + Vector3.UP * 0.7 + side * 0.9) or absf(game.map.floor_height(c.global_position + side * 0.7) - c.global_position.y) > 0.45:
		_dir = -_dir
		return
	m.move = Vector2(_dir, 0)

func _physics_process(dt: float) -> void:
	if not c.alive:
		_dead += dt
		if _dead > 1.6:
			respawn()
