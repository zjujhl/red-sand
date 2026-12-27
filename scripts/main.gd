extends Node
## 入口：地图常驻，负责菜单 <-> 比赛切换。

var map: GameMap
var game: Game
var pc: PlayerControl
var hud: Hud
var buy: BuyMenu
var menu: Menu
var _hints: Hints
var exp_hud: ExpHud
var _view: ReplayView             # 正在放回放
var menu_cam := Camera3D.new()
var ui := CanvasLayer.new()
var _t := 0.0
var _args := {}
var map_id := ""
var amb := AudioStreamPlayer.new()
var _loading: Control
var _chat: LineEdit          # 联机时的聊天输入框
var _retrying := false        # 正在自动重连
var _retry_why := ""
var _net_gen := 0            # 第几次联机开局；载入途中又变了就放弃旧的

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		_args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	_load_map(Settings.map_id if Web.has_map(Settings.map_id) else Web.first)
	Settings.changed.connect(func() -> void: map.apply_quality(Settings.quality))
	menu_cam.fov = 60.0
	menu_cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(menu_cam)
	add_child(ui)
	menu = Menu.new()
	ui.add_child(menu)
	menu.start_requested.connect(func() -> void: _begin(start_match))
	menu.practice_requested.connect(func() -> void: _begin(start_practice))
	menu.dm_requested.connect(func() -> void: _begin(start_dm))
	menu.rematch_requested.connect(func() -> void:
		if game and game.intro:
			start_intro()
		elif game and game.war:
			start_war()
		else:
			_begin(start_dm if game and game.dm else start_match))
	menu.intro_requested.connect(start_intro)
	menu.exp_requested.connect(start_exp)
	menu.war_requested.connect(start_war)
	menu.exp_map = func() -> String: return map_id
	menu.hints_off.connect(func() -> void: _hints.visible = false)
	menu.page_changed.connect(func(b: bool) -> void:
		if hud:
			hud.board = b)
	_loading = _make_loading()
	ui.add_child(_loading)
	amb.volume_db = -14.0
	amb.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(amb)
	_play_ambience()
	menu.resume_requested.connect(_resume)
	menu.quit_to_menu.connect(to_menu)
	Net.match_begin.connect(_net_begin)
	Net.match_init.connect(_net_init)
	Net.match_back.connect(_net_back)
	Net.lost.connect(_net_lost)
	_chat = _make_chat()
	ui.add_child(_chat)
	to_menu()
	if Web.on:
		await _web_ready()
	if _args.has("smoke"):
		_smoke()

## 网页版：画出第一帧之后再撤掉网页上的载入画面
func _web_ready() -> void:
	for i in 2:
		await RenderingServer.frame_post_draw
	if not _args.has("net"):             # 联机自检不看画面
		await _warm()
	Web.js.hide()
	if bool(Web.js.hasInvite()):          # 从邀请链接打开：直接给出回应码
		menu.join_code(str(Web.js.invited()))

## 网页版：浏览器第一次画某种材质时要现编译，会卡一下。趁画面还被遮着，
## 把整张地图、人物、武器、枪火、烟雾和火焰都先画一遍，对局里就不会卡
func _warm() -> void:
	var box := Node3D.new()
	add_child(box)
	var cam := Camera3D.new()
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cam.far = 900.0
	cam.fov = 100.0
	box.add_child(cam)
	var fx := Effects.new()
	box.add_child(fx)
	var vm := ViewModel.new()
	cam.add_child(vm)
	vm.setup_light(map.sun)
	map.show_all()
	for i in 6:
		cam.position = map.site_center(i % 2) + Vector3.UP * (2.0 if i < 4 else 14.0)
		cam.rotation = Vector3(-0.15 if i < 4 else -0.9, i * PI / 2, 0)
		cam.make_current()
		var at := cam.position + cam.basis * Vector3(0, -1.6, -4.0)
		if i < 2:
			for k in 3:
				var m := CharacterModel.new()
				box.add_child(m)
				m.build(i, k)
				m.set_weapon("k47" if i == 0 else "r4")
				m.position = at + cam.basis.x * (k - 1.0)
		if i < 4:
			vm.build_arms(i % 2)
			vm.set_weapon(["k47", "molly", "s12", "n96"][i])
			vm.shell.visible = true
		if i == 0:
			for w: String in WeaponModel.GUNS:
				for fp in 2:
					var g := WeaponModel.create(w, fp == 1)
					box.add_child(g)
					g.position = at + Vector3.UP
			fx.explosion(at, false)
			fx.smoke_cloud(at, 9.0)
			fx.fire(1, PackedVector3Array([at, at + Vector3.RIGHT]), 9.0)
			fx._fires[1].snd = 99.0         # 不出声
			fx.impact(at + Vector3.UP, cam.basis.z, "sand", -cam.basis.z)
			fx.shell(at + Vector3.UP, Vector3.ZERO)
			fx.tracer(at, at + cam.basis.x * 9.0)
		fx.light(cam.position, Color.WHITE, 0.5, 90.0, 9.0)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
	box.queue_free()
	map.apply_quality(Settings.quality)
	(pc.cam if game and pc else menu_cam).make_current()

func _load_map(id: String) -> void:
	if id == map_id:
		return
	if map:
		remove_child(map)
		map.free()
	map_id = id
	map = GameMap.create(id)
	map.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(map)
	move_child(map, 0)
	map.build(Settings.quality)
	_play_ambience()

func _play_ambience() -> void:
	if not amb.is_inside_tree() or not Sfx.enabled:
		return
	if Sfx.js:
		Sfx.js.ambience(map.ambience(), -14.0)
		return
	amb.bus = "Air"
	amb.stream = Sfx.stream(map.ambience())
	if amb.stream:
		amb.play()

func _make_loading() -> Control:
	var r := ColorRect.new()
	r.color = Color(0.04, 0.036, 0.032)
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var l := UiKit.label("正在载入…", 34)
	l.name = "L"
	l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	r.add_child(l)
	var b := UiKit.button("离开房间", to_menu, 20)
	b.name = "B"
	b.theme = UiKit.theme()
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.anchor_left = 0.5
	b.anchor_right = 0.5
	b.anchor_top = 0.5
	b.anchor_bottom = 0.5
	b.offset_left = -100
	b.offset_right = 100
	b.offset_top = 64
	b.offset_bottom = 112
	r.add_child(b)
	r.visible = false
	return r

## 需要换地图时先显示载入画面，再开始
func _begin(what: Callable) -> void:
	if Settings.map_id != map_id:
		if Web.on:
			Web.js.lock()           # 趁点击还算数先锁住鼠标，载入久了浏览器会拒绝
		_end_game()
		var id := Settings.map_id
		if not await _load_with_cover(id):
			if Web.on:
				Web.js.unlock()
			return
		_loading.visible = false
	what.call()

func _cover(text: String, can_leave := false) -> void:
	_loading.get_node("L").text = text
	_loading.get_node("B").visible = can_leave
	_loading.visible = true
	ui.move_child(_loading, -1)

func _load_with_cover(id: String) -> bool:
	var title := "正在载入 " + Towns.title(id) + " …"
	if Towns.is_town(id):
		title = Towns.title(id) + "\n" + Towns.note(id) + "\n正在搭建镇子 …"
	if Towns.is_war(id):
		title = Towns.title(id) + "战役\n田野和战壕后面是街区，尽头是敌人的指挥部\n正在布置战场 …"
	_cover(title)
	if not Web.has_map(id):
		var gen := _net_gen
		var why: String = await Web.fetch(id, func(s: String) -> void: _loading.get_node("L").text = title + "\n" + s)
		if gen != _net_gen:
			return false
		if why != "":
			to_menu()
			menu.show_error(why, _again)
			return false
		_loading.get_node("L").text = title
	get_tree().paused = false
	await get_tree().process_frame
	await get_tree().process_frame
	_load_map(id)
	if not map.gi_ready:
		var m := map
		await GiLive.bake(m, self, Settings.quality, func(k: float) -> void: _loading.get_node("L").text = title.replace("正在搭建镇子 …", "正在布置光照 %d%%" % int(k * 100)))
		if m != map:
			return false
	if Web.on:
		await _warm()
	await get_tree().physics_frame
	await get_tree().physics_frame
	return true

func to_menu() -> void:
	_net_gen += 1
	Net.close()
	_end_game()
	_loading.visible = false
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	menu.show_main()
	menu_cam.make_current()

func _end_game() -> void:
	if map:
		Night.rise(map)
	Net.host = null
	Net.client = null
	_close_chat(false)
	if game and game.intro and game.history.size() > 0:
		Settings.intro_done = true
		Settings.save()
	for n: Variant in [hud, buy, pc, game, _hints, exp_hud]:
		if is_instance_valid(n):
			n.queue_free()
	_hints = null
	exp_hud = null
	hud = null
	buy = null
	pc = null
	game = null
	if is_instance_valid(_view):          # 正放着回放：收掉。要在 game 清空之后，等着它的那一头才知道对局没了
		_view.finish()
	if Web.on:
		Web.js.setPlaying(false)

func start_practice() -> void:
	start_match("practice")

func start_intro() -> void:
	if not Towns.is_town(map_id):     # 用已经载入的地图，点了就进
		Settings.map_id = map_id
	_begin(start_match.bind("intro"))

func start_dm() -> void:
	start_match("dm")

func start_match(kind := "") -> void:
	var practice := kind == "practice"
	if Web.on:
		Web.js.lock()               # 趁点击还算数先锁住鼠标，载入久了浏览器会拒绝
	if Settings.map_id != map_id:
		_load_map(Settings.map_id)
	_end_game()
	menu.hide_menu()
	get_tree().paused = false
	game = Game.new()
	game.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(game)
	game.setup(map)
	game.map_id = map_id
	var side := Settings.team if Settings.team < 2 else randi() % 2
	if kind == "intro":
		game.start_intro()
	elif practice:
		Dummy.mode = Settings.practice_mode
		Dummy.armored = Settings.practice_armor
		game.start_practice(side, Settings.practice_count)
	else:
		game.set_length(Settings.first_to)
		game.start_match(side, Settings.bots_per_team, Settings.difficulty, true, Settings.dm_minutes if kind == "dm" else 0.0)
	_enter()

## 远征：打 run 当前这一关。地图不同就先载入
func start_exp(run: Expedition) -> void:
	_again = start_exp.bind(run)
	await _start_exp(run)
	_again = Callable()

var _again := Callable()         # 地图没下载成时，再试一次要做的事
func _start_exp(run: Expedition) -> void:
	if Web.on:
		Web.js.lock()
	_end_game()
	menu.hide_menu()
	get_tree().paused = false
	if run.map_id() != map_id:
		if not await _load_with_cover(run.map_id()):
			if Web.on:
				Web.js.unlock()
			return
		_loading.visible = false
	var g := ExpGame.new()
	game = g
	g.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(g)
	g.setup(map)
	g.map_id = map_id
	if run.daily != "" and not run.practice:
		Career.daily_begun(run.daily)
	g.start_run(run)
	_enter()
	_ahead(run)

## 大战役。再来一局时换一张战场
func start_war() -> void:
	_again = start_war
	if Web.on:
		Web.js.lock()
	var l: Array = Towns.wars().filter(func(i: String) -> bool: return i != map_id)
	var id: String = map_id if Towns.is_war(map_id) and not (game and game.war) or l.is_empty() else l.pick_random()
	_end_game()
	menu.hide_menu()
	get_tree().paused = false
	if id != map_id:
		if not await _load_with_cover(id):
			if Web.on:
				Web.js.unlock()
			return
		_loading.visible = false
	var g := WarGame.new()
	game = g
	g.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(g)
	g.setup(map)
	g.map_id = map_id
	g.start_war(Settings.difficulty, war_size(), true, Settings.war_role)
	_enter()
	_again = Callable()

static func war_size() -> int:
	return Settings.war_size if Settings.war_size > 0 else (25 if Web.on else 50)

## 网页版：趁打这一关先下载后面可能用到的素材
func _ahead(run: Expedition) -> void:
	if run.mode == "" and run.stage < Expedition.LENGTH - 1:
		for l: Dictionary in Towns.LOOKS.values():
			Web.ahead(l.pack)

## 角色已就位：接上操作、界面
func _enter() -> void:
	Perf.mark()
	pc = PlayerControl.new()
	pc.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(pc)
	pc.setup(game.player, game)
	pc.on_spawn()
	if Web.on:
		Web.js.setPlaying(true)
	hud = Hud.new()
	hud.theme = UiKit.theme()
	hud.process_mode = Node.PROCESS_MODE_PAUSABLE
	ui.add_child(hud)
	hud.setup(game, pc)
	buy = ExpPick.new() if game.exped else BuyMenu.new()
	buy.process_mode = Node.PROCESS_MODE_PAUSABLE
	ui.add_child(buy)
	buy.setup(game, pc)
	if game.war:
		exp_hud = WarHud.new()
		exp_hud.theme = UiKit.theme()
		exp_hud.process_mode = Node.PROCESS_MODE_PAUSABLE
		ui.add_child(exp_hud)
		exp_hud.setup(game, pc)
		game.notice.emit("你是一班班长，七个人跟着你。%s 下命令，按住 %s 看战场" % ["%s - %s" % [Settings.key("cmd1"), Settings.key("cmd5")], Settings.key("score")])
	if game.exped:
		exp_hud = ExpHud.new()
		exp_hud.theme = UiKit.theme()
		exp_hud.process_mode = Node.PROCESS_MODE_PAUSABLE
		ui.add_child(exp_hud)
		exp_hud.setup(game, pc)
		buy.visibility_changed.connect(func() -> void:       # 单机时世界停着，要叫它们重画一次
			hud.queue_redraw()
			exp_hud.queue_redraw())
		var now: Dictionary = game.run.now if not game.net or Net.is_host() else Net.lobby.exp.now
		if now.intel == "night" or now.kind == "town":
			var n := Night.new()
			game.add_child(n)
			n.start(game, pc)
	ui.move_child(menu, -1)
	if not game.net and not game.practice and not game.intro and not game.war and Settings.replay:      # 单机也录：没有人要发，只留着自己看
		var h := NetHost.new()
		h.game = game
		h.rec = Recorder.new(h)
		game.add_child(h)
		Net.host = h
	Net.clip = PackedByteArray()
	game.match_over.connect(_on_over)
	if game.intro:
		_hints = Hints.new()
		_hints.theme = UiKit.theme()
		_hints.process_mode = Node.PROCESS_MODE_PAUSABLE
		ui.add_child(_hints)
		_hints.setup(game, pc)
		ui.move_child(menu, -1)
	if game.dm:
		game.notice.emit("死亡竞赛：击杀最多的人获胜，按 [%s] 随时换枪" % Settings.key("buy") + ("，按 [%s] 聊天" % Settings.key("chat") if game.net else ""))
	elif game.player.has_bomb:
		game.notice.emit("你携带着炸药包，前往 A 或 B 包点安放")
	elif game.net:
		game.notice.emit("按 [%s] 和大家聊天" % Settings.key("chat"))
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

# ---------- 联机 ----------

func _net_begin() -> void:
	_net_gen += 1
	var gen := _net_gen
	var id: String = Net.lobby.map
	if not Towns.known(id):
		_net_lost("房主选择了本机没有的地图")
		return
	_end_game()
	menu.hide_menu()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if not await _load_with_cover(id):
		return
	if gen != _net_gen or not Net.active():
		return
	_cover("等待其他玩家载入 …" if Net.is_host() else "等待房主 …", true)
	Net.loaded()
	if not Net.is_host():
		return
	var limit := 25.0                       # 超时的人载入完再进场
	while limit > 0.0 and not Net.all_loaded():
		await get_tree().process_frame
		limit -= get_process_delta_time()
		if gen != _net_gen or not Net.active():
			return
	await get_tree().physics_frame
	var lb := Net.lobby
	game = ExpGame.new() if lb.exped else Game.new()
	game.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(game)
	game.setup(map)
	game.map_id = id
	var h := NetHost.new()
	h.game = game
	game.add_child(h)
	h.rec = Recorder.new(h)
	Net.host = h
	if lb.exped:
		(game as ExpGame).start_party(Net.run, lb.players.map(func(p: Dictionary) -> Dictionary: return {peer = p.peer, name = p.name, token = Net.token(p.peer), slot = p.slot, gun = p.get("gun", ""), spec = p.get("spec", "")}))
		Net.share_run()                          # 谁扮演谁已经定了
		Net.push_lobby()
		_ahead(Net.run)
	else:
		game.set_length(lb.first_to)
		game.start_net(lb.players, lb.per_team, lb.diff, lb.minutes if lb.dm else 0.0, lb.bots)
	for p: Dictionary in lb.players:
		if p.peer != 1 and p.loaded:
			h.on_loaded(p.peer)
	_loading.visible = false
	_enter()

func _net_init(d: Dictionary) -> void:
	if game or Net.is_host():
		return
	var g := NetGame.new()
	g.process_mode = Node.PROCESS_MODE_PAUSABLE
	game = g
	add_child(g)
	g.setup(map)
	g.map_id = map_id
	g.start(d)
	Net.client = g
	_loading.visible = false
	_enter()
	if g.exped:
		_ahead(Expedition.from(Net.lobby.exp))
	if g.state == Game.State.OVER:          # 进来时比赛刚好结束
		_on_over(d.winner, true)

func _net_back() -> void:
	_net_gen += 1
	_end_game()
	_loading.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	menu.show_room()
	menu_cam.make_current()

func _net_lost(why: String) -> void:
	if _retrying:
		_retry_why = why
		return
	var again := Net.retry_to
	to_menu()
	if again != "":
		_reconnect(again)
	else:
		menu.show_lan(why, true)

## 比赛中掉线：自动重试，成功后由正常的中途加入流程进场，回到原来的位置
func _reconnect(addr: String) -> void:
	_net_gen += 1
	var gen := _net_gen
	var end := Time.get_ticks_msec() + 25000
	_retrying = true
	_retry_why = ""
	_cover("与房主的连接断开了，正在重新连接 …", true)
	while gen == _net_gen and Time.get_ticks_msec() < end:
		if Net.join_room(addr) != "":
			break
		while gen == _net_gen and Net.mode == Net.Mode.CLIENT and Net.me().is_empty() and Time.get_ticks_msec() < end:
			await get_tree().process_frame
		if gen != _net_gen:
			break
		if not Net.me().is_empty():
			_retrying = false
			if not Net.lobby.started:            # 房主已经回到房间
				_loading.visible = false
				menu.show_room()
			return
		if Net.refused:
			break
		await get_tree().create_timer(1.0, true).timeout
	_retrying = false
	if gen == _net_gen:
		var why := _retry_why if Net.refused else "与房主的连接断开了，没能重新连上"
		to_menu()
		menu.show_lan(why, true)

func _make_chat() -> LineEdit:
	var e := LineEdit.new()
	e.theme = UiKit.theme()
	e.placeholder_text = "对所有人说…（回车发送，Esc 取消）"
	e.max_length = 80
	e.anchor_bottom = 0.81            # 压在聊天记录下面
	e.anchor_top = 0.81
	e.offset_left = 28
	e.offset_right = 548
	e.offset_top = 0
	e.offset_bottom = 42
	e.visible = false
	e.text_submitted.connect(func(t: String) -> void:
		Net.say(t)
		_close_chat())
	return e

func _open_chat() -> void:
	buy.close()
	_chat.text = ""
	var at := 1.0 if game and game.exped else 0.81         # 远征左边一列长，聊天框放到血量上面
	_chat.anchor_top = at
	_chat.anchor_bottom = at
	_chat.offset_top = -124.0 if at == 1.0 else 0.0
	_chat.offset_bottom = _chat.offset_top + 42.0
	_chat.visible = true
	ui.move_child(_chat, -1)
	Input.mouse_mode = Input.MOUSE_MODE_CONFINED_HIDDEN
	_chat.grab_focus()

func _close_chat(capture := true) -> void:
	if _chat and _chat.visible:
		_chat.release_focus()
		_chat.visible = false
		if capture:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _on_over(winner_group: int, late := false) -> void:
	buy.close()
	_close_chat(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if game.exped:
		if Net.is_host():
			Net.run.save(true)
			Net.share_run()
			Net.push_lobby()
		elif not game.net:
			game.run.save(false)
		var run: Expedition = Net.run if Net.is_host() else (Expedition.from(Net.lobby.exp) if game.net else game.run)
		var news := []
		if run.over and not late:
			news = Career.record_exp(run, int(Net.mine().get("kills", 0)) if game.net else run.captain.kills)
		if not late and not await _best_shot():
			return
		if game.net:                          # 看回放的时候，别人可能已经投了票
			run = Net.run if Net.is_host() else Expedition.from(Net.lobby.exp)
		menu.exp.show_result(run, game.net, news)
		return
	if game.war:
		var was := game
		var lines := Career.record_war(game)
		await get_tree().create_timer(2.5).timeout
		if game != was:
			return
		menu.show_war(game, lines)
		return
	var mine := game.group(pc.c)
	if _hints and is_instance_valid(_hints):
		_hints.queue_free()
		_hints = null
	var lines := []
	if game.intro:
		Settings.intro_done = true
		Settings.save()
		lines = [["试玩完成。点“返回主菜单 → 开始对局”，可以选地图、难度和回合数。", true]]
	elif not late:
		lines = Career.record(game, game.ranking()[0] == pc.c if game.dm else winner_group == mine, int(Net.lobby.get("diff", 1)) if game.net else game.difficulty)
	if not late and not game.intro and not await _best_shot():
		return
	if game.dm:
		var n := game.ranking().find(pc.c) + 1
		menu.show_over("第 %d 名" % n, n <= 3, "击杀 %d    死亡 %d" % [pc.c.kills, pc.c.deaths], game, lines)
		return
	var win := winner_group == mine
	menu.show_over("胜利" if win else "失败", win, "%d : %d" % [game.score[mine], game.score[1 - mine]], game, lines)

## 放这一局最精彩的一击，放完或者跳过才返回；期间对局没了（房主重开、断线）返回 false
func _best_shot() -> bool:
	var g := game
	if g.net and not Net.is_host():               # 房主先发片段再宣布结束，网络抖时可能晚一点
		var till := Time.get_ticks_msec() + 700
		while Settings.replay and Net.clip.is_empty() and Time.get_ticks_msec() < till:
			await get_tree().process_frame
			if game != g:
				return false
	var clip := {}
	if Settings.replay:
		if g.net and not Net.is_host():
			clip = Recorder.unpack(Net.clip)
		elif Net.host and Net.host.rec:
			Net.host.rec.cut()
			clip = Net.host.rec.best.get("clip", {})
	Net.clip = PackedByteArray()
	if clip.is_empty() or clip.map != map_id:
		return true
	for n: Variant in [hud, exp_hud, pc.cam, g]:
		if is_instance_valid(n):
			n.visible = false
	pc.process_mode = Node.PROCESS_MODE_DISABLED
	for n in g.get_children():                    # 天色归回放管
		if n is Night:
			n.process_mode = Node.PROCESS_MODE_DISABLED
	if Web.on:
		Web.js.setPlaying(false)
	var v := ReplayView.new()
	v.theme = UiKit.theme()
	ui.add_child(v)
	_view = v
	v.setup(map, self, clip)
	await v.over
	_view = null
	if game != g:
		return false
	for n: Variant in [hud, exp_hud, pc.cam, g]:
		if is_instance_valid(n):
			n.visible = true
	pc.process_mode = Node.PROCESS_MODE_PAUSABLE
	for n in g.get_children():
		if n is Night:
			n.process_mode = Node.PROCESS_MODE_INHERIT
	pc.cam.make_current()
	return true

func _resume() -> void:
	menu.hide_menu()
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _pause() -> void:
	if _args.has("night") or _args.has("war"):                  # 自检时浏览器锁不住鼠标，照样往下演
		return
	buy.close()
	_close_chat(false)
	get_tree().paused = not game.net        # 联机时比赛照常进行
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	menu.show_pause(game.net, _hints != null and is_instance_valid(_hints) and _hints.visible, game.exped, game.war)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and game and game.state != Game.State.OVER and not menu.visible and not _args.has("smoke"):
		_pause()

func _input(ev: InputEvent) -> void:
	if game == null or game.state == Game.State.OVER:
		return
	if ev.is_action_pressed("pause"):
		if _chat.visible:
			_close_chat()
		elif buy.visible:
			buy.close()
		elif menu.visible:
			_resume()
		else:
			_pause()
		get_viewport().set_input_as_handled()
	elif menu.visible or _chat.visible:
		return
	elif game.net and ev.is_action_pressed("chat"):
		_open_chat()
		get_viewport().set_input_as_handled()
	elif ev.is_action_pressed("buy"):
		if buy.visible:
			buy.close()
		elif game.exped:
			buy.open()
		else:
			if not game.can_buy(pc.c) and pc.c.alive:
				game.notice.emit("购买时间已经过了" if game.buy_left <= 0.0 or game.state == Game.State.POST else "回到出生点才能购买")
			buy.open()

func _process(dt: float) -> void:
	if Web.on and Web.lost_mouse() and game and game.state != Game.State.OVER and not menu.visible and not buy.visible and not _chat.visible:
		_pause()
	if game == null:
		# 菜单背景：缓慢环绕小镇
		_t += dt
		var o := map.menu_orbit()
		var a := _t * 0.025 + 0.7
		menu_cam.position = o.center + Vector3(cos(a) * o.radius, o.height + sin(_t * 0.1) * 0.8, sin(a) * o.radius)
		menu_cam.look_at(o.center)

## 导出版自检：自动开一局，截图后退出。 -- --smoke=输出目录
func _smoke() -> void:
	var dir: String = _args.smoke
	if _args.has("towns"):                   # 新镇子的布局必须和挑种子的机器排得一样，否则联机时各看各的
		var why := Towns.check()
		print("TOWNS " + ("OK %d+%d 座" % [Seeds.LIST.size(), Seeds.BIG.size()] if why == "" else "FAIL " + why))
		get_tree().quit()
		return
	if _args.has("net"):
		_net_smoke(_args.net)
		return
	get_viewport().disable_3d = _args.has("night") or _args.has("war")       # 没有显卡时一帧要好几秒：布置好了再画
	await get_tree().create_timer(1.5).timeout
	get_viewport().get_texture().get_image().save_png(dir + "/smoke_menu.png")
	Settings.map_id = map_id                # 网页版可能只下载了这一张
	if _args.has("night"):                   # 一镇一夜：天黑、停电、东西炸着火，各种着色器都用上
		var run := Expedition.night(map_id)
		await start_exp(run)
		game.time_left = 0.0
		await get_tree().create_timer(1.0).timeout
		game.nt._base = 300.0
		game.player.spawn_protect = 999.0      # 别还没拍就倒下
		for n: Night in find_children("*", "Night", true, false):
			n._dark = -1.0                     # 不等它慢慢黑
		for k: String in ["radio", "power", "armory"]:
			game.nt._done(k, game.player)
		var at: Vector3 = map.places[game.nt.sites.armory.i].at
		var way := NavigationServer3D.map_get_path(map.get_world_3d().navigation_map, at, game.player.global_position, true)
		var eye := way[-1]
		for q: Vector3 in way:                 # 走开几步，回头看着火的军火库
			if q.distance_to(at) > 5.0:
				eye = at.lerp(q, minf(8.0 / q.distance_to(at), 1.0))
				break
		game.player.spawn(eye + Vector3.UP * 0.1, atan2(eye.x - at.x, eye.z - at.z))
		pc.look = Vector2(atan2(eye.x - at.x, eye.z - at.z), -0.05)
		await get_tree().create_timer(2.0).timeout
		get_viewport().disable_3d = false
		for i in 3:
			await get_tree().process_frame
	elif _args.has("war"):                   # 大战役：先让两边打一阵，看每秒最慢的一拍要多少毫秒
		await start_war()
		game.player.spawn_protect = 999.0
		var w := game as WarGame
		var sum := 0.0
		var n := 0
		while n < 1200 or n < 5000 and w.men[0] + w.men[1] == w.full[0] + w.full[1]:
			n += 1
			await get_tree().physics_frame
			sum += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
		print("SMOKE WAR %d 人，倒下 %d，每秒最慢的一拍 %.1f 毫秒" % [w.chars.size(), w.full[0] + w.full[1] - w.men[0] - w.men[1], sum / n])
		get_viewport().disable_3d = false
		for i in 3:
			await get_tree().process_frame
	else:
		start_match()
	print("SMOKE GAME")
	if _args.has("night"):
		for i in 4:
			await get_tree().process_frame
		print("SMOKE NIGHT dark=%s black=%s" % [map.get_meta("dark", 0.0), map.has_meta("black")])
	else:
		await get_tree().create_timer(4.0).timeout
	get_viewport().get_texture().get_image().save_png(dir + "/smoke_game.png")
	if _args.has("night"):                   # 打倒一个，收场，回放要放得出来
		for i in 40:                         # 等 smoke.js 把上一张拍完
			if not Web.on or JavaScriptBridge.eval("window.SHOTS_DONE||0") == 1:
				break
			await get_tree().process_frame
		get_viewport().disable_3d = true
		for c in game.team_chars(0):
			if c.alive:
				game._kill(c, game.player, "r4", true, false, Vector3.FORWARD)
				break
		await get_tree().create_timer(1.5).timeout
		game._finish(true, "")
		for i in 900:
			if is_instance_valid(_view):
				break
			await get_tree().process_frame
		get_viewport().disable_3d = false
		for i in 3:
			await get_tree().process_frame
		print("SMOKE REPLAY %s" % is_instance_valid(_view))
		for i in 40:
			if not Web.on or JavaScriptBridge.eval("window.SHOTS_DONE||0") == 2:
				break
			await get_tree().process_frame
	print("SMOKE OK state=%d chars=%d %s" % [game.state, game.chars.size(), map_id])
	get_tree().quit()

## 网页联机自检：走一遍真正的界面。邀请码与回应码打印出来，由 tools/web/netsmoke.js 在两个页面之间传递
func _web_net_smoke(role: String, limit: int) -> void:
	var tm := get_tree()
	var rtc := JavaScriptBridge.get_interface("RS_RTC")
	get_viewport().disable_3d = true         # 没有显卡时太慢，这里只看联机
	if role == "host":
		print("NET open '%s'" % Net.open_room())
		Net.set_exped(_args.has("exp"))
		menu.show_room()
		menu._show_invite()
		while str(rtc.code) == "" and Time.get_ticks_msec() < limit:
			await tm.process_frame
		print("INVITE ", rtc.code)
		menu.show_room()                     # 离开邀请页再回来，邀请仍然有效
		await tm.process_frame
		menu._show_invite()
		while Net.lobby.players.size() < 2 and Time.get_ticks_msec() < limit:
			var t := str(JavaScriptBridge.eval("var m=window.MAIL||'';window.MAIL='';m"))
			if t != "":
				for e: LineEdit in menu.find_children("*", "LineEdit", true, false):
					if e.editable and e.is_visible_in_tree():
						e.text = t
						e.text_changed.emit(t)
			await tm.process_frame
		Net.start_match()
	else:
		while str(rtc.code) == "" and Time.get_ticks_msec() < limit:
			await tm.process_frame
		print("ANSWER ", rtc.code)

## 联机自检：两个进程，一个 --net=host，另一个 --net=find（经由局域网搜索加入）
func _net_smoke(role: String) -> void:
	var tm := get_tree()
	var limit := Time.get_ticks_msec() + (240000 if Web.on else 100000)
	if Web.on:
		await _web_net_smoke(role, limit)
	elif role == "host":
		print("NET open '%s'" % Net.open_room())
		Net.set_exped(_args.has("exp"))
		while Net.lobby.players.size() < 2 and Time.get_ticks_msec() < limit:
			await tm.process_frame
		Net.start_match()
	else:
		Net.start_find()
		while Net.rooms.is_empty() and Time.get_ticks_msec() < limit:
			await tm.process_frame
		if not Net.rooms.is_empty():
			var r: Dictionary = Net.rooms.values()[0]
			print("NET found %s v%s join '%s'" % [r.room, r.v, Net.join_room("%s:%d" % [r.ip, r.port])])
	while (game == null or not game.player.alive) and Time.get_ticks_msec() < limit:
		await tm.process_frame
	await tm.create_timer(6.0).timeout
	if game:
		if DisplayServer.get_name() != "headless":
			get_viewport().get_texture().get_image().save_png("%s/net_%s.png" % [_args.smoke, role])
		print("NET SMOKE OK %s state=%d round=%d chars=%d alive=%s name=%s%s" % [role, game.state, game.round_no, game.chars.size(), game.player.alive, game.player.display_name, " 远征 %s %d 人" % [game.xs.kind, game.xs.squad.size()] if game.exped else ""])
	else:
		print("NET SMOKE FAIL " + role)
	await tm.create_timer(4.0 if role == "host" else 0.1).timeout
	tm.quit()
