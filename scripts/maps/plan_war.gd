class_name WarPlan
extends TownPlan
## 大战役的战场：北边是一片街区和指挥部，南边是田野、两道战壕和进攻方的营地。编号形如 w1-种子-外观。
## 街区照 TownPlan 的办法排；田野是一整块 1.2 米高的台地，战壕从台地上挖下去，和街面一样平。
## 整张图分成 11 块阵地：指挥部 / 街里三块 / 街口三块 / 战壕三块 / 营地，从北往南。

const WAR_VER := 1
const TOWN := 94                    # 街区从北到南多少格
const FIELD := 54                   # 田野多少格
const LANE := 26
const HIGH := 12                    # 台地高度，单位 0.1 米
const CUTS := [22, 58, TOWN, TOWN + 38, TOWN + FIELD]        # 每一排阵地到哪儿为止

const MORE := {tent = [4, 5], hay = [2, 2], wreck = [2, 5], stump = [1, 1]}
const HQ_STUFF := [["bags", "bags", "car", "crates"], ["bags", "crates", "barrel"]]

## 阵地 [x, z, w, h, 场子 x, z, w, h, 第几排, 第几路, 旗杆 x, z]，编号就是下标
var sectors := []
## 每块阵地能架枪的地方 [朝北的, 朝南的]，各是 [x, z, 看向 x, 看向 z]
var posts := []
## 每块阵地里站得下人的空地 [x, z]
var open_pts := []
var trench := []                    # 战壕占的格子 [x, z]
var hq := []                        # 指挥部那栋楼 [x, z, w, h]
var _spot := []                     # 街区七块阵地的场子
var _low := PackedByteArray()       # 1 米格：蹲着才挡得住的矮东西


func build(s: int, _strict := false) -> String:
	_g.seed = s
	style = 1 + s % 3
	turn = 0
	nx = 7
	nz = 8
	_wide = 1
	gw = LANE * 3
	gh = TOWN
	_t = -1
	_ct = -1
	_cell.resize(gw * gh)
	_cell.fill(0)
	_lev.resize(gw * gh)
	_lev.fill(0)
	var why := _bones()
	if why == "":
		_rooms()
		why = _raise()
	if why == "":
		_find_halls()
		why = _find_breaches()
	if why == "":
		_islands()
		_kinks()
		why = _alone()
	if why == "":
		_find_tower()
		_field()
		why = _points()
	if why == "":
		_place_covers()
		why = _find_holds()
	return why


# ───────────────────────── 街区 ─────────────────────────

func _bones() -> String:
	_net()
	for i in 7:
		var c := Vector2i(gw / 2, 10) if i == 0 else Vector2i(LANE * ((i - 1) % 3) + LANE / 2, [40, 76][(i - 1) / 3])
		var best := -1
		var bd := 9999
		for a in nx * nz:
			var m := _mid_of(_room[a])
			var d := absi(m.x - c.x) + absi(m.y - c.y)
			if a not in _spot and _deg(a) > 1 and d < bd:
				bd = d
				best = a
		_spot.append(best)
	var big := []
	for i in 7:
		if not _grow(_spot[i], 12 if i == 0 else _rr(8, 10), 10 if i == 0 else _rr(8, 9), big):
			return "场子挤在一起"
		big.append(_spot[i])
	_main = big
	_site = [_spot[0], _spot[2]]
	_mid = _spot[5]
	return ""


func _use(a: int) -> String:
	return "hq" if a == _spot[0] else ("mid" if a in _spot else "")


func _find_breaches() -> String:
	var l := _thin()
	var n := 0
	for a: int in _spot.slice(1):
		n += int(_way_in(_room[a], l))
	return "" if n > 2 else "没有值得炸的墙"


func _islands() -> void:
	var r: Array = _room[_spot[0]]              # 指挥部：场子靠北立一栋楼，三面能绕过去
	hq = [r[0] + r[2] / 2 - 2, r[1] + 2, 5, 3]
	if _lev[r[1] * gw + r[0]] == 0:
		fill.append(hq)
		for z in range(hq[1], hq[1] + hq[3]):
			for x in range(hq[0], hq[0] + hq[2]):
				_cell[z * gw + x] = 0
	var up := 3
	for a: int in _mix(_spot.slice(1)):
		if up > 0 and _lev[_room[a][1] * gw + _room[a][0]] == 0 and _terrace(_room[a]):
			up -= 1
		else:
			_house(_room[a])


## 每块阵地都走得到，而且至少两条路
func _alone() -> String:
	var c: Array = _spot.map(func(a: int) -> Vector2i: return _open_near(_room[a], _mid_of(_room[a])))
	var f := _flood(c[0])
	for q: Vector2i in c:
		if f[q.y * gw + q.x] >= 9999:
			return "走不到"
	for q: Array in [[0, 2], [1, 4], [2, 5], [3, 6], [0, 1], [0, 3]]:
		if _ways(c[q[0]], c[q[1]]) < 2:
			return "只有一条走法"
	return ""


# ───────────────────────── 田野 ─────────────────────────

func _field() -> void:
	var f := TOWN
	gh = TOWN + FIELD
	_cell.resize(gw * gh)
	_lev.resize(gw * gh)
	for i in range(gw * f, gw * gh):         # 新加的一段先全空着
		_cell[i] = 0
		_lev[i] = 0
	# 街口：最南一排场子各通一条路出来
	var id := _link.size()
	for i in nx:
		var a := (nz - 1) * nx + i
		var r: Array = _room[a]
		if not _is(r[0], r[1]):
			continue
		var w: int = mini(_rr(3, 4), r[2])
		var x: int = r[0] + _r(r[2] - w + 1)
		var z: int = r[1] + r[3]
		_dig(x, z, w, f - z, false, 0)
		roads.append([x, z, w, f - z, id + i, w])
	_dig(2, f, gw - 4, FIELD - 2, false, 0)
	roads.append([2, f, gw - 4, 4, id + nx, 4])
	for z in range(f + 4, gh - 2):
		for x in range(2, gw - 2):
			_lev[z * gw + x] = HIGH if z >= f + 7 else 255
	# 两道战壕，各自有几条交通壕通向自己后方，每隔一段有坡道上下
	var cut := func(x: int, z: int, w: int, h: int) -> void:
		for j in range(z, z + h):
			for i in range(x, x + w):
				_lev[j * gw + i] = 0
	var slope := func(x: int, z: int, face: int) -> void:
		ramps.append([x, z, 1, 2, face, HIGH / 10.0])
		for j in 2:
			_lev[(z + j) * gw + x] = 255
	for t in 2:
		var z0: int = f + [15, 33][t]
		var bend := _r(2)
		var last := -1
		var x := 2
		while x < gw - 2:
			var w := mini(_rr(6, 8), gw - 2 - x)
			var z := z0 + (bend % 2) * 2
			cut.call(x, z, w, 1)
			if last >= 0:
				cut.call(x, mini(last, z), 1, absi(last - z) + 1)
			if w >= 6:                         # 一段朝前、一段朝后，轮着来
				var front := bend % 2 == (1 if t == 0 else 0)
				if front == (t == 0):
					slope.call(x + w / 2, z + 1, 2)
				else:
					slope.call(x + w / 2, z - 2, 0)
			last = z
			bend += 1
			x += w
	for k in 3:                              # 交通壕：北边那道直通街面，南边那道通到营地前
		for t in 30:
			var x := LANE * k + 4 + _r(18)
			var j := f + 7
			while _lev[j * gw + x] == HIGH:
				j += 1
			if _lev[j * gw + x] == 0 and _lev[(f + 7) * gw + x - 1] == HIGH and _lev[(f + 7) * gw + x + 1] == HIGH:
				cut.call(x, f + 4, 1, j - f - 4)
				break
		for t in 30:
			var x := LANE * k + 4 + _r(18)
			var j := f + 39
			while _lev[j * gw + x] == HIGH:
				j -= 1
			if _lev[j * gw + x] == 0:
				cut.call(x, j, 1, f + 40 - j)
				slope.call(x, f + 40, 2)
				break
	# 台地分成矩形，坡面分成段
	for z in range(f + 7, gh - 2):
		for x in range(2, gw - 2):
			if _lev[z * gw + x] == 0:
				trench.append([x, z])
	var used := {}
	for z in range(f + 7, gh - 2):
		for x in range(2, gw - 2):
			if _lev[z * gw + x] != HIGH or used.has(z * gw + x):
				continue
			var w := 1
			while w < 12 and x + w < gw - 2 and _lev[z * gw + x + w] == HIGH and not used.has(z * gw + x + w):
				w += 1
			var h := 1
			while h < 12 and z + h < gh - 2 and range(x, x + w).all(func(i: int) -> bool: return _lev[(z + h) * gw + i] == HIGH and not used.has((z + h) * gw + i)):
				h += 1
			for j in range(z, z + h):
				for i in range(x, x + w):
					used[j * gw + i] = 1
			platforms.append([x, z, w, h, HIGH / 10.0])
	var x := 2
	while x < gw - 2:
		if _lev[(f + 4) * gw + x] != 255:
			x += 1
			continue
		var w := 0
		while x + w < gw - 2 and w < 13 and _lev[(f + 4) * gw + x + w] == 255:
			w += 1
		ramps.append([x, f + 4, w, 3, 2, HIGH / 10.0])
		x += w


# ───────────────────────── 点位 ─────────────────────────

func _points() -> String:
	var row := func(z0: int, z1: int, n: int) -> void:
		for k in n:
			sectors.append([k * gw / n, z0, gw / n, z1 - z0])
	row.call(0, CUTS[0], 1)
	row.call(CUTS[0], CUTS[1], 3)
	row.call(CUTS[1], CUTS[2], 3)
	row.call(CUTS[2], CUTS[3], 3)
	row.call(CUTS[3], CUTS[4], 1)
	for i in 11:
		var y: Array
		if i < 7:
			y = _room[_spot[i]].duplicate()
		elif i < 10:
			y = [LANE * (i - 7) + 7, TOWN + 11, 12, 10]
		else:
			y = [gw / 2 - 10, TOWN + 43, 20, 8]
		sectors[i].append_array(y)
		sectors[i].append_array([0 if i == 0 else (4 if i == 10 else (i - 1) / 3 + 1), 1 if i in [0, 10] else (i - 1) % 3])
	for t in 2:
		var i: int = [0, 10][t]
		var s: Array = sectors[i]
		var c := _open_near(s.slice(4, 8), _mid_of(s.slice(4, 8)))
		spawn_pts[t] = [[c.x + 0.5, c.y + 0.5]]
		buy_rects[t] = Rect2(s[4] * 2, s[5] * 2, s[6] * 2, s[7] * 2)
	spawn_yaws = [PI, 0.0]
	for i in 2:
		var s: Array = sectors[[0, 5][i]]
		var c := _open_near(s.slice(4, 8), _mid_of(s.slice(4, 8)))
		site_rects[i] = Rect2(s[4] * 2, s[5] * 2, s[6] * 2, s[7] * 2)
		site_centers[i] = [c.x + 0.5, c.y + 0.5]
		plant_pts[i] = [site_centers[i]]
		route_pts[i] = [[site_centers[i]]]
	starts = [spawn_pts[1][0]]
	return ""


func _dims(k: String) -> Array:
	return MORE[k] if MORE.has(k) else SIZE[k]


func _theme(y: Array, k: String) -> String:
	return "hq" if y[6] == "hq" else k


func _stuff(k: String) -> Array:
	return HQ_STUFF if k == "hq" else THEMES[k]


## 田野自己摆：两道战壕之间稀稀拉拉，营地里帐篷、卡车和物资
func _first_covers() -> void:
	var W := gw * 2
	var f := TOWN * 2
	for z in range(f, gh * 2):
		for x in W:
			_gap[z * W + x] = 0
	for c: Array in trench:                      # 战壕和它的边上别压东西
		for z in range(c[1] * 2 - 1, c[1] * 2 + 3):
			for x in range(c[0] * 2 - 1, c[0] * 2 + 3):
				if _occ[z * W + x] == 0:
					_occ[z * W + x] = 2
	for s: Array in sectors:                     # 旗杆周围空着
		var c := _open_near(s.slice(4, 8), _mid_of(s.slice(4, 8)))
		s.append_array([c.x, c.y])
		for z in range(c.y * 2, c.y * 2 + 2):
			for x in range(c.x * 2, c.x * 2 + 2):
				if _occ[z * W + x] == 0:
					_occ[z * W + x] = 2
	var strew := func(l: Array, x0: int, z0: int, x1: int, z1: int, n: int, apart: int) -> void:
		var at := []
		for t in n * 14:
			if at.size() >= n:
				break
			var x := _rr(x0, x1)
			var z := _rr(z0, z1)
			if at.all(func(o: Vector2i) -> bool: return absi(o.x - x) + absi(o.y - z) > apart) and _put(l[_r(l.size())], x, z, _r(4)):
				at.append(Vector2i(x, z))
	strew.call(["ruin", "wreck", "low", "crates", "hay", "low", "pile", "ruin", "tree"], 6, f + 36, W - 6, f + 64, 42, 9)
	strew.call(["low", "hay", "tree", "bags", "crates", "stump"], 6, f + 17, W - 6, f + 28, 16, 12)
	strew.call(["low", "crates", "bags", "barrel", "hay"], 6, f + 1, W - 6, f + 8, 14, 9)
	for k: String in ["tent", "tent", "tent", "tent", "tent", "car", "car", "box", "box"]:
		for t in 40:
			var x := _rr(8, W - 8)
			var z := _rr(f + 86, f + 100)
			if absi(x - W / 2) > 18 and _put(k, x, z, _r(4)):
				break
	strew.call(["crates", "barrel", "bags", "pile", "tree"], 6, f + 78, W - 6, f + 102, 26, 8)


# ───────────────────────── 架枪的地方 ─────────────────────────

const LOWS := ["bags", "low", "barrel", "pile", "table", "chest", "jars", "pots", "bed", "hay", "stump"]

func _find_holds() -> String:
	var W := gw * 2
	var H := gh * 2
	_low.resize(W * H)
	_low.fill(0)
	for c: Array in covers:
		if c[0] in LOWS:
			for z in range(c[2], c[2] + c[4]):
				for x in range(c[1], c[1] + c[3]):
					_low[z * W + x] = 1
	for s: Array in sectors:
		var by := [[], []]
		for t in 2:
			var l := []
			for z in range(maxi(s[1], 2) * 2, mini(s[1] + s[3], gh - 2) * 2):
				for x in range(maxi(s[0], 2) * 2, mini(s[0] + s[2], gw - 2) * 2):
					var q := _post(x, z, -1 if t == 0 else 1, s)
					if not q.is_empty():
						l.append(q)
			l.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0] or a[0] == b[0] and a[2] * W + a[1] < b[2] * W + b[1])
			var got := []
			for q: Array in l:
				if got.size() >= 48:
					break
				if got.all(func(o: Array) -> bool: return maxi(absi(o[1] - q[1]), absi(o[2] - q[2])) > 2):
					got.append(q)
			if got.size() < 10:
				return "架枪的地方少"
			by[t] = got.map(func(q: Array) -> Array: return [q[1] * 0.5 + 0.25, q[2] * 0.5 + 0.25, q[3] * 0.5 + 0.25, q[4] * 0.5 + 0.25])
		posts.append(by)
		# 空地：隔两米一个，由场子当中往外找
		var c := Vector2i(s[4] * 2 + s[6], s[5] * 2 + s[7])
		var l := []
		for z in range(maxi(s[1], 2) * 2 + 1, mini(s[1] + s[3], gh - 2) * 2 - 1, 2):
			for x in range(maxi(s[0], 2) * 2 + 1, mini(s[0] + s[2], gw - 2) * 2 - 1, 2):
				var i := (z >> 1) * gw + (x >> 1)
				if _cell[i] != 1 or _lev[i] == 255 or _lev[i] > 20 or trench.any(func(o: Array) -> bool: return o[0] == x >> 1 and o[1] == z >> 1):
					continue
				var free := true
				for o: int in [0, 1, -1, W, -W]:
					free = free and _occ[z * W + x + o] != 1
				if free:
					l.append([absi(x - c.x) + absi(z - c.y), x, z])
		l.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] or a[0] == b[0] and a[2] * W + a[1] < b[2] * W + b[1])
		open_pts.append(l.slice(0, 64).map(func(q: Array) -> Array: return [q[1] * 0.5 + 0.25, q[2] * 0.5 + 0.25]))
		if open_pts[-1].size() < 30:
			return "空地少"
	hold_pts = [posts[0][1].duplicate(true), posts[5][1].duplicate(true), posts[2][1].duplicate(true)]
	return ""


## 站在 (x, z) 朝北（d = -1）或朝南（d = 1）架枪行不行：身前有矮东西、战壕沿，或者身边有墙角，前面看得出去
func _post(x: int, z: int, d: int, s: Array) -> Array:
	var W := gw * 2
	var i := (z >> 1) * gw + (x >> 1)
	if _cell[i] == 0 or _occ[z * W + x] == 1 or _lev[i] == 255 or z < 6 or z > gh * 2 - 7:
		return []
	var here := _lev[i]
	var ahead := (z + d) * W + x
	var fi := ((z + d) >> 1) * gw + (x >> 1)
	var k := 0
	var from := 1
	if _occ[ahead] == 1 and _low[ahead]:
		k = 30
		while from < 5 and _occ[(z + d * from) * W + x] == 1 and _low[(z + d * from) * W + x]:
			from += 1
	elif here == 0 and _lev[fi] == HIGH:
		k = 34
	elif _occ[ahead] != 1 and _cell[fi] > 0:
		var l := _occ[(z + d) * W + x - 1] == 1 or _occ[z * W + x - 1] == 1
		var r := _occ[(z + d) * W + x + 1] == 1 or _occ[z * W + x + 1] == 1
		if not l and not r or l and r:
			return []
		k = 20
	else:
		return []
	if here > 20 and here < 255:
		k += 12
	var far := 0
	var look := Vector2i.ZERO
	for a: int in [0, -2, 2, -4, 4]:             # 每走五步横移几步
		var n := from
		var q := Vector2i(x, z)
		while n < 44:
			q = Vector2i(x + a * n / 5, z + d * n)
			if q.x < 3 or q.x > W - 4 or q.y < 3 or q.y > gh * 2 - 4:
				break
			var j := q.y * W + q.x
			var c := (q.y >> 1) * gw + (q.x >> 1)
			if _cell[c] == 0 or _occ[j] == 1 and not _low[j] or _lev[c] == 26 and here != 26:
				break
			n += 1
		if n - absi(a) * 2 > far:
			far = n - absi(a) * 2
			look = q
	if far < 10:
		return []
	# 离场子近的先挑
	var m := maxi(absi(x - s[4] * 2 - s[6]), absi(z - s[5] * 2 - s[7]))
	return [k + mini(far, 36) / 3 - m / 3 + _r(6), x, z, look.x, look.y]


func _all() -> Array:
	return super._all() + [sectors, posts, open_pts, trench]
