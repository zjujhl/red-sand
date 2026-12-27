class_name WarGame
extends Game
## 大战役：两边各几十人，围着一道战线打。地图分成 11 块阵地，只能打紧挨着自己人的那几块；
## 阵亡的人由援兵补上，援兵从后方走上来，兵力打光就输。只有单机。
##
## 人多，全靠省：离玩家远的人隔 2 到 4 拍才算一次（一次走完几拍的路，画面上把这段路匀开），
## 看不见的人很少摆姿势，找路每一拍最多算两条，谁离谁近隔一会儿才数一遍。

const BLUE := 1                   # 进攻方，玩家这边
const RED := 0
const HQ := 0                     # 阵地编号：指挥部
const CAMP := 10                  # 蓝方营地
const WAVE := 18.0                # 隔多久上来一批援兵
const LIMIT := 25.0 * 60.0        # 打这么久还没拿下就算守住了
const SLOW := 24.0                # 只多一个人时占领要多久；多五个人以上最快
const FAST := 10.0
const SOFT := [0.29, 0.24]          # 机器人打机器人的伤害折扣（红、蓝挨打）；冲锋的一方要穿过空地，再让一点
const MEN := [410, 470]           # 各 50 人时双方的总兵力
const RADIO := [["follow", "跟我来"], ["go", "去那边"], ["fire", "压制那里"], ["hold", "原地守住"], ["free", "自由行动"]]

## 每班：名字、兵种
const SQUADS := [["一班", "assault"], ["二班", "assault"], ["三班", "mg"], ["四班", "scout"], ["五班", "eng"], ["六班", "assault"]]
const ROLE_NAMES := {"assault": "突击班", "mg": "机枪班", "scout": "侦察班", "eng": "工兵班"}
## 玩家自己能挑的兵种：名字、主武器（红、蓝）、手雷、说明
const CLASSES := {
	"rifle": {name = "突击手", guns = ["k47", "r4"], nades = ["he", "smoke", "flash"], note = "步枪，三种手雷"},
	"mg": {name = "机枪手", guns = ["m80", "m80"], nades = ["he", "smoke"], note = "百发弹箱，压得敌人抬不起头"},
	"scout": {name = "侦察兵", guns = ["n96", "n96"], nades = ["smoke", "flash"], note = "狙击枪，田野上打得远"},
	"eng": {name = "工兵", guns = ["s12", "s12"], nades = ["he", "molly", "smoke"], note = "霰弹枪和燃烧弹，清房子"},
}


class Sector:
	var id := 0
	var name := ""
	var pos := Vector3.ZERO           # 旗
	var yard := Rect2()               # 占领要站在里面，米
	var area := Rect2()               # 整块阵地，米
	var row := 0
	var lane := 0
	var own := 0
	var cap := 0.0                    # 对方占了多少，0..1
	var n := [0, 0]                   # 场子里双方人数
	var near := [0, 0]                # 阵地一带双方人数
	var adj: Array[int] = []
	var posts := [[], []]             # 朝北、朝南架枪的地方 {pos, look, by}
	var open: Array = []              # 空地 {pos, by}
	var fore: Array = []              # 田野：蓝方出发那道战壕里架枪的地方
	var since := 0.0                  # 上次易手的时刻
	var warned := -99.0


signal news(text: String, team: int)      # 战况

var sectors: Array[Sector] = []
var men := [0, 0]                 # 还剩多少兵力，包括场上的
var full := [0, 0]
var per := 50                     # 每边多少人
var role := "rifle"               # 玩家的兵种
var wave := [WAVE, WAVE]
var win := -1
var why := ""
var log: Array = []               # 打过的仗 {t, text, team}
var probe := Vector3.INF          # 无人观看的测试里，假装镜头在这里
var paths := 0                    # 这一拍还能算几条路
var front := PackedVector2Array() # 战线，两点一段
var taken := [0, 0]               # 各拿下几块
var _pos := PackedVector3Array()  # 每人的位置，下标是 cid
var _live := PackedByteArray()    # 1 红 2 蓝 0 不在场
var _zone := PackedByteArray()    # 每格属于哪块场子，255 没有
var _area := PackedByteArray()    # 每格属于哪块阵地
var _gw := 1
var _gh := 1
var _heard := {}                  # cid -> 上次枪声传出去的时刻
var _eye := Vector3.ZERO          # 镜头
var _ahead := Vector3.FORWARD
var _cone := 0.3
var _zoomed := 1.0
var _seeing := false
var _nav := NavigationPathQueryParameters3D.new()
var _res := NavigationPathQueryResult3D.new()


func _init() -> void:
	war = true
	brain = [WarBrain.new(), WarBrain.new()]
	_nav.path_search_max_polygons = 20000


func start_war(diff: int, count := 50, with_player := true, kind := "rifle") -> void:
	difficulty = diff
	per = count
	role = kind
	map_id = map.map_id if "map_id" in map else map_id
	_read_map()
	for t in 2:
		men[t] = roundi(MEN[t] * count / 50.0 * (1.0 if t == BLUE else [0.85, 1.0, 1.15][diff]))
		full[t] = men[t]
		brain[t].game = self
		brain[t].war = self
		brain[t].team = t
	names.shuffle()
	var pool := _names(count * 2)
	for t in 2:
		for q in SQUADS.size():
			var n := 8                        # 一班总是玩家加七个人，其余平分
			if q > 0:
				n = (count - 8) / 5 + int(q <= (count - 8) % 5)
			brain[t].add_squad(q, SQUADS[q][0], SQUADS[q][1])
			for i in n:
				var c := _new_char(t, i)
				c.set_physics_process(false)
				c.squad = q
				c.role = _role_of(SQUADS[q][1], q, i)
				if with_player and t == BLUE and q == 0 and i == 0:
					c.is_player = true
					c.display_name = "你"
					player = c
				else:
					_make_bot(c)
					c.display_name = pool.pop_back()
				brain[t].squads[q].men.append(c)
	_pos.resize(chars.size())
	_live.resize(chars.size())
	round_no = 1
	state = State.LIVE
	time_left = LIMIT
	for t in 2:
		brain[t].new_round()
		brain[t].deploy()
	_count_lod()
	_lists(true)
	round_began.emit()
	banner.emit("进攻开始", "拿下敌人的%s" % sectors[HQ].name, BLUE)
	Sfx.ui("round_start", -8.0)


func _names(n: int) -> Array:
	var out := NAMES.duplicate()
	var a := ["老", "小", "阿", "大"]
	var b := "周吴郑王冯陈蒋沈韩杨朱秦许何吕施张孔曹严金魏陶姜谢邹章苏潘葛"
	while out.size() < n + 4:
		var s: String = a.pick_random() + b[randi() % b.length()]
		if not s in out:
			out.append(s)
	out.shuffle()
	return out


## 每班里各人拿什么
func _role_of(kind: String, q: int, i: int) -> String:
	if q == 0:                        # 一班什么都有一点，玩家好指挥
		return ["rifle", "rifle", "mg", "rifle", "scout", "eng", "rifle", "mg"][i % 8]
	match kind:
		"mg":
			return "mg" if i % 2 == 0 else "rifle"
		"scout":
			return "scout" if i % 2 == 0 else "smg"
		"eng":
			return ["eng", "smg", "rifle"][i % 3]
	return "mg" if i == 4 else ("smg" if i % 4 == 3 else "rifle")


func _make_bot(c: Character) -> void:
	c.is_player = false
	var b := WarBot.new()
	b.setup(c, self, difficulty)
	b.war = self
	c.controller = b
	c.add_child(b)


# ---------- 阵地 ----------

func _read_map() -> void:
	var p: WarPlan = map.plan
	_gw = p.gw
	_gh = p.gh
	_zone.resize(_gw * _gh)
	_zone.fill(255)
	_area.resize(_gw * _gh)
	_area.fill(255)
	sectors.clear()
	for i in p.sectors.size():
		var d: Array = p.sectors[i]
		var s := Sector.new()
		s.id = i
		s.name = map.sector_name(i)
		s.pos = map._c(d[10] + 0.5, d[11] + 0.5)
		var y := Rect2i(d[4], d[5], d[6], d[7]).grow(1)
		s.yard = Rect2(Vector2(y.position) * GameMap.CELL, Vector2(y.size) * GameMap.CELL)
		s.area = Rect2(d[0], d[1], d[2], d[3]).intersection(Rect2(0, 0, _gw, _gh))
		s.area = Rect2(s.area.position * GameMap.CELL, s.area.size * GameMap.CELL)
		s.row = d[8]
		s.lane = d[9]
		s.own = BLUE if i == CAMP else RED
		for z in range(maxi(d[1], 0), mini(d[1] + d[3], _gh)):
			for x in range(maxi(d[0], 0), mini(d[0] + d[2], _gw)):
				_area[z * _gw + x] = i
		for z in range(maxi(y.position.y, 0), mini(y.end.y, _gh)):
			for x in range(maxi(y.position.x, 0), mini(y.end.x, _gw)):
				_zone[z * _gw + x] = i
		for k in 2:
			for q: Array in p.posts[i][k]:
				s.posts[k].append({pos = map._c(q[0], q[1]), look = map._c(q[2], q[3]) + Vector3.UP * 1.2, by = null})
		if s.row == 3:                    # 南边那道是蓝方的
			var edge := (WarPlan.TOWN + 28) * GameMap.CELL
			s.fore = s.posts[0].filter(func(o: Dictionary) -> bool: return o.pos.z > edge and o.pos.y < 0.3)
			s.posts[0] = s.posts[0].filter(func(o: Dictionary) -> bool: return o.pos.z <= edge)
			s.posts[1] = s.posts[1].filter(func(o: Dictionary) -> bool: return o.pos.z <= edge - 9 * GameMap.CELL)      # 红方不站到两道战壕中间去
		for q: Array in p.open_pts[i]:
			s.open.append({pos = map._c(q[0], q[1]), by = null})
		sectors.append(s)
	for a in sectors:
		for b in sectors:
			if a == b:
				continue
			var side := a.row == b.row and absi(a.lane - b.lane) == 1
			var up := absi(a.row - b.row) == 1 and (a.lane == b.lane or HQ in [a.id, b.id] or CAMP in [a.id, b.id])
			if side or up:
				a.adj.append(b.id)
	_draw_front()


## 重画战线：两边地盘交界的地方
func _draw_front() -> void:
	front.clear()
	for a in sectors:
		for b in sectors:
			if a.id >= b.id or a.own == b.own:
				continue
			var r := a.area
			var q := b.area
			for f: float in [r.position.y, r.end.y]:
				if absf(f - q.position.y) < 0.1 or absf(f - q.end.y) < 0.1:
					var x0 := maxf(r.position.x, q.position.x)
					var x1 := minf(r.end.x, q.end.x)
					if x1 > x0 + 0.1:
						front.append_array([Vector2(x0, f), Vector2(x1, f)])
			for f: float in [r.position.x, r.end.x]:
				if absf(f - q.position.x) < 0.1 or absf(f - q.end.x) < 0.1:
					var y0 := maxf(r.position.y, q.position.y)
					var y1 := minf(r.end.y, q.end.y)
					if y1 > y0 + 0.1:
						front.append_array([Vector2(f, y0), Vector2(f, y1)])


static func role_name(r: String) -> String:
	return CLASSES[r].name if CLASSES.has(r) else "冲锋枪手"


func zone_at(p: Vector3) -> int:
	var x := int(p.x / GameMap.CELL)
	var z := int(p.z / GameMap.CELL)
	return _zone[z * _gw + x] if x >= 0 and z >= 0 and x < _gw and z < _gh else 255


func area_at(p: Vector3) -> int:
	var x := int(p.x / GameMap.CELL)
	var z := int(p.z / GameMap.CELL)
	return _area[z * _gw + x] if x >= 0 and z >= 0 and x < _gw and z < _gh else 255


## 这块阵地 t 方现在能不能打：得紧挨着自己的地盘；营地打不下来。
## 进攻方还得一排一排推：前一排三块里拿下两块，才能往后面打，免得一路捅到底
func can_take(s: Sector, t: int) -> bool:
	return s.own != t and s.id != CAMP and (t == RED or behind(s) >= 2) and touches(s, t)


## 蓝方在前面那一排拿下了几块；最前面一排总是可以打
func behind(s: Sector) -> int:
	return 2 if s.row >= 3 else sectors.filter(func(o: Sector) -> bool: return o.row == s.row + 1 and o.own == BLUE).size()


func touches(s: Sector, t: int) -> bool:
	return s.adj.any(func(i: int) -> bool: return sectors[i].own == t)


## 挨着敌人的
func is_front(s: Sector) -> bool:
	return s.adj.any(func(i: int) -> bool: return sectors[i].own != s.own)


func _capture(dt: float) -> void:
	for s in sectors:
		s.n = [0, 0]
		s.near = [0, 0]
	for c in chars:
		if not c.alive:
			continue
		var p := _pos[c.cid]
		var z := zone_at(p)
		if z < 255:
			sectors[z].n[c.team] += 1
		var a := area_at(p)
		if a < 255:
			sectors[a].near[c.team] += 1
	for s in sectors:
		var o := s.own
		var e := 1 - o
		if s.n[e] > s.n[o] and can_take(s, e):
			var more := clampi(s.n[e] - s.n[o], 1, 5)
			s.cap += dt * lerpf(1.0 / SLOW, 1.0 / FAST, (more - 1) / 4.0)
			if s.cap > 0.35 and clock - s.warned > 45.0:
				s.warned = clock
				_news("%s快守不住了" % s.name if o == BLUE else "我们正在拿下%s" % s.name, o if o == BLUE else BLUE)
			if s.cap >= 1.0:
				_flip(s, e)
		elif s.n[e] == 0 and s.cap > 0.0:
			s.cap = maxf(0.0, s.cap - dt / 8.0)


func _flip(s: Sector, t: int) -> void:
	s.own = t
	s.cap = 0.0
	s.since = clock
	s.warned = -99.0
	taken[t] += 1
	_draw_front()
	var who := {}
	for c in chars:
		if c.alive and c.team == t and zone_at(_pos[c.cid]) == s.id:
			who[c.squad] = who.get(c.squad, 0) + 1
	var best := 0
	for q: int in who:
		if who[q] > who.get(best, 0):
			best = q
	for b: WarBrain in brain:
		b.on_flip(s, t)
	if s.id == HQ and t == BLUE:
		_news("%s拿下了%s！" % [SQUADS[best][0], s.name], t)
		_finish(BLUE, "hq")
		return
	if t == BLUE:
		_news("%s拿下了%s" % [SQUADS[best][0], s.name], t)
		banner.emit("拿下 %s" % s.name, "%s第一个冲上去" % SQUADS[best][0], t)
	else:
		_news("%s丢了，敌人反扑" % s.name, t)
		banner.emit("%s 失守" % s.name, "敌人反扑上来了", t)
	if player:
		Sfx.ui("round_win" if t == BLUE else "round_lose", -10.0)


func _news(text: String, team: int) -> void:
	log.append({t = clock, text = text, team = team})
	news.emit(text, team)


func _finish(t: int, reason: String) -> void:
	if state == State.OVER:
		return
	win = t
	why = reason
	state = State.OVER
	time_left = maxf(time_left, 0.0)
	for c in chars:
		c.velocity = Vector3.ZERO
	if player:
		Sfx.ui("round_win" if player.team == t else "round_lose", -4.0)
	match_over.emit(t)


# ---------- 每一拍 ----------

func _physics_process(dt: float) -> void:
	if state == State.IDLE or state == State.OVER:
		return
	clock += dt
	_tick += 1
	_burn_tick()
	paths = 2
	_look_from()
	if _tick % 16 == 0:
		_count_lod()
	_lists(false)
	_run(dt)
	if _tick % 8 == 0:
		_sight()
		_smoke_fire_tick()
	if _tick % 16 == 4:
		_capture(dt * 16.0)
	if _tick % 16 == 12:
		_items_tick()
		_supply(dt * 16.0)
	for t in 2:
		brain[t].tick(dt)
		wave[t] -= dt
		if wave[t] <= 0.0:
			wave[t] = WAVE
			_send(t)
	time_left -= dt
	if state != State.LIVE:
		return
	for t in 2:
		if men[t] <= 0:
			_finish(1 - t, "men")
			return
	if time_left <= 0.0:
		_finish(RED, "time")


func _look_from() -> void:
	var cam := get_viewport().get_camera_3d()
	_seeing = cam != null and player != null
	_zoomed = 1.0
	if _seeing:
		_eye = cam.global_position
		_ahead = -cam.global_basis.z
		var h := tan(deg_to_rad(cam.fov * 0.5)) * 1.85          # 半个对角
		_cone = cos(minf(atan(h) + 0.06, 1.5))
		_zoomed = clampf(cam.fov / 74.0, 0.15, 1.0)
	elif player:
		_eye = player.global_position + Vector3.UP * 1.6
		_ahead = player.aim_dir()
	else:
		_eye = probe


## 谁算得密、谁算得稀
func _count_lod() -> void:
	for c in chars:
		if c.is_player:
			c.stride = 1
			c.pose_gap = 1
			continue
		if not c.alive:
			c.stride = 1 if _eye.distance_squared_to(c.global_position) < 3600.0 else 4
			c.pose_gap = 1
			continue
		var to := c.global_position + Vector3.UP - _eye
		var d := to.length()
		var seen := d < 3.0 or to.dot(_ahead) > d * _cone
		var e := d * _zoomed if seen else d
		var s := 1 if e < (30.0 if seen else 14.0) else (2 if e < (62.0 if seen else 30.0) else 4)
		if s < c.stride and c.model.position != Vector3.ZERO:
			c.model.position = Vector3.ZERO
		c.stride = s
		c.pose_gap = (1 if e < 22.0 else (2 if e < 45.0 else 4)) if seen else (8 if d < 30.0 else 16)
		c.pose_gap = maxi(c.pose_gap, s)


func _run(dt: float) -> void:
	for c in chars:
		var s := c.stride
		if s > 1:
			var k := (_tick + c.cid) % s
			if k:
				if c.pose_gap < 8 and c.alive:           # 上一次走的路，匀到这几拍里
					var o := c.model.position
					if o != Vector3.ZERO:
						c.model.position = o * (float(s - 1 - k) / (s - k))
				continue
		var was := c.global_position
		if c.supp > 0.0:
			c.supp = maxf(0.0, c.supp - dt * s * 0.4)
		c.tick(dt * s)
		var now := c.global_position
		_pos[c.cid] = now
		_live[c.cid] = c.team + 1 if c.alive else 0
		if s > 1 and c.alive:
			var gone := was - now
			c.model.position = gone * (float(s - 1) / s) if c.pose_gap < 8 and gone.length_squared() < 1.0 else Vector3.ZERO


## 每人附近有谁。all 时全部重数一遍，平时每拍数几个人
func _lists(all: bool) -> void:
	var n := chars.size()
	if all:
		for c in chars:
			_pos[c.cid] = c.global_position
			_live[c.cid] = c.team + 1 if c.alive else 0
	for c in chars:
		var k := (_tick + c.cid * 7) % 32
		if not all and k % 16:
			continue
		if not c.alive:
			c.foes.clear()
			c.mates.clear()
			continue
		var me := _pos[c.cid]
		var mine := c.team + 1
		var lo := 0 if c.team == 0 else n / 2            # 同一边的人排在一起
		c.mates.clear()
		for i in range(lo, lo + n / 2):
			if _live[i] == mine and i != c.cid and absf(_pos[i].x - me.x) < 3.2 and absf(_pos[i].z - me.z) < 3.2:
				c.mates.append(chars[i])
		if k and not all:
			continue
		var far: float = {"n96": 100.0, "m80": 62.0, "k47": 50.0, "r4": 50.0}.get(c.cur, 40.0)
		far *= far
		var l := []
		lo = n / 2 - lo
		for i in range(lo, lo + n / 2):
			if _live[i]:
				var d := me.distance_squared_to(_pos[i])
				if d < far:
					l.append([d, i])
		if l.size() > 1:
			l.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
		c.foes.clear()
		for i in mini(l.size(), 14):
			c.foes.append(chars[l[i][1]])


## 找路：一拍最多两条，排不上的下一拍再来
func way(from: Vector3, to: Vector3) -> PackedVector3Array:
	paths -= 1
	_nav.map = get_world_3d().navigation_map
	_nav.start_position = from
	_nav.target_position = to
	NavigationServer3D.query_path(_nav, _res)
	return _res.path


# ---------- 开枪 ----------

func _in_line(sh: Character, from: Vector3, dir: Vector3) -> Array[Character]:
	var out: Array[Character] = []
	var n := chars.size() / 2
	var lo := n if sh.team == 0 else 0
	var up := from - Vector3.UP * 0.9
	for i in range(lo, lo + n):
		if _live[i]:
			var to := _pos[i] - up
			var t := to.dot(dir)
			if t > -1.0 and (to - dir * t).length_squared() < 7.0:
				out.append(chars[i])
	return out


## 玩家打远处的人：以画面上看到的位置为准
func _seen(c: Character, by: Character) -> Array:
	if by == player and c.stride > 1:
		return [c.global_position + c.model.position, c.yaw, c.pitch, c.crouch]
	return []


func _near_miss(c: Character, id: String) -> void:
	c.supp = minf(1.0, c.supp + {"m80": 0.11, "n96": 0.3, "s12": 0.08, "k47": 0.07, "r4": 0.07}.get(id, 0.05))


## 离镜头远的、背后的打点不画
func _fx(kind: String, args: Array, _others := []) -> void:
	match kind:
		"impact", "blood", "helmet_spark":
			var to: Vector3 = args[0] - _eye
			var d := to.length()
			if d > 60.0 * (1.0 / _zoomed) or d > 4.0 and to.dot(_ahead) < d * _cone:
				return
		"muzzle", "tracer":
			var d := _eye.distance_to(args[0])
			if d > 30.0 and (args[0] - _eye).dot(_ahead) < d * _cone and kind == "muzzle":
				return
	fx.callv(kind, args)


func noise(pos: Vector3, radius: float, src: Character) -> void:
	if radius > 50.0:                 # 枪声：同一个人半秒传一次
		if clock - _heard.get(src.cid, -9.0) < 0.5:
			return
		_heard[src.cid] = clock
	var n := chars.size() / 2
	var lo := n if src.team == 0 else 0
	var r := radius * radius
	for i in range(lo, lo + n):
		if _live[i] and pos.distance_squared_to(_pos[i]) < r:
			var b := chars[i].controller
			if b is WarBot:
				b.on_noise(pos, src)


func sight(_e: Character) -> float:
	return 118.0


## 玩家看见的敌人：标到雷达上，也告诉一班
func _sight() -> void:
	if player == null or not player.alive or player.blind_t > 0.6:
		return
	var eye := player.eye()
	var d := player.aim_dir()
	for e in player.foes:
		if e.alive:
			var to := e.chest_pos() - eye
			if d.dot(to.normalized()) > 0.62 and visible_between(eye, e.chest_pos()):
				mark_spotted(e)
				brain[player.team].report(e, player)
				for o: Character in brain[player.team].squads[0].men:
					if o.alive and o.controller is WarBot and o.global_position.distance_to(player.global_position) < 25.0:
						o.controller.on_told(e.global_position)


# ---------- 兵力 ----------

func _kill(v: Character, a: Character, id: String, head: bool, wallbang: bool, dir: Vector3) -> void:
	men[v.team] = maxi(0, men[v.team] - 1)
	v.supp = 0.0
	v.model.position = Vector3.ZERO
	brain[v.team].leave_spot(v)
	super(v, a, id, head, wallbang, dir)


## 只有玩家附近的枪才掉在地上
func drop_weapon(c: Character, w: Weapons.Inst) -> void:
	if player and c.global_position.distance_to(player.global_position) < 45.0:
		super(c, w)


func _items_tick() -> void:
	items.filter(func(it: Dictionary) -> bool: return clock - it.t > 60.0).map(_remove_item)


## 一批援兵
func _send(t: int) -> void:
	var up := alive_count(t)
	var room: int = men[t] - up
	var b: WarBrain = brain[t]
	for q: WarBrain.Squad in b.squads:
		var l: Array = q.men.filter(func(c: Character) -> bool: return not c.alive and c.death_t > 3.0)
		if player in l:                    # 兵力吃紧时先让玩家上
			l.erase(player)
			l.push_front(player)
		l = l.slice(0, maxi(room, 0))
		if l.is_empty():
			continue
		var at := entry(t, q.sec, l.size())
		if at.is_empty():
			continue
		for i in l.size():
			enlist(l[i], at[i % at.size()], sectors[q.sec].pos)
		room -= l.size()


## 援兵从哪里上来：战线后面、离这一班最近的自己的阵地；四周没有敌人，玩家也看不见
func entry(t: int, near: int, n: int) -> Array:
	var goal := sectors[near].pos
	var home := HQ if t == RED else CAMP
	var l := sectors.filter(func(s: Sector) -> bool: return s.own == t and s.n[1 - t] == 0 and (s.id == home or not is_front(s)))
	l.sort_custom(func(a: Sector, b: Sector) -> bool: return a.pos.distance_to(goal) < b.pos.distance_to(goal))
	if not l.any(func(s: Sector) -> bool: return s.id == home) and sectors[home].own == t:
		l.append(sectors[home])
	for s: Sector in l:
		var out := []
		for o: Dictionary in s.open:
			if _calm(o.pos, t, 34.0 if s.id != home else 22.0) and not _watched(o.pos):
				out.append(o.pos)
		if out.size() >= mini(n, 6):
			var c: Vector3 = out.reduce(func(a: Vector3, b: Vector3) -> Vector3: return a if a.distance_to(goal) > b.distance_to(goal) else b)
			out.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.distance_to(c) < b.distance_to(c))       # 从后面那头，聚在一起
			return out
	return []


func _calm(p: Vector3, t: int, r: float) -> bool:
	var n := chars.size() / 2
	var lo := n if t == 0 else 0
	for i in range(lo, lo + n):
		if _live[i] and p.distance_squared_to(_pos[i]) < r * r:
			return false
	return true


func _watched(p: Vector3) -> bool:
	if player == null:
		return false
	var to := p + Vector3.UP - _eye
	var d := to.length()
	return d < 12.0 or d < 130.0 and to.dot(_ahead) > d * _cone and _clear(_eye, p + Vector3.UP * 1.4)


func enlist(c: Character, p: Vector3, look: Vector3) -> void:
	c.model.position = Vector3.ZERO
	c.reset_gear()
	var k: String = role if c == player else c.role
	var gun := ""
	var nades := []
	if CLASSES.has(k):
		gun = CLASSES[k].guns[c.team]
		nades = CLASSES[k].nades
	else:
		gun = "c9" if c.team == BLUE else "v10"
		nades = ["flash", "he"]
	c.weapons[0] = Weapons.Inst.new(gun)
	c.armor = 100
	c.helmet = true
	c.kit = false
	c.supp = 0.0
	if c == player:
		for n: String in nades:
			c.nades.append("inc" if n == "molly" and c.team == BLUE else n)
	else:
		var n: String = nades.pick_random()
		if randf() < 0.6:
			c.nades.append("inc" if n == "molly" and c.team == BLUE else n)
	var to := look - p
	c.spawn(p, atan2(-to.x, -to.z))
	c.spawn_protect = 5.0 if c == player else 2.0       # 刚上来，别一露头就倒下；自己开枪就没有了
	for w: Weapons.Inst in c.weapons:
		if w and w.id != "knife":
			w.reserve = _reserve(w)
	_pos[c.cid] = p
	_live[c.cid] = c.team + 1
	if c == player:
		player_back.emit()


signal player_back()              # 玩家随援兵上来了


func _reserve(w: Weapons.Inst) -> int:
	return int(w.data().reserve) * (1 if w.id == "m80" else 2)


## 自己的旗帜旁边能补弹药、包扎；人机的子弹用不完
func _supply(dt: float) -> void:
	for c in chars:
		if not c.alive:
			continue
		if c != player:
			for w: Weapons.Inst in c.weapons:
				if w and w.reserve < 60 and w.id != "knife":
					w.reserve = 90
		if c.squad == 0 and c.team == BLUE and at_flag(c) and clock - c.get_meta("hit_t", -9.0) > 4.0:
			c.set_meta("heal", minf(c.get_meta("heal", 0.0) + dt * 9.0, 20.0))
			var h := int(c.get_meta("heal"))
			c.set_meta("heal", c.get_meta("heal") - h)
			c.hp = mini(100, c.hp + h)
			c.armor = mini(100, c.armor + h)
			if c == player:
				for w: Weapons.Inst in c.weapons:
					if w and w.id != "knife":
						w.reserve = mini(_reserve(w), w.reserve + ceili(int(w.data().mag) * dt * 0.4))
				for n: String in CLASSES[role].nades:
					var id := "inc" if n == "molly" and c.team == BLUE else n
					if not id in c.nades and clock - c.get_meta("nade_t", -99.0) > 8.0:
						c.set_meta("nade_t", clock)
						c.nades.append(id)
						break


func at_flag(c: Character) -> bool:
	var z := zone_at(c.global_position)
	return z < 255 and sectors[z].own == c.team and sectors[z].cap <= 0.0 and c.global_position.distance_to(sectors[z].pos) < 9.0


func damage(v: Character, a: Character, dmg: int, id: String, grp: int, dir: Vector3, wallbang := false) -> void:
	v.set_meta("hit_t", clock)
	v.supp = minf(1.0, v.supp + 0.12)
	if a and a != player and v != player and id != "he":      # 机器人之间打得慢一些，仗才打得起来
		dmg = ceili(dmg * SOFT[v.team])
	super(v, a, dmg, id, grp, dir, wallbang)


func take_over(p: Character, b: Character) -> bool:
	if b.squad != p.squad:
		return false
	if not super(p, b):
		return false
	p.model.position = Vector3.ZERO
	b.model.position = Vector3.ZERO
	b.death_t = 0.0
	brain[p.team].leave_spot(b)
	_pos[p.cid] = p.global_position
	_live[p.cid] = p.team + 1
	_live[b.cid] = 0
	return true


func can_take_over(p: Character, b: Character) -> bool:
	return super(p, b) and b.squad == p.squad


# ---------- 其他规则用不上的 ----------

func can_buy(_c: Character) -> bool:
	return false


func can_plant(_c: Character) -> bool:
	return false


func can_defuse(_c: Character) -> bool:
	return false


func _check_elim() -> void:
	pass


func _end_round(_t: int, _r: String) -> void:
	pass


# ---------- 班长的命令 ----------

func order(c: Character, i: int) -> void:
	if not c.alive or state != State.LIVE or clock < c.get_meta("order_cd", 0.0) or i >= RADIO.size():
		return
	c.set_meta("order_cd", clock + 0.8)
	say_radio(c, RADIO[i][1])
	var at := Vector3.INF
	if RADIO[i][0] in ["go", "fire"]:
		var h := _world_ray(c.eye(), c.eye() + c.aim_dir() * 150.0)
		at = h.position if not h.is_empty() else c.eye() + c.aim_dir() * 60.0
		if RADIO[i][0] == "go":
			at = floor_at(at - c.aim_dir() * 0.4)
	brain[c.team].lead(c, RADIO[i][0], at)
