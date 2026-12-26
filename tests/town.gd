extends Node
## 新镇子：布局每台机器都一样、搭出来没毛病、墙能炸开。
##   godot --headless --fixed-fps 64 --path . res://tests/town.tscn -- [part=plan|build|wall] [n=抽几座]
var fails := 0
var a := {}


func ok(c: bool, w: String) -> void:
	print(("ok   " if c else "FAIL ") + w)
	fails += int(not c)


func _ready() -> void:
	for x in OS.get_cmdline_user_args():
		var kv := x.split("=")
		a[kv[0]] = kv[1] if kv.size() > 1 else "1"
	for p: String in ([a.part] if a.has("part") else ["plan", "build", "wall"]):
		await call(p)
	print("town: 失败 ", fails)
	get_tree().quit(int(fails > 0))


## 整张名单的布局合成一个指纹：换了机器、引擎或者不小心改了算法都会变
func plan() -> void:
	var h := 0
	var slow := 0
	var bad := []
	var t0 := Time.get_ticks_msec()
	for s: int in Seeds.LIST:
		var p := TownPlan.new()
		var t := Time.get_ticks_usec()
		if p.build(s) != "" or p.starts.size() < 2 or p.breaches.is_empty() or p.hold_pts.any(func(l: Array) -> bool: return l.size() < 20):
			bad.append(s)
		slow = maxi(slow, Time.get_ticks_usec() - t)
		h = (h * 31 + p.stamp()) & 0x7fffffff
	ok(bad.is_empty(), "%d 座镇子都排得出来，出发点至少两处，每区守位至少 20 %s" % [Seeds.LIST.size(), bad])
	ok(h == Seeds.STAMP, "布局指纹 %d，应为 %d" % [h, Seeds.STAMP])
	print("     平均 %.0f 毫秒，最慢 %.0f 毫秒" % [float(Time.get_ticks_msec() - t0) / Seeds.LIST.size(), slow / 1000.0])
	for look: String in Towns.LOOKS:
		var names := {}
		var kinds := {}
		for s: int in Seeds.LIST:
			var id := Towns.make(s, look)
			names[Towns.title(id)] = 1
			kinds[Towns.note(id)] = 1
		ok(names.size() == Seeds.LIST.size(), "%s：%d 个镇名不重样，%d 种样子" % [look, names.size(), kinds.size()])
	ok(not Towns.is_town("g1-1-sand") and not Towns.is_town("g1-030-sand") and not Towns.is_town("g1-30-moon") and not Towns.is_town("town"), "不认识的编号不收")
	ok(Towns.known("port") and Towns.known(Towns.make(Seeds.LIST[0], "snow")), "认识的编号都收")


func _town(id: String) -> GameMap:
	var m := GameMap.create(id)
	add_child(m)
	m.build(0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	return m


## 抽几座搭起来，用物理和寻路核对：出发点没人看见、守位都走得到
func build() -> void:
	var looks: Array = Towns.LOOKS.keys()
	var n := int(a.get("n", "8"))
	for i in n:
		var id := Towns.make(Seeds.LIST[(i * 97 + 5) % Seeds.LIST.size()], looks[i % looks.size()])
		var m := await _town(id)
		var why: String = load("res://tools/towns/pick.gd").fault(m)
		ok(why == "", "%s %s %s" % [id, Towns.title(id), why])
		m.free()


## 能炸开的墙：没炸时挡路挡视线，炸开后少绕路，换一局又补上
func wall() -> void:
	for i in 4:
		var id := Towns.make(Seeds.LIST[(i * 31 + 3) % Seeds.LIST.size()], Towns.LOOKS.keys()[i % 2])
		var m := await _town(id)
		var g := Game.new()
		add_child(g)
		g.setup(m)
		for k in m.breaches.size():
			var b: Dictionary = m.breaches[k]
			var p: Vector3 = b.pos + b.normal * 1.8
			var q: Vector3 = b.pos - b.normal * 1.8
			var before := _walk(m, p, q)
			ok(before > b.saves - 4.0 and _blocked(m, p, q), "%s 第 %d 处：绕路 %.0f 米（记的是 %d），看不穿" % [id, k, before, b.saves])
			g.breach_near(p + Vector3.UP * 0.2, 1.0)
			ok(not b.open, "离得远炸不开")
			g.breach_near(p + Vector3.UP * 0.2, 3.5)
			await get_tree().physics_frame
			await get_tree().physics_frame
			ok(b.open and _walk(m, p, q) < 6.0 and not _blocked(m, p, q), "炸开后走 %.1f 米就到" % _walk(m, p, q))
		g.free()
		g = Game.new()
		add_child(g)
		g.setup(m)
		await get_tree().physics_frame
		await get_tree().physics_frame
		var b: Dictionary = m.breaches[0]
		ok(not b.open and _blocked(m, b.pos + b.normal, b.pos - b.normal) and _walk(m, b.pos + b.normal * 1.8, b.pos - b.normal * 1.8) > 12.0, "再开一局又是好墙")
		g.free()
		m.free()


func _blocked(m: GameMap, p: Vector3, q: Vector3) -> bool:
	return not m.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 1.5, q + Vector3.UP * 1.5, 1)).is_empty()


func _walk(m: GameMap, p: Vector3, q: Vector3) -> float:
	var l := NavigationServer3D.map_get_path(m.get_world_3d().navigation_map, p, q, true)
	var d := 0.0
	for i in l.size() - 1:
		d += l[i].distance_to(l[i + 1])
	return d if not l.is_empty() and l[-1].distance_to(q) < 1.0 else INF
