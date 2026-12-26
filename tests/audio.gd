extends Node
## 空间音频：把声音真的混出来再录下来测量。godot --headless --path . res://tests/audio.tscn
## Dummy 驱动也会混音，所以无声卡的机器上也能跑。
var fails := 0
var cap := AudioEffectCapture.new()
var cam := Camera3D.new()

func ok(c: bool, w: String) -> void:
	print(("ok   " if c else "FAIL ") + w)
	fails += int(not c)

func noise() -> AudioStreamWAV:
	var r := RandomNumberGenerator.new()
	r.seed = 5
	var b := PackedByteArray()
	b.resize(44100)
	for i in 22050:
		b.encode_s16(i * 2, int(r.randf_range(-9000, 9000)))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = 44100
	s.data = b
	return s

func quiet() -> void:
	for v in Sfx._voices:
		v.p.stop()
	await get_tree().create_timer(0.15).timeout
	cap.clear_buffer()

## 播放并录一段，跳过开头
func take(s: AudioStream, pos: Vector3, radius := 60.0, far := 0) -> PackedVector2Array:
	await quiet()
	Sfx._cache["test"] = s
	Sfx._start("test", pos, radius, 0.0, 1.0, far, Sfx._ear())
	await get_tree().create_timer(0.34).timeout
	var a := cap.get_buffer(cap.get_frames_available())
	var i0 := 0
	while i0 < a.size() and absf(a[i0].x) + absf(a[i0].y) < 0.0005:
		i0 += 1
	return a.slice(i0 + 1024, i0 + 1024 + 6144)

func rms(a: PackedVector2Array, k: int) -> float:
	var s := 0.0
	for v in a:
		s += v[k] * v[k]
	return sqrt(s / maxf(a.size(), 1))

## 差分即高通：衡量高频成分
func high(a: PackedVector2Array, k: int) -> float:
	var s := 0.0
	for i in range(2, a.size()):
		var d := a[i][k] - 2.0 * a[i - 1][k] + a[i - 2][k]
		s += d * d
	return sqrt(s / maxf(a.size(), 1))

## 左声道相对右声道晚多少个采样
func lag(a: PackedVector2Array) -> int:
	var best := -1e9
	var at := 0
	for l in range(-45, 46):
		var s := 0.0
		for i in range(50, 3000):
			s += a[i + l].x * a[i].y
		if s > best:
			best = s
			at = l
	return at

static func db(x: float) -> float:
	return linear_to_db(maxf(x, 1e-9))

## 本进程在一段时间里占用的处理器核数（只在 Linux 上量得到）
func cpu(t: float) -> float:
	var a := _ticks()
	await get_tree().create_timer(t).timeout
	return (_ticks() - a) / 100.0 / t

func _ticks() -> float:
	var f := FileAccess.open("/proc/self/stat", FileAccess.READ)
	if f == null:
		return 0.0
	var p := f.get_line().get_slice(") ", 1).split(" ")
	return p[11].to_float() + p[12].to_float()

func wall(c: Vector3, s: Vector3) -> StaticBody3D:
	var b := StaticBody3D.new()
	var k := CollisionShape3D.new()
	var x := BoxShape3D.new()
	x.size = s
	k.shape = x
	b.add_child(k)
	add_child(b)
	b.global_position = c
	return b

func _ready() -> void:
	add_child(cam)
	cam.make_current()
	Sfx.build()
	Sfx.spatial = true
	AudioServer.set_bus_volume_db(0, 0.0)
	cap.buffer_length = 2.0
	AudioServer.add_bus_effect(0, cap)
	await get_tree().create_timer(0.3).timeout
	var s := noise()
	var rate := AudioServer.get_mix_rate()
	var r := await take(s, Vector3(6, 0, 0))
	var l := await take(s, Vector3(-6, 0, 0))
	if r.size() < 6000 or l.size() < 6000:
		ok(false, "没有录到声音（%d / %d 帧）" % [r.size(), l.size()])
		get_tree().quit(1)
		return
	var want := 0.0875 / 343.0 * (PI / 2 + 1.0) * rate
	ok(absf(lag(r) - want) < 3 and absf(lag(l) + want) < 3, "两耳时间差：右侧来声左耳晚 %d 采样，左侧来声右耳晚 %d（理论 %.0f）" % [lag(r), -lag(l), want])
	var ild := db(rms(r, 1) / rms(r, 0))
	var ildh := db(high(r, 1) / high(r, 0))
	ok(ild > 5.0 and ild < 18.0 and ildh > ild + 3.0, "两耳强度差 %.1f dB，高频 %.1f dB" % [ild, ildh])
	var f := await take(s, Vector3(0, 0, -6))
	var b := await take(s, Vector3(0, 0, 6))
	ok(lag(f) == 0 and absf(db(rms(f, 0) / rms(f, 1))) < 1.5, "正前方两耳一致")
	var fb := db(high(f, 0) / high(b, 0))
	ok(fb > 5.0, "背后的声音高频比前方少 %.1f dB" % fb)
	var u := await take(s, Vector3(0, 6, -2))
	var dn := await take(s, Vector3(0, -6, -2))
	var ud := db(high(u, 0) / rms(u, 0)) - db(high(dn, 0) / rms(dn, 0))
	ok(ud > 2.0, "上方比下方亮 %.1f dB" % ud)
	# 转头：同一个声源，头转 90 度后换到另一边
	cam.rotation.y = PI
	await get_tree().process_frame
	var t := await take(s, Vector3(6, 0, 0))
	ok(lag(t) < -20, "转身后左右对调")
	cam.rotation.y = 0.0
	# 音箱模式：没有时间差，只有左右声像
	Sfx.spatial = false
	var sp := await take(s, Vector3(6, 0, 0))
	ok(lag(sp) == 0 and db(rms(sp, 1) / rms(sp, 0)) > 8.0, "音箱模式只做左右声像")
	Sfx.spatial = true
	# 距离
	var n0 := await take(s, Vector3(0, 0, -10))
	var n1 := await take(s, Vector3(0, 0, -30))
	ok(db(rms(n0, 0) / rms(n1, 0)) > 8.0, "越远越轻（10 米比 30 米高 %.1f dB）" % db(rms(n0, 0) / rms(n1, 0)))
	# 遮挡
	var w := wall(Vector3(0, 0, -5), Vector3(20, 12, 0.4))
	await get_tree().physics_frame
	await get_tree().physics_frame
	ok(Sfx.occlusion(Vector3.ZERO, Vector3(0, 0, -10)) > 0.95, "整面墙完全遮挡")
	var o := await take(s, Vector3(0, 0, -10))
	var mu := db(high(n0, 0) / high(o, 0))
	ok(mu > 14.0 and db(rms(n0, 0) / rms(o, 0)) < 22.0, "隔墙高频少 %.1f dB，但仍然听得见（总量少 %.1f dB）" % [mu, db(rms(n0, 0) / rms(o, 0))])
	w.global_position = Vector3(-10.2, 0, -5)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var part := Sfx.occlusion(Vector3.ZERO, Vector3(0, 0, -10))
	ok(part > 0.0 and part < 0.7, "墙角处是渐变（%.2f）" % part)
	w.queue_free()
	# 混响：露天 -> 封闭房间
	Sfx._look(Vector3.ZERO)
	await get_tree().create_timer(1.6).timeout
	var out_wet := Sfx._verb.wet
	var box := [wall(Vector3(0, 3, 0), Vector3(12, 0.4, 12)), wall(Vector3(6, 0, 0), Vector3(0.4, 8, 12)), wall(Vector3(-6, 0, 0), Vector3(0.4, 8, 12)), wall(Vector3(0, 0, 6), Vector3(12, 8, 0.4)), wall(Vector3(0, 0, -6), Vector3(12, 8, 0.4))]
	await get_tree().create_timer(2.6).timeout
	ok(Sfx._verb.wet > out_wet * 2.5 and Sfx.room > 0.8, "进屋后混响从 %.3f 升到 %.3f" % [out_wet, Sfx._verb.wet])
	for x: Node in box:
		x.queue_free()
	# 远处枪声换音色
	var one := func() -> Array:
		return Sfx._voices.filter(func(v: Object) -> bool: return v.p.playing).map(func(v: Object) -> int: return v.far)
	await quiet()
	Sfx.play("shot_k47", Vector3(0, 0, -5), 130.0)
	var a0: Array = one.call()
	await quiet()
	Sfx.play("shot_k47", Vector3(0, 0, -35), 130.0)
	var a1: Array = one.call()
	await quiet()
	Sfx.play("shot_k47", Vector3(0, 0, -80), 130.0)
	var a2: Array = one.call()
	a1.sort()
	ok(a0 == [0] and a1 == [-1, 1] and a2 == [1], "枪声随距离换音色 %s %s %s" % [a0, a1, a2])
	# 大混战：声源不够时顶掉轻的，不爆音
	await quiet()
	for i in 70:
		Sfx.play("he_explode", Vector3(randf_range(-9, 9), 0, randf_range(-9, 9)), 150.0, 8.0)
		Sfx.play("step1", Vector3(20, 0, 0), 26.0)
	await get_tree().create_timer(0.4).timeout
	var pk := 0.0
	for v in cap.get_buffer(cap.get_frames_available()):
		pk = maxf(pk, maxf(absf(v.x), absf(v.y)))
	ok(pk > 0.3 and pk <= 1.0, "七十声爆炸同时响，峰值 %.2f 不超过 1" % pk)
	ok(Sfx._dazed > 0.3, "近处爆炸后听觉发闷")
	await get_tree().create_timer(3.0).timeout
	ok(not AudioServer.is_bus_effect_enabled(1, 0), "几秒后恢复")
	# 全部声源满载时混音的开销
	await quiet()
	s.loop_mode = AudioStreamWAV.LOOP_FORWARD
	s.loop_end = 22050
	Engine.max_fps = 60
	await get_tree().create_timer(0.2).timeout
	var idle: float = await cpu(1.5)
	Sfx._cache["test"] = s
	for i in Sfx.VOICES:
		Sfx._start("test", Vector3(i - 12, 0, 5), 60.0, -10.0, 1.0, 0, Sfx._ear())
	var busy: float = await cpu(1.5)
	await quiet()
	ok(busy - idle < 0.35, "%d 个声源满载多占 %.0f%% 个核心（空闲 %.2f，满载 %.2f）" % [Sfx.VOICES, (busy - idle) * 100.0, idle, busy])
	# 每种材质的脚步、每把枪的远声都在
	var miss := []
	for n: String in ["step1", "step_stone4", "step_wood4", "step_metal4", "he_explode_far"]:
		if not Sfx.stream(n):
			miss.append(n)
	for k: String in Weapons.DATA:
		var sn: String = Weapons.d(k).get("snd", "")
		if sn.begins_with("shot_") and not Sfx.stream(sn + "_far"):
			miss.append(sn + "_far")
	ok(miss.is_empty(), "音效齐全 %s" % [miss])
	await voices()
	print("失败 %d" % fails)
	get_tree().quit(int(fails > 0))

## 喊话：录音齐全、长短与响度合适；同时最多两个人说，一个人不会连着说
func voices() -> void:
	var bad := []
	var loud := []
	for n in Voice.clips():
		var st := Sfx.stream(n) as AudioStreamOggVorbis
		if st == null:
			bad.append(n)
			continue
		var len := st.get_length()
		var pb := st.instantiate_playback()
		pb.start()
		var f := pb.mix_audio(1.0, int(len * AudioServer.get_mix_rate()))
		var e := 0.0
		var pk := 0.0
		for v in f:
			e += v.x * v.x
			pk = maxf(pk, absf(v.x))
		var db := linear_to_db(sqrt(e / f.size()))
		loud.append(db)
		if len < 0.3 or len > 2.5 or pk > 1.05 or db < -22.0 or db > -11.0:
			bad.append("%s %.2f 秒 %.1f dB 峰 %.2f" % [n, len, db, pk])
	ok(bad.is_empty() and loud.size() >= 40, "喊话 %d 句，响度 %.1f 到 %.1f dB %s" % [loud.size(), loud.min(), loud.max(), bad])
	var used: Array = Array(DirAccess.get_files_at("res://assets/sfx")).filter(func(x: String) -> bool: return x.begins_with("vo_") and x.ends_with(".import"))
	ok(used.size() == loud.size(), "没有多余的录音 %d" % used.size())
	var g := Game.new()
	var cs: Array[Character] = []
	for i in 5:
		var c := Character.new()
		c.cid = i
		c.game = g
		add_child(c)
		c.position = Vector3(i, 0, -4)
		c.set_physics_process(false)
		cs.append(c)
	g.clock = 10.0
	ok(Voice.say(cs[0], "spot") and not Voice.say(cs[1], "spot") and Voice.say(cs[1], "push") and not Voice.say(cs[2], "boss_tu"), "同一句不抢着喊，同时最多两个人说")
	g.clock = 12.0
	ok(not Voice.say(cs[0], "down") and Voice.say(cs[2], "boss_tu"), "一个人四秒内只说一句")
	g.clock = 13.0
	cs[4].display_name = "青松"
	ok(not Voice.mate(cs[4], "kill", "解决了") and not Voice.mate(cs[4], "没有这句"), "有人在喊时队员让一让")
	g.clock = 13.9
	cs[3].is_player = true
	ok(Voice.mate(cs[4], "kill", "解决了") and not Voice.mate(cs[3], "down"), "队员报一声，真人不替他开口")
	cs[3].is_player = false
	g.clock = 17.0
	ok(Voice.say(cs[3], "boss_tu") and not Voice.say(cs[4], "没有这句"), "首领的话不受同句间隔限制")
	# 音量与枪声、脚步相称；关掉就没有
	var lv := {}
	for x: Array in [["开", "vo_1_spot1", 38.0, 2.0], ["关", "vo_1_spot1", 38.0, 2.0], ["脚步", "step1", 26.0, 0.0], ["枪", "shot_k47", 150.0, 4.0]]:
		Settings.voice = float(x[0] != "关")
		await quiet()
		await get_tree().create_timer(1.2).timeout
		cap.clear_buffer()
		Sfx.play(x[1], Vector3(0, 0, -20), x[2], x[3])
		await get_tree().create_timer(0.7).timeout
		var pk := 0.0
		for v in cap.get_buffer(cap.get_frames_available()):
			pk = maxf(pk, maxf(absf(v.x), absf(v.y)))
		lv[x[0]] = pk
	Settings.voice = 1.0
	ok(lv["开"] > lv["脚步"] * 1.5 and lv["开"] < lv["枪"] and lv["关"] < 0.01, "二十米外的喊话比脚步响、比枪声轻，关掉就没有 %s" % lv)
	for c in cs:
		c.queue_free()
	g.free()
