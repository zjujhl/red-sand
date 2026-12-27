extends Node
## 真人操作路径测试：用模拟按键走一遍 开局->购买->移动->射击->换弹->投掷->死亡观战->暂停->结算->返回菜单
var main: Node
var fails := 0
var out := ""

func ok(c: bool, w: String) -> void:
	print(("ok   " if c else "FAIL ") + w)
	if not c:
		fails += 1

func wait(t: float) -> void:
	await get_tree().create_timer(t, true, true).timeout

func key(a: String, on := true) -> void:
	var e: InputEvent = InputMap.action_get_events(a)[0].duplicate()
	e.pressed = on
	if e is InputEventKey:
		e.keycode = e.physical_keycode
	Input.parse_input_event(e)

func tap(a: String, t := 0.08) -> void:
	key(a)
	await wait(t)
	key(a, false)
	await wait(0.05)

func mouse(rel: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.relative = rel
	e.screen_relative = rel
	Input.parse_input_event(e)

func snap(n: String) -> void:
	if out != "":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, n])

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="):
			out = a.substr(4)
		if a.begins_with("map="):
			Settings.map_id = a.substr(4)
	seed(9)
	PlayerControl.force_captured = DisplayServer.get_name() == "headless"
	process_mode = Node.PROCESS_MODE_ALWAYS
	Settings.team = 0
	Settings.quality = 0
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await wait(0.2)
	main.start_match()
	await wait(0.4)
	var g: Game = main.game
	var p := g.player
	var pc: PlayerControl = main.pc
	ok(pc.captured(), "鼠标已锁定")
	# 购买
	p.money = 6000
	await tap("buy")
	ok(main.buy.visible, "打开购买菜单")
	await tap("slot2"); await tap("slot2")
	ok(p.has_item("k47"), "数字键 2-2 买到 K47")
	await tap("slot4"); await tap("slot2")
	ok(p.helmet and p.armor == 100, "数字键 4-2 买到头盔")
	await tap("slot3"); await tap("slot1")
	ok("flash" in p.nades, "数字键 3-1 买到闪光")
	await tap("buy")
	ok(not main.buy.visible and pc.captured(), "关闭购买菜单")
	var pos := p.global_position
	key("fwd"); await wait(0.5); key("fwd", false)
	ok(p.global_position.distance_to(pos) < 0.3, "冻结时间不能移动")
	g.time_left = 0.01
	await wait(0.1)
	for c in g.chars:          # 让机器人站着别动，专测玩家
		if c != p:
			c.controller = null
			c.cmd = Cmd.new()
	pos = p.global_position
	key("fwd"); await wait(1.0)
	var sp := Vector2(p.velocity.x, p.velocity.z).length()
	key("fwd", false)
	ok(p.global_position.distance_to(pos) > 2.5 and sp > 4.5 and sp < 5.7, "持步枪跑动速度 %.2f m/s（应约 5.46）" % sp)
	await wait(0.4)
	ok(Vector2(p.velocity.x, p.velocity.z).length() < 0.1, "松键后停稳")
	var y0 := p.global_position.y
	key("jump"); await wait(0.06); key("jump", false)
	var top := 0.0
	for i in 40:
		await get_tree().physics_frame
		top = maxf(top, p.global_position.y - y0)
	ok(top > 1.3 and top < 1.5, "跳跃高度 %.2f m" % top)
	key("crouch"); await wait(0.4)
	ok(p.crouch > 0.95 and p.eye_height() < 1.25, "蹲下")
	key("crouch", false); await wait(0.4)
	ok(p.crouch < 0.05, "站起")
	var yw := pc.look.x
	mouse(Vector2(100, 0)); await wait(0.05)
	ok(absf(rad_to_deg(wrapf(yw - pc.look.x, -PI, PI)) - 100 * 0.022 * Settings.sensitivity) < 0.05, "鼠标 100 计数转角符合灵敏度换算")
	await wait(1.0)
	var am := p.inst().ammo
	key("fire"); await wait(1.0)
	var climb := p.recoil.y
	key("fire", false)
	ok(am - p.inst().ammo in [10, 11], "K47 一秒 %d 发" % (am - p.inst().ammo))
	ok(climb > 2.5, "后坐力上抬 %.1f 度" % climb)
	await snap("play_fire")
	await wait(0.9)
	ok(p.recoil.length() < 0.6, "停火后准星恢复")
	await tap("reload")
	ok(p.reload_t > 0.0, "开始换弹")
	await wait(1.2); await snap("play_reload"); await wait(1.6)
	ok(p.inst().ammo == 30, "换弹完成")
	await tap("slot4"); await wait(0.7)
	ok(p.cur == "flash", "切到闪光弹")
	key("fire"); await wait(0.3); key("fire", false); await wait(0.15)
	ok(not "flash" in p.nades and p.cur == "k47", "投出后切回步枪")
	await tap("slot3")
	ok(p.cur == "knife", "切到刀")
	await tap("lastweapon")
	ok(p.cur == "k47", "Q 切回上一把")
	await tap("drop"); await wait(0.3)
	ok(not p.has_item("k47") and g.items.size() >= 1, "G 丢枪")
	# 对着敌人开枪
	var e := g.team_chars(1)[0]
	p.give("k47"); p.draw_t = 0.0
	e.armor = 0
	var f := p.aim_dir() * Vector3(1, 0, 1)
	f = f.normalized()
	for k in 24:                # 选一个 6 米内没有遮挡的方向
		if g._clear(p.eye(), p.eye() + f * 7.0) and g._clear(p.global_position + Vector3.UP * 0.4, p.global_position + Vector3.UP * 0.4 + f * 7.0):
			break
		f = f.rotated(Vector3.UP, TAU / 24.0)
	e.global_position = p.global_position + f * 6.0
	var to := e.head_pos() - p.eye()
	pc.look = Vector2(atan2(-to.x, -to.z), atan2(to.y, Vector2(to.x, to.z).length()))
	await wait(0.25)
	to = e.head_pos() - p.eye()          # 可能被道具挤开，重新瞄准
	pc.look = Vector2(atan2(-to.x, -to.z), atan2(to.y, Vector2(to.x, to.z).length()))
	await wait(0.05)
	await tap("fire", 0.05)
	if e.alive:
		print("DBG hp ", e.hp, " p ", p.global_position, " e ", e.global_position, " clear ", g._clear(p.eye(), e.head_pos()), " ammo ", p.inst().ammo, " spread ", p.spread(), " ang ", rad_to_deg(p.aim_dir().angle_to(e.head_pos() - p.eye())))
	ok(not e.alive and p.kills == 1, "瞄头单发击杀，击杀数 %d" % p.kills)
	# 拉枪栓时按换弹也算数；再开枪就作废
	p.give("n96"); p.draw_t = 0.0; await wait(0.05)
	await tap("fire", 0.05)
	await tap("reload")
	ok(p.inst().ammo == 4 and p.reload_t <= 0.0 and p.next_fire > 0.5, "还在拉枪栓 %d 发 %.2f %.2f %s" % [p.inst().ammo, p.reload_t, p.next_fire, p.cur])
	await wait(1.4)
	ok(p.reload_t > 0.0, "枪栓拉完自动接着换弹")
	p.give("s12"); p.draw_t = 0.0; await wait(0.05)
	await tap("fire", 0.05)
	await tap("reload")
	await tap("fire", 0.05)
	await wait(0.8)
	ok(p.reload_t <= 0.0 and p.inst().ammo == 6, "按了换弹又开枪，就不换了")
	# 下包
	for c in g.chars: c.has_bomb = false
	p.has_bomb = true
	p.global_position = g.map.plant_spots(0)[0] + Vector3.UP * 0.05
	await wait(0.3)
	await tap("slot5"); await wait(0.6)
	key("fire"); await wait(1.5); await snap("play_plant"); await wait(2.0); key("fire", false)
	ok(g.bomb.get("state", "") == "planted", "安放炸药包")
	# 暂停
	await tap("pause"); await wait(0.2)
	ok(get_tree().paused and main.menu.visible, "Esc 暂停")
	var t0 := g.bomb.t as float
	await wait(0.4)
	ok(is_equal_approx(t0, g.bomb.t), "暂停时计时停止")
	await tap("pause"); await wait(0.1)
	ok(not get_tree().paused and pc.captured(), "Esc 继续")
	# 死亡观战
	g.damage(p, null, 500, "bomb", 3, Vector3.FORWARD)
	await wait(2.8)
	ok(not p.alive and pc.spec != null and pc.spec.team == p.team, "死亡后观战队友")
	await snap("play_spec")
	g.bomb.t = 0.05
	await wait(0.4)
	ok(g.state == Game.State.POST and g.history[-1].reason == "bomb", "炸药包爆炸，回合结束")
	await snap("play_boom")
	g.time_left = 0.05
	await wait(0.4)
	ok(g.round_no == 2 and p.alive and p.has_item("g9") and not p.has_item("k47"), "下一回合复活，死亡丢失装备")
	g.score = [12, 0]
	g.state = Game.State.LIVE
	g._end_round(0, "elim")
	g.time_left = 0.05
	await wait(0.6)
	ok(g.state == Game.State.OVER and is_instance_valid(main._view) and not main.menu.visible, "赛点获胜，先放精彩一击")
	await tap("jump")
	await wait(0.8)
	ok(g.state == Game.State.OVER and main.menu.visible and main.menu.mode == "over", "赛点获胜进入结算")
	await snap("play_over")
	main.menu.quit_to_menu.emit()
	await wait(0.3)
	ok(main.game == null and main.menu.mode == "main" and get_tree().get_nodes_in_group("x").is_empty(), "返回主菜单")
	main.start_match()
	await wait(0.3)
	ok(main.game.player.alive, "可再次开局")
	print("play: 失败 %d" % fails)
	get_tree().quit(1 if fails else 0)
