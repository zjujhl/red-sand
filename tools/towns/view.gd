extends Node3D
## 给几座镇子拍照：人眼高度几张、屋里一张、俯视一张
##   godot --path . res://tools/towns/view.tscn -- out=目录 ids=g1-258-sand,g1-30-sand [n=3] [top] [hall] [mark] [foes] [gap]
## mark 是从街上看地标，foes 在 40 米处站两个人看和墙分不分得开，gap 是能炸开的墙：炸前、炸后
var cam := Camera3D.new()


func _ready() -> void:
	var a := {}
	for x in OS.get_cmdline_user_args():
		var kv := x.split("=")
		a[kv[0]] = kv[1] if kv.size() > 1 else "1"
	add_child(cam)
	cam.far = 900
	cam.make_current()
	for id: String in a.ids.split(","):
		var m := GameMap.create(id)
		add_child(m)
		m.build(2)
		var t := Time.get_ticks_msec()
		await GiLive.bake(m, self, 2)
		print("算光 ", Time.get_ticks_msec() - t, " 毫秒")
		print(id, " ", Towns.title(id), " ", Towns.note(id))
		cam.projection = Camera3D.PROJECTION_PERSPECTIVE
		cam.fov = 75
		var l := _spots(m)
		for i in mini(int(a.get("n", "3")), l.size()):
			await _shot(l[i][0], l[i][1], "%s/%s_%d.png" % [a.out, id, i])
		if a.has("hall") and not m.plan.halls.is_empty():
			var h: Array = m.plan.halls[0]
			await _shot(Vector3(h[0] * 2 + 0.6, 1.65, h[1] * 2 + 0.6), Vector3((h[0] + h[2]) * 2, 1.0, (h[1] + h[3]) * 2), "%s/%s_hall.png" % [a.out, id])
		if a.has("mark") and m.plan.tower:
			var q: Array = m.plan.tower
			var o := Vector3(q[0] * 2 + q[2], 13.0, q[1] * 2 + q[3])
			var best := Vector3.ZERO
			for z in m.gh:
				for x in m.gw:
					var p := Vector3(x * 2 + 1, 1.65, z * 2 + 1)
					if m.is_floor(x, z) and not m.is_roofed(x, z) and m.floor_height(p) < 0.1 and absf(p.distance_to(o) - 30.0) < absf(best.distance_to(o) - 30.0):
						var h := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p, p.move_toward(o, p.distance_to(o) - 7.0), 1))
						if h.is_empty():
							best = p
			await _shot(best, Vector3(o.x, 6.5, o.z), "%s/%s_mark.png" % [a.out, id])
		if a.has("foes"):
			await _foes(m, "%s/%s" % [a.out, id])
		if a.has("gap"):
			var b: Dictionary = m.breaches[0]
			var o: Vector3 = b.pos
			var n: Vector3 = b.normal
			if get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(o - n + Vector3.UP * 1.6, o - n * 6.0 + Vector3.UP * 1.6, 1)).is_empty():
				n = -n
			var eye := o + n * 5.0 + n.cross(Vector3.UP) * 0.8 + Vector3.UP * 1.65
			await _shot(eye, o + Vector3.UP * 1.4, "%s/%s_gap0.png" % [a.out, id])
			b.node.blow(o + n)
			for at: float in [0.35, 9.0]:
				b.node._mat.set_shader_parameter("t", at)
				b.node.set_process(false)
				await _shot(eye, o + Vector3.UP * 1.4, "%s/%s_gap%s.png" % [a.out, id, "1" if at < 1.0 else "2"])
		if a.has("top"):
			m.show_all()
			m.environment.fog_enabled = false
			m.environment.volumetric_fog_enabled = false
			m.sun.directional_shadow_max_distance = 250
			cam.projection = Camera3D.PROJECTION_ORTHOGONAL
			cam.size = m.gh * 2 + 4
			await _shot(Vector3(m.gw, 90, m.gh + 36), Vector3(m.gw, 0, m.gh), "%s/%s_top.png" % [a.out, id])
		m.free()
	get_tree().quit()


## 站在几处要紧的地方，朝看得最远的方向
func _spots(m: GameMap) -> Array:
	var out := []
	for p: Vector3 in [m.starts()[0], m.hold_spots(2)[0].pos, m.hold_spots(0)[1].pos, m.hold_spots(1)[1].pos, m.starts()[1], m.hold_spots(2)[5].pos]:
		var eye := p + Vector3.UP * 1.65
		var best := eye + Vector3.FORWARD
		var far := 0.0
		for k in 24:
			var d := Vector3(cos(k * TAU / 24), 0, sin(k * TAU / 24))
			var n := 0.0
			for s: float in [-0.35, 0.0, 0.35]:
				var h := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(eye, eye + d.rotated(Vector3.UP, s) * 40.0, 1))
				n += 40.0 if h.is_empty() else eye.distance_to(h.position)
			if n > far:
				far = n
				best = eye + d * 20.0 - Vector3.UP * 0.6
		out.append([eye, best])
	return out


## 找一条四十米上下的直街，尽头站一个蓝衣队员、一个土黄衣敌人
func _foes(m: GameMap, f: String) -> void:
	var best := [0.0]
	for z in m.gh:
		for x in m.gw:
			var p := Vector3(x * 2 + 1, 1.65, z * 2 + 1)
			if not m.is_floor(x, z) or m.is_roofed(x, z) or m.floor_height(p) > 0.1:
				continue
			for k in 16:
				var d := Vector3(cos(k * TAU / 16), 0, sin(k * TAU / 16))
				var n := 41.0
				for q: Vector3 in [Vector3.ZERO, d.cross(Vector3.UP), d.cross(Vector3.DOWN)]:       # 三条线都要贴地通到头
					q += p - Vector3.UP * 1.2
					var h := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(q, q + d * 42.0, 1))
					if not h.is_empty():
						n = minf(n, q.distance_to(h.position) - 1.0)
				if n > best[0]:
					best = [n, p, d]
	var two := []
	for i in 2:
		var c := CharacterModel.new()
		add_child(c)
		c.build(i, 0)
		c.set_weapon("k47")
		c.position = best[1] + best[2] * (best[0] - 1.0) + best[2].cross(Vector3.UP) * (i - 0.5) * 1.6 - Vector3.UP * 1.65
		c.rotation.y = atan2(best[2].x, best[2].z)
		two.append(c)
	print("两人在 %.0f 米外" % (best[0] - 1.0))
	await _shot(best[1], best[1] + best[2] * 20.0, f + "_foes.png")
	cam.fov = 18
	await _shot(best[1], best[1] + best[2] * 20.0, f + "_foes_near.png")
	cam.fov = 75
	for c: Node in two:
		c.free()


func _shot(p: Vector3, look: Vector3, f: String) -> void:
	cam.position = p
	cam.look_at(look)
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(f)
