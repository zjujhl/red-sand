extends Node
## 队友沟通与残局：godot --headless --fixed-fps 64 --path . res://tests/squad.tscn -- map=town
var fails := 0
var g: Game
var talk := []
var map: GameMap

func ok(c: bool, w: String) -> void:
	print(("ok   " if c else "FAIL ") + w)
	fails += int(not c)

func said(part: String) -> bool:
	return talk.any(func(x: Array) -> bool: return part in x[1])

func ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

## 开一局，把某一方挪到地图外当摆设
func fresh(player_team: int, away: int, bots := 5) -> void:
	if g:
		g.queue_free()
		await ticks(2)
	g = Game.new()
	add_child(g)
	g.setup(map)
	talk.clear()
	g.radio.connect(func(c: Character, t: String) -> void: talk.append([c, t]))
	g.start_match(player_team, bots, 1, player_team >= 0)
	for c in g.team_chars(away):
		c.controller = null
		c.global_position.y = -60.0
		c.process_mode = Node.PROCESS_MODE_DISABLED
		c.has_bomb = false

func walk(c: Character, to: Vector3, secs: float) -> void:
	var path := NavigationServer3D.map_get_path(g.get_world_3d().navigation_map, c.global_position, to, true)
	var i := 0
	for k in int(secs * 64):
		while i < path.size() - 1 and Vector2(path[i].x - c.global_position.x, path[i].z - c.global_position.z).length() < 0.6:
			i += 1
		var d := path[i] - c.global_position
		c.cmd.yaw = atan2(-d.x, -d.z)
		c.cmd.move = Vector2(0, 1) if c.global_position.distance_to(to) > 1.0 else Vector2.ZERO
		await get_tree().physics_frame
	c.cmd.move = Vector2.ZERO

func _ready() -> void:
	seed(5)
	var id := "town"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("map="):
			id = a.substr(4)
	map = GameMap.create(id)
	add_child(map)
	map.build(0)
	await ticks(3)
	# --- 玩家带包：队友跟着，由玩家决定打哪边 ---
	await fresh(0, 1)
	for c in g.chars:
		c.has_bomb = c == g.player
	g.brain[0].new_round()
	ok(g.brain[0].escort == g.player, "玩家带包时由玩家带队")
	await ticks(64 * 4)
	ok(said("你带包"), "开局说明 %s" % str(talk.map(func(x: Array) -> String: return x[1])))
	g.time_left = 0.0
	await ticks(4)
	var z := 1 if g.brain[0].site == 0 else 0        # 故意去和随机目标相反的一侧
	var r: Array = map.routes(z)[0]
	await walk(g.player, r[mini(2, r.size() - 2)], 6.0)
	var near := g.team_chars(0).filter(func(c: Character) -> bool: return c != g.player and c.global_position.distance_to(g.player.global_position) < 12.0).size()
	ok(near >= 3, "跟随人数 %d" % near)
	await walk(g.player, map.site_center(z), 16.0)
	ok(g.brain[0].site == z and g.brain[0].go and g.brain[0].plan.values().all(func(p: Dictionary) -> bool: return p.zone == z), "玩家走到哪边就打哪边")
	ok(said("进 %s 点" % "AB"[z]), "喊进点")
	# --- 玩家看见的敌人，队友也知道 ---
	var e: Character = g.team_chars(1)[0]
	var p := g.player
	p.cmd.yaw = p.yaw
	var ahead := p.global_position + p.aim_dir() * Vector3(1, 0, 1) * 3.0
	e.global_position = Vector3(ahead.x, p.global_position.y, ahead.z)
	g.brain[0].info.clear()
	for c in g.team_chars(0):
		if c != p:
			c.controller.on_spawn()
			c.controller.target = null
			c.blind_t = 3.0                         # 队友自己看不见
	await ticks(20)
	ok(g.brain[0].info.any(func(x: Dictionary) -> bool: return x.c == e) and g.spotted.get(e, 0.0) > g.clock, "玩家看见的敌人进入队伍情报")
	# --- 带包的人走一段后停下：队友等一会儿就自己先去 ---
	await fresh(0, 1)
	for c in g.chars:
		c.has_bomb = c == g.player
	g.brain[0].new_round()
	g.time_left = 0.0
	await ticks(4)
	await walk(g.player, map.routes(0)[0][0], 2.5)
	ok(g.brain[0].escort == g.player, "刚停下时还跟着")
	await ticks(64 * 18)
	ok(g.brain[0].escort == null and g.brain[0]._solo, "停久了队友先走")
	# --- 去一个包点的路上经过另一个包点附近：不会误会 ---
	for side in 2:
		for way: Array in map.routes(side):
			var nav := g.get_world_3d().navigation_map
			var at: Vector3 = map.spawns(0)[0]
			var wrong := false
			for q: Vector3 in way:
				for x in NavigationServer3D.map_get_path(nav, at, q, true):
					wrong = wrong or g.brain[0]._near_site(x, 1 - side)
				at = q
			ok(not wrong and g.brain[0]._near_site(map.site_center(side), side), "去 %s 点的路上不会被当成打 %s 点" % ["AB"[side], "BA"[side]])
	# --- 回防：先集合，再一起进，拆掉 ---
	for side in 2:
		await fresh(-1, 0, 4)
		g.time_left = 0.0
		await ticks(64 * 8)
		var t: Character = g.team_chars(0)[0]
		var spot: Vector3 = map.plant_spots(side)[0]
		t.global_position = spot + Vector3.UP * 0.05
		g.plant(t)
		t.global_position.y = -60.0
		var seen := {}
		var gather := 0
		while g.state == Game.State.LIVE and g.bomb.t > 0.2:
			await get_tree().physics_frame
			var ph: String = g.brain[1].phase
			if not seen.has(ph):
				seen[ph] = g.bomb.t
				if ph == "go":
					gather = g.team_chars(1).filter(func(c: Character) -> bool: return c.global_position.distance_to(g.brain[1].rally.get(c, spot)) < 6.0 or c.global_position.distance_to(spot) < 14.0).size()
		ok(seen.has("rally") and seen.has("go") and seen.rally > seen.go, "%s 点回防先集合再进 %s" % ["AB"[side], str(seen)])
		ok(gather >= 3, "进点时已到齐 %d / 4" % gather)
		ok(g.history.size() > 0 and g.history[0].reason == "defuse" and g.bomb.t > 1.0, "拆除成功，剩 %.1f 秒" % g.bomb.t)
	ok(said("掩护我") and said("我来拆"), "拆包时有沟通")
	# --- 人数差太多：保枪；有真人在场就打到底 ---
	for human in 2:
		await fresh(1 if human else -1, 0, 5)
		g.time_left = 0.0
		await ticks(64 * 6)
		var ct := g.team_chars(1)
		for c in ct.slice(2):
			c.alive = false
		for i in 2:
			ct[i].global_position = map.spawns(1)[i]
		var t: Character = g.team_chars(0)[0]
		t.global_position = map.plant_spots(0)[0]
		g.plant(t)
		t.global_position.y = -60.0
		await ticks(64 * 5)
		if human:
			ok(g.brain[1].phase != "save", "有真人时不丢下他")
		else:
			ok(g.brain[1].phase == "save" and said("保枪"), "2 打 5 保枪 %s %s" % [g.brain[1].phase, str(talk.slice(-4).map(func(x: Array) -> String: return x[1]))])
			await ticks(64 * 17)
			ok(g.team_chars(1).all(func(c: Character) -> bool: return c.global_position.distance_to(map.plant_spots(0)[0]) > 20.0), "保枪的人离开包点")
	# --- 进攻方守包：有人看住炸药包 ---
	await fresh(-1, 1, 5)
	g.time_left = 0.0
	await ticks(64)
	for side in 2:
		var t: Character = g.team_chars(0)[0]
		t.global_position = map.plant_spots(side)[0]
		g.plant(t)
		await ticks(40)
		var post: Dictionary = g.brain[0].post
		ok(post.size() == 5 and post.values().filter(func(s: Dictionary) -> bool: return s.bomb).size() >= 1, "%s 点守包站位 %d 人，看得见包 %d 人" % ["AB"[side], post.size(), post.values().filter(func(s: Dictionary) -> bool: return s.bomb).size()])
	print("squad: 失败 ", fails)
	get_tree().quit(1 if fails else 0)
