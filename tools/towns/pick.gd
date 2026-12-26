extends Node3D
## 离线挑合格的种子。只看格子（快，先筛一遍）：
##   godot --headless --path . res://tools/towns/pick.tscn -- from=1 to=20000 out=/tmp/a.txt
## 把筛过的搭起来，用物理和寻路再核对一遍（慢，每座一两秒），合格的写进名单：
##   … -- check=/tmp/a.txt out=/tmp/b.txt
## 全套见 pick.sh。画成文字看布局：… -- show=种子
const MOST := 1220000        # 三角面最多是赤砂小镇（94 万）的 1.3 倍
var a := {}


func _ready() -> void:
	for x in OS.get_cmdline_user_args():
		var kv := x.split("=")
		a[kv[0]] = kv[1] if kv.size() > 1 else "1"
	if a.has("show"):
		show_town(int(a.show))
	elif a.has("check"):
		await check()
	else:
		scan()
	get_tree().quit()


func scan() -> void:
	var tally := {}
	var good := PackedStringArray()
	for s in range(int(a.from), int(a.to)):
		var p := TownPlan.new()
		var why := p.build(s, true)
		tally[why] = tally.get(why, 0) + 1
		if why == "":
			good.append(str(s))
	print(tally)
	if a.has("out"):
		FileAccess.open(a.out, FileAccess.WRITE).store_string("\n".join(good))
	else:
		print(" ".join(good))


func show_town(s: int) -> void:
	var p := TownPlan.new()
	var t := Time.get_ticks_usec()
	print("种子 %d：%s，%d 微秒" % [s, p.build(s), Time.get_ticks_usec() - t])
	var g := []
	for z in p.gh * 2:
		var row := []
		row.resize(p.gw * 2)
		row.fill("#")
		g.append(row)
	var put := func(r: Array, k: int, ch: String) -> void:
		for z in range(r[1] * k, (r[1] + r[3]) * k):
			for x in range(r[0] * k, (r[0] + r[2]) * k):
				g[z][x] = ch
	for r: Array in p.carve:
		put.call(r, 2, " ")
	for r: Array in p.carve:
		if r[4]:
			put.call(r, 2, ".")
	for r: Array in p.platforms:
		put.call(r, 2, "%d" % int(r[4]) if r[4] > 2 else "'")
	for r: Array in p.ramps:
		put.call(r, 2, "^>v<"[r[4]])
	for r: Array in p.fill:
		put.call(r, 2, "#")
	if p.tower:
		put.call(p.tower, 2, "M")
	for b: Array in p.breaches:
		put.call([b[0], b[1], 1, 1], 2, "X")
	for c: Array in p.covers:
		put.call([c[1], c[2], c[3], c[4]], 1, c[0].left(1))
	for i in 3:
		for h: Array in p.hold_pts[i]:
			g[int(h[1] * 2)][int(h[0] * 2)] = "ABC"[i]
	for q: Array in p.starts:
		g[int(q[1] * 2)][int(q[0] * 2)] = "@"
	for row: Array in g:
		print("".join(row))
	print(TownPlan.STYLES[p.style], " 转", p.turn, " ", p.info, " 守位 ", p.hold_pts.map(func(l: Array) -> int: return l.size()), " 破墙 ", p.breaches, " 指纹 ", p.stamp())
	print(p.yards.map(func(y: Array) -> String: return y[4]), p.halls)


## 搭出来的镇子有没有毛病，空串为没有
static func fault(m: GameMap) -> String:
	var sp := m.get_world_3d().direct_space_state
	var nav := m.get_world_3d().navigation_map
	var see := func(p: Vector3, q: Vector3) -> bool:
		return sp.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 1.6, q + Vector3.UP * 1.5, 1)).is_empty()
	var way := func(p: Vector3, q: Vector3) -> float:
		var l := NavigationServer3D.map_get_path(nav, p, q, true)
		if l.is_empty() or l[-1].distance_to(q) > 1.0 or l[0].distance_to(p) > 1.0:
			return INF
		var d := 0.0
		for i in l.size() - 1:
			d += l[i].distance_to(l[i + 1])
		return d
	var from := m.starts()
	var posts: Array = (m.hold_spots(0) + m.hold_spots(1) + m.hold_spots(2)).map(func(h: Dictionary) -> Vector3: return h.pos)
	for p in from:
		if posts.any(func(q: Vector3) -> bool: return q.distance_to(p) < 20.0 or q.distance_to(p) < 95.0 and see.call(p, q)):
			return "出发点被看见"
		if minf(way.call(p, m.site_center(0)), way.call(p, m.site_center(1))) < 26.0:
			return "出发点离包点近"
		if way.call(from[0], p) == INF or p != from[0] and way.call(from[0], p) < 25.0:
			return "出发点挤在一起"
	for q: Vector3 in posts + m.plant_spots(0) + m.plant_spots(1) + m.spawns(1).slice(0, 5):
		if way.call(from[0], q) == INF:
			print("  走不到 %s，高 %.1f" % [q, m.floor_height(q)])
			return "有守位走不到"
		if absf(NavigationServer3D.map_get_closest_point(nav, q).y - q.y) > 0.4:
			return "守位悬空"
	for i in 2:                                  # 每个包点边上都有一处值得炸的墙
		var c := m.site_center(i)
		if not m.breaches.any(func(b: Dictionary) -> bool:
				return b.pos.distance_to(c) <= 16.0 and absf(way.call(b.pos + b.normal * 1.5, c) - way.call(b.pos - b.normal * 1.5, c)) - 3.0 >= 15.0):
			return "破墙省不了路"
	return ""


## 整张图有多少三角面
func _tris(m: GameMap) -> int:
	var n := 0
	for q: Node in m.find_children("*", "GeometryInstance3D", true, false):
		var mesh: Mesh = q.mesh if q is MeshInstance3D else (q.multimesh.mesh if q is MultiMeshInstance3D and q.multimesh else null)
		for i in (mesh.get_surface_count() if mesh else 0):
			var l := mesh.surface_get_arrays(i)
			n += (l[Mesh.ARRAY_INDEX].size() if l[Mesh.ARRAY_INDEX] else l[Mesh.ARRAY_VERTEX].size()) / 3 * (q.multimesh.instance_count if q is MultiMeshInstance3D else 1)
	return n


func check() -> void:
	var tally := {}
	var good := PackedStringArray()
	for s: String in FileAccess.get_file_as_string(a.check).split("\n", false):
		var why := ""
		for look: String in Towns.LOOKS:          # 两种外观的掩体、陈设不一样，都要走得通
			var m: GameMap = (load(Towns.LOOKS[look].script) as GDScript).new(Towns.make(int(s), look))      # 还不在名单里，GameMap.create 不认
			add_child(m)
			m.build(0)
			await get_tree().physics_frame
			await get_tree().physics_frame
			why = fault(m)
			if why == "" and _tris(m) > MOST:
				why = "三角面太多"
			m.free()
			if why != "":
				why = look + " " + why
				break
		tally[why] = tally.get(why, 0) + 1
		if why == "":
			good.append(s)
		else:
			print(s, " ", why)
	print(tally)
	FileAccess.open(a.out, FileAccess.WRITE).store_string("\n".join(good) + "\n")
