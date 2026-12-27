class_name Replay
extends NetGame
## 放录像：把片段喂给“加入者”那套显示代码。所有角色都只是照着录像演。

var clip := {}
var rate := 1.0                  # 放得多快；慢动作时小于 1
var done := false

func play(c: Dictionary) -> void:
	clip = c
	film = true
	map.place_reset()
	var key: Dictionary = c.key.duplicate(true)
	key.me = 0
	Sfx.muted = true
	start(key)
	player.puppet = true
	for f: Array in c.frames:
		var s := StreamPeerBuffer.new()
		s.data_array = f[1]
		_snaps.append([f[0], read_chars(s)])
	for e: Array in c.evs:
		if e[0] > c.from or not e[1][0] in FX + ["fx", "snd", "flinch", "block", "shake", "shot"]:
			_events.append([e[0], [e[1]]])
	view = c.from
	_synced = true
	step(0.0)
	Sfx.muted = false

func _physics_process(dt: float) -> void:
	if done or clip.is_empty():
		return
	view += rate
	if view >= clip.to:
		view = clip.to
		done = true
	step(dt * rate)

func step(dt: float) -> void:
	clock += dt
	while not _events.is_empty() and _events[0][0] <= view:
		for e: Array in _events.pop_front()[1]:
			_event(e)
	while _snaps.size() > 2 and _snaps[1][0] <= view:
		_snaps.pop_front()
	_a = _snaps[0]
	_b = _snaps[1] if _snaps.size() > 1 else _a
	_k = clampf((view - _a[0]) / float(_b[0] - _a[0]), 0.0, 1.0) if _b[0] > _a[0] else 0.0
	if _tick % 8 == 0:
		_smoke_fire_tick()
	_tick += 1
	if xs:
		xs.tick(dt)
		xs.draw_lasers()

func puppet_tick(c: Character, dt: float) -> void:
	super(c, dt * rate)
