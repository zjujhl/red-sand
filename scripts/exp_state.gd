class_name ExpState
extends RefCounted
## 远征一关里界面与预测需要知道的一切。单机和房主从 ExpGame 取（pull），变了就发给其他人；
## 加入者收到后（unpack）自己接着倒计时。HUD、雷达只读这里，所以各台机器看到的一样。

const SEND := ["kind", "stage", "zone", "point", "exit_pos", "phase", "alarmed", "chief_known", "chief", "wave", "waves", "cap", "exit_t", "leaving", "shells", "perks", "squad", "downed", "rings", "ready"]

var g: Game
var ready := false
var kind := "raid"
var stage := 0
var zone := 0
var point := Vector3.ZERO
var exit_pos := Vector3.ZERO
var phase := 0
var alarmed := false
var chief := -1                  # 头目的角色编号
var chief_known := false
var wave := 0
var waves := 0
var cap := 0.0
var exit_t := 0.0
var leaving := false             # 人够了，正在倒数出发
var shells := 0
var perks: Array = []
var squad: Array = []            # [代号, 兵种, 角色编号（没有为 -1）, 0 在场 1 倒下 2 没了, 玩家名（机器人为空）]
var downed: Array = []           # [角色编号, 位置, 还剩几秒, 已救几秒, 正在救他的角色编号（没有为 -1）]
var rings: Array = []            # [位置, 半径, 颜色]
var scans := {}                  # 无人机标出的敌人：角色编号 -> 截止时刻
var _drawn := 0
var _last: Array = []

func _init(game: Game) -> void:
	g = game

func has(p: String) -> bool:
	return p in perks

# ---------- 房主 ----------

func pull(e: ExpGame) -> void:
	ready = true
	kind = e.kind
	stage = e.run.stage
	zone = e.zone
	point = e.point
	exit_pos = e.exit_pos
	phase = e.phase
	alarmed = e.alarm >= 0.0
	chief = e.chief.cid if e.chief else -1
	chief_known = e.chief_known
	wave = e.wave
	waves = e.waves.size()
	cap = e.cap
	exit_t = e.exit_t
	leaving = e.leaving
	shells = e.shells
	perks = e.run.perks
	rings = e._rings
	downed.clear()
	for d: Dictionary in e.downed:
		downed.append([d.c.cid, d.pos, d.t, d.k, d.by.cid if d.by else -1])
	squad.clear()
	for r: Array in e.roster:
		var m: Dictionary = r[1]
		var at := -1
		for c: Character in e.mems:
			if is_same(e.mems[c], m):
				at = c.cid
		var st := 0 if at >= 0 and e.chars[at].alive else (1 if e.downed.any(func(d: Dictionary) -> bool: return is_same(d.mem, m)) else 2)
		squad.append([m.name, m.role, at, st, e.chars[at].display_name if at >= 0 and e.chars[at].is_player else ""])

## 变了才发。倒计时取整，免得每次都算变了
func sync() -> void:
	if Net.host == null:
		return
	var p := pack()
	if p != _last:
		_last = p
		Net.host.ev(["exp", p])

func pack() -> Array:
	var out := []
	for k: String in SEND:
		var v: Variant = get(k)
		if v is float:
			v = snappedf(v, 0.5)
		elif k == "downed":
			v = v.map(func(d: Array) -> Array: return [d[0], d[1], ceilf(d[2]), snappedf(d[3], 0.5), d[4]])
		elif v is Array:
			v = v.duplicate()
		out.append(v)
	return out

func scan(ids: Array, secs: float) -> void:
	for i: int in ids:
		scans[i] = g.clock + secs
	if Net.host:
		Net.host.ev(["scan", ids, secs])

# ---------- 加入者 ----------

func unpack(a: Array) -> void:
	var was := alarmed
	var first := not ready
	var hold := downed
	var c := cap
	for i in SEND.size():
		set(SEND[i], a[i])
	# 取整过的数只用来纠正，误差小就继续用自己数的，画面不跳
	if absf(c - cap) < 0.6:
		cap = c
	for d: Array in downed:
		for o: Array in hold:
			if o[0] == d[0]:
				if absf(o[2] - d[2]) < 1.2:
					d[2] = o[2]
				if absf(o[3] - d[3]) < 0.6:
					d[3] = o[3]
	if not first and alarmed and not was and kind != "hold" and phase == 0:
		Sfx.ui("round_start", -12.0)

func tick(dt: float) -> void:
	for d: Array in downed:
		if d[4] >= 0:
			d[3] = minf(d[3] + dt, ExpGame.SAVE_TIME)
		else:
			d[2] = maxf(d[2] - dt, 0.0)
			d[3] = maxf(d[3] - dt, 0.0)
	if leaving:
		exit_t = maxf(exit_t - dt, 0.0)

# ---------- 两边都用 ----------

## 地上的圈：据点、撤离点的范围
func draw_rings() -> void:
	while _drawn < rings.size():
		var r: Array = rings[_drawn]
		_drawn += 1
		var m := MeshInstance3D.new()
		var t := CylinderMesh.new()
		t.top_radius = r[1]
		t.bottom_radius = r[1]
		t.height = 0.08
		t.cap_top = false
		t.cap_bottom = false
		t.radial_segments = 48
		t.rings = 0
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.albedo_color = Color(r[2], 0.55)
		t.material = mat
		m.mesh = t
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		g.add_child(m)
		m.global_position = g.floor_at(r[0]) + Vector3.UP * 0.05

func who(cid: int) -> Character:
	return g.chars[cid] if cid >= 0 and cid < g.chars.size() else null

func the_chief() -> Character:
	return who(chief)

## 身边有没有等着救的人
func near_down(p: Vector3) -> Array:
	var best := []
	for d: Array in downed:
		if d[1].distance_to(p) < ExpGame.SAVE_R and (best.is_empty() or d[1].distance_to(p) < best[1].distance_to(p)):
			best = d
	return best

func down_of(c: Character) -> Array:
	for d: Array in downed:
		if d[0] == c.cid:
			return d
	return []

func scanned(c: Character) -> float:
	return scans.get(c.cid, 0.0) - g.clock

## 目标：[位置, 字, 颜色, 离地多高]。HUD 和雷达用同一份
func goals() -> Array:
	var out := []
	match kind:
		"raid":
			if not chief_known:
				for z in 2:
					out.append([g.map.site_center(z), "AB"[z], UiKit.ACC, 2.0])
			else:
				out.append([point, "AB"[zone], UiKit.ACC, 2.0])
		"hold":
			out.append([point, "据点", UiKit.BAD if cap > 0.0 else UiKit.ACC, 2.0])
		"bomb":
			if phase == 0:
				out.append([g.bomb.get("pos", point), "炸药包", UiKit.ACC, 1.0])
	if phase == 1:
		out.append([exit_pos, "撤离点", UiKit.GOOD, 1.6])
	return out

const SHORT := {"据点": "守", "炸药包": "包", "撤离点": "撤"}

func radar() -> Array:
	var out := goals().map(func(q: Array) -> Array: return [q[0], SHORT.get(q[1], q[1]), q[2]])
	var ch := the_chief()
	if chief_known and ch and ch.alive and g.spotted.get(ch, 0.0) > g.clock:
		out.append([ch.global_position, "头目", UiKit.BAD])
	for d: Array in downed:
		out.append([d[1], "救", UiKit.BAD])
	return out
