extends Node3D
## 倒地检查：三张地图上专挑墙边、台阶、箱子边沿倒下，看有没有卡进墙、悬空、离开原位太远。 -- n=300 map=town v
## 加 shots=目录 时改为拍照，每张图 12 具，要开窗口跑
const TOL := 0.045        # 骨头点陷进实体的容许深度
class Doll extends Character:
	func _ready() -> void: pass
	func _physics_process(_d: float) -> void: pass

func _ready() -> void:
	var n := 300
	var maps := ["town", "port", "frost"]
	var verbose := false
	var shots := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("n="): n = int(a.substr(2))
		if a.begins_with("map="): maps = [a.substr(4)]
		if a == "v": verbose = true
		if a.begins_with("shots="): shots = a.substr(6); n = 12
	var bad := 0; var brief := 0; var total := 0
	for id: String in maps:
		seed(7)
		var map := GameMap.create(id)
		add_child(map)
		map.build(0)
		for i in 3: await get_tree().physics_frame
		var sp := get_world_3d().direct_space_state
		var cap := CapsuleShape3D.new(); cap.radius = 0.32; cap.height = 1.7
		var sq := PhysicsShapeQueryParameters3D.new(); sq.shape = cap; sq.collision_mask = 1
		var sz := map.size_m()
		var sheet := Image.create(2000, 1125, false, Image.FORMAT_RGB8)
		var cam := Camera3D.new(); cam.fov = 50; cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF; add_child(cam)
		if shots != "": cam.current = true; seed(31)
		var m := CharacterModel.new(); add_child(m); m.build(0, 0); m.set_weapon("k47")
		var c := Doll.new(); c.cur = "k47"; c.on_ground = true; c.weapons = [Weapons.Inst.new("k47"), null, null]
		var tally := {}; var kinds := {}; var worst := {wall = 0.0, high = 0.0, low = 0.0, away = 0.0}
		var t_die := 0; var t_step := 0; var steps := 0; var most := 0; var done := 0; var tries := 0; var rays := 0
		while done < n and tries < n * 400:
			tries += 1
			var p := Vector3(randf() * sz.x, 0, randf() * sz.y)
			if not map.is_floor(int(p.x / GameMap.CELL), int(p.z / GameMap.CELL)): continue
			var h := sp.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * (map.floor_height(p) + [0.5, 1.6, 2.4].pick_random()), p + Vector3.DOWN, 1))
			if h.is_empty() or h.normal.y < 0.6: continue
			p = h.position
			sq.transform = Transform3D(Basis.IDENTITY, p + Vector3.UP * 0.95)
			if not sp.intersect_shape(sq, 1).is_empty(): continue
			# 三分之二挑在墙边或高低不平处
			var wall := false; var edge := false
			for k in 8:
				var d := Vector3.RIGHT.rotated(Vector3.UP, k * TAU / 8)
				wall = wall or not sp.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.5, p + Vector3.UP * 0.5 + d * 0.8, 1)).is_empty()
				var q := sp.intersect_ray(PhysicsRayQueryParameters3D.create(p + d * 0.6 + Vector3.UP * 0.5, p + d * 0.6 + Vector3.DOWN * 3, 1))
				edge = edge or q.is_empty() or absf(q.position.y - p.y) > 0.1
			if done % 3 > 0 and not (wall if done % 3 == 1 else edge): continue
			done += 1
			m.revive()
			m.position = p
			var yaw := randf() * TAU
			m.rotation = Vector3(0, yaw, 0)
			c.crouch = float(randf() < 0.25)
			c.velocity = Vector3.ZERO if randf() < 0.6 else Vector3(0, 0, -5.2).rotated(Vector3.UP, yaw)
			for k in 6: m.animate(c, 0.0156)
			var t0 := Time.get_ticks_usec()
			m.die(Vector3(0, 0, 1).rotated(Vector3.UP, randf() * TAU), yaw, [0, 1, 1, 2, 3].pick_random(), "he" if randf() < 0.15 else "k47", c.velocity)
			var dt := Time.get_ticks_usec() - t0
			t_die += dt; most = maxi(most, dt); rays += m._fall.rays
			var why := ""
			var xf := m.global_transform * m._body.transform
			for k in 100:
				t0 = Time.get_ticks_usec()
				m.animate_dead(k / 64.0)
				t_step += Time.get_ticks_usec() - t0
				steps += 1
				if not m.rig.pose[m.rig.ix["head"]].is_finite() or not m.rig.pose[m.rig.ix["hand_l"]].is_finite(): why = "NaN"
				if k % 8 == 0 and k > 24 or k == 99:
					for b: String in ["pelvis", "spine_03", "head", "hand_r", "hand_l", "lowerarm_r", "lowerarm_l", "calf_r", "calf_l", "foot_r", "foot_l"]:
						var o := xf * m.rig.pose[m.rig.ix[b]].origin
						var dp := _depth(sp, p, o)
						if dp > TOL + (0.05 if k < 99 else 0.0) and k == 99 or dp > 0.16:
							why = "%s 陷入 %.2f (%d)" % [b, dp, k]
						if k == 99: worst.wall = maxf(worst.wall, dp)
			var hip := xf * m.rig.pose[m.rig.ix["pelvis"]].origin
			var chest := xf * m.rig.pose[m.rig.ix["spine_03"]].origin
			var away := Vector2(hip.x - p.x, hip.z - p.z).length()
			worst.away = maxf(worst.away, away)
			if away > 0.5: why = "离开 %.2f" % away
			var up := 9.0
			for o: Vector3 in [hip, chest]:
				for s: Vector3 in [Vector3.ZERO, Vector3(0.12, 0, 0), Vector3(-0.12, 0, 0), Vector3(0, 0, 0.12), Vector3(0, 0, -0.12)]:
					var g := sp.intersect_ray(PhysicsRayQueryParameters3D.create(o + s, o + s + Vector3.DOWN * 4, 1))
					if not g.is_empty(): up = minf(up, o.y - g.position.y)
			worst.high = maxf(worst.high, up)
			if up > 0.32: why = "悬空 %.2f" % up
			var kind := ["BACK", "DROP", "FOLD", "TRIP", "BLAST", "SLUMP"][[DeathAnim.BACK, DeathAnim.DROP, DeathAnim.FOLD, DeathAnim.TRIP, DeathAnim.BLAST, DeathAnim.SLUMP].find(m._fall.table)] as String
			kinds[kind] = kinds.get(kind, 0) + 1
			if shots != "":
				var best := hip + Vector3(1.6, 1.9, 1.6); var far := 0.0        # 挑一个没挡住的机位
				for k in 12:
					var d := Vector3(1.7, 1.55, 0).rotated(Vector3.UP, k * TAU / 12 + 0.2)
					var q := sp.intersect_ray(PhysicsRayQueryParameters3D.create(hip + Vector3.UP * 0.4, hip + d * 1.15, 1))
					var l := 9.0 if q.is_empty() else hip.distance_to(q.position)
					if l > far + 0.05: far = l; best = hip + d * (1.0 if q.is_empty() else 0.8 * l / d.length())
				cam.global_position = best; cam.look_at(hip)
				m.visible = true; m.reset_physics_interpolation()
				for k in 3: await RenderingServer.frame_post_draw
				var im := get_viewport().get_texture().get_image(); im.convert(Image.FORMAT_RGB8); im.resize(500, 375)
				sheet.blit_rect(im, Rect2i(0, 0, 500, 375), Vector2i((done - 1) % 4 * 500, (done - 1) / 4 * 375))
				if done == n: sheet.save_png("%s/body_%s.png" % [shots, id])
			if why != "":
				var key := why.get_slice(" ", 0) + " " + why.get_slice(" ", 1).rstrip("0123456789.")
				tally[key] = tally.get(key, 0) + 1
				if why.ends_with("(99)") or "陷入" not in why: bad += 1
				else: brief += 1
				if verbose: print("  %s %s 墙%d 边%d %s" % [p.snappedf(0.01), kind, int(wall), int(edge), why])
		print("%s 倒地 %d 次：有问题 %s  最深 %.3f 最高 %.3f 最远 %.3f | %s | 倒下 %.2f ms（最长 %.2f，射线 %.0f 条），之后每人每刻 %.3f ms" % [id, done, tally, worst.wall, worst.high, worst.away, kinds, t_die / 1000.0 / done, most / 1000.0, float(rays) / done, t_step / 1000.0 / steps])
		total += done
		c.free(); m.free(); cam.free(); map.free()
		await get_tree().physics_frame
	if brief > maxi(1, total / 100): bad += total            # 倒下途中一闪而过的穿插，容许百分之一
	if bad <= total / 500: bad = 0                    # 极窄的角落里偶尔压住一只胳膊肘，容许千分之二
	print("bodies: 失败 %d，途中擦到 %d / %d" % [bad, brief, total])
	get_tree().quit(1 if bad else 0)

## 一个点陷在实体里多深：0 为没有；沿六个方向探最近的出口
func _depth(sp: PhysicsDirectSpaceState3D, _p: Vector3, o: Vector3) -> float:
	var q := PhysicsPointQueryParameters3D.new(); q.position = o; q.collision_mask = 1
	if sp.intersect_point(q, 1).is_empty(): return 0.0
	for r: float in [0.02, 0.045, 0.08, 0.12, 0.16, 0.25, 0.4]:
		for d: Vector3 in [Vector3.UP, Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK, Vector3(0.7, 0, 0.7), Vector3(-0.7, 0, 0.7), Vector3(0.7, 0, -0.7), Vector3(-0.7, 0, -0.7)]:
			q.position = o + d * r
			if sp.intersect_point(q, 1).is_empty(): return r
	return 0.9
