extends Node
## 音效播放：3D/2D 播放器池。

const DIR := "res://assets/sfx/"
var _cache := {}
var _pool3d: Array[AudioStreamPlayer3D] = []
var _pool2d: Array[AudioStreamPlayer] = []
var _i3 := 0
var _i2 := 0
var enabled := true
var muted := false          # 联机回滚重算时不重复出声

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	enabled = DisplayServer.get_name() != "headless"
	if not enabled:
		return
	for i in 48:
		var p := AudioStreamPlayer3D.new()
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(p)
		_pool3d.append(p)
	for i in 16:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_pool2d.append(p)

func stream(n: String) -> AudioStream:
	if not _cache.has(n):
		var path := DIR + n + ".wav"
		_cache[n] = load(path) if ResourceLoader.exists(path) else null
		if _cache[n] == null:
			push_warning("缺少音效: " + n)
	return _cache[n]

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
	var s := stream(n)
	if s == null:
		return
	var p := _pool3d[_i3]
	_i3 = (_i3 + 1) % _pool3d.size()
	p.stream = s
	p.global_position = pos
	p.unit_size = radius * 0.14
	p.max_distance = radius
	p.volume_db = db
	p.pitch_scale = randf_range(1.0 - pitch_var, 1.0 + pitch_var)
	p.play()

func ui(n: String, db := 0.0, pitch_var := 0.0) -> void:
	if not enabled or muted:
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
