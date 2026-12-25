extends Node
## 记录最近一段对局的帧时间，生成可以直接发给开发者的性能报告。不含名字、IP 等个人信息。

const KEEP := 60.0 * 1e6         # 微秒

var _d := PackedInt32Array()     # 每帧耗时（微秒），环形
var _i := 0
var _n := 0
var _sum := 0
var _last := 0
var _cpu := 0.0
var _gpu := 0.0
var _phy := 0.0
var _played := 0.0               # 本局已经操作了多少秒
var _early: Array = []           # 本局前 30 秒里的卡顿 [第几秒, 毫秒]
var test: Array = []             # 画面测试结果 [100% 帧率, 50% 帧率]
var testing := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_d.resize(65536)
	RenderingServer.viewport_set_measure_render_time(get_tree().root.get_viewport_rid(), true)

func _process(_dt: float) -> void:
	var now := Time.get_ticks_usec()
	var d := now - _last
	_last = now
	# 只统计正在操作角色的时候；切回来的第一帧不算
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or get_tree().paused or not get_window().has_focus():
		_last = 0
		return
	if d == now:
		return
	add(d)
	_played += d / 1e6
	if d > 50000 and _played < 30.0 and _early.size() < 40:
		_early.append([_played, d / 1000])
	var v := get_tree().root.get_viewport_rid()
	_cpu = lerpf(_cpu, RenderingServer.viewport_get_measured_render_time_cpu(v) + RenderingServer.get_frame_setup_time_cpu(), 0.02)
	_gpu = lerpf(_gpu, RenderingServer.viewport_get_measured_render_time_gpu(v), 0.02)
	_phy = lerpf(_phy, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, 0.02)

## 新的一局开始
func mark() -> void:
	_played = 0.0
	_early = []

## 画面测试：同一个镜头，分别用 100% 和 50% 分辨率各画几秒。
## 分辨率减半后明显变快，说明瓶颈在显卡；几乎不变，说明在处理器
func bench(say: Callable, secs := 6.0) -> void:
	if testing:
		return
	testing = true
	var keep := [Settings.render_scale, Engine.max_fps]
	var win := DisplayServer.window_get_vsync_mode()
	var out := []
	for sc in [100, 50]:
		Settings.render_scale = sc
		Settings.apply()
		Engine.max_fps = 0
		if not Web.on:
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		say.call("正在测试 %d%% 分辨率 …" % sc)
		var t0 := Time.get_ticks_usec()
		while Time.get_ticks_usec() - t0 < 1.5e6:      # 切换分辨率后先稳定一下
			await get_tree().process_frame
		t0 = Time.get_ticks_usec()
		var n := 0
		while Time.get_ticks_usec() - t0 < secs * 1e6:
			await get_tree().process_frame
			n += 1
		out.append(n * 1e6 / (Time.get_ticks_usec() - t0))
	Settings.render_scale = keep[0]
	Settings.apply()
	Engine.max_fps = keep[1]
	if not Web.on:
		DisplayServer.window_set_vsync_mode(win)
	test = out
	testing = false
	say.call(verdict())

func verdict() -> String:
	if test.is_empty():
		return "还没有做过画面测试"
	var a: float = test[0]
	var b: float = test[1]
	var why := "瓶颈主要在显卡：降低渲染分辨率或画质会更流畅" if b > a * 1.25 else "分辨率减半也没有变快：瓶颈在处理器"
	if Web.on and a > 55.0 and b < a * 1.06:
		why = "已经达到屏幕刷新率，画面没有压力"
	elif a > 144.0:
		why = "画面没有压力"
	return "画面测试：100%% 分辨率 %.0f 帧，50%% 分辨率 %.0f 帧。%s" % [a, b, why]

func add(us: int) -> void:
	_d[_i] = us
	_i = (_i + 1) % _d.size()
	_n = mini(_n + 1, _d.size())
	_sum += us
	while _n > 1 and (_sum > KEEP or _n == _d.size()):
		_sum -= _d[posmod(_i - _n, _d.size())]
		_n -= 1

func enough() -> bool:
	return _sum > 20e6

func frames() -> PackedInt32Array:
	var a := PackedInt32Array()
	for k in _n:
		a.append(_d[posmod(_i - 1 - k, _d.size())])
	a.sort()
	return a

## 平均帧率、最慢 1% 帧的平均帧率、最慢一帧毫秒、超过 50 毫秒的次数
func stats() -> Array:
	var a := frames()
	if a.is_empty():
		return [0.0, 0.0, 0.0, 0]
	var k := maxi(1, a.size() / 100)
	var s := 0
	for x in a.slice(-k):
		s += x
	return [a.size() * 1e6 / maxf(_sum, 1.0), k * 1e6 / maxf(s, 1.0), a[-1] / 1000.0, Array(a).filter(func(x: int) -> bool: return x > 50000).size()]

func report() -> String:
	var s := stats()
	var w := get_window().size
	var px := Vector2i(Vector2(w) * get_tree().root.scaling_3d_scale)
	var mem := OS.get_memory_info()
	var l := ["《赤砂行动》性能报告", "版本 %s   %s %s" % [Net.version, OS.get_name(), OS.get_version()],
		"处理器 %s（%d 线程）   内存 %.0f GB" % ["" if Web.on else OS.get_processor_name().strip_edges(), OS.get_processor_count(), maxf(mem.get("physical", 0), 0.0) / 1073741824.0],
		"" if Web.on else "显卡 %s   驱动 %s   接口 %s %s" % [RenderingServer.get_video_adapter_name(), " ".join(OS.get_video_adapter_driver_info()), RenderingServer.get_current_rendering_driver_name(), RenderingServer.get_video_adapter_api_version()],
		"窗口 %d×%d（%s）   渲染 %d×%d（%d%%）   屏幕 %.0f Hz" % [w.x, w.y, "全屏" if Settings.fullscreen else "窗口", px.x, px.y, Settings.render_scale, DisplayServer.screen_get_refresh_rate()],
		"画质 %s   垂直同步 %s   帧率上限 %s   地图 %s" % [["低", "中", "高"][Settings.quality], "开" if Settings.vsync else "关", str(Settings.fps_cap) if Settings.fps_cap > 0 else "不限", Settings.map_id if not Net.active() else str(Net.lobby.get("map", ""))]]
	if _n == 0:
		l.append("还没有对局数据")
	else:
		l.append("最近 %.0f 秒：平均 %.0f 帧   最慢 1%% %.0f 帧   最慢一帧 %.0f 毫秒   卡顿 %d 次" % [_sum / 1e6, s[0], s[1], s[2], s[3]])
		l.append("每帧：显卡 %s   绘制准备 %.1f 毫秒   物理与逻辑 %.1f 毫秒" % ["测不到" if _gpu <= 0.0 else "%.1f 毫秒" % _gpu, _cpu, _phy])
		if not _early.is_empty():
			var worst: Array = _early.reduce(func(m: Array, x: Array) -> Array: return x if x[1] > m[1] else m)
			l.append("本局前 30 秒卡顿 %d 次，最长 %d 毫秒：第 %s 秒" % [_early.size(), worst[1], "、".join(_early.slice(0, 12).map(func(x: Array) -> String: return "%.1f" % x[0]))])
	if not test.is_empty():
		l.append(verdict())
	l.append("显存 %.0f MB   绘制 %d 次" % [Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
	if Net.active():
		l.append("联机：%s，%d 人，延迟 %d 毫秒%s" % ["房主" if Net.is_host() else "加入者", Net.lobby.get("players", []).size(), Net.me().get("ping", 0), "" if Net.client == null else "，抖动 %.1f 帧，纠正 %d 次" % [Net.client._dev, Net.client.fixes]])
	l = l.filter(func(x: String) -> bool: return x != "")
	if Web.on:
		l.append(str(Web.js.diag()))
	return "\n".join(l)
