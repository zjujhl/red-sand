extends Node
## 截图测试：在指定场景摆拍。 -- out=目录 set=hold|hud|fight|menu
## 用少量帧，软件渲染也能在一分钟内完成。
var main: Node
var out := ""
var which := "hold"

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv[0] == "out": out = kv[1]
		if kv[0] == "set": which = kv[1]
	seed(5)
	Settings.team = 0
	Settings.quality = 1
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await frames(3)
	await call("set_" + which)
	get_tree().quit()

func frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

func snap(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, n])
	print("shot ", n)

func begin(team := 0) -> Game:
	Settings.team = team
	main.start_match()
	var g: Game = main.game
	await frames(2)
	return g

func place(g: Game, p: Vector3, look: Vector3) -> void:
	g.player.global_position = p
	g.player.reset_physics_interpolation()
	var to := look - (p + Vector3.UP * 1.63)
	main.pc.look = Vector2(atan2(-to.x, -to.z), atan2(to.y, Vector2(to.x, to.z).length()))

func set_menu() -> void:
	await snap("menu")
	main.menu._show_setup()
	await frames(2)
	await snap("menu_setup")
	main.menu._show_settings()
	await frames(2)
	await snap("menu_settings")
	main.menu._show_help()
	await frames(2)
	await snap("menu_help")

func set_hold() -> void:
	var g := await begin()
	for id in ["k47", "r4", "n96", "v10", "g9", "u45", "hawk", "knife", "he", "bomb"]:
		g.player.has_bomb = true
		if id in Weapons.NADES:
			g.player.nades.append(id)
			g.player.select(id)
		elif id in ["knife", "bomb"]:
			g.player.select(id)
		else:
			g.player.give(id)
		main.pc.vm._t_draw = 1.0
		g.player.draw_t = 0.0
		await frames(3)
		await snap("hold_" + id)

func set_hud() -> void:
	var g := await begin()
	await frames(2)
	await snap("freeze")
	g.player.money = 4200
	main.buy.open()
	await frames(2)
	await snap("buy")
	main.buy.close()
	g.killed.emit({victim = g.chars[7], attacker = g.player, weapon = "k47", head = true, wall = true, assist = g.chars[2]})
	g.killed.emit({victim = g.chars[1], attacker = g.chars[8], weapon = "n96", head = false, wall = false, assist = null})
	g.banner.emit("赤砂武装 获胜", "炸药包已引爆   MVP  你 · 击杀 3 人", 0)
	Input.action_press("score")
	await frames(3)
	await snap("score")
	Input.action_release("score")
	main.hud.show_score = false
	await frames(10)
	await snap("banner")

func set_fight() -> void:
	var g := await begin()
	g.player.give("k47")
	g.player.draw_t = 0.0
	main.pc.vm._t_draw = 1.0
	g.time_left = 0.0
	var sp := g.map.site_center(0)
	place(g, g.map.floor_height(sp + Vector3(6, 0, 6)) * Vector3.UP + (sp + Vector3(6, 0, 6)) * Vector3(1, 0, 1), sp + Vector3.UP)
	var i := 0
	for c in g.chars:
		if c == g.player:
			continue
		if c.controller:
			c.controller.set_script(null)
			c.controller = null
		var a := TAU * i / 9.0
		var p := sp + Vector3(cos(a) * 2.6, 0, sin(a) * 2.6)
		p.y = g.map.floor_height(p)
		c.global_position = p
		c.cmd.yaw = a
		c.give(["k47", "r4", "n96", "v10"][i % 4])
		i += 1
	await frames(6)
	await snap("chars")
	g.throw_nade(g.player, "smoke", sp + Vector3(-4, 1, 0), Vector3.ZERO)
	g.fx.explosion(sp + Vector3(3, 0.5, -3), false)
	main.pc._on_fired("k47")
	g.fire_bullet(g.player, g.player.eye(), g.player.aim_dir(), "k47")
	await frames(2)
	await snap("boom")
	g.fx.smoke_cloud(sp + Vector3(-3, 0, -3), 18.0)
	for c in g.chars:
		if c.team == 1:
			g.damage(c, g.player, 500, "k47", 0, Vector3(1, 0, 0.3))
	for k in 12:
		await get_tree().process_frame
	await snap("smoke_dead")

func set_views() -> void:
	var g := await begin(1)
	for c in g.chars:
		if c != g.player:
			c.controller = null
			c.cmd = Cmd.new()
	g.state = Game.State.LIVE
	g.time_left = 95.0
	var m := g.map
	# 狙击开镜看长道
	g.player.give("n96")
	g.player.draw_t = 0.0
	var e := g.team_chars(0)[1]
	var s: Dictionary = m.hold_spots(0)[0]
	place(g, s.pos, s.look + Vector3.UP * 1.3)
	e.global_position = m.floor_at_dbg(s.look) if m.has_method("floor_at_dbg") else Vector3(s.look.x, m.floor_height(s.look), s.look.z)
	g.player.zoom = 1
	await frames(12)
	await snap("scope")
	# 隧道内面对敌人
	g.player.zoom = 0
	g.player.give("r4")
	g.player.draw_t = 0.0
	main.pc.vm._t_draw = 1.0
	var a := Vector3(9.0, 0, 50.0)
	place(g, a, a + Vector3(0, 1.4, 12))
	e.global_position = a + Vector3(0.6, 0, 9)
	e.cmd.yaw = 0.0
	e.give("k47")
	await frames(8)
	await snap("tunnel")
	# 换弹中段
	g.player.inst().ammo = 3
	g.player.start_reload()
	for i in 22:
		await get_tree().process_frame
	await snap("reload")
	# 连发 + 受伤 + 闪光尾段
	g.player.reload_t = 0.0
	g.player.inst().ammo = 30
	main.pc._on_fired("r4")
	g.fire_bullet(g.player, g.player.eye(), g.player.aim_dir(), "r4")
	g.damage(g.player, e, 60, "k47", 1, Vector3(0, 0, -1))
	await frames(1)
	await snap("hurt")
	# 观战
	g.damage(g.player, e, 500, "k47", 0, Vector3(0, 0, -1))
	main.pc._dead_t = 3.0
	await frames(14)
	await snap("spectate")
