extends Node
## 队友指令与训练场：godot --headless --fixed-fps 64 --path . res://tests/coop.tscn -- map=town
var fails := 0
var g: Game
var p: Character

func ok(c: bool, w: String) -> void:
	print(("ok   " if c else "FAIL ") + w)
	fails += int(not c)

func steps(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func far(z: Vector3, r: float) -> int:
	return g.team_chars(0).filter(func(c: Character) -> bool: return c != p and c.global_position.distance_to(z) < r).size()

func _ready() -> void:
	seed(5)
	var id := "town"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("map="):
			id = a.substr(4)
	var map := GameMap.create(id)
	add_child(map)
	map.build(0)
	await steps(3)
	g = Game.new()
	add_child(g)
	g.setup(map)
	g.start_match(0, 5, 1)
	p = g.player
	var foes := g.team_chars(1)
	for c in foes:                 # 敌人不参与，只留一个远处的维持回合
		c.controller.set_physics_process(false)
		c.controller = null
		c.set_physics_process(false)
		c.alive = c == foes[0]
		c.global_position = Vector3(0, -50, 0)
	g.time_left = 0.01
	await steps(64)
	var br: TeamBrain = g.brain[0]
	br.command(p, "hold")
	var at := {}
	for c in g.team_chars(0):
		at[c] = c.global_position
	await steps(64 * 4)
	var moved := 0.0
	for c: Character in at:
		if c != p:
			moved = maxf(moved, c.global_position.distance_to(at[c]))
	ok(moved < 1.6, "原地防守：最大移动 %.1f 米" % moved)
	br.command(p, "follow")
	p.global_position = map.routes(0)[0][0]
	await steps(64 * 22)
	ok(far(p.global_position, 8.0) >= 3, "跟我来：%d 人到身边" % far(p.global_position, 8.0))
	br.command(p, "site", 1)
	ok(br.site == 1 and br.order.is_empty(), "改打 B")
	await steps(64 * 30)
	ok(far(map.site_center(1), 30.0) >= 3, "去 B 点：%d 人到位" % far(map.site_center(1), 30.0))
	g.free()
	# --- 训练场 ---
	g = Game.new()
	add_child(g)
	g.setup(map)
	g.start_practice(0, 4)
	p = g.player
	await steps(64 * 3)
	var alive := g.chars.filter(func(c: Character) -> bool: return c.alive).size()
	ok(alive == 5, "靶子已生成 %d" % alive)
	var vis := g.team_chars(1).filter(func(c: Character) -> bool: return g._clear(p.eye(), c.chest_pos())).size()
	ok(vis >= 2, "看得见的靶子 %d" % vis)
	for c in g.team_chars(1):
		g.damage(c, p, 200, "k47", 0, Vector3.FORWARD)
	ok(p.kills == 4, "击倒 4 个")
	await steps(64 * 3)
	ok(g.team_chars(1).size() == 4 and g.state == Game.State.LIVE, "靶子重生且不结算")
	ok(g.buy(p, "n96") == "" and g.buy(p, "r4") == "" and p.cur == "r4", "训练场任意购买")
	var inside := true
	for c in g.team_chars(1):
		inside = inside and absf(c.global_position.y - map.floor_height(c.global_position)) < 0.4
	ok(inside, "靶子站在地面上")
	print("coop: 失败 %d" % fails)
	get_tree().quit(1 if fails else 0)
