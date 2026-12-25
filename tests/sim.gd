extends Node
## 机器人整局模拟。用法：
##   godot --headless --fixed-fps 64 --path . res://tests/sim.tscn -- rounds=8 diff=1 seed=1
var game: Game
var rounds := 6
var diff := 1
var per := 5
var mapid := "town"
var t0 := 0
var idle := {}
var last := {}
var stuck_total := 0.0
var alive_total := 0.0
var round_len: Array = []
var _live_start := 0.0
var _last_state := -1
var verbose := false
var _fire_uid := 0
var _burned := 0

func _ready() -> void:
	var sd := 1
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		match kv[0]:
			"rounds": rounds = int(kv[1])
			"diff": diff = int(kv[1])
			"seed": sd = int(kv[1])
			"per": per = int(kv[1])
			"map": mapid = kv[1]
			"verbose": verbose = true
	seed(sd)
	t0 = Time.get_ticks_msec()
	var map := GameMap.create(mapid)
	add_child(map)
	map.build(0)
	game = Game.new()
	add_child(game)
	game.setup(map)
	print("map %d ms" % (Time.get_ticks_msec() - t0))
	game.banner.connect(func(t: String, s: String, _tm: int) -> void: print("R%d %s | %s | %.0fs | %s" % [game.round_no, t, s, game.clock - _live_start, str(game.score)]))
	game.killed.connect(_log_kill)
	game.bomb_event.connect(func(k: String) -> void:
		if k == "planted":
			print("PLANT,%d,%.0f,%d,%d" % [game.bomb.site, game.clock - _live_start, game.alive_count(0), game.alive_count(1)]))
	game.damaged.connect(func(v: Character, _a: Character, n: int, _h: bool) -> void:
		if not game.fires.is_empty() and game._burn.has(v) and n <= Game.FIRE_DMG:
			_burned += n)
	if verbose:
		game.killed.connect(func(i: Dictionary) -> void: print("   %.0f %s -> %s [%s]%s" % [game.clock - _live_start, i.attacker.display_name if i.attacker else "-", i.victim.display_name, i.weapon, " HS" if i.head else ""]))
		game.radio.connect(func(c: Character, t: String) -> void: print("   %.1f 〔%s %s〕%s" % [game.clock - _live_start, ["T", "CT"][c.team], c.display_name, t]))
		game.bomb_event.connect(func(k: String) -> void: print("   %.0f bomb %s" % [game.clock - _live_start, k]))
	await get_tree().physics_frame
	await get_tree().physics_frame
	game.start_match(0, per, diff, false)

## 每个击杀输出一行 CSV，供 tests/kills.py 汇总
func _log_kill(i: Dictionary) -> void:
	var a: Character = i.attacker
	var v: Character = i.victim
	if a == null:
		return
	var va := Vector2(a.velocity.x, a.velocity.z).length()
	var vv: Vector2 = Vector2(v.get_meta("lastv", Vector3.ZERO).x, v.get_meta("lastv", Vector3.ZERO).z)
	for x: Array in [[a, 1], [v, 0]]:           # 防守方守位的好坏
		var b: Character = x[0]
		var sp: Dictionary = game.brain[1].plan.get(b, {}).get("spot", {})
		if b.team == 1 and game.bomb.get("state", "") != "planted" and not sp.is_empty() and sp.pos.distance_to(b.global_position) < 1.5:
			for z in 3:
				for k in game.map.hold_spots(z).size():
					if game.map.hold_spots(z)[k].pos.distance_to(sp.pos) < 0.1:
						print("SPOT,%d,%d,%d" % [z, k, x[1]])
	var near := 0
	for c in game.team_chars(a.team):
		if c.global_position.distance_to(v.global_position) < 35.0 and game._clear(c.eye(), v.global_position + Vector3.UP * 1.3):
			near += 1
	var saw: bool = v.controller.target != null
	print("KILL,%d,%.0f,%s,%s,%.0f,%.1f,%.1f,%d,%s,%s,%s" % [a.team, game.clock - _live_start, game.map.area_name(a.global_position), game.map.area_name(v.global_position), a.global_position.distance_to(v.global_position), va, vv.length(), near, saw, game.bomb.get("state", "-"), i.weapon])

func _physics_process(dt: float) -> void:
	if game == null:
		return
	if game.state == Game.State.LIVE and _last_state != Game.State.LIVE:
		_live_start = game.clock
	_last_state = game.state
	for f: Dictionary in game.fires:
		if f.uid > _fire_uid:
			_fire_uid = f.uid
			print("FIRE,%s,%.0f,%s,%d" % [f.id, game.clock - _live_start, game.map.area_name(f.pos), f.pts.size()])
	if game.state == Game.State.LIVE:
		for c in game.chars:
			if c.alive:
				c.set_meta("lastv", c.velocity)
				alive_total += dt
				if c.global_position.y < -2.0:
					print("!! 掉出地图 ", c.display_name, c.global_position)
					c.global_position = game.map.spawns(c.team)[0]
				var want := c.cmd.move.length() > 0.3 and c.controller.target == null
				var key: Vector3 = last.get(c, Vector3.INF)
				idle[c] = idle.get(c, 0.0) + dt
				if idle[c] > 1.0:
					if want and key != Vector3.INF and key.distance_to(c.global_position) < 0.4:
						stuck_total += 1.0
						if verbose:
							print("   stuck ", c.display_name, c.global_position, " goal ", c.controller.goal)
					last[c] = c.global_position
					idle[c] = 0.0
	if game.history.size() >= rounds or game.state == Game.State.OVER:
		var win := [0, 0]
		var why := {}
		for h: Dictionary in game.history:
			win[h.team] += 1
			why[h.reason] = why.get(h.reason, 0) + 1
		print("== rounds %d  T/CT胜 %s  原因 %s" % [game.history.size(), str(win), str(why)])
		print("== stats ", game.stats, "  命中率 %.1f%%  爆头率 %.1f%%" % [100.0 * game.stats.hits / maxf(1, game.stats.shots), 100.0 * game.stats.heads / maxf(1, game.stats.hits)])
		print("== 卡住占比 %.2f%%" % (100.0 * stuck_total / maxf(1.0, alive_total)))
		print("烧伤 %d" % _burned)
		for c in game.chars:
			print("  %s %s K%d D%d A%d $%d" % [["T", "CT"][c.team], c.display_name, c.kills, c.deaths, c.assists, c.money])
		print("== wall %.1fs" % ((Time.get_ticks_msec() - t0) / 1000.0))
		get_tree().quit()
		game = null
