extends Node
signal voiced(n: String, pos: Vector3)      # 听得见的一句人声，界面上配字幕
## 音效播放。世界里的声音走“双耳”总线：每个声源独占一条总线，按它相对头部的方位设置
## 两耳时间差、远侧耳的高频遮挡、前后上下的频谱差异；隔墙时变闷，远处的枪声换成远距离音色，
## 所有世界声音再按玩家所处空间（露天、巷道、室内）加混响。

const DIR := "res://assets/sfx/"
const VOICES := 24
const EAR := 0.0875                       # 头半径（米）
const EPS := 0.7                          # 遮挡探测时声源四周的偏移

var _cache := {}
var _pool2d: Array[AudioStreamPlayer] = []
var _i2 := 0
var enabled := true
var muted := false                        # 联机回滚重算时不重复出声
var spatial := true                       # 耳机模式；音箱模式只做左右声像
var js: JavaScriptObject                  # 网页版：滤波与混响交给浏览器的音频线程（web/src/audio.js）

class Src:
	var p := AudioStreamPlayer.new()
	var bus := ""
	var low: AudioEffectLowPassFilter     # 隔墙与空气吸收
	var eq: AudioEffectEQ10               # 前后、上下
	var ear: AudioEffectDelay             # 两耳时间差与强度差
	var head: Array[AudioEffectDelay] = []    # 远侧耳的高频遮挡
	var pos := Vector3.ZERO
	var radius := 30.0
	var db := 0.0
	var occ := 0.0
	var occ_to := 0.0
	var occ_t := 0.0
	var loud := -80.0
	var stamp := 0
	var on := true
	var far := 0                          # 1 为远距离音色，-1 为与之搭配的近处音色
	var id := 0
	var web := []
	var until := 0                        # 网页版：放完的时刻（毫秒）

	func busy(web: bool) -> bool:
		return Time.get_ticks_msec() < until if web else p.playing

var _voices: Array[Src] = []
var _stamp := 0
var _verb: AudioEffectReverb
var _verb_far: AudioEffectReverb
var _dull: AudioEffectLowPassFilter
var _air: AudioEffectLowPassFilter         # 环境音：进屋后变闷
var _dazed := 0.0
var _dull_on := false
var _probe := PackedFloat32Array()
var _probe_i := 0
var _probe_t := 0.0
var room := 0.0                           # 0 露天 .. 1 封闭
var span := 20.0                          # 四周墙面的平均距离

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	enabled = DisplayServer.get_name() != "headless"
	if enabled:
		build()

func _bus(n: String, send: String) -> int:
	var i := AudioServer.bus_count
	AudioServer.add_bus(i)
	AudioServer.set_bus_name(i, n)
	AudioServer.set_bus_send(i, send)
	return i

func build() -> void:
	enabled = true
	if not _voices.is_empty():
		return
	_probe.resize(12)
	_probe.fill(20.0)
	if OS.has_feature("web"):
		js = JavaScriptBridge.get_interface("RS_AUDIO")
	if js:
		for i in VOICES:
			var v := Src.new()
			v.id = i
			v.on = false
			_voices.append(v)
		volume(Settings.volume)
		return
	var lim := AudioEffectHardLimiter.new()       # 多人交火时不爆音
	lim.ceiling_db = -0.5
	lim.release = 0.08
	AudioServer.add_bus_effect(0, lim)
	# 世界总线：近处的声音混响少，远处和隔墙的混响多
	var w := _bus("World", "Master")
	_dull = AudioEffectLowPassFilter.new()
	_dull.cutoff_hz = 20000.0
	AudioServer.add_bus_effect(w, _dull)
	AudioServer.set_bus_effect_enabled(w, 0, false)
	_verb = _reverb(_bus("Near", "World"))
	_verb_far = _reverb(_bus("Far", "World"))
	_air = AudioEffectLowPassFilter.new()
	_air.cutoff_hz = 20000.0
	AudioServer.add_bus_effect(_bus("Air", "World"), _air)
	for i in VOICES:
		var v := Src.new()
		v.bus = "V%d" % i
		var b := _bus(v.bus, "Near")
		v.low = AudioEffectLowPassFilter.new()
		v.eq = AudioEffectEQ10.new()
		v.ear = AudioEffectDelay.new()
		v.head.assign([AudioEffectDelay.new(), AudioEffectDelay.new()])
		for d: AudioEffectDelay in [v.ear, v.head[0], v.head[1]]:
			d.feedback_active = false
			d.tap1_active = true
			d.tap2_active = true
			d.tap1_pan = -1.0
			d.tap2_pan = 1.0
		v.ear.dry = 0.0
		for j in 2:
			v.head[j].dry = 1.0
			v.head[j].tap1_delay_ms = (j + 1.4) * 1000.0 / AudioServer.get_mix_rate()
			v.head[j].tap2_delay_ms = v.head[j].tap1_delay_ms
		for e: AudioEffect in [v.low, v.eq, v.ear, v.head[0], v.head[1]]:
			AudioServer.add_bus_effect(b, e)
		v.p.bus = v.bus
		add_child(v.p)
		_voices.append(v)
	for i in 16:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool2d.append(p)

func _reverb(bus: int) -> AudioEffectReverb:
	var r := AudioEffectReverb.new()
	r.dry = 1.0
	r.wet = 0.05
	r.hipass = 0.12
	r.spread = 1.0
	AudioServer.add_bus_effect(bus, r)
	return r

func stream(n: String) -> AudioStream:
	if not _cache.has(n):
		var path := DIR + n + (".ogg" if n.begins_with("vo_") else ".wav")      # 人声
		_cache[n] = load(path) if ResourceLoader.exists(path) else null
		if _cache[n] == null and not n.ends_with("_far"):
			push_warning("缺少音效: " + n)
	return _cache[n]

func has(n: String) -> bool:
	return js.has(n) if js else stream(n) != null

func volume(v: float) -> void:
	if js:
		js.volume(v)
	else:
		AudioServer.set_bus_volume_db(0, linear_to_db(maxf(v, 0.0001)))

## 世界中的声音；做房主时同时发给其他人。radius 为大致可听半径（米）
func at(n: String, pos: Vector3, radius := 30.0, db := 0.0, pitch_var := 0.04) -> void:
	if muted:
		return
	if Net.host:
		Net.host.ev(["snd", n, pos, radius, db, pitch_var])
	play(n, pos, radius, db, pitch_var)

## 只在本机播放
func play(n: String, pos: Vector3, radius := 30.0, db := 0.0, pitch_var := 0.04) -> void:
	if not enabled or muted:
		return
	if n.begins_with("vo_"):               # 人声有自己的音量，各人在自己的电脑上调
		if _ear().origin.distance_to(pos) < radius:
			voiced.emit(n, pos)
		if Settings.voice <= 0.0:
			return
		db += linear_to_db(Settings.voice)
	if not has(n):
		return
	var ear := _ear()
	var d := ear.origin.distance_to(pos)
	if d >= radius:
		return
	var pitch := randf_range(1.0 - pitch_var, 1.0 + pitch_var)
	if d < 14.0 and n == "he_explode":
		daze(0.9 - d / 16.0)
	elif n == "bomb_explode":
		daze(1.0 - d / 60.0)
	if radius >= 100.0 and d > 16.0 and has(n + "_far"):
		_start(n + "_far", pos, radius, db, pitch, 1, ear)
		if d < 60.0:
			_start(n, pos, radius, db, pitch, -1, ear)
		return
	_start(n, pos, radius, db, pitch, 0, ear)

func _start(n: String, pos: Vector3, radius: float, db: float, pitch: float, far: int, ear: Transform3D) -> void:
	# 先用空闲的，没有就顶掉最轻的；比正在响的都轻就不放了
	var v: Src = null
	for x in _voices:
		if not x.busy(js != null):
			v = x
			break
	var loud := db + linear_to_db(maxf(_gain(ear.origin.distance_to(pos), radius), 0.0001))
	if v == null:
		for x in _voices:
			if v == null or x.loud - 0.5 * float(_stamp - x.stamp) < v.loud - 0.5 * float(_stamp - v.stamp):
				v = x
		if v.loud - 0.5 * float(_stamp - v.stamp) > loud + 6.0:
			return
	_stamp += 1
	v.stamp = _stamp
	v.pos = pos
	v.radius = radius
	v.db = db
	v.far = far
	v.occ_to = occlusion(ear.origin, pos)
	v.occ = v.occ_to
	v.occ_t = 0.12
	if js:
		_place(v, ear)
		v.until = Time.get_ticks_msec() + int(js.play(v.id, n, pitch, _pack(v)) * 1000.0)
		return
	v.p.stream = stream(n)
	v.p.pitch_scale = pitch
	_place(v, ear)
	_switch(v, true)
	v.p.play()

## 声音放完就跳过这条总线的效果：滤波器尾音衰减到极小的非规格化数时，处理器会慢几十倍
func _switch(v: Src, on: bool) -> void:
	v.on = on
	AudioServer.set_bus_bypass_effects(AudioServer.get_bus_index(v.bus), not on)

func ui(n: String, db := 0.0, pitch_var := 0.0) -> void:
	if not enabled or muted:
		return
	if js:
		js.ui(n, db, randf_range(1.0 - pitch_var, 1.0 + pitch_var))
		return
	var s := stream(n)
	if s == null:
		return
	var p := _pool2d[_i2]
	_i2 = (_i2 + 1) % _pool2d.size()
	p.stream = s
	p.volume_db = db
	p.pitch_scale = randf_range(1.0 - pitch_var, 1.0 + pitch_var)
	p.play()

## 爆炸、闪光后听觉暂时发闷。k 0..1
func daze(k: float) -> void:
	_dazed = maxf(_dazed, clampf(k, 0.0, 1.0))

# ---------- 方位 ----------

func _ear() -> Transform3D:
	var c := get_viewport().get_camera_3d()
	return c.global_transform.orthonormalized() if c else Transform3D.IDENTITY

## 距离衰减：近处封顶，边界处平滑到零
static func _gain(d: float, radius: float) -> float:
	return minf(radius * 0.14 / maxf(d, 0.01), 1.41) * clampf(1.0 - d / radius, 0.0, 1.0)

## 由相对方位算出双耳参数。rel 是头部坐标系里的声源位置（-Z 为正前方）。
## 返回 {itd: [左,右] 毫秒, db: [左,右], shade: 远侧耳遮挡 0..1, side, eq: [10 段增益]}
static func cues(rel: Vector3, headphones := true) -> Dictionary:
	var d := rel.length()
	var u := rel / maxf(d, 0.001)
	var k := smoothstep(0.25, 1.6, d)      # 贴身的声音（自己的枪、脚步）不分方位
	var x := clampf(u.x, -1.0, 1.0) * k
	var front := -u.z * k
	var up := u.y * k
	var lat := asin(x)
	var itd := EAR / 343.0 * (absf(lat) + absf(x)) * 1000.0
	if not headphones:
		# 音箱：等功率声像
		var a := (x * 0.9 + 1.0) * PI * 0.25
		return {itd = [0.0, 0.0], db = [linear_to_db(maxf(cos(a) * 1.4142, 0.03)), linear_to_db(maxf(sin(a) * 1.4142, 0.03))], shade = 0.0, side = signf(x), eq = [0, 0, 0, 0, 0, 0, 0, -2.0 * maxf(-front, 0.0), -3.0 * maxf(-front, 0.0), -3.0 * maxf(-front, 0.0)]}
	var near := 2.2 * absf(x)
	var away := -4.5 * absf(x) - 2.0 * x * x
	var b := maxf(-front, 0.0)
	var f := maxf(front, 0.0)
	var hi := maxf(up, 0.0)
	var lo := maxf(-up, 0.0)
	return {
		itd = [itd if x > 0.0 else 0.0, itd if x < 0.0 else 0.0],
		db = [away if x > 0.0 else near, away if x < 0.0 else near],
		shade = 0.82 * absf(x), side = signf(x),
		# 31 62 125 250 500 1k 2k 4k 8k 16k：背后 1k 突出、4k 以上被耳廓挡掉；上方 8k 抬高；下方 8k 以上压低
		eq = [0.0, 0.0, 0.0, 0.0, 1.0 * f - 1.0 * b, 2.5 * b - 1.0 * hi, 1.0 * f - 1.5 * b, 2.5 * f - 5.5 * b - 3.0 * hi + 1.0 * lo, 1.0 * f - 9.0 * b + 6.0 * hi - 6.0 * lo, -10.0 * b + 3.0 * hi - 8.0 * lo],
	}

func _place(v: Src, ear: Transform3D) -> void:
	var rel := ear.affine_inverse() * v.pos
	var d := rel.length()
	var c := cues(rel, spatial)
	var g := _gain(d, v.radius)
	# 隔墙：整体降低并切掉高频；空气吸收随距离缓慢切高频
	var fc := minf(20000.0 * exp(-maxf(d - 6.0, 0.0) / 48.0), 20000.0) * pow(0.075, v.occ)
	var db := v.db + linear_to_db(maxf(g, 0.00003)) - 4.5 * v.occ
	if v.far != 0:                         # 近处音色与远处音色按距离交叠
		var k := smoothstep(16.0, 60.0, d)
		db += linear_to_db(maxf(sqrt(k) if v.far > 0 else sqrt(1.0 - k), 0.001)) + (5.0 if v.far > 0 else 0.0)
	v.loud = db
	if js:
		var shade: Array[float] = [c.shade if c.side > 0.0 else 0.0, c.shade if c.side < 0.0 else 0.0]
		v.web = [db, clampf(fc, 300.0, 20000.0), c.itd[0], c.itd[1], c.db[0], c.db[1], shade[0], shade[1], c.eq[4], c.eq[5], c.eq[6], c.eq[7], c.eq[8], c.eq[9], 1 if d > 22.0 or v.occ > 0.6 else 0]
		return
	v.low.cutoff_hz = clampf(fc, 300.0, 20000.0)
	for i in 10:
		v.eq.set_band_gain_db(i, c.eq[i])
	v.ear.tap1_delay_ms = c.itd[0]
	v.ear.tap2_delay_ms = c.itd[1]
	v.ear.tap1_level_db = c.db[0]
	v.ear.tap2_level_db = c.db[1]
	# 远侧耳：先后与一个、两个采样之后的自己相加，低频不变、越往高频越弱
	var s: float = c.shade
	var tap := linear_to_db(maxf(s, 0.0001))
	for h in v.head:
		h.tap1_level_db = tap if c.side > 0.0 else -80.0
		h.tap2_level_db = tap if c.side < 0.0 else -80.0
	if s > 0.0:                            # 相加后低频变大，从强度差里扣回去
		var fix := 2.0 * linear_to_db(1.0 + s)
		if c.side > 0.0:
			v.ear.tap1_level_db -= fix
		else:
			v.ear.tap2_level_db -= fix
	v.p.volume_db = db
	var send := "Far" if d > 22.0 or v.occ > 0.6 else "Near"
	var bi := AudioServer.get_bus_index(v.bus)
	if AudioServer.get_bus_send(bi) != StringName(send):
		AudioServer.set_bus_send(bi, send)

func _pack(v: Src) -> String:
	return ",".join(v.web.map(func(x: float) -> String: return String.num(x, 3)))

# ---------- 环境 ----------

func _hit(a: Vector3, b: Vector3) -> Dictionary:
	var w := get_viewport().find_world_3d()
	if w == null:
		return {}
	return w.direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, 1))

## 0 完全通透，1 完全被挡。声源四周取几个点，墙角附近是渐变而不是突变
func occlusion(ear: Vector3, pos: Vector3) -> float:
	var to := pos - ear
	var d := to.length()
	if d < 1.2:
		return 0.0
	var n := to / d
	var side := n.cross(Vector3.UP)
	side = side.normalized() if side.length() > 0.05 else Vector3.RIGHT
	var end := pos - n * 0.15 + Vector3(0, 0.12, 0)
	var miss := 0.0
	var all := 0.0
	for o: Array in [[Vector3.ZERO, 2.0], [side * EPS, 1.0], [-side * EPS, 1.0], [Vector3(0, 1.1, 0), 1.0]]:
		all += o[1]
		if not _hit(ear, end + o[0]).is_empty():
			miss += o[1]
	return miss / all

func _process(dt: float) -> void:
	if _voices.is_empty():
		return
	var ear := _ear()
	var out := ""
	for v in _voices:
		if not v.busy(js != null):
			if v.on and js == null:
				_switch(v, false)
			continue
		v.occ_t -= dt
		if v.occ_t <= 0.0:
			v.occ_t = 0.12
			v.occ_to = occlusion(ear.origin, v.pos)
		v.occ = move_toward(v.occ, v.occ_to, dt * 6.0)
		_place(v, ear)
		if js:
			out += "%d,%s;" % [v.id, _pack(v)]
	if out != "":
		js.update(out)
	_probe_t -= dt
	if _probe_t <= 0.0:
		_probe_t = 0.04
		_look(ear.origin)
	_dazed = maxf(0.0, _dazed - dt / 2.6)
	var on := _dazed > 0.01
	if js:
		if on or _dull_on:
			js.dull(20000.0 * pow(0.03, minf(_dazed * 1.3, 1.0)))
		_dull_on = on
		return
	if on != AudioServer.is_bus_effect_enabled(1, 0):
		AudioServer.set_bus_effect_enabled(1, 0, on)
	if on:
		_dull.cutoff_hz = 20000.0 * pow(0.03, minf(_dazed * 1.3, 1.0))

## 每次探一条射线，十二条轮完约半秒：八个水平方向、三个斜上方、一个正上方
func _look(p: Vector3) -> void:
	var i := _probe_i
	_probe_i = (_probe_i + 1) % 12
	var a := TAU * i / 8.0
	var dir := Vector3(cos(a), 0.05, sin(a)) if i < 8 else (Vector3(cos(a * 2.1), 1.3, sin(a * 2.1)).normalized() if i < 11 else Vector3.UP)
	var h := _hit(p, p + dir * 40.0)
	# 往上的射线只认朝下的面（天花板），碰到墙不算
	_probe[i] = 40.0 if h.is_empty() or (i > 7 and h.normal.y > -0.5) else p.distance_to(h.position)
	var roof := 0.0
	for j in range(8, 12):
		roof += 0.25 if _probe[j] < 14.0 else 0.0
	var wall := 0.0
	for j in 8:
		wall += minf(_probe[j], 30.0) / 8.0
	room = lerpf(room, roof, 0.10)
	span = lerpf(span, wall, 0.10)
	var tight := clampf(1.0 - span / 26.0, 0.0, 1.0)       # 巷道比广场更有回响
	var size := clampf(0.22 + span * 0.022 + 0.14 * room, 0.0, 0.92)
	var wet := 0.025 + 0.05 * tight + 0.17 * room
	var air := 20000.0 * pow(0.09, room)
	if js:
		if i % 3 == 0:
			js.room(size, lerpf(0.75, 0.42, room), clampf(span * 5.8, 8.0, 120.0), lerpf(0.10, 0.25, tight), wet, wet * 1.9, air)
		return
	_air.cutoff_hz = air
	for r: Array in [[_verb, 1.0], [_verb_far, 1.9]]:
		var e: AudioEffectReverb = r[0]
		e.room_size = size
		e.damping = lerpf(0.75, 0.42, room)
		e.wet = wet * r[1]
		e.predelay_msec = clampf(span * 5.8, 8.0, 120.0)
		e.predelay_feedback = lerpf(0.10, 0.25, tight)
