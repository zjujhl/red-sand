extends Node
## 界面流程：改键、死亡竞赛开局与结算、再来一局。godot --headless --path . res://tests/ui.tscn
var fails := 0
var main: Node

func ok(c: bool, w: String) -> void:
	print(("ok   " if c else "FAIL ") + w)
	fails += int(not c)

func frames(n := 3) -> void:
	for i in n:
		await get_tree().process_frame

func press(code: int) -> void:
	for d in [true, false]:
		var e: InputEvent
		if code > 0:
			e = InputEventKey.new()
			e.physical_keycode = code as Key
		else:
			e = InputEventMouseButton.new()
			e.button_index = -code as MouseButton
		e.pressed = d
		Input.parse_input_event(e)
		await frames(2)

func buttons(text: String) -> Array:
	return main.menu.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.is_visible_in_tree() and b.text == text)

func _ready() -> void:
	var keep := FileAccess.get_file_as_string(Settings.PATH)      # 测试会存盘，结束时还原
	var had := FileAccess.file_exists(Settings.PATH)
	Settings.reset_binds()
	Settings.map_id = "town"
	Settings.bots_per_team = 3
	Settings.dm_minutes = 5
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await frames()
	main.menu._show_keys()
	await frames()
	buttons("R")[0].pressed.emit()
	await press(KEY_F)
	ok(Settings.key("reload") == "F" and buttons("F").size() == 1, "点按钮后按 F 改键")
	buttons("G")[0].pressed.emit()
	await press(KEY_ESCAPE)
	ok(Settings.key("drop") == "G" and main.menu._wait.is_empty(), "Esc 取消")
	buttons("G")[0].pressed.emit()
	await press(-MOUSE_BUTTON_MIDDLE)
	ok(Settings.key("drop") == "中键", "绑定鼠标中键")
	buttons("Q")[0].pressed.emit()
	await press(KEY_DELETE)
	ok(Settings.key("lastweapon") == "未设置", "Delete 清空")
	buttons("Tab")[0].pressed.emit()
	await press(KEY_E)
	ok(Settings.key("score") == "E" and Settings.key("use") == "未设置", "冲突转移")
	var cf := ConfigFile.new()
	cf.load(Settings.PATH)
	ok(cf.get_value("keys", "reload") == [int(KEY_F), 0], "已存盘")
	buttons("恢复默认")[0].pressed.emit()
	await frames()
	# 新版本多出来的键撞上玩家自己改过的键：换一个空着的
	cf = ConfigFile.new()
	cf.set_value("keys", "drop", [int(KEY_F), 0])
	Settings.reset_binds()
	Settings._load_binds(cf)
	ok(Settings.binds.drop[0] == KEY_F and Settings.binds.tool_charge[0] not in [0, int(KEY_F)] and Settings.binds.values().filter(func(q: Array) -> bool: return q[0] == Settings.binds.tool_charge[0]).size() == 1, "新道具键让开玩家改过的键：%s" % Settings.key("tool_charge"))
	Settings.reset_binds()
	# 每一页都要放得下（画布 1600×900）
	for q: Array in [["常规", main.menu._show_settings], ["画面", main.menu._show_video], ["按键", main.menu._show_keys], ["说明", main.menu._show_help], ["远征说明", func() -> void:
		main.menu._help_tab = 1
		main.menu._show_help()
		main.menu._help_tab = 0], ["一镇一夜的说明", func() -> void:
		main.menu._help_tab = 2
		main.menu._show_help()
		main.menu._help_tab = 0], ["敌人的打法", func() -> void:
		main.menu._help_tab = 3
		main.menu._show_help()
		main.menu._help_tab = 0], ["特殊敌人", func() -> void:
		main.menu._help_tab = 4
		main.menu._show_help()
		main.menu._help_tab = 0], ["对局", main.menu._show_setup], ["训练场", main.menu._show_practice]]:
		q[1].call()
		await frames(4)
		var r: Rect2 = main.menu._right.get_global_rect()
		ok(r.end.x <= 1590.0 and r.size.y + 84.0 <= 900.0, "“%s”放得下 %s" % [q[0], r])
	await frames()
	ok(Settings.key("reload") == "R" and Settings.key("use") == "E", "恢复默认")
	main.menu._show_settings()
	await frames()
	ok(main.menu._right.size.y < 806.0, "常规页放得下 高 %.0f" % main.menu._right.size.y)   # 900 减去上边距 84
	main.menu._show_setup()
	await frames()
	buttons("7")[0].pressed.emit()
	ok(Settings.first_to == 7, "选先赢 7 回合")
	main.menu._show_video()
	await frames()
	ok(main.menu._right.size.y < 806.0, "画面页放得下 高 %.0f" % main.menu._right.size.y)   # 900 减去上边距 84
	var was := Settings.render_scale
	buttons("75%")[0].pressed.emit()
	buttons("144")[0].pressed.emit()
	ok(is_equal_approx(get_tree().root.scaling_3d_scale, 0.75) and get_tree().root.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR and Engine.max_fps == 144, "渲染分辨率与帧率上限生效")
	Settings.quality = 0
	Settings.render_scale = was
	Settings.fps_cap = 0
	Settings.apply()
	ok(get_tree().root.msaa_3d == Viewport.MSAA_DISABLED and get_tree().root.scaling_3d_scale == was / 100.0, "低画质关闭多重采样")
	for i in 990:
		Perf.add(10000)
	for i in 10:
		Perf.add(100000)
	var st := Perf.stats()
	ok(absf(st[0] - 91.7) < 0.1 and absf(st[1] - 10.0) < 0.01 and st[2] == 100.0 and st[3] == 10, "帧时间统计 %s" % str(st))
	for i in 7000:
		Perf.add(10000)
	ok(absf(Perf._sum / 1e6 - 60.0) < 0.1 and Perf.stats()[3] == 0, "只保留最近 60 秒")
	Settings.player_name = "张三丰"
	var rep := Perf.report()
	ok("平均 100 帧" in rep and "张三丰" not in rep, "性能报告")
	var said := [""]
	await Perf.bench(func(t: String) -> void: said[0] = t, 0.2)
	ok(Perf.test.size() == 2 and Settings.render_scale == was and get_tree().root.scaling_3d_scale == was / 100.0 and "画面测试" in said[0] and said[0] in Perf.report(), "画面测试，结束后恢复原设置")
	print(rep)
	main.menu._show_dm()
	await frames()
	buttons("开始")[0].pressed.emit()
	await frames(8)
	var g: Game = main.game
	ok(g != null and g.dm and g.chars.size() == 6 and not main.menu.visible, "死亡竞赛开局")
	main._pause()
	main.menu._show_keys()
	await frames()
	buttons("空格")[0].pressed.emit()
	await press(KEY_ESCAPE)
	ok(get_tree().paused and main.menu.visible, "改键时按 Esc 不会退出暂停")
	main._resume()
	g.player.kills = 9
	g.time_left = 0.01
	for i in 5:
		await get_tree().physics_frame
	await frames()
	ok(main.menu.mode == "over" and buttons("我的数据").size() == 1 and main.hud.show_score, "结算页")
	buttons("我的数据")[0].pressed.emit()
	await frames()
	ok(main.menu._view.visible and not main.hud.show_score, "切到个人数据")
	buttons("再来一局")[0].pressed.emit()
	await frames(8)
	ok(main.game != g and main.game.dm and main.game.state == Game.State.LIVE and main.menu._view == null, "再来一局仍是死亡竞赛")
	main.to_menu()
	await frames()
	ok(absf(main._chat.size.y - 42.0) < 4.0 and main._chat.size.x == 520.0 and main._chat.position.y > 600.0, "聊天框位置 %s" % main._chat.get_rect())
	stored()
	await exped_pages()
	main.menu.show_lan()
	ok(Net.open_room() == "", "创建房间")
	main.menu.show_room()
	Net.set_option("bots", true)
	for dm: bool in [false, true]:
		Net.set_option("dm", dm)
		await get_tree().process_frame
		await get_tree().process_frame
		ok(main.menu._right.size.y < 806.0, "房间页放得下 高 %.0f" % main.menu._right.size.y)   # 900 减去上边距 84
	await exped_room()
	Net._links[9] = 0.0
	Net._budget[9] = 60.0
	Net.lobby.players.append({peer = 9, name = "捣乱的人", team = 1, ready = false, ping = 12, loaded = false})
	Net._tokens[9] = "x"
	Net.push_lobby()
	await get_tree().process_frame
	await get_tree().process_frame
	ok(main.menu._right.size.y < 806.0, "有玩家时放得下 高 %.0f" % main.menu._right.size.y)   # 900 减去上边距 84
	buttons("移出")[0].pressed.emit()
	await frames()
	ok(Net.lobby.players.size() == 2 and buttons("确定移出？").size() == 1, "移出前要再点一次")
	buttons("确定移出？")[0].pressed.emit()
	await frames()
	ok(Net.lobby.players.size() == 1 and Net._banned.has("x") and buttons("移出").is_empty(), "已移出")
	main.to_menu()
	ok(not Net.active() and main.menu.mode == "main", "关闭房间")
	main.start_match()
	await frames(4)
	ok(not main.game.dm and main.game.state == Game.State.FREEZE and main.game.target == 7, "普通对局，先赢 7 回合")
	main.to_menu()
	await frames()
	if had:
		var f := FileAccess.open(Settings.PATH, FileAccess.WRITE)
		f.store_string(keep)
		f.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	print("ui: 失败 ", fails)
	get_tree().quit(fails)

## 左右两栏都放得下，卡片里的字不出框
func fits(n: String) -> void:
	await frames(3)
	var m: Menu = main.menu
	var l := m._left.get_combined_minimum_size()
	ok(m._right.size.y < 806.0 and m._right.size.x < 1000.0 and l.y < 752.0 and l.x < 400.0, "%s放得下 右 %.0f×%.0f 左 %.0f×%.0f" % [n, m._right.size.x, m._right.size.y, l.x, l.y])
	var out := []
	for b: Button in m._right.find_children("*", "Button", true, false):
		if b.get_child_count() > 0 and b.get_child(0) is VBoxContainer:
			var box: VBoxContainer = b.get_child(0)
			var h := box.get_combined_minimum_size().y - (24.0 if box.get_child(-1).text == "" else 0.0)   # 最后一行平时空着
			if h > b.size.y - 16.0:
				out.append("%s 缺 %.0f" % [box.get_child(0).get_child(0).text, h + 16.0 - b.size.y])
	ok(out.is_empty(), "%s卡片里的字不出框 %s" % [n, "，".join(out)])

## 远征的每一页，都用最长的内容
func exped_pages() -> void:
	var m: Menu = main.menu
	Expedition.new("town").save(false)        # 有没打完的一轮时，多一个按钮
	Settings.exp_mode = ""
	m.exp.show_start()
	await fits("出发页，五关远征")
	Settings.exp_mode = "town"
	m.exp.show_start()
	await fits("出发页")
	ok(main.menu.find_children("*", "Button", true, false).any(func(b: Button) -> bool: return b.is_visible_in_tree() and b.text.begins_with("接着上次")), "能接着上次的打")
	Expedition.forget("solo")
	var keep := Career.data.duplicate(true)
	Career.data.best.exp_ladder = 5
	m.exp.run.diff = 1
	m.exp.run.ladder = 5
	m.exp.show_start(true)
	await fits("出发页，加码全开")
	var today := Expedition.today()
	for sc: int in [-2, -1, 5000]:
		Career.data.daily = {} if sc == -2 else {today: {day = today, score = sc, stages = 5, left = 3, kills = 40, secs = 700}}
		m.exp.show_daily(Expedition.code({day = today, score = 5873, stages = 5, left = 3, kills = 47, secs = 512}))
		await fits("每日远征 %d" % sc)
	var dr := Expedition.new("", today)
	dr.over = true
	dr.won = true
	for i in 5:
		dr.log.append({kind = "raid", map = "town", win = true, why = "头目倒下", secs = 100.0, kills = 9, lost = [], gifts = ["perk"], new = ""})
	m.exp.show_result(dr, false, [["新纪录：每日远征 5873 分", true], ["完成挑战：每天一局 · 铜", true]])
	await fits("每日远征总结")
	Career.data = keep
	var r := Expedition.new("town")
	var ps: Array = Expedition.PERKS.keys()
	ps.sort_custom(func(x: String, y: String) -> bool: return Expedition.perk_text(x).length() > Expedition.perk_text(y).length())
	for x: Dictionary in r.members:
		x.died = {stage = 3, place = "B 区平台后面", by = "独眼龙", w = "k47", head = true, dist = 38.0}
		x.alive = false
	for i in 4:
		r.log.append({kind = "ambush", map = "town", win = true, why = "头目倒下，全员撤出", secs = 188.0, kills = 12, lost = r.members.map(func(x: Dictionary) -> String: return Expedition.label(x)), gifts = ["perk", "supply", "recruit"], new = "山雀"})
	r.stage = 2
	r.captain.hurt = true
	r.deal()
	for c: Dictionary in r.cards:
		c.kind = "rescue"
		c.who = "山雀"
		c.intel = "night" if Expedition.INTEL.has("night") else Expedition.INTEL.keys()[-1]
		c.gifts = ["person", "perk", "supply"]
	r.perks.assign(ps.slice(0, 5))
	r.offers()
	r.captain.offer = ps.slice(5, 8)
	r.due = true
	m.exp.show_result(r)
	await fits("结算页")
	ok(m.exp._cards.size() == 3, "三选一")
	r.due = false
	m.exp._cards.clear()
	for i in range(0, ps.size(), 3):
		var v := m._panel("强化")
		for p: String in ps.slice(i, i + 3):
			v.add_child(m.exp._card(p))
		await fits("强化卡 %d" % i)
	r.over = true
	r.perks.assign(ps.slice(0, 5))
	r.log.append(r.log[0].merged({win = false, why = "全队倒下"}, true))
	m.exp.show_result(r)
	await fits("总结页")
	m.show_main()
	await frames()

func exped_room() -> void:
	var m: Menu = main.menu
	var ids: Array = GameMap.LIST.map(func(q: Dictionary) -> String: return q.id)
	var was := Settings.map_id
	ok(Net.set_exped(true) == "" and Towns.is_town(Net.lobby.map) and Net.run.map_id() == Net.lobby.map, "房间改成远征，第一关是 %s" % Towns.title(Net.lobby.map))
	Net.set_exped(false)
	ok(Net.lobby.map == Settings.map_id, "切回对战，还是选好的图")
	Settings.map_id = ids[(ids.find(was) + 1) % ids.size()]
	Net.lobby.map = Settings.map_id
	Net.set_exped(true)
	for i in 3:
		Net.lobby.players.append({peer = 20 + i, name = "名字有十二个字的朋友啊" + "甲乙丙"[i], team = 1, ready = i > 0, ping = 120, loaded = false, slot = i + 1})
	Net.push_lobby()
	await fits("远征房间")
	Settings.exp_mode = ""
	Net.new_run()
	Net.push_lobby()
	await fits("远征房间，五关远征")
	Settings.exp_mode = "town"
	Net.new_run()
	Net.push_lobby()
	Expedition.new("town").save(true)
	Net.push_lobby()
	await fits("远征房间，有没打完的一轮")
	Expedition.forget("room")
	Net.set_exped(false)
	Net.set_exped(true)
	var keep := Career.data.duplicate(true)
	Career.data.best.exp_ladder = 5
	Net.run.diff = 1
	Net.run.ladder = 4
	Net.push_lobby()
	m.show_room()
	await fits("远征房间，加码")
	for q: Array in [["加码 4 / 5", 1, 5], ["困难", 2, 5], ["简单", 0, 0]]:
		var b: Array = m._right.find_children("*", "Button", true, false).filter(func(x: Button) -> bool: return x.is_visible_in_tree() and x.text == q[0])
		ok(b.size() == 1, "有“%s”" % q[0])
		if b.size() == 1:
			b[0].pressed.emit()
			await frames(5)
			ok(Net.lobby.exp.diff == q[1] and Net.lobby.exp.ladder == q[2], "点“%s”后房间里都知道 %s" % [q[0], [Net.lobby.exp.diff, Net.lobby.exp.ladder]])
	Career.data = keep
	Net.lobby.players.resize(1)
	Net.lobby.map = was                    # 打到别的图去了
	Net.end_match()
	ok(Net.lobby.map == Net.run.map_id() and Net.run.stage == 0, "回到房间后，起始地图对得上")
	Settings.map_id = was
	Net.lobby.map = was
	Net.set_exped(false)
	m.show_room()
	await frames()

## 每一项设置都存得住，直接关窗口也不丢
func stored() -> void:
	var was := {}
	for k: String in Settings._KEYS:
		was[k] = Settings.get(k)
	var want := {sensitivity = 2.5, zoom_sens = 0.7, volume = 0.3, fov = 80.0, quality = 2, render_scale = 75, fps_cap = 144, crosshair_color = 3, first_to = 7, difficulty = 2, team = 1, bots_per_team = 3, map_id = "frost", practice_mode = 1, practice_count = 6, dm_minutes = 15, player_name = "改过的名字", last_ip = "10.0.0.8"}
	for k: String in was:
		Settings.set(k, want.get(k, not was[k] if was[k] is bool else was[k]))
	var old: Array = Settings.binds.chat.duplicate()
	Settings.bind("chat", 0, KEY_F9)
	var keep_keys := Settings.binds.duplicate(true)
	get_tree().root.propagate_notification(NOTIFICATION_WM_CLOSE_REQUEST)
	var s: Node = load("res://scripts/settings.gd").new()
	add_child(s)
	var bad := []
	for k: String in was:
		if s.get(k) != Settings.get(k):
			bad.append(k)
	ok(bad.is_empty() and s.binds == keep_keys, "关掉重开后设置都还在 %s" % ", ".join(bad))
	s.queue_free()
	for k: String in was:
		Settings.set(k, was[k])
	Settings.binds.chat = old
	Settings.apply_binds()
	Settings.apply()
