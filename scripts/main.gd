extends Node
## 入口：地图常驻，负责菜单 <-> 比赛切换。

var map: GameMap
var game: Game
var pc: PlayerControl
var hud: Hud
var buy: BuyMenu
var menu: Menu
var menu_cam := Camera3D.new()
var ui := CanvasLayer.new()
var _t := 0.0
var _args := {}
var map_id := ""
var amb := AudioStreamPlayer.new()
var _loading: Control

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		_args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	_load_map(Settings.map_id)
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
	menu.rematch_requested.connect(func() -> void: _begin(start_dm if game and game.dm else start_match))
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
	to_menu()
	if _args.has("smoke"):
		_smoke()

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
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		map.environment.tonemap_exposure *= 0.55      # 备用渲染器的光照偏亮
	_play_ambience()

func _play_ambience() -> void:
	if not amb.is_inside_tree() or not Sfx.enabled:
		return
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
	r.visible = false
	return r

## 需要换地图时先显示载入画面，再开始
func _begin(what: Callable) -> void:
	if Settings.map_id != map_id:
		_end_game()
		for m: Dictionary in GameMap.LIST:
			if m.id == Settings.map_id:
				_loading.get_node("L").text = "正在载入 " + m.name + " …"
		_loading.visible = true
		ui.move_child(_loading, -1)
		get_tree().paused = false
		await get_tree().process_frame
		await get_tree().process_frame
		_load_map(Settings.map_id)
		await get_tree().physics_frame
		await get_tree().physics_frame
		_loading.visible = false
	what.call()

func to_menu() -> void:
	_end_game()
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	menu.show_main()
	menu_cam.make_current()

func _end_game() -> void:
	for n: Node in [hud, buy, pc, game]:
		if n and is_instance_valid(n):
			n.queue_free()
	hud = null
	buy = null
	pc = null
	game = null

func start_practice() -> void:
	start_match("practice")

func start_dm() -> void:
	start_match("dm")

func start_match(kind := "") -> void:
	var practice := kind == "practice"
	if Settings.map_id != map_id:
		_load_map(Settings.map_id)
	_end_game()
	menu.hide_menu()
	get_tree().paused = false
	game = Game.new()
	game.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(game)
	game.setup(map)
	var side := Settings.team if Settings.team < 2 else randi() % 2
	pc = PlayerControl.new()
	pc.process_mode = Node.PROCESS_MODE_PAUSABLE
	# 先建立角色再绑定控制器
	if practice:
		Dummy.mode = Settings.practice_mode
		Dummy.armored = Settings.practice_armor
		game.start_practice(side, Settings.practice_count)
	else:
		game.start_match(side, Settings.bots_per_team, Settings.difficulty, true, Settings.dm_minutes if kind == "dm" else 0.0)
	add_child(pc)
	pc.setup(game.player, game)
	pc.on_spawn()
	hud = Hud.new()
	hud.theme = UiKit.theme()
	hud.process_mode = Node.PROCESS_MODE_PAUSABLE
	ui.add_child(hud)
	hud.setup(game, pc)
	buy = BuyMenu.new()
	buy.process_mode = Node.PROCESS_MODE_PAUSABLE
	ui.add_child(buy)
	buy.setup(game, pc)
	ui.move_child(menu, -1)
	game.match_over.connect(_on_over)
	if game.dm:
		game.notice.emit("死亡竞赛：击杀最多的人获胜，按 [%s] 随时换枪" % Settings.key("buy"))
	elif game.player.has_bomb:
		game.notice.emit("你携带着炸药包，前往 A 或 B 包点安放")
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _on_over(winner_group: int) -> void:
	buy.close()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var mine := game.group(pc.c)
	if game.dm:
		var n := game.ranking().find(pc.c) + 1
		menu.show_over("第 %d 名" % n, n <= 3, "击杀 %d    死亡 %d" % [pc.c.kills, pc.c.deaths], game)
		return
	var win := winner_group == mine
	menu.show_over("胜利" if win else "失败", win, "%d : %d" % [game.score[mine], game.score[1 - mine]], game)

func _resume() -> void:
	menu.hide_menu()
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _pause() -> void:
	buy.close()
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	menu.show_pause()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and game and game.state != Game.State.OVER and not get_tree().paused and not _args.has("smoke"):
		_pause()

func _input(ev: InputEvent) -> void:
	if game == null or game.state == Game.State.OVER:
		return
	if ev.is_action_pressed("pause"):
		if buy.visible:
			buy.close()
		elif get_tree().paused:
			_resume()
		else:
			_pause()
		get_viewport().set_input_as_handled()
	elif ev.is_action_pressed("buy") and not get_tree().paused:
		if buy.visible:
			buy.close()
		else:
			buy.open()

func _process(dt: float) -> void:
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
	await get_tree().create_timer(1.5).timeout
	get_viewport().get_texture().get_image().save_png(dir + "/smoke_menu.png")
	start_match()
	await get_tree().create_timer(4.0).timeout
	get_viewport().get_texture().get_image().save_png(dir + "/smoke_game.png")
	print("SMOKE OK state=%d chars=%d" % [game.state, game.chars.size()])
	get_tree().quit()
