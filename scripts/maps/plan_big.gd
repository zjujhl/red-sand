class_name BigPlan
extends TownPlan
## 大镇子的布局：一整夜就在这一座里打。骨架 5×6，四面各有一处入口，中间五处要地。
## 编号形如 n1-种子-外观，名单在 Seeds.BIG。做法和 TownPlan 一样，只用整数。

const BIG_VER := 1
const KINDS := ["radio", "armory", "jail", "power", "hq"]
## 每处正中摆的东西占几格 [长, 宽]，长边冲着正面。指挥部是一栋楼
const CORE := {radio = [2, 2], armory = [3, 2], jail = [3, 2], power = [3, 2], hq = [4, 3]}
## 每处的掩体，格式同 THEMES
const PLACES := {
	radio = [["crates", "low"], ["crates", "low", "barrel", "pots"]],
	armory = [["crates", "crates", "bags"], ["crates", "barrel", "bags"]],
	jail = [["bags", "bags"], ["low", "bags", "barrel"]],
	power = [["pile", "barrel"], ["low", "pile", "barrel"]],
	hq = [["bags", "bags", "car"], ["bags", "crates", "barrel"]],
}

var places := []                    # 按 KINDS 的顺序 [种类, 场子 x, z, w, h, 正中那件 x, z, w, h, 正面朝向, 站在哪儿动手 x, z]
var place_pts := []                 # 每处的守位，格式同 hold_pts
var _spot := []                     # 五处各在哪个场子，按 KINDS 的顺序
var _gates := []


func _size() -> void:
	nx = 5
	nz = 6
	gw = 52 + _r(4)
	gh = 58 + _r(4)


# ───────────────────────── 骨架 ─────────────────────────

func _bones() -> String:
	_net()
	_t = nx * (nz - 1) + 1 + _r(nx - 2)
	_ct = 1 + _r(nx - 2)
	_gates = [_t, _ct, nx * (1 + _r(nz - 2)), nx * (1 + _r(nz - 2)) + nx - 1]
	if _gates.any(func(a: int) -> bool: return _deg(a) < 2):
		return "入口只有一条路"
	for i in 2:
		var a: int = _gates[i]
		_room[a] = [clampi(_room[a][0], 2, gw - 12), 2 if i else gh - 7, 10, 5]
		a = _gates[2 + i]
		_room[a] = [gw - 7 if i else 2, clampi(_room[a][1], 9, gh - 17), 5, 8]
	# 五处：离入口两条街，互相也隔着别的场子
	var all := range(nx * nz).filter(func(a: int) -> bool: return a not in _gates and _deg(a) > 1)
	var hop: Array = range(nx * nz).map(func(a: int) -> Array: return _hops(a))
	var most := -1
	for k in 40:
		var got := []
		for a: int in _mix(all):
			if got.size() < 5 and _gates.all(func(g: int) -> bool: return hop[a][g] > 1) and got.all(func(o: int) -> bool: return hop[a][o] > 1 and _off(a, o) > 1):
				got.append(a)
		if got.size() < 5:
			continue
		var s := 0
		for a: int in got:
			for b: int in got:
				s += mini(_off(a, b), 5)
		if s > most:
			most = s
			_spot = got
	if most < 0:
		return "五处放不下"
	var best := -9999
	for a: int in all:
		var s := _deg(a) * 5 - 4 * absi(a % nx * 2 - nx + 1) - 4 * absi(a / nx * 2 - nz + 1)
		if a not in _spot and s > best:
			best = s
			_mid = a
	_site = _spot.slice(0, 2)            # 哪处是什么等街道挖好再定，见 _islands
	var big := _gates.duplicate()
	for a: int in _spot + [_mid]:
		if not _grow(a, _rr(7, 9) if a != _mid else 7, _rr(7, 8) if a != _mid else 6, big):
			return "场子挤在一起"
		big.append(a)
	_main = big
	return ""


func _off(a: int, b: int) -> int:
	return absi(a % nx - b % nx) + absi(a / nx - b / nx)


func _use(a: int) -> String:
	return "mid" if a == _mid else ("t" if a == _t else ("ct" if a == _ct else ("gate" if a in _gates else "")))


## 至少三处边上有能炸的墙
func _find_breaches() -> String:
	var l := _thin()
	var n := 0
	for a: int in _mix(_spot.duplicate()):
		n += int(_way_in(_room[a], l))
	return "" if n > 2 else "没有值得炸的墙"


## 指挥部离哪个入口都远；其余随便排。正中的东西也在这时放好
func _islands() -> void:
	var f: Array = _gates.map(func(a: int) -> PackedInt32Array: return _flood(_open_near(_room[a], _mid_of(_room[a]))))
	var far := func(a: int) -> int:
		var c := _open_near(_room[a], _mid_of(_room[a]))
		return f.map(func(d: PackedInt32Array) -> int: return d[c.y * gw + c.x]).min()
	var l := _mix(_spot.duplicate())
	var hq: int = l[0]
	for a: int in l:
		if far.call(a) > far.call(hq):
			hq = a
	l.erase(hq)
	_spot = l + [hq]
	_site = [hq, l[0]]
	for i in 5:
		var a: int = _spot[i]
		for y: Array in yards:
			if y[5] == a:
				y[6] = KINDS[i]
		_core(KINDS[i], _room[a])
	if not _terrace(_room[_mid]):
		_house(_room[_mid])
	var up := 2                          # 别处的场子再有两处能上屋顶
	for a: int in _mix(range(nx * nz)):
		if up > 0 and a not in _main and _terrace(_room[a]):
			up -= 1


## 正中那件东西：靠近场子当中，四周留一格能走，正面留给动手的人
func _core(k: String, r: Array) -> void:
	var best := []
	var bs := 9999
	for face in 4:                       # 正面：0 南 1 东 2 北 3 西，和掩体一样
		var w: int = CORE[k][face % 2]
		var h: int = CORE[k][1 - face % 2]
		var d: Vector2i = DIR[(6 - face) % 4]
		for z in range(r[1] + 1, r[1] + r[3] - h):
			for x in range(r[0] + 1, r[0] + r[2] - w):
				if not _clear_box(x - 1, z - 1, w + 2, h + 2, r):
					continue
				var o := Vector2i(x + w / 2 if d.x == 0 else (x - 1 if d.x < 0 else x + w), z + h / 2 if d.y == 0 else (z - 1 if d.y < 0 else z + h))
				var open := 0
				var c := o
				while _is(c.x, c.y) and open < 6:
					open += 1
					c += d
				var s := (absi(2 * x + w - 2 * r[0] - r[2]) + absi(2 * z + h - 2 * r[1] - r[3])) * 2 - open * 2 + _r(5)
				if s < bs:
					bs = s
					best = [k] + r + [x, z, w, h, face, o.x, o.y]
	places.append(best)
	if best:
		for z in range(best[6], best[6] + best[8]):
			for x in range(best[5], best[5] + best[7]):
				_cell[z * gw + x] = 0
		if k == "hq":
			fill.append(best.slice(5, 9))


## 动手的地方跟前空着
func _keep(c: Vector2i) -> bool:
	return places.any(func(q: Array) -> bool: return not q.is_empty() and absi(c.x - q[10]) < 2 and absi(c.y - q[11]) < 2)


# ───────────────────────── 点位 ─────────────────────────

func _points() -> String:
	if places.any(func(q: Array) -> bool: return q.is_empty()):
		return "正中放不下"
	var why := super._points()
	for i in 2:
		var q: Array = places[[4, 0][i]]
		site_centers[i] = [q[10] + 0.5, q[11] + 0.5]
	return why


## 四个入口，边上再挑一两处。五处互相、入口互相都要隔得够远，指挥部最深
func _find_starts() -> String:
	var at: Array = places.map(func(q: Array) -> Vector2i: return Vector2i(q[10], q[11]))
	var f: Array = at.map(func(c: Vector2i) -> PackedInt32Array: return _flood(c))
	for i in 5:
		for j in i:
			if f[i][at[j].y * gw + at[j].x] < 21:
				return "两处挨着"
	var ok := func(x: int, z: int) -> bool:
		var i := z * gw + x
		if _lev[i] != 0 or _cell[i] != 1 or f.any(func(d: PackedInt32Array) -> bool: return d[i] < 19):
			return false
		for d: Vector2i in DIR:
			if _cell[i + d.y * gw + d.x] == 0 or _lev[i + d.y * gw + d.x] != 0:
				return false
		return at.all(func(c: Vector2i) -> bool: return not _see(Vector2i(x, z), c))
	var out: Array[Vector2i] = []
	var near := PackedInt32Array()
	near.resize(gw * gh)
	near.fill(999)
	for k in 6:
		var best := Vector2i(-1, -1)
		var most := -9999
		var r: Array = _room[_gates[k]] if k < 4 else [3, 3, gw - 6, gh - 6]
		for z in range(r[1] + 1, r[1] + r[3] - 1):
			for x in range(r[0] + 1, r[0] + r[2] - 1):
				var i := z * gw + x
				var s := -absi(2 * x - 2 * r[0] - r[2]) - absi(2 * z - 2 * r[1] - r[3]) if k < 4 else mini(near[i], 60)
				if s > most and near[i] >= 24 and (k < 4 or mini(mini(x, gw - x), mini(z, gh - z)) < 9) and ok.call(x, z):
					most = s
					best = Vector2i(x, z)
		if best.x < 0:
			if k < 4:
				return "入口不合适"
			break
		out.append(best)
		var g := _flood(best)
		for i in near.size():
			near[i] = mini(near[i], g[i])
	var deep: Array = f.map(func(d: PackedInt32Array) -> int: return out.map(func(c: Vector2i) -> int: return d[c.y * gw + c.x]).min())
	if deep.slice(0, 4).max() >= deep[4]:
		return "指挥部不够深"
	starts = out.map(func(c: Vector2i) -> Array: return [c.x + 0.5, c.y + 0.5])
	return ""


## 动手的地方四周空着；指挥部门口两边垒着沙袋
func _first_covers() -> void:
	for q: Array in places:
		for z in range(q[11] * 2 - 1, q[11] * 2 + 3):
			for x in range(q[10] * 2 - 1, q[10] * 2 + 3):
				if _occ[z * gw * 2 + x] == 0:
					_occ[z * gw * 2 + x] = 2
	var q: Array = places[4]
	var d: Vector2i = DIR[(6 - q[9]) % 4]
	var s := Vector2i(absi(d.y), absi(d.x))
	for k: int in [-3, 3, -5, 5]:
		var c := Vector2i(q[10], q[11]) * 2 + Vector2i.ONE + s * k + d * (3 if absi(k) < 4 else 1)
		_put("bags", c.x, c.y, q[9] if absi(k) < 4 else q[9] + 1)


func _theme(y: Array, k: String) -> String:
	return y[6] if PLACES.has(y[6]) else ("post" if y[5] in _gates else k)


func _stuff(k: String) -> Array:
	return PLACES[k] if PLACES.has(k) else THEMES[k]


func _find_holds() -> String:
	for q: Array in places.slice(0, 4):      # 正中那几件东西走不进去，但看得穿；也不是能盖地标的楼
		for z in range(q[6], q[6] + q[8]):
			for x in range(q[5], q[5] + q[7]):
				_cell[z * gw + x] = 1
	var l := _holds(_spot + [_mid], 14)
	if l.is_empty():
		return "守位少"
	place_pts = l.slice(0, 5)
	hold_pts = [l[4], l[0], l[5]].duplicate(true)
	return ""


func _rotate() -> void:
	var h := gh
	var w := gw
	for k in turn:
		for q: Array in places:
			for i: int in [1, 5]:
				var o := q.slice(i, i + 4)
				q[i] = h - o[1] - o[3]
				q[i + 1] = o[0]
				q[i + 2] = o[3]
				q[i + 3] = o[2]
			var x: int = q[10]
			q[10] = h - q[11] - 1
			q[11] = x
			q[9] = (q[9] + 3) % 4
		for l: Array in place_pts:
			for p: Array in l:
				for i: int in [0, 2]:
					var x: float = p[i]
					p[i] = h - p[i + 1]
					p[i + 1] = x
		var t := h
		h = w
		w = t
	super._rotate()


func _all() -> Array:
	return super._all() + [places, place_pts]


# ───────────────────────── 质量关 ─────────────────────────

func _judge() -> String:
	for ax in 2:
		for a in (gh if ax == 0 else gw):
			var n := 0
			for b in (gw if ax == 0 else gh):
				n = n + 1 if _cell[a * gw + b if ax == 0 else b * gw + a] else 0
				if n > 25:
					return "街太直"
	info.loops = _loops()
	if info.loops < 12:
		return "环路少"
	for b: Array in breaches:            # 尽头是能炸的墙，不算死路
		_cell[b[1] * gw + b[0]] = 1
	info.dead = _dead()
	for b: Array in breaches:
		_cell[b[1] * gw + b[0]] = 0
	if info.dead > 8:
		return "死路多"
	var c: Array = places.map(func(q: Array) -> Vector2i: return Vector2i(q[10], q[11]))
	for i in 4:                          # 每处至少两条路进出，去指挥部也是
		if _ways(c[i], c[4]) < 2 or _ways(c[i], c[(i + 1) % 4]) < 2:
			return "只有一条走法"
	return ""
