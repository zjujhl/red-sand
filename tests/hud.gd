extends Node
## 局内界面：各种任务、各个阶段画出来的字有没有叠在一起、有没有过时的。
## godot --headless --path . res://tests/hud.tscn    加 -- w=1024 h=768 换窗口大小，shots=目录 时顺便截图（要有画面，不画三维场景）
var fails := 0
var main: Node
var a := {}
var texts: Array = []            # 这一帧画的字 [范围, 内容]

class H extends Hud:
	var log := []
	func _draw() -> void:
		log.clear()
		super()
	func _text(p: Vector2, s: String, z: int, col: Color, align := 0, shadow := true) -> float:
		log.append([Rect2(p - Vector2(_w(s, z) * [0.0, 0.5, 1.0][align], z * 0.8), Vector2(_w(s, z), z)), s, col.a])
		return super(p, s, z, col, align, shadow)

class E extends ExpHud:
	var log := []
	func _draw() -> void:
		log.clear()
		super()
	func _text(p: Vector2, s: String, z: int, col: Color, align := 0) -> float:
		log.append([Rect2(p - Vector2(_w(s, z) * [0.0, 0.5, 1.0][align], z * 0.8), Vector2(_w(s, z), z)), s, col.a])
		return super(p, s, z, col, align)

func ok(c: bool, w: String) -> void:
	print(("ok   " if c else "FAIL ") + w)
	fails += int(not c)

func ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame

func frames(n := 3) -> void:
	for i in n:
		await get_tree().process_frame

## 换成会记下每个字的界面
func tap() -> void:
	main.hud.queue_free()
	var h := H.new()
	h.theme = UiKit.theme()
	main.hud = h
	main.ui.add_child(h)
	h.setup(main.game, main.pc)
	if main.exp_hud:
		main.exp_hud.queue_free()
		var e := E.new()
		e.theme = UiKit.theme()
		main.exp_hud = e
		main.ui.add_child(e)
		e.setup(main.game, main.pc)
	main.ui.move_child(main.menu, -1)

## 画一帧，截图，检查有没有字叠在一起
func look(n: String, clean := true) -> void:
	await frames(2)
	texts = main.hud.log.duplicate()
	if main.exp_hud:
		texts.append_array(main.exp_hud.log)
	if a.has("shots"):
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [a.shots, n])
	var bad := []
	for i in texts.size():
		for j in i:
			var r: Rect2 = texts[i][0].intersection(texts[j][0])
			if r.size.x > 3.0 and r.size.y > 4.0 and texts[i][2] > 0.2 and texts[j][2] > 0.2 and not (mark(texts[i]) or mark(texts[j])):
				bad.append("“%s”压着“%s”" % [texts[j][1], texts[i][1]])
	if clean:
		ok(bad.is_empty(), "%s 没有叠字 %s" % [n, "，".join(bad)])
	elif not bad.is_empty():
		print("     %s %s" % [n, "，".join(bad)])

## 雷达上的字和场景里的标记跟着位置走，碰到一起是正常的
func mark(t: Array) -> bool:
	return t[1].length() == 1 or (t[1].ends_with(" 米") and t[1].trim_suffix(" 米").is_valid_int()) or t[1].begins_with("救 ") or t[1] in ExpState.SHORT or place(t)

func place(t: Array) -> bool:
	return t[1] == "指挥部" or ExpTown.SITES.values().any(func(s: Dictionary) -> bool: return s.name == t[1])

func shown(s: String) -> bool:
	return texts.any(func(t: Array) -> bool: return s in t[1])

func begin(kind: String, perks := [], intel := "") -> ExpGame:
	var run := Expedition.new("town")
	if kind == "town":
		run = Expedition.night("town")
	run.perks.assign(perks)
	if kind == "town":
		await main.start_exp(run)
		tap()
		await ticks(3)
		return main.game
	run.stage = 4 if kind == "hq" else 1
	run.now = {kind = kind, map = "town", intel = intel, gifts = ["perk"]}
	await main.start_exp(run)
	tap()
	await ticks(3)
	return main.game

## 开打，但谁也不动
func live(g: ExpGame) -> void:
	g.time_left = 0.0
	await ticks(3)
	for c in g.chars:
		if c.controller is Bot:
			c.controller.queue_free()
			c.controller = null
	g._more = 999.0
	if g.nt:                             # 驻军也不再上场
		for q: Dictionary in g.nt.sites.values():
			q.left = 0
		g.nt._roam = 9999.0
	for t: String in ["我从侧面绕！", "别让他露头！"]:        # 敌人喊话的字幕一直在，看会不会压着别的
		main.exp_hud._heard.append({t = 999.0, text = t, pos = g.player.global_position + Vector3(5, 0, 0)})

func _ready() -> void:
	for x in OS.get_cmdline_user_args():
		var kv := x.split("=")
		a[kv[0]] = kv[1] if kv.size() > 1 else "1"
	seed(7)
	get_viewport().disable_3d = true
	if not a.has("shots"):
		get_window().size = Vector2i(int(a.get("w", 1600)), int(a.get("h", 900)))
	Settings.quality = 0
	Settings.map_id = "town"
	Settings.reset_binds()
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await frames()
	if not a.has("only") or a.only in Expedition.KINDS:
		await exped()
	if not a.has("only") or a.only == "match":
		await normal()
	main.to_menu()
	print("hud: 失败 ", fails)
	get_tree().quit(fails)

func exped() -> void:
	var g: ExpGame
	for k: String in Expedition.KINDS:
		if a.has("only") and not k in a.only.split(","):
			continue
		g = await begin(k, ["sync", "decoy", "mortar", "charge"], "snipe" if k != "hq" else "")
		await look(k + "_1brief")
		await live(g)
		await look(k + "_2live")
		if k == "town":
			g.nt.twists = []
			for yaw in 8:                      # 转一圈：五处的名字谁也别压着谁
				main.pc.look.x = yaw * TAU / 8.0
				await frames()
				var l: Array = texts.filter(func(t: Array) -> bool: return place(t))
				var hit := []
				for i in l.size():
					for j in i:
						if l[i][0].intersection(l[j][0]).get_area() > 12.0:
							hit.append(l[i][1] + l[j][1])
				ok(l.size() == 5 and hit.is_empty(), "朝 %d 度：%d 处都标着，没有叠在一起 %s" % [yaw * 45, l.size(), str(hit)])
			g.nt._done("radio", g.player)
			await ticks(20)
			await look("town_3done")
			ok(shown("电台炸了") and shown("挑一样强化"), "做完一处的提示")
			main.buy.open()
			await frames()
			await look("town_3pick")
			ok(not shown("电台炸了") and not texts.any(func(t: Array) -> bool: return place(t)), "挑强化时别的字让开")
			main.buy.close()
			g.nt._done("power", g.player)
			await ticks(20)
			await look("town_3black")
			ok(shown("全镇停电"), "停电的提示")
			await ticks(64 * 6)
		if k in ["bomb", "hq", "loot", "rescue"]:
			g.open_exit("出口开了", "说明", 90.0)
			await ticks(20)
			await look(k + "_3exit")
			ok(shown("出口开了") and shown("撤离点"), "提示去撤离点")
			await ticks(64 * 6)
			g.exit_t = 5.0
			g.player.global_position = g.exit_pos + Vector3.UP * 0.05
			g.drop_weapon(g.player, Weapons.Inst.new("k47"))
			await ticks(60)
			await look(k + "_4at_exit")
			ok(not shown("出口开了") and shown("捡起") and (shown("秒后出发") or k == "rescue"), "横幅会收走，等车和捡枪的提示分两行")
			g.player.global_position = g.map.spawns(0)[0]
		var m: Character = g.roster[1][0]
		m.global_position = g.player.global_position + Vector3(1.0, 0, 0)
		g._kill(m, g.chief, "k47", false, false, Vector3.FORWARD)
		g.raise_alarm(g.point)
		await ticks(4)
		if k == "bomb":                       # 倒下的人就在炸药包旁边
			g.bomb.state = "planted"
			g.phase = 0
			g.bomb.pos = g.player.global_position + g.player.aim_dir() * Vector3(1, 0, 1)
			main.pc.look.y = -0.9
			await ticks(4)
		await look(k + "_5save")
		ok(shown("待救") and (shown("] 救 " + m.display_name) if k != "bomb" else shown("拆除炸药包") and not shown("] 救 ")), "救人提示；对着炸药包只提示拆弹")
		main.pc.look.y = 0.0
		for i in 4:
			g.say_radio(g.roster[2][0], "第 %d 句话" % i)
		var foes := g.chars.filter(func(c: Character) -> bool: return c.team == 0)
		var foe: Character = foes[0]
		g._kill(g.player, foe, "k47", true, false, Vector3.FORWARD)
		main.hud.rep.rows = [[foe.cid, 0, 0, 90, 3], [foes[1].cid, 40, 1, 12, 2]]      # 阵亡面板摆满
		g.notice.emit("老鹰离开指挥部，去看被你们毁掉的地方了")
		await ticks(4)
		await look(k + "_6down")
		var down: Array = texts.filter(func(t: Array) -> bool: return "你倒下了" in t[1])
		ok(texts.filter(func(t: Array) -> bool: return mark(t) and t[1].length() > 1).all(func(t: Array) -> bool: return not t[0].intersects(down[0][0])), "地点的标记不压着“你倒下了”")
		ok(shown("等队员来救") and not shown("你已阵亡"), "倒下还能救，不说阵亡")
		await ticks(170)
		await look(k + "_7spec")
		var n: int = g.team_chars(1).size()
		g._finish(true, "完成")
		await ticks(20)
		await look(k + "_8post")
		ok(not shown("牺牲") and shown("已救回") and n > 0, "打赢了，倒下的人会抬回来")
		ok(not texts.any(func(t: Array) -> bool: return t[1].begins_with("0:0")) and g.xs.goals().is_empty() and shown("任务完成"), "打完不再倒数、不再指路")
	# 队员五名、道具四样、无线电说满，左边一列也放得下
	var run := Expedition.new("town")
	run.perks.assign(["sync", "decoy", "mortar", "charge"])
	run._hire("medic")
	run.stage = 3
	run.now = {kind = "raid", map = "town", intel = "", gifts = ["perk"]}
	await main.start_exp(run)
	tap()
	g = main.game
	await live(g)
	g.net = true
	for i in 6:
		main.hud._on_chat("名字很长很长的朋友%d" % i, 1, "第 %d 句" % i)
	await look("full")
	main._open_chat()
	await frames()
	var box: Rect2 = main._chat.get_global_rect()
	ok(texts.all(func(t: Array) -> bool: return not t[0].intersects(box)) and shown("第 5 句") and (a.has("h") or not shown("第 0 句")), "聊天记录不压着聊天框和血量 %s" % box)
	main._close_chat()
	Input.action_press("score")
	await look("board")
	ok(shown("你的强化") and shown("医护兵") and shown("这一关打倒"), "按住计分板键看小队")
	Input.action_release("score")
	main.hud.chat.clear()
	main.hud._on_chat("名字很长很长的朋友九", 1, "一二三四五六七八九十".repeat(8))
	await look("longchat")
	ok(main.hud.chat.size() >= 3 and texts.filter(func(t: Array) -> bool: return "六七八" in t[1]).all(func(t: Array) -> bool: return t[0].end.x < 640.0), "很长的话折成几行")
	g.net = false
	# 加入者：占领进度退到 0，警告要跟着消失
	var x := g.xs
	x.cap = 0.0
	var p := x.pack()
	x.cap = 0.5
	x.unpack(p)
	ok(x.cap == 0.0, "占领进度归零")

## 普通对局和死亡竞赛：名字很长的朋友
func normal() -> void:
	for dm: bool in [false, true]:
		var kind := "dm" if dm else "match"
		Settings.team = 1
		main.start_match("dm" if dm else "")
		var g: Game = main.game
		tap()
		for i in g.chars.size():
			var c := g.chars[i]
			if i % 2 == 0 or c == g.player:
				c.display_name = "名字有十二个字的朋友啊" + "甲乙丙丁戊己庚辛壬癸"[i]
				c.is_player = true
				c.ping = 188
		g.net = true
		await ticks(3)
		await look(kind + "_1freeze")
		g.time_left = 0.0 if not dm else 100.0
		await ticks(3)
		g.net = false
		await look(kind + "_2live")
		if not dm:
			main.pc.c.global_position = Vector3(0, 0, 0)
			g.buy_left = 0.0
			var why := [""]
			g.notice.connect(func(t: String) -> void: why[0] = t)
			var e := InputEventAction.new()
			e.action = "buy"
			e.pressed = true
			main._input(e)
			ok(why[0] == "购买时间已经过了" and not main.buy.visible, "买不了时说明原因")
			g.team_chars(1).filter(func(c: Character) -> bool: return c != g.player)[0].alive = false
			g.team_chars(1)[0].has_bomb = true
			g.team_chars(1)[-1].has_bomb = true
		g.net = true
		Input.action_press("score")
		await look(kind + "_3board")
		Input.action_release("score")
		g.net = false
		var longest := "k47"             # 名字最长的枪
		for w: String in WeaponModel.GUNS:
			if main.hud._w(Weapons.d(w).name, 17) > main.hud._w(Weapons.d(longest).name, 17):
				longest = w
		g._kill(g.player, g.team_chars(0)[0], longest, true, true, Vector3.FORWARD)
		await look(kind + "_4dead")
		main.hud.rep.rows = [0, 1, 2, 3, 4].map(func(i: int) -> Array: return [g.team_chars(0)[mini(i, g.team_chars(0).size() - 1)].cid] + main.hud.rep.rows[0].slice(1))
		main.hud._rep_t = 0.0
		g.notice.emit("购买时间已经过了")
		await look(kind + "_4rows")
		var said: Array = texts.filter(func(t: Array) -> bool: return t[1] == "购买时间已经过了")
		var top: Array = texts.filter(func(t: Array) -> bool: return t[1] == "击倒了你")
		ok(not said.is_empty() and not top.is_empty() and said[0][0].end.y + 10.0 < top[0][0].position.y - 12.0, "提示不压着阵亡面板")
		await ticks(150)
		main.hud.note_t = 0.0            # 提示按画面时间淡出，机器忙时会比物理帧慢
		await look(kind + "_5spec")
		if not dm:
			g._end_round(0, "elim")
			await ticks(30)
			await look(kind + "_6post")
			g.score[0] = 13
			g.time_left = 0.0
		else:
			g.time_left = 0.0
		await ticks(3)
		await look(kind + "_7over")
