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
	var v := get_tree().root.get_viewport_rid()
	_cpu = lerpf(_cpu, RenderingServer.viewport_get_measured_render_time_cpu(v) + RenderingServer.get_frame_setup_time_cpu(), 0.02)
	_gpu = lerpf(_gpu, RenderingServer.viewport_get_measured_render_time_gpu(v), 0.02)
	_phy = lerpf(_phy, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, 0.02)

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
		"处理器 %s（%d 线程）   内存 %.0f GB" % [OS.get_processor_name().strip_edges(), OS.get_processor_count(), maxf(mem.get("physical", 0), 0.0) / 1073741824.0],
		"显卡 %s   驱动 %s   接口 %s %s" % [RenderingServer.get_video_adapter_name(), " ".join(OS.get_video_adapter_driver_info()), RenderingServer.get_current_rendering_driver_name(), RenderingServer.get_video_adapter_api_version()],
		"窗口 %d×%d（%s）   渲染 %d×%d（%d%%）   屏幕 %.0f Hz" % [w.x, w.y, "全屏" if Settings.fullscreen else "窗口", px.x, px.y, Settings.render_scale, DisplayServer.screen_get_refresh_rate()],
		"画质 %s   垂直同步 %s   帧率上限 %s   地图 %s" % [["低", "中", "高"][Settings.quality], "开" if Settings.vsync else "关", str(Settings.fps_cap) if Settings.fps_cap > 0 else "不限", Settings.map_id if not Net.active() else str(Net.lobby.get("map", ""))]]
	if _n == 0:
		l.append("还没有对局数据")
	else:
		l.append("最近 %.0f 秒：平均 %.0f 帧   最慢 1%% %.0f 帧   最慢一帧 %.0f 毫秒   卡顿 %d 次" % [_sum / 1e6, s[0], s[1], s[2], s[3]])
		l.append("每帧：显卡 %.1f 毫秒   绘制准备 %.1f 毫秒   物理与逻辑 %.1f 毫秒" % [_gpu, _cpu, _phy])
	l.append("显存 %.0f MB   绘制 %d 次" % [Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)])
	if Net.active():
		l.append("联机：%s，%d 人，延迟 %d 毫秒%s" % ["房主" if Net.is_host() else "加入者", Net.lobby.get("players", []).size(), Net.me().get("ping", 0), "" if Net.client == null else "，抖动 %.1f 帧，纠正 %d 次" % [Net.client._dev, Net.client.fixes]])
	return "\n".join(l)
