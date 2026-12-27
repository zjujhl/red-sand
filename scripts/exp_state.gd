class_name ExpState
extends RefCounted
## 远征一关里界面与预测需要知道的一切。单机和房主从 ExpGame 取（pull），变了就发给其他人；
## 加入者收到后（unpack）自己接着倒计时。HUD、雷达只读这里，所以各台机器看到的一样。

const SEND := ["kind", "stage", "zone", "point", "exit_pos", "phase", "alarmed", "chief_known", "chief", "wave", "waves", "cap", "exit_t", "leaving", "bags", "kits", "squad", "downed", "rings", "ready", "intel", "things", "uses", "got", "ends", "gone", "captive", "sync_t", "call", "lasers", "boss", "boss_k", "bare", "from", "foes", "cuts", "down_max", "ladder", "sites", "dark", "black"]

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
var bags := {}                   # 每个真人的主动道具：角色编号 -> [[名字, 还剩几次]]
var tools: Array:                # 自己的那一份
	get: return bags.get(g.player.cid, []) if g.player else []
var intel := ""
var things: Array = []           # 地上的东西 [种类, 位置, 朝向, 状态]
var uses: Array = []             # 要按住使用键的 [位置, 说明, 要按几秒, 已按几秒, 谁在按（没有为 -1）]
var got := 0                     # 搜到几箱
var ends: Array = []             # 死守：下一波从哪来；伏击：通讯员要去的地方
var gone := false                # 通讯员出发了
var captive := -1                # 还绑着的人
var sync_t := 0.0                # 同步开火：还等几秒
var call: Array = []             # 通讯兵正在呼叫增援：[角色编号, 已喊几秒]
var lasers: Array = []           # 猎手的激光：[[猎手, 照着谁]]
var boss := ""                   # 最后一关的指挥官
var boss_k := 0.0                # 他还剩几成血
var bare := false                # 屠夫的重甲没了
var from := Vector3.INF          # 小队从哪进来
var foes: Array = []             # 这一关有哪几种特殊敌人
var down_max := 25.0             # 倒下的人最多等几秒
var ladder := 0                  # 加码到第几级
var sites: Array = []            # 一镇一夜的五处地方，见 ExpTown.show
var dark := 0.0                  # 一镇一夜：天有多黑
var black := false               # 全镇停电
var cuts := ""                   # 指挥官被削弱成什么样
var kits := {}                   # 每个真人的强化和专长：角色编号 -> [强化, 专长]。-1 是机器人队员，跟队长一样
var perks: Array:                # 自己的强化
	get: return kit(g.player)[0]
var offer: Array:                # 局内等着自己挑的强化
	get: return kit(g.player)[2]
var squad: Array = []            # [代号, 兵种, 角色编号（没有为 -1）, 0 在场 1 倒下 2 没了 3 打赢后抬了回来, 玩家名（机器人为空）, 带伤]
var downed: Array = []           # [角色编号, 位置, 还剩几秒, 已救几秒, 正在救他的角色编号（没有为 -1）]
var rings: Array = []            # [位置, 半径, 颜色]
var scans := {}                  # 无人机标出的敌人：角色编号 -> 截止时刻
var _drawn: Array = []           # 画好的圈 [[位置, 节点]]
var _nodes := {}
var _off := {}                   # 已经换成毁掉样子的地方
var _last: Array = []

func _init(game: Game) -> void:
	g = game

func kit(c: Character) -> Array:
	return kits.get(c.cid if c and c.is_player and kits.has(c.cid) else -1, [[], "", []])

func owns(c: Character, p: String) -> bool:
	return p in kit(c)[0]

## 换子弹要花平时的几成时间
func reload_k(c: Character) -> float:
	if c.team != 1:
		return 1.0
	var k := kit(c)
	return (0.75 if k[1] == "assault" else 1.0) * (0.8 if Expedition.style_n(k[0], "storm") >= 2 else 1.0)

## 他救人是不是快一倍
func medic(id: int) -> bool:
	return kits[id][1] == "medic" if kits.has(id) else squad.any(func(q: Array) -> bool: return q[2] == id and q[1] == "medic")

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
	bags.clear()
	for id: int in e.gear.bags:
		bags[id] = Expedition.TOOLS.filter(func(t: String) -> bool: return e.gear.bags[id].has(t)).map(func(t: String) -> Array: return [t, e.gear.bags[id][t]])
	intel = e.intel
	things = e.things
	got = e.job.got
	gone = e.job.gone
	captive = e.job.captive.cid if e.job.captive and e.job.captive.bound else -1
	sync_t = e.gear.mark_t
	ends = [e.job.path[-1]] if e.kind == "ambush" else e.ways
	uses = e.job.uses.map(func(u: Dictionary) -> Array: return [u.pos, u.text, u.need, u.k, u.by.cid if u.by else -1])
	call = [e.foes.radio.cid, e.foes.calling] if e.foes.calling >= 0.0 and e.foes.radio else []
	lasers = e.foes.lasers()
	boss = e.foes.boss if e.nt == null else e.run.boss
	boss_k = e.foes.boss_k()
	bare = e.foes.bare
	from = e.start if e.kind != "hold" else Vector3.INF
	foes = e.run.now.get("foes", [])
	cuts = e.run.cuts_text()
	down_max = e.run.down_time()
	ladder = e.run.ladder
	kits = {-1: [e.run.perks, "", e.run.captain.offer if e.nt else []]}
	if e.nt:
		sites = e.nt.show()
		dark = e.nt.dark
		black = e.nt.black
	for id: int in e.souls:
		if e.chars[id].is_player:
			kits[id] = [e.souls[id].perks, Expedition.spec(e.souls[id]), e.souls[id].offer if e.nt else []]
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
		var st := 0 if at >= 0 and e.chars[at].alive else (1 if e.downed.any(func(d: Dictionary) -> bool: return is_same(d.mem, m)) else (3 if e.state == Game.State.POST and e.win and m.alive else 2))
		squad.append([m.name, m.role, at, st, e.chars[at].display_name if at >= 0 and e.chars[at].is_player else "", m.hurt, Expedition.spec(m) if m.role == "lead" else ""])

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
		if k in ["boss_k", "dark"]:
			v = snappedf(v, 0.02)
		elif k == "call" and not v.is_empty():
			v = [v[0], snappedf(v[1], 0.5)]
		elif v is float:
			v = snappedf(v, 0.5)
		elif k == "downed":
			v = v.map(func(d: Array) -> Array: return [d[0], d[1], ceilf(d[2]), snappedf(d[3], 0.5), d[4]])
		elif k == "uses":
			v = v.map(func(d: Array) -> Array: return [d[0], d[1], d[2], snappedf(d[3], 0.5), d[4]])
		elif v is Array or v is Dictionary:
			v = v.duplicate(true)
		out.append(v)
	return out

func scan(ids: Array, secs: float) -> void:
	for i: int in ids:
		scans[i] = g.clock + secs
	if Net.host:
		Net.host.ev(["scan", ids, secs])

## 还标着的敌人：角色编号 -> 还剩几秒，发给刚进来的人
func scan_left() -> Dictionary:
	var out := {}
	for i: int in scans:
		if scans[i] > g.clock:
			out[i] = scans[i] - g.clock
	return out

# ---------- 加入者 ----------

func unpack(a: Array) -> void:
	var was := alarmed
	var first := not ready
	var hold := downed
	var held := uses
	var t := exit_t
	for i in SEND.size():
		set(SEND[i], a[i])
	# 取整过的数只用来纠正，误差小就继续用自己数的，画面不跳
	if leaving and absf(t - exit_t) < 0.6:
		exit_t = t
	for d: Array in downed:
		for o: Array in hold:
			if o[0] == d[0]:
				if absf(o[2] - d[2]) < 1.2:
					d[2] = o[2]
				if absf(o[3] - d[3]) < 0.6:
					d[3] = o[3]
	for u: Array in uses:
		for o: Array in held:
			if o[0] == u[0] and absf(o[3] - u[3]) < 0.6:
				u[3] = o[3]
	for c2 in g.chars:
		c2.bound = c2.cid == captive
	if not first and alarmed and not was and kind != "hold" and phase == 0:
		Sfx.ui("round_start", -12.0)

func tick(dt: float) -> void:
	for d: Array in downed:
		if d[4] >= 0:
			d[3] = minf(d[3] + dt * (2.0 if medic(d[4]) else 1.0), ExpGame.SAVE_TIME)
		else:
			d[2] = maxf(d[2] - dt, 0.0)
			d[3] = maxf(d[3] - dt, 0.0)
	for u: Array in uses:
		u[3] = clampf(u[3] + (dt if u[4] >= 0 else -dt), 0.0, u[2])
	sync_t = maxf(sync_t - dt, 0.0)
	if not call.is_empty():
		call[1] = minf(call[1] + dt, ExpFoes.CALL_T)
	if leaving:
		exit_t = maxf(exit_t - dt, 0.0)

# ---------- 两边都用 ----------

## 猎手的激光：从枪口沿瞄准方向一直照到墙上
var _beams := {}
func draw_lasers() -> void:
	var live := {}
	for l: Array in lasers:
		var c := who(l[0])
		if c == null or not c.alive:
			continue
		live[c.cid] = true
		if not _beams.has(c.cid):
			_beams[c.cid] = _beam()
		var from_ := c.model.muzzle_world()
		var h := g._world_ray(c.eye(), c.eye() + c.aim_dir() * 120.0)
		var to: Vector3 = c.eye() + c.aim_dir() * 120.0 if h.is_empty() else h.position
		var t := who(l[1])
		if t and t.alive:                     # 照在人身上就停在那里
			var near := Geometry3D.get_closest_point_to_segment(t.chest_pos(), c.eye(), to)
			if near.distance_to(t.chest_pos()) < 0.3:
				to = near
		var n: Node3D = _beams[c.cid]
		n.visible = true
		var d := to - from_
		n.global_transform = Transform3D(Basis.looking_at(d.normalized(), Vector3.UP if absf(d.normalized().y) < 0.98 else Vector3.RIGHT), from_)
		n.get_node("line").scale = Vector3(1, 1, d.length())
		n.get_node("line").position = Vector3(0, 0, -d.length() * 0.5)
		n.get_node("dot").position = Vector3(0, 0, -d.length() + 0.02)
	for id: int in _beams:
		if not live.has(id):
			_beams[id].visible = false
	if bare and the_chief() and the_chief().model.kit:
		the_chief().model.kit.shed()

func _beam() -> Node3D:
	var n := Node3D.new()
	n.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(1.0, 0.08, 0.05, 0.75)
	for q: Array in [["line", BoxMesh.new()], ["dot", SphereMesh.new()]]:
		var m := MeshInstance3D.new()
		m.name = q[0]
		if q[1] is BoxMesh:
			q[1].size = Vector3(0.014, 0.014, 1.0)
		else:
			q[1].radius = 0.045
			q[1].height = 0.09
			q[1].radial_segments = 12
			q[1].rings = 6
		q[1].material = mat
		m.mesh = q[1]
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.add_child(m)
	g.add_child(n)
	return n

## 有没有猎手正瞄着我
func aimed_at(cid: int) -> Character:
	for l: Array in lasers:
		if l[1] == cid:
			return who(l[0])
	return null

## 地上的圈：据点、撤离点的范围
func draw_rings() -> void:
	for q: Array in _drawn.duplicate():         # 撤离点换了地方
		if not rings.any(func(r: Array) -> bool: return r[0] == q[0]):
			_drawn.erase(q)
			q[1].queue_free()
	for r: Array in rings:
		if _drawn.any(func(q: Array) -> bool: return q[0] == r[0]):
			continue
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
		_drawn.append([r[0], m])

## 地上的东西：补给箱、炸药、诱饵
## 我按下去会引爆的炸药：自己放的，或者放的人已经倒下
func my_charges(cid: int) -> int:
	return things.filter(func(t: Array) -> bool: return t[0] == "charge" and (t[3] == cid or who(t[3]) == null or not who(t[3]).alive)).size()

func draw_things() -> void:
	for s: Array in sites:
		if s[2] == 1 and s[0] != "hq" and not _off.has(s[0]):
			_off[s[0]] = true
			g.map.place_off(s[0])
	var seen := {}
	for t: Array in things:
		var key := "%s%s" % [t[0], t[1]]
		seen[key] = true
		if not _nodes.has(key):
			_nodes[key] = _thing(t)
		if t[0] == "crate":
			_nodes[key].get_node("lid").visible = t[3] == 0
			_nodes[key].get_node("glow").visible = t[3] == 0
	for key: String in _nodes.keys():
		if not seen.has(key):
			_nodes[key].queue_free()
			_nodes.erase(key)

func _thing(t: Array) -> Node3D:
	var n := Node3D.new()
	g.add_child(n)
	n.global_position = t[1]
	n.rotation.y = t[2]
	match t[0]:
		"crate":
			_box(n, "body", Vector3(0.95, 0.44, 0.6), 0.22, Color(0.20, 0.25, 0.16))
			_box(n, "lid", Vector3(1.0, 0.12, 0.65), 0.5, Color(0.27, 0.33, 0.20))
			for x: float in [-0.3, 0.3]:
				_box(n, "band", Vector3(0.07, 0.58, 0.68), 0.29, Color(0.10, 0.10, 0.09), 0.6).position.x = x
			_box(n, "glow", Vector3(0.22, 0.13, 0.67), 0.34, UiKit.ACC, 0.0, true)
		"charge", "fuse":
			var w := WeaponModel.create("bomb")
			w.scale = Vector3.ONE * 0.8
			n.add_child(w)
			w.position.y = 0.04
		"decoy":
			_box(n, "body", Vector3(0.24, 0.16, 0.16), 0.08, Color(0.12, 0.13, 0.12), 0.4)
			_box(n, "glow", Vector3(0.06, 0.05, 0.17), 0.1, UiKit.BAD, 0.0, true)
	n.reset_physics_interpolation()
	return n

func _box(n: Node3D, id: String, size: Vector3, y: float, col: Color, metal := 0.0, glow := false) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.name = id
	m.mesh = MeshKit.bevel_box(size, 0.015)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = 0.7
	mat.metallic = metal
	if glow:
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = 1.6
	m.material_override = mat
	m.position.y = y
	n.add_child(m)
	return m

## 还绑着的人，没有就是 null
func the_captive() -> Character:
	for c in g.chars:
		if c.cid == captive:
			return c
	return null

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

## 身边有没有要按住使用键的东西
func near_use(p: Vector3) -> Array:
	var best := []
	for u: Array in uses:
		if u[0].distance_to(p) < ExpGame.SAVE_R and (best.is_empty() or u[0].distance_to(p) < best[0].distance_to(p)):
			best = u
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
	if g.state in [Game.State.POST, Game.State.OVER]:        # 打完了，不再指路
		return out
	match kind:
		"raid", "hq":
			if phase == 1:
				pass
			elif not chief_known:
				for z in 2:
					out.append([g.map.site_center(z), "AB"[z], UiKit.ACC, 2.0])
			else:
				out.append([point, "AB"[zone], UiKit.ACC, 2.0])
		"hold":
			out.append([point, "据点", UiKit.BAD if cap > 0.0 else UiKit.ACC, 2.0])
			for p: Vector3 in ends:
				out.append([p, "来路", UiKit.BAD, 1.8])
		"ambush":
			if not alarmed:
				out.append([point, "他会经过", UiKit.ACC, 1.8])
			if not ends.is_empty():
				out.append([ends[0], "他的终点", UiKit.BAD, 1.8])
		"loot":
			for u: Array in uses:
				out.append([u[0], "补给", UiKit.ACC, 1.0])
		"rescue":
			for u: Array in uses:
				out.append([u[0], "被俘的人", UiKit.ACC, 1.7])
		"town":
			for s: Array in sites:
				if phase == 0 and s[2] != 1:
					var nm: String = "指挥部" if s[0] == "hq" else ExpTown.SITES[s[0]].name
					if s[0] == "hq" and chief_known:
						nm = Expedition.BOSSES[boss].name if boss != "" else "指挥官"
					out.append([s[1], nm if s[2] == 0 else "%s  %d 秒后炸" % [nm, int(s[3])], UiKit.BAD if s[0] == "hq" or s[2] == 2 else UiKit.ACC, 2.4])
		"bomb":
			if phase == 0:
				out.append([g.bomb.get("pos", point), "炸药包", UiKit.ACC, 1.0])
	if phase == 1:
		out.append([exit_pos, "撤离点", UiKit.GOOD, 1.6])
	return out

const SHORT := {"据点": "守", "炸药包": "包", "撤离点": "撤", "来路": "来", "他会经过": "过", "他的终点": "终", "补给": "箱", "被俘的人": "人", "电台": "台", "军火库": "军", "俘虏营": "俘", "配电房": "电", "指挥部": "指", "指挥官": "指", "屠夫": "屠", "老鹰": "鹰"}

func radar() -> Array:
	var out := goals().map(func(q: Array) -> Array: return [q[0], SHORT.get(q[1].get_slice("  ", 0), q[1]), q[2]])
	var ch := the_chief()
	if chief_known and ch and ch.alive and g.spotted.get(ch, 0.0) > g.clock:
		out.append([ch.global_position, ch.display_name, UiKit.BAD])
	for d: Array in downed:
		out.append([d[1], "救", UiKit.BAD])
	return out
