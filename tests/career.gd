extends Node
## 生涯存档、挑战、一键重买、新手试玩：godot --headless --path . res://tests/career.tscn
var fails := 0
var main: Node

## 联机加入者：买的东西要等房主答复才到手，钱也不会马上变
class Lag extends Game:
	func can_buy(_c: Character) -> bool:
		return true
	func buy(c: Character, id: String) -> String:
		return buy_error(c, id)

func ok(c: bool, w: String) -> void:
	print(("ok   " if c else "FAIL ") + w)
	fails += int(not c)

func frames(n := 3) -> void:
	for i in n:
		await get_tree().process_frame

func put(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()

func buttons(text: String) -> Array:
	return main.menu.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.is_visible_in_tree() and text in b.text)

func key(code: int) -> void:
	for d in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code as Key
		e.pressed = d
		Input.parse_input_event(e)
		await frames(2)

func _ready() -> void:
	var files := [Settings.PATH, Career.PATH, Career.BAK, "user://career.broken.json"]
	var keep := {}
	for p: String in files:
		if FileAccess.file_exists(p):
			keep[p] = FileAccess.get_file_as_string(p)
			DirAccess.remove_absolute(p)
	Settings.reset_binds()
	Settings.map_id = "town"
	# --- 存档 ---
	Career.load_file()
	ok(Career.data.total.matches == 0 and Career.note == "", "没有文件时从零开始")
	Career.data.total.kills = 60
	Career.data.guns = {"k47": {k = 40, s = 200, h = 60}}
	ok(Career.save(), "保存")
	Career.data.total.kills = 61
	Career.save()
	Career.load_file()
	ok(Career.data.total.kills == 61 and Career.data.total.kills is int and Career.data.guns.k47.k == 40, "读回来一样")
	put(Career.PATH, FileAccess.get_file_as_string(Career.PATH).substr(0, 60))
	Career.load_file()
	ok(Career.data.total.kills == 60 and "备份" in Career.note, "文件写坏了用备份 %d" % Career.data.total.kills)
	put(Career.PATH, "垃圾")
	put(Career.BAK, "{}")
	Career.load_file()
	ok(Career.data.total.kills == 0 and FileAccess.file_exists("user://career.broken.json") and Career.note != "", "两份都坏：另存并重新开始")
	put(Career.PATH, '{"v":1,"total":{"kills":"9","wins":-4,"shots":1e300,"matches":3.0,"x":1},"guns":{"../a":{"k":1},"k47":5},"maps":{"town":{"n":2,"w":1}},"last":[1,{"map":7},{"map":"town","r":1.2,"k":3,"win":true}]}')
	Career.load_file()
	var d: Dictionary = Career.data
	ok(d.total.kills == 0 and d.total.wins == 0 and d.total.shots <= 1e9 and d.total.matches == 3 and d.guns.is_empty() and d.maps.town.w == 1 and d.last.size() == 1, "乱填的数值被挡住")
	put(Career.PATH, '{"v":99,"total":{"kills":5}}')
	Career.load_file()
	ok(Career.locked and not Career.save() and '"v":99' in FileAccess.get_file_as_string(Career.PATH), "更新版本的存档不会被覆盖")
	# --- 存档码 ---
	DirAccess.remove_absolute(Career.PATH)
	DirAccess.remove_absolute(Career.BAK)
	Career.load_file()
	Career.data.total.kills = 123
	Career.data.total.matches = 4
	var code := Career.export_code()
	ok(Career.parse_code("\n " + code.substr(0, 30) + "\n" + code.substr(30)).get("data", {}).get("total", {}).get("kills") == 123, "存档码可还原（%d 字）" % code.length())
	ok(Career.parse_code("你好").has("why") and Career.parse_code(code.substr(0, code.length() - 20)).has("why") and Career.parse_code(Career.HEAD + "AAAA").has("why") and Career.parse_code("").has("why"), "坏的存档码有说明")
	# --- 生涯页 ---
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	Settings.intro_done = false
	main.menu.show_main()
	await frames()
	ok(buttons("新手试玩").size() == 1, "第一次启动有新手试玩")
	ok(main.menu._left.get_combined_minimum_size().y < 752.0, "主菜单放得下 高 %.0f" % main.menu._left.get_combined_minimum_size().y)
	for i in 3:
		main.menu._show_career(i)
		await frames()
		ok(main.menu._right.size.y < 806.0 and main.menu._right.size.x < 1080.0, "生涯第 %d 页放得下 %s" % [i + 1, str(main.menu._right.size)])
	var box: LineEdit = main.menu._right.find_children("*", "LineEdit", true, false)[0]
	Career.data.total.kills = 1
	box.text = code
	buttons("恢复存档")[0].pressed.emit()
	await frames()
	ok(Career.data.total.kills == 1, "恢复前要确认")
	buttons("确定恢复")[0].pressed.emit()
	await frames()
	ok(Career.data.total.kills == 123 and buttons("恢复存档").size() == 1, "恢复成功")
	# --- 新手试玩 ---
	main.menu.show_main()
	buttons("新手试玩")[0].pressed.emit()
	await frames(6)
	var g: Game = main.game
	ok(g != null and g.intro and g.target == 3 and g.difficulty == 0 and g.player.team == 0 and g.time_left > 15.0 and not main.menu.visible, "一键进入短局")
	ok(main._hints.cur.get("s", [""])[0] == "buy", "第一条提示是买枪 %s" % str(main._hints.cur.get("s", [""])[0]))
	PlayerControl.force_captured = true
	main.buy.open()
	ok("一键配装" in main.buy._again.text, "还没买过东西时是一键配装")
	await key(KEY_R)
	var c := g.player
	ok(c.weapons[0] != null and c.weapons[0].id == "k47" and c.armor == 100, "按 R 配齐 %s 护甲 %d 剩 $%d %s" % [c.weapons[0].id if c.weapons[0] else "-", c.armor, c.money, main.buy._msg.text])
	main.buy.close()
	await get_tree().create_timer(2.0).timeout
	ok(main._hints._seen.has("buy"), "做到后换下一条")
	main._pause()
	await frames()
	buttons("关闭新手提示")[0].pressed.emit()
	await frames()
	ok(not main._hints.visible and not get_tree().paused, "可以关掉提示")
	# --- 重买 ---
	g.next_swap = 99
	g._start_round()
	c.reset_gear()
	c.money = 9000
	main.buy.open()
	ok("重复上次购买" in main.buy._again.text, "之后是重复上次购买")
	main.buy.rebuy()
	var nades := c.nades.duplicate()
	ok(c.weapons[0].id == "k47" and c.helmet and nades.size() >= 1, "重复上次购买 %s" % main.buy._msg.text)
	var left := c.money
	main.buy.rebuy()
	ok(c.money == left, "已有的不会重复买")
	main.buy.close()
	c.set_team(1)
	g.next_swap = 99
	g._start_round()
	c.set_team(1)
	c.global_position = g.map.spawns(1)[0]
	c.reset_gear()
	c.money = 9000
	main.buy.open()
	main.buy.rebuy()
	ok(c.weapons[0] != null and c.weapons[0].id == "r4", "换边后买对应的枪 %s" % main.buy._msg.text)
	main.buy.close()
	c.reset_gear()
	c.money = 700
	main.buy.open()
	main.buy.rebuy()
	ok(c.weapons[0] == null and "钱不够买" in main.buy._msg.text, "钱不够时说明 %s" % main.buy._msg.text)
	main.buy.close()
	# 换边后燃烧瓶也要换成对应的燃烧弹；只补了护甲的回合不会冲掉记住的整套
	main.buy._last = ["k47", "helmet", "molly", "flash", "flash"]
	main.buy._now = ["kevlar"]
	g.round_began.emit()
	c.reset_gear()
	c.money = 9000
	main.buy.open()
	main.buy.rebuy()
	ok(c.weapons[0] != null and c.weapons[0].id == "r4" and "inc" in c.nades and c.nades.count("flash") == 2, "记住的是整套，燃烧弹也买到 %s" % main.buy._msg.text)
	c.reset_gear()
	c.money = 2600
	main.buy._refresh()
	main.buy.rebuy()
	ok(c.weapons[0] != null and c.weapons[0].id != "r4" and not "钱不够买 R4" in main.buy._msg.text, "买不起上次的枪就换一把 %s" % main.buy._msg.text)
	main.buy.close()
	c.set_team(0)
	var lag := Lag.new()
	main.buy.game = lag
	c.reset_gear()
	c.money = 3500
	main.buy._last = ["k47", "helmet", "flash", "flash", "smoke"]
	main.buy._refresh()
	main.buy._now = []
	main.buy.rebuy()
	var cost := 0
	for id: String in main.buy._now:
		cost += lag.price_of(c, id)
	ok("k47" in main.buy._now and cost <= 3500 and not "helmet" in main.buy._now, "联机时不会谎报买到的东西 $%d %s" % [cost, main.buy._msg.text])
	main.buy.game = g
	lag.free()
	# --- 试玩不计入生涯；正式对局计入 ---
	g.history.append({team = 0, group = 0, reason = "elim", round = 1, kills = 0, died = false, by = []})
	g.score = [3, 0]
	g.state = Game.State.OVER
	main._on_over(0)
	ok(Career.data.total.kills == 123 and Settings.intro_done, "试玩不计入生涯")
	main.to_menu()
	await frames()
	ok(buttons("新手试玩").is_empty(), "玩过之后主菜单不再突出试玩")
	Career.data = Career.blank()
	for i in 4:
		Settings.difficulty = 2
		main.start_match()
		await frames(3)
		g = main.game
		var me := g.player
		me.kills = 10 + i
		me.deaths = 4
		me.rec.shots = 100
		me.rec.hits = 30
		me.rec.multi = [2, 1, 1, 1, 0, 1]
		me.rec.guns = {"n96": {shots = 5, hits = 5, heads = 0, kills = 5, dmg = 500}}
		me.rec.longest = 33.3
		for r in 6:
			g.history.append({team = 0, group = 0, reason = "elim", round = r, kills = 1, died = false, by = []})
		g.state = Game.State.OVER
		main._on_over(g.group(me) if i < 3 else 1 - g.group(me))
		await frames()
		if i == 0:
			ok(main.menu.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return "完成挑战" in l.text), "结算页显示完成的挑战")
		if i == 3:
			ok(main.menu.find_children("*", "Label", true, false).any(func(l: Label) -> bool: return "平均" in l.text), "结算页和最近几场比较")
		main.to_menu()
	d = Career.data
	ok(d.total.matches == 4 and d.total.wins == 3 and d.total.kills == 46 and d.total.hard_wins == 3 and d.total.multi5 == 4 and d.total.multi3 == 8 and d.best.streak == 3 and d.streak == 0 and d.maps.town.n == 4 and d.guns.n96.k == 20 and d.last.size() == 4, "累计正确 %s" % str(d.total))
	Career.load_file()
	ok(Career.data.total.kills == 46, "已经存盘")
	Settings.practice_count = 1
	main.start_practice()
	await frames(4)
	ok(Career.record(main.game, true, 1).is_empty() and Career.data.total.matches == 4, "训练场不计入")
	main.to_menu()
	await frames()
	for p: String in files:
		if keep.has(p):
			put(p, keep[p])
		elif FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
	print("career: 失败 ", fails)
	get_tree().quit(1 if fails else 0)
