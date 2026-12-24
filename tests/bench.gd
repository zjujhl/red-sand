extends Node
## 性能基准：开一局 5v5，统计每帧脚本、物理与绘制准备耗时。 -- map=town secs=20 q=1
var main: Node
var acc := {}
var n := 0

func _ready() -> void:
	var secs := 20.0
	var hide := false
	Settings.quality = 1
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv[0] == "map": Settings.map_id = kv[1]
		if kv[0] == "secs": secs = float(kv[1])
		if kv[0] == "q": Settings.quality = int(kv[1])
		if kv[0] == "hide": hide = true
	seed(4)
	Settings.team = 0
	var t0 := Time.get_ticks_msec()
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	print("BENCH load ms ", Time.get_ticks_msec() - t0)
	t0 = Time.get_ticks_msec()
	main.start_match()
	print("BENCH match ms ", Time.get_ticks_msec() - t0)
	if hide:
		get_viewport().disable_3d = true
	await get_tree().process_frame
	main.game.time_left = 0.1
	var end := Time.get_ticks_msec() + int(secs * 1000)
	var last := Time.get_ticks_usec()
	var f0 := Engine.get_physics_frames()
	var w0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() < end:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		var v := get_tree().root.get_viewport_rid()
		add("frame", (now - last) / 1000.0)
		last = now
		add("physics", Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
		add("process", Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
		add("nav", Performance.get_monitor(Performance.TIME_NAVIGATION_PROCESS) * 1000.0)
		add("draw_cpu", RenderingServer.viewport_get_measured_render_time_cpu(v) + RenderingServer.get_frame_setup_time_cpu())
		add("calls", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		add("prims", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		n += 1
	var s := "BENCH %s frames %d ticks %d in %d ms" % [Settings.map_id, n, Engine.get_physics_frames() - f0, Time.get_ticks_msec() - w0]
	for k: String in acc:
		s += "  %s %.2f" % [k, acc[k] / n]
	print(s, "  vram %.0f MB" % (Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0))
	get_tree().quit()

func add(k: String, v: float) -> void:
	acc[k] = acc.get(k, 0.0) + v
