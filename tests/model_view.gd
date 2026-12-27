extends Node3D
## 模型检查：godot --path . tests/model_view.tscn -- 输出目录 tp|fp 武器...
class Doll extends Character:
	func _ready() -> void: pass
	func _physics_process(_d: float) -> void: pass
func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	var e := WorldEnvironment.new(); e.environment = Environment.new(); add_child(e)
	var sky := Sky.new(); sky.sky_material = ProceduralSkyMaterial.new()
	e.environment.background_mode = Environment.BG_SKY; e.environment.sky = sky; e.environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY; e.environment.ssao_enabled = true
	var l := DirectionalLight3D.new(); l.rotation = Vector3(-0.7, 2.5, 0); l.light_energy = 2.2; l.shadow_enabled = true; add_child(l)
	var g := MeshInstance3D.new(); g.mesh = PlaneMesh.new(); g.mesh.size = Vector2(40, 40); g.material_override = MeshKit.mat(Color(0.35, 0.33, 0.30), 0.9); add_child(g)
	var cam := Camera3D.new(); cam.physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF; add_child(cam); cam.current = true; cam.cull_mask = 0xFFFFF; cam.near = 0.01
	await get_tree().process_frame
	if a[1] == "foes":                      # 特殊敌人：正面、侧后各一排
		var ids := ["radio", "hunter", "shield", "tu", "ying"]
		for i in 5:
			for back in 2:
				var m := CharacterModel.new(); add_child(m); m.build(0, i)
				var gun: String = ["v10", "n96", "g9", "s12", "n96"][i]
				m.set_weapon(gun if Weapons.IDS.has(gun) else Weapons.IDS[1]); m.wear(ids[i])
				var c := Doll.new(); c.model = m; c.special = ids[i]; c.cur = gun if Weapons.IDS.has(gun) else Weapons.IDS[1]; c.on_ground = true; c.alive = true
				for q in 40: m.animate(c, 0.0156)
				m.position = Vector3((2 - i) * 1.1, 0, back * 30.0); m.rotation.y = 0.35 if back == 0 else 2.4
		cam.fov = 24
		for back in 2:
			cam.position = Vector3(0, 1.45, -4.9 + back * 30.0); cam.look_at(Vector3(0, 1.1, back * 30.0))
			await _shot(a[0], "foes%d" % back)
		get_tree().quit(); return
	if a[1] == "dead":
		for i in 6:
			var m := CharacterModel.new(); add_child(m); m.build(i % 2, i / 2)
			m.die(Basis(Vector3.UP, i * TAU / 6.0) * Vector3.FORWARD, i * 0.9); m.animate_dead(1.2)
			m.position += Vector3((i % 3 - 1) * 2.0, 0, (i / 3) * 2.0)
		cam.fov = 45; cam.position = Vector3(0, 3.2, -4.6); cam.look_at(Vector3(0, 0, 0.8))
		await _shot(a[0], "dead"); get_tree().quit(); return
	if a[1] == "deadfoes":                  # 特殊敌人倒下以后，身上的东西还在身上
		var ids := ["radio", "hunter", "shield", "tu", "ying"]
		for i in 10:
			var m := CharacterModel.new(); add_child(m); m.build(0, i % 5)
			m.set_weapon("k47"); m.wear(ids[i % 5])
			var c := Doll.new(); c.model = m; c.special = ids[i % 5]; c.cur = "k47"; c.on_ground = true; c.alive = true
			for q in 40: m.animate(c, 0.0156)
			m.position = Vector3((2 - i % 5) * 1.9, 0, (i / 5) * 2.4)
			m.die(Vector3(sin(i * 2.1), 0, cos(i * 2.1)), 0.35, i % 4)
			for q in 100: m.animate_dead(q / 64.0)
		cam.fov = 42; cam.position = Vector3(0, 4.2, -7.0); cam.look_at(Vector3(0, 0, 1.0))
		await _shot(a[0], "deadfoes"); get_tree().quit(); return
	if a[1] == "hurt":                      # 中弹反应：每行头 胸 腹 腿 挡弹，前 5 个时刻
		var sheet := Image.create(1800, 2000, false, Image.FORMAT_RGB8)
		cam.fov = 26; cam.position = Vector3(2.4, 1.6, -3.4); cam.look_at(Vector3(0, 0.95, 0))
		for n in 5:
			var m := CharacterModel.new(); add_child(m); m.build(n % 2, 0); m.set_weapon("r4")
			var c := Doll.new(); c.cur = "r4"; c.on_ground = true
			for q in 40: m.animate(c, 0.0156)
			for k in 6:
				if k == 1:
					if n == 4: m.on_block(Vector3.BACK)
					else: m.on_hurt(n, Vector3(0.4, 0, 1))
				for q in [0, 1, 1, 2, 4, 6][k]: m.animate(c, 0.0156)
				for q in 2: await RenderingServer.frame_post_draw
				var im := get_viewport().get_texture().get_image(); im.convert(Image.FORMAT_RGB8)
				im = im.get_region(Rect2i((im.get_width() - im.get_height() * 3 / 4) / 2, 0, im.get_height() * 3 / 4, im.get_height())); im.resize(300, 400)
				sheet.blit_rect(im, Rect2i(0, 0, 300, 400), Vector2i(k * 300, n * 400))
			c.free(); m.free()
		sheet.save_png(a[0] + "/hurt.png"); get_tree().quit(); return
	if a[1] == "fall":                      # 倒地分解动作：每行一种倒法，8 个时刻；fall 序号 种子
		cam.fov = 40
		var rows := [[Vector3(0.1, 0, 1), 1, "", Vector3.ZERO], [Vector3(0.2, 0, 1), 0, "", Vector3.ZERO], [Vector3(0.3, 0, 1), 2, "", Vector3.ZERO],
			[Vector3(0.2, 0, 1), 1, "", Vector3(0, 0, -5)], [Vector3(0.4, 0.3, 1), 1, "he", Vector3.ZERO], [Vector3(-0.3, 0, -1), 1, "", Vector3.ZERO]]
		for r in a.slice(2):
			var row: Array = rows[int(r) % 6]
			var sheet := Image.create(2240, 960, false, Image.FORMAT_RGB8)
			for n in 2:
				for k in 8:
					var m := CharacterModel.new(); add_child(m); m.build(int(r) % 2, n); m.set_weapon("r4")
					var c := Doll.new(); c.cur = "r4"; c.on_ground = true; c.velocity = row[3]
					for q in 40: m.animate(c, 0.0156)
					c.free()
					m.die(row[0] + Vector3(0, 0.001 * (n + int(r) / 6), 0), 0.0, row[1], row[2], row[3])
					for q in int([0.03, 0.12, 0.25, 0.4, 0.55, 0.7, 0.9, 1.6][k] * 64): m.animate_dead(q / 64.0)
					if k == 7: m.animate_dead(1.6)
					cam.fov = 36; cam.position = Vector3(3.0, 1.9, -2.6); cam.look_at(Vector3(0, 0.75, 0))
					for q in 2: await RenderingServer.frame_post_draw
					var im := get_viewport().get_texture().get_image(); im.convert(Image.FORMAT_RGB8)
					im = im.get_region(Rect2i((im.get_width() - im.get_height()) / 2, 0, im.get_height(), im.get_height())); im.resize(560, 560)
					sheet.blit_rect(im, Rect2i(0, 40, 280 * 2, 480), Vector2i(k % 4 * 560, k / 4 * 480)); m.free()
				sheet.save_png("%s/fall_%s_%d.png" % [a[0], r, n])
		get_tree().quit(); return
	if a[1] == "grip":                      # 右手握把左右两侧近景；s12 附护木前后两个位置
		for id in a.slice(2):
			var c := Doll.new(); c.cur = id; c.on_ground = true; c.weapons = [Weapons.Inst.new(id), Weapons.Inst.new(id), null]
			var vm := ViewModel.new(); add_child(vm); vm.build_arms(0); vm.set_weapon(id); vm._t_draw = 1.0
			vm.update(c, 0.0001)
			l.rotation = Vector3(-0.6, -1.2, 0); cam.fov = 58; cam.environment = null
			var o := vm.root.position
			for k in 3:
				if k == 2 and id == "s12":
					vm._pump = 0.5; vm.update(c, 0.0001)
				cam.position = o + [Vector3(-0.42, 0.12, -0.02), Vector3(0.42, 0.12, 0.02), Vector3(-0.42, 0.10, -0.30)][k]
				cam.look_at(o + ([Vector3(0, 0, -0.05), Vector3(0, 0, -0.05), Vector3(0, 0.0, -0.33)][k]))
				await _shot(a[0], "grip_%s_%d" % [id, k])
			vm.free(); c.free()
		get_tree().quit(); return
	for id in a.slice(2):
		var c := Doll.new(); c.cur = id; c.on_ground = true
		if a[1] == "anim":              # 换弹（s12 为拉护木）分解动作：8 张小图
			cam.fov = 74; cam.position = Vector3(0, 1.63, 0); cam.rotation = Vector3.ZERO
			var vm := ViewModel.new(); cam.add_child(vm); vm.build_arms(1 if id in ["r4", "u45", "n96", "s12"] else 0); vm.set_weapon(id); vm._t_draw = 1.0
			l.rotation = Vector3(-0.8, 0.6, 0); c.reload_t = 1.0
			c.weapons = [Weapons.Inst.new(id), Weapons.Inst.new(id), null]
			var sheet := Image.create(1280 * 2, 360 * 4 * 1, false, Image.FORMAT_RGB8)
			for k in 8:
				var f := (k + 0.5) / 8.0
				vm._reload_len = 1.0; vm._reload = -1.0 if id == "s12" else f; vm._pump = f if id == "s12" else -1.0
				vm.update(c, 0.0001)
				for q in 2: await RenderingServer.frame_post_draw
				var im := get_viewport().get_texture().get_image(); im.convert(Image.FORMAT_RGB8); im.resize(1280, 720)
				im.resize(640, 360); sheet.blit_rect(im, Rect2i(0, 0, 640, 360), Vector2i(k % 4 * 640, k / 4 * 360))
			sheet.crop(2560, 720); sheet.save_png("%s/anim_%s.png" % [a[0], id]); vm.free()
		elif a[1] == "fp":
			cam.fov = 74; cam.position = Vector3(0, 1.63, 0); cam.rotation = Vector3.ZERO
			var vm := ViewModel.new(); cam.add_child(vm); vm.build_arms(1 if id in ["r4", "u45", "n96", "s12"] else 0); vm.set_weapon(id); vm._t_draw = 1.0
			l.rotation = Vector3(-0.8, 0.6, 0)
			vm.update(c, 0.015)
			await _shot(a[0], "fp_" + id)
			vm.free()
		else:
			var i := 0
			for cfg: Array in [[0, 0.0, 0.0, 0.0], [1, 0.0, 0.0, 0.0], [2, 5.4, 0.0, 0.0], [3, 0.0, 1.0, 0.0], [5, 0.0, 0.0, 9.0]]:
				var m := CharacterModel.new(); add_child(m); m.build(int(cfg[0]) % 2, int(cfg[0]) / 2); m.set_weapon(id)
				c.velocity = Vector3(0, 0, -cfg[1]); c.crouch = cfg[2]
				for k in 47: m.animate(c, 0.0156)
				if cfg[3] > 0.0:
					m.die(Vector3(0.3, 0, 1), 0.0); m.animate_dead(1.2)
				m.position.x = (i - 2) * 1.35; i += 1
				if i < 5: m.rotation.y = [0.5, -0.4, 1.2, 0.3][i - 1]
			cam.fov = 40; cam.position = Vector3(0.2, 1.35, -6.6); cam.look_at(Vector3(0, 0.85, 0))
			await _shot(a[0], "tp_" + id)
			cam.fov = 26; cam.position = Vector3(0.75, 1.5, -3.6); cam.look_at(Vector3(0.75, 1.05, 0))
			await _shot(a[0], "tpa_" + id)
			cam.position = Vector3(-0.9, 0.9, -3.6); cam.look_at(Vector3(-0.75, 0.6, 0))
			await _shot(a[0], "tpb_" + id)
			for m in get_children():
				if m is CharacterModel: m.free()
		c.free()
	get_tree().quit()
func _shot(d: String, n: String) -> void:
	for i in 4: await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [d, n])
