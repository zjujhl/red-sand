extends Node
## 素材画质对比用的近景：菜单、六种人物、第一人称武器、地图机位。
## 网页里跑：LOOK=1 sh tools/web/make.sh，再用 tools/web/look.js 打开
var main: Node
var out := ""
var late := false
var qual := 1
var sets: PackedStringArray = ["menu", "chars", "guns", "map"]

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv[0] == "out": out = kv[1]
		if kv[0] == "set": sets = kv[1].split(",")
		if kv[0] == "late": late = OS.has_feature("web")
		if kv[0] == "qual": qual = int(kv[1])
		if kv[0] == "map": Settings.map_id = kv[1]
	seed(5)
	Settings.team = 0
	Settings.quality = qual
	Settings.show_fps = false
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await frames(3)
	print("LOOK 开始")
	while OS.has_feature("web") and not JavaScriptBridge.eval("RS.times.ready>0"):       # 等预热画面过去
		await frames(1)
	if late:
		get_viewport().disable_3d = true
		while JavaScriptBridge.eval("Object.keys(RS.done).flatMap((g)=>RS_CONFIG.later[g]||[]).some((x)=>!RS.done[x])||RS.fresh.length>0") or not Web._finer.is_empty():
			await frames(1)
		get_viewport().disable_3d = false
		var worst := 0
		for f: String in ["characters/t0_nrm", "characters/c0_orm", "weapons/k47_nrm"]:
			var x: Array = JavaScriptBridge.eval("Object.values(RS_CONFIG.packs).flatMap((p)=>p.up||[]).find((u)=>u[0].includes('%s'))[1]" % f).split("|")
			var t := load("res://assets/%s.jpg" % f) as CompressedTexture2D
			var at := Time.get_ticks_usec()
			t.load("res://" + x[0])
			worst = maxi(worst, Time.get_ticks_usec() - at)
		print("LOOK 换好了，换一张最多 %.1f 毫秒" % (worst / 1000.0))
	for s in sets:
		await call("set_" + s)
	print("LOOK OK")
	if not OS.has_feature("web"):
		get_tree().quit()

func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func snap(n: String) -> void:
	await RenderingServer.frame_post_draw
	var im := get_viewport().get_texture().get_image()
	if OS.has_feature("web"):
		JavaScriptBridge.eval("(window.SHOTS=window.SHOTS||{})['%s']='%s'" % [n, Marshalls.raw_to_base64(im.save_png_to_buffer())])
	else:
		im.save_png("%s/%s.png" % [out, n])
	print("shot ", n)

func _cam(p: Vector3, look: Vector3, fov: float) -> void:
	var cam := get_node_or_null("Cam") as Camera3D
	if cam == null:
		cam = Camera3D.new()
		cam.name = "Cam"
		cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		cam.far = 900.0
		add_child(cam)
	cam.fov = fov
	cam.position = p
	cam.look_at(look)
	cam.make_current()

func set_menu() -> void:
	await snap("menu")

func set_chars() -> void:
	main.menu.visible = false
	var at: Vector3 = main.map.site_center(0)
	for i in 6:
		var m := CharacterModel.new()
		add_child(m)
		m.build(i % 2, i / 2)
		m.set_weapon("k47" if i % 2 == 0 else "r4")
		m.position = at
		m.rotation.y = PI * 0.12
		_cam(at + Vector3(0.1, 1.55, -1.5), at + Vector3(0, 1.25, 0), 60.0)       # 一米半外，比平时见到的都近
		await frames(5)
		await snap("char%d" % i)
		m.free()

func set_guns() -> void:
	main.menu.visible = false
	Settings.team = 1
	main.start_match()
	var g: Game = main.game
	await frames(3)
	g.player.global_position = main.map.site_center(1) + Vector3(0, 0.3, 0)
	g.player.reset_physics_interpolation()
	main.pc.look = Vector2(0.6, -0.05)
	await frames(6)
	for id: String in ["k47", "r4", "n96", "v10", "g9", "u45", "hawk", "s12", "c9"]:
		if not Weapons.DATA.has(id):
			continue
		g.player.give(id)
		main.pc.vm._t_draw = 1.0
		g.player.draw_t = 0.0
		await frames(4)
		await snap("gun_" + id)
	main.to_menu()
	await frames(2)

func set_map() -> void:
	main.menu.visible = false
	var map: GameMap = main.map
	var up := Vector3.UP * 1.63
	var l: Array = []
	for t in 2:
		var p: Vector3 = map.spawns(t)[0] + up
		l.append([p, p + Vector3(-sin(map.spawn_yaw(t)), -0.05, -cos(map.spawn_yaw(t)))])
	for i in 2:
		var h: Dictionary = map.hold_spots(i)[0]
		l.append([h.pos + up, h.look + Vector3.UP * 1.2])
	# 贴着墙和地面看材质
	var w := map.hold_spots(0)[1] as Dictionary
	l.append([w.pos + up, w.pos + Vector3(0.9, 0.2, 0.5)])
	var q := map.hold_spots(1)[1] as Dictionary
	l.append([q.pos + up, q.pos + Vector3(-0.8, 1.0, 0.6)])
	for i in l.size():
		_cam(l[i][0], l[i][1], 74.0)
		await frames(12)
		await snap("%s%d" % [Settings.map_id, i])

## 只在网页里：换地图、提前下载时，高清贴图最后都要在（先到的高清包不能被后装的地图包盖掉）
func set_swap() -> void:
	get_viewport().disable_3d = true
	var bad := 0
	for m: String in ["frost", "port"]:
		if m == "frost":                    # 提前下好、还没装上：高清包得先留着
			Web.ahead(m)
			while str(Web.js.status(m)) != "" or not _all():
				await frames(1)
			print("LOOK 留着 ", Web._held.size())
			bad += int(Web._held.is_empty())
		await Web.fetch(m, func(_t: String) -> void: pass)
		while not _all() or not Web._held.is_empty() or not Web._finer.is_empty():
			await frames(1)
	var l := str(JavaScriptBridge.eval("Object.values(RS_CONFIG.packs).flatMap((p)=>p.up||[]).map((u)=>u.join('|')).join(';')")).split(";")
	for x in l:
		var t := load("res://" + x.get_slice("|", 0)) as Texture2D
		var want := 1024 if "/maps/" in x else 2048
		if t.get_width() < want:
			bad += 1
			print("LOOK 还是小图 ", x, " ", t.get_width())
	print("LOOK 换地图：%d 张，不对的 %d" % [l.size(), bad])

func _all() -> bool:
	return bool(JavaScriptBridge.eval("Object.keys(RS.done).flatMap((g)=>RS_CONFIG.later[g]||[]).every((x)=>RS.done[x])&&!RS.fresh.length"))
