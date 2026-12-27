extends Node3D
## 精彩回放：录下来的能原样重放，镜头不进墙、不隔着墙拍。
## godot --headless --fixed-fps 64 --path . res://tests/replay.tscn -- [map=port] [exp] [town] [secs=60] [seed=1]
var fails := 0
var a := {}

func ok(c: bool, w: String) -> void:
	print(("ok   " if c else "FAIL ") + w)
	fails += int(not c)

func _ready() -> void:
	for x in OS.get_cmdline_user_args():
		var kv := x.split("=")
		a[kv[0]] = kv[1] if kv.size() > 1 else "1"
	seed(int(a.get("seed", "3")))
	var run: Expedition
	var id: String = a.get("map", "town")
	if a.has("town"):
		run = Expedition.night("town")
		id = run.map_id()
	elif a.has("exp"):
		run = Expedition.new(id)
		run.now = {kind = a.get("kind", "raid"), map = id, intel = "", gifts = ["perk"]}
	var m := GameMap.create(id)
	add_child(m)
	m.build(0)
	for i in 3:
		await get_tree().physics_frame
	var g: Game = ExpGame.new() if run else Game.new()
	add_child(g)
	g.setup(m)
	g.map_id = id
	var h := NetHost.new()
	h.game = g
	Net.host = h
	if run:
		(g as ExpGame).start_run(run, false)
	else:
		g.start_match(0, 5, 1, false)
	h.rec = Recorder.new(h)
	g.add_child(h)
	if a.has("late"):                                     # 深夜，全镇停电
		g.nt._base = 200.0
		g.nt._done("power", g.player)
	var clips := []
	var kills := []
	var truth := {}
	var cost := 0
	g.killed.connect(func(i: Dictionary) -> void: kills.append([Net.tick, i.attacker.cid if i.attacker else -1, i.victim.cid]))
	for n in 64 * int(a.get("secs", "60")):
		await get_tree().physics_frame
		truth[Net.tick] = g.chars.map(func(c: Character) -> Vector3: return c.global_position if c.alive else Vector3.INF)
		if not h.rec.best.is_empty():                     # 每一击都存下来，拿来查镜头
			clips.append(h.rec.best.clip)
			h.rec.best = {}
		if g.state == Game.State.OVER:
			break
	var spent := [0, 0]
	for i in 20:
		var t0 := Time.get_ticks_usec()
		h.full_state(0)
		spent[0] = maxi(spent[0], Time.get_ticks_usec() - t0)
		t0 = Time.get_ticks_usec()
		h._encode_chars()
		spent[1] = maxi(spent[1], Time.get_ticks_usec() - t0)
	ok(spent[0] < 8000 and spent[1] < 2000, "录像开销：每 3 秒一次 %.1f 毫秒，每 4 帧一次 %.2f 毫秒，%d 人" % [spent[0] / 1000.0, spent[1] / 1000.0, g.chars.size()])
	var bytes := clips.map(func(c: Dictionary) -> int: return Recorder.pack(c).size())
	ok(clips.size() >= 3, "%s 录到 %d 段，每段 %s KB" % [id, clips.size(), str(bytes.map(func(b: int) -> int: return b / 1024))])
	var back := Recorder.unpack(Recorder.pack(clips[0]))
	ok(var_to_bytes(back) == var_to_bytes(clips[0]) and Recorder.unpack(PackedByteArray([1, 2, 3])).is_empty() and Recorder.unpack(Recorder.pack({v = 99})).is_empty(), "打包再拆开一样，坏的和别的版本的不认")
	if a.has("save"):                                     # 存下来给 shots.gd 的 replay 场景看
		for i in mini(clips.size(), 6):
			FileAccess.open("%s_%d.clip" % [a.save, i], FileAccess.WRITE).store_buffer(Recorder.pack(clips[-1 - i]))
	Net.host = null
	g.free()
	var in_wall := 0
	var blind := 0
	var frames := 0
	var cut := 0
	var hid := 0
	var shake := 0
	var used := clips.slice(0, int(a.get("n", "25")))
	for c: Dictionary in used:
		var t0 := Time.get_ticks_usec()
		var r := Replay.new()
		add_child(r)
		r.setup(m)
		r.map_id = id
		var seen := []
		r.killed.connect(func(i: Dictionary) -> void: seen.append([i.attacker.cid if i.attacker else -1, i.victim.cid]))
		r.play(c)
		seen.clear()
		var p := ReplayCam.new(get_world_3d(), c, r._snaps)
		cost = maxi(cost, Time.get_ticks_usec() - t0)
		cut += int(p.fixed != Vector3.INF)
		var far := 0.0
		var was := Vector3.INF
		var turn := Vector3.ZERO
		while not r.done:
			await get_tree().physics_frame
			var s := p.shot(r.view)
			frames += 1
			p._shape.radius = 0.15
			in_wall += int(not p.free_at(s[0]))
			p._shape.radius = ReplayCam.BODY
			var fix := p.cutting(r.view)
			var eye := p.head(c.who if fix and r.view < c.at else c.by, r.view)
			if fix and r.view >= c.at:
				eye = p.pos(c.who, r.view) + Vector3.UP * 0.35
			if (fix and r.view < c.at + ReplayCam.STAY or not fix and p.alive(c.by, r.view)) and not p.clear(s[0], eye):
				blind += 1
			hid += int(s[2])
			var dir: Vector3 = (s[1] - s[0]).normalized()
			if was != Vector3.INF and not (fix and r.view < c.at - ReplayCam.CUT + 2.0):      # 除了切镜头，不许猛跳
				shake += int(was.distance_to(s[0]) > 0.45 or turn.angle_to(dir) > 0.2)
			was = s[0]
			turn = dir
			var want: Array = truth.get(int(r.view), [])
			for i in mini(want.size(), r.chars.size()):
				if want[i] != Vector3.INF and r.chars[i].alive:
					far = maxf(far, minf(want[i].distance_to(r.chars[i].global_position), 9.0) if want[i].distance_to(r.chars[i].global_position) < 3.0 else 0.0)
		var need := kills.filter(func(q: Array) -> bool: return q[0] > c.from and q[0] <= c.to).map(func(q: Array) -> Array: return q.slice(1))
		ok(seen == need and far < 0.6, "%s 击倒 %s %s：%d 次击倒对得上，位置最多差 %.2f 米%s" % [c.name, c.loser, str(c.tags), seen.size(), far, "" if seen == need else " " + str([seen, need])])
		r.free()
	ok(in_wall == 0, "镜头进墙 %d / %d 帧" % [in_wall, frames])
	ok(blind <= frames * 0.004, "隔着墙拍 %d / %d 帧" % [blind, frames])
	ok(shake <= frames * 0.004, "猛跳 %d 帧" % shake)
	ok(cut >= used.size() * 0.7, "%d / %d 段找到了切过去的机位；贴着后脑勺 %d 帧；准备最多 %d 毫秒" % [cut, used.size(), hid, cost / 1000])
	print("replay: 失败 ", fails)
	get_tree().quit(1 if fails else 0)
