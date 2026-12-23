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

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		_args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	map = GameMap.new()
	map.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(map)
	map.build(Settings.quality)
	Settings.changed.connect(func() -> void: map.apply_quality(Settings.quality))
	menu_cam.fov = 60.0
	menu_cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(menu_cam)
	add_child(ui)
	menu = Menu.new()
	ui.add_child(menu)
	menu.start_requested.connect(start_match)
	menu.resume_requested.connect(_resume)
	menu.quit_to_menu.connect(to_menu)
	to_menu()
	if _args.has("smoke"):
		_smoke()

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

func start_match() -> void:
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
	game.start_match(side, Settings.bots_per_team, Settings.difficulty)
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
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _on_over(winner_group: int) -> void:
	buy.close()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var mine := game.group(pc.c)
	menu.show_over(winner_group == mine, "%d : %d" % [game.score[mine], game.score[1 - mine]])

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
		var ctr := Vector3(40, 2, 40)
		var a := _t * 0.025 + 0.7
		menu_cam.position = ctr + Vector3(cos(a) * 46.0, 21.0 + sin(_t * 0.1) * 1.5, sin(a) * 46.0)
		menu_cam.look_at(ctr + Vector3(0, 1, 0))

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
