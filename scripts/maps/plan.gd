class_name TownPlan
extends RefCounted
## 新镇子的布局：一个种子排出一座镇子，在任何机器上都一模一样（联机、每日远征靠它）。
## 所以只用整数随机数、整数距离，按格子顺序走，不累加小数，也不靠字典的先后。
## 只管哪里是路、哪里是楼、掩体放哪；长什么样由 maps/gen.gd、maps/gen_frost.gd 决定。
## 合格的种子由 tools/towns/pick.gd 离线挑好，名单在 maps/seeds.gd。

const VER := 1                      # 布局算法改了就加一：旧编号的镇子不再认
const STYLES := ["巷", "街", "场", "坡"]    # 窄巷老城 / 一条大街 / 大集市 / 高低错落
const DIR := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]

## 与 GameMap 同名的布局数据，格子坐标
var gw := 40
var gh := 44
var carve := []
var fill := []
var platforms := []
var ramps := []
var lintels := []
var spawn_pts := [[], []]
var spawn_yaws := [0.0, PI]
var buy_rects := [Rect2(), Rect2()]
var site_rects := [Rect2(), Rect2()]
var site_centers := [[0.0, 0.0], [0.0, 0.0]]
var plant_pts := [[], []]
var route_pts := [[], []]
var hold_pts := [[], [], []]

## 新镇子才有的
var style := 0
var turn := 0                       # 进攻方一侧朝哪：排好以后整张图转过来
var starts := []                    # 小队可以出发的几处 [x, z]，据点里看不见
var breaches := []                  # 封死的门洞 [x, z, 墙朝向(0 南北走 1 东西走), 打通后省几米]
var covers := []                    # 掩体与摆设 [种类, x, z, w, h, 朝向, 花样]，1 米一格
var halls := []                     # 能进的屋子 [x, z, w, h, 用途]
var yards := []                     # 场子 [x, z, w, h, 主题, 编号, 用途 a/b/mid/t/ct/空]
var roads := []                     # 街道 [x, z, w, h, 哪一条, 街宽]
var doors := []                     # 屋门 [x, z, 1, 1, 哪间屋子]
var roofs := []                     # 能上的屋顶 [x, z, w, h]
var tower := []                     # 地标占的地 [x, z, w, h]
var info := {}

var nx := 4                         # 骨架是 4×4 个场子；大镇子更多，见 plan_big.gd
var nz := 4
var _wide := 0                      # 街道再加宽几格，见 plan_war.gd
var _main := []                     # 要紧的场子：总要挖出来，不盖顶
var _g := RandomNumberGenerator.new()
var _cell := PackedByteArray()      # 0 实心 1 露天 2 有顶
var _lev := PackedByteArray()       # 地面高低，单位 0.1 米；255 是坡道
var _room := []
var _link := []
var _site := [0, 0]
var _mid := 0
var _t := 0
var _ct := 0
var _mouth := []                    # 路口 [场子, x, z, w, h, 向外的方向, 直着走多远]
var _occ := PackedByteArray()       # 1 米格：0 空 1 占了 2 不许放
var _gap := PackedByteArray()       # 1 米格：离墙或掩体多远，1 米记 3


## strict 只在挑种子时用。返回不合格的原因，空串为合格
func build(s: int, strict := false) -> String:
	_g.seed = s
	style = s % STYLES.size()
	turn = _r(4)
	_size()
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
		why = _points()
	if why == "" and strict:
		why = _judge()
	if why == "":
		why = _find_starts()
	if why == "":
		_place_covers()
		why = _find_holds()
	if why == "":
		_find_tower()
		_rotate()
	return why


func _size() -> void:
	gw = 38 + _r(5)
	gh = 40 + _r(5)


# ───────────────────────── 小工具 ─────────────────────────

func _r(n: int) -> int:
	return _g.randi() % maxi(n, 1)


func _rr(a: int, b: int) -> int:
	return a + _g.randi() % maxi(b - a + 1, 1)


## 百分之 p 的机会
func _hit(p: int) -> bool:
	return _g.randi() % 100 < p


func _mix(l: Array) -> Array:
	for i in range(l.size() - 1, 0, -1):
		var j := _r(i + 1)
		var x: Variant = l[i]
		l[i] = l[j]
		l[j] = x
	return l


func _is(x: int, z: int) -> bool:
	return x >= 0 and z >= 0 and x < gw and z < gh and _cell[z * gw + x] > 0


func _dig(x: int, z: int, w: int, h: int, roof: bool, pave: int) -> void:
	carve.append([x, z, w, h, int(roof), pave])
	for j in range(z, z + h):
		for i in range(x, x + w):
			if _cell[j * gw + i] != 1:
				_cell[j * gw + i] = 2 if roof else 1


## 走到各处要几步（四个方向）；走不到为 9999。只关心 to 一格时到了就停
func _flood(at: Vector2i, to := -1) -> PackedInt32Array:
	var d := PackedInt32Array()
	d.resize(gw * gh)
	d.fill(9999)
	var q := PackedInt32Array([at.y * gw + at.x])
	d[q[0]] = 0
	var k := 0
	while k < q.size():
		var i := q[k]
		k += 1
		if i == to:
			break
		for o: int in [i - gw, i + 1, i + gw, i - 1]:      # 图边上一圈总是实心，不会越界
			if _cell[o] > 0 and d[o] == 9999:
				d[o] = d[i] + 1
				q.append(o)
	return d


## 带代价的最短路，返回经过的格子编号。cost 是每格额外的代价
func _way(from: Vector2i, to: Vector2i, cost: PackedInt32Array) -> PackedInt32Array:
	var a := from.y * gw + from.x
	var b := to.y * gw + to.x
	var d := PackedInt32Array()
	d.resize(gw * gh)
	d.fill(99999)
	d[a] = 0
	var by := PackedInt32Array()
	by.resize(gw * gh)
	by.fill(-1)
	var bin: Array[PackedInt32Array] = [PackedInt32Array([a])]
	var k := 0
	while k < bin.size():
		for i in bin[k]:
			if d[i] != k:
				continue
			if i == b:
				k = bin.size()
				break
			for o: int in [i - gw, i + 1, i + gw, i - 1]:
				if _cell[o] == 0:
					continue
				var c := d[i] + 2 + cost[o]
				if c < d[o]:
					d[o] = c
					by[o] = i
					while bin.size() <= c:
						bin.append(PackedInt32Array())
					bin[c].append(o)
		k += 1
	var out := PackedInt32Array()
	var p := b if d[b] < 99999 else -1
	while p >= 0:
		out.append(p)
		p = by[p]
	out.reverse()
	return out


## 两格之间有没有墙挡着。能上的屋顶也算墙
func _see(a: Vector2i, b: Vector2i) -> bool:
	var d := b - a
	var n := maxi(absi(d.x), absi(d.y)) * 2
	for k in range(1, n):
		var x := (a.x * 2 * n + d.x * 2 * k + n) / (2 * n)
		var z := (a.y * 2 * n + d.y * 2 * k + n) / (2 * n)
		var i := z * gw + x
		if _cell[i] == 0 or _lev[i] > 20 and _lev[i] < 255:
			return false
	return true


## 更细的一种：坐标以半米计（一格 4 份）。over 为真时能从矮楼顶上望过去
func _sight(ax: int, az: int, bx: int, bz: int, over: bool) -> bool:
	var n := maxi(absi(bx - ax), absi(bz - az)) * 2
	for k in range(1, n):
		var i := (az * n + (bz - az) * k) / (n * 4) * gw + (ax * n + (bx - ax) * k) / (n * 4)
		if _cell[i] == 0 or not over and _lev[i] == 26:
			return false
	return true


func _mid_of(r: Array) -> Vector2i:
	return Vector2i(r[0] + r[2] / 2, r[1] + r[3] / 2)


func _cross(a: Array, b: Array, grow := 0) -> bool:
	return a[0] < b[0] + b[2] + grow and b[0] < a[0] + a[2] + grow and a[1] < b[1] + b[3] + grow and b[1] < a[1] + a[3] + grow


# ───────────────────────── 骨架 ─────────────────────────

## 场子和它们之间的连接：先连成一片，再多连几条成环
func _net() -> void:
	var small := style == 0
	for j in nz:
		for i in nx:
			var x0 := 2 + i * (gw - 4) / nx
			var z0 := 2 + j * (gh - 4) / nz
			var pw := 2 + (i + 1) * (gw - 4) / nx - x0
			var ph := 2 + (j + 1) * (gh - 4) / nz - z0
			var w := _rr(3, 5 if small else 7)
			var h := _rr(3, 5 if small else 6)
			_room.append([x0 + _r(pw - w + 1), z0 + _r(ph - h + 1), w, h])
	var road := 1 + _r(nx - 2)           # 大街在哪一列
	var e := []
	for j in nz:
		for i in nx:
			var a := j * nx + i
			if i + 1 < nx:
				e.append([a, a + 1])
			if j + 1 < nz:
				e.append([a, a + nx])
	_mix(e)
	if style == 1:                       # 大街一定从头通到尾
		e.sort_custom(func(p: Array, q: Array) -> bool: return _on(p, road) and not _on(q, road) or _on(p, road) == _on(q, road) and p[0] * 20 + p[1] < q[0] * 20 + q[1])
	var up := range(nx * nz)
	var root := func(x: int) -> int:
		while up[x] != x:
			x = up[x]
		return x
	var more := []
	for q: Array in e:
		var a: int = root.call(q[0])
		var b: int = root.call(q[1])
		if a != b:
			up[a] = b
			_link.append(q)
		elif _hit(66):
			more.append(q)
	_link.append_array(more)


## 挑出两边的场子、两个包点和中路
func _bones() -> String:
	_net()
	_t = nx * (nz - 1) + _r(nx)
	_ct = _r(nx)
	_room[_t] = [clampi(_room[_t][0], 2, gw - 12), gh - 7, 10, 5]
	_room[_ct] = [clampi(_room[_ct][0], 2, gw - 12), 2, 10, 5]
	# 两个包点：离进攻方远、左右错开、至少两个口
	var d0 := _hops(_t)
	var d1 := _hops(_ct)
	var best := -9999
	for a in nx * nz:
		for b in nx * nz:
			if a == b or a in [_t, _ct] or b in [_t, _ct] or a % nx <= b % nx or _deg(a) < 2 or _deg(b) < 2:
				continue
			var s := _r(16) - 5 * absi(2 * d1[a] - 3) - 5 * absi(2 * d1[b] - 3) - 12 * absi(d0[a] - d0[b]) + 6 * mini(d0[a] + d0[b], 7) + 10 * mini(a % nx - b % nx, 2)
			if mini(d0[a], d0[b]) < 2:
				s -= 60
			if s > best:
				best = s
				_site = [a, b]
	if best < -20:
		return "没地方放包点"
	# 中路：靠近正中、路口多的场子
	best = -9999
	for a in nx * nz:
		if a in _site or a in [_t, _ct]:
			continue
		var s := _deg(a) * 5 - 5 * absi(a % nx * 2 - 3) - 5 * absi(a / nx * 2 - 3)
		if s > best:
			best = s
			_mid = a
	var big: Array = [_t, _ct]
	for a: int in [_mid] + _site if style == 2 else _site + [_mid]:
		var w := _rr(9, 10) if a == _mid and style == 2 else (_rr(7, 9) if a != _mid else maxi(_room[a][2], 5))
		var h := _rr(8, 9) if a == _mid and style == 2 else (_rr(7, 9) if a != _mid else maxi(_room[a][3], 5))
		if not _grow(a, w, h, big):
			return "场子挤在一起"
		big.append(a)
	_main = _site + [_t, _ct, _mid]
	return ""


func _on(q: Array, col: int) -> bool:
	return q[1] == q[0] + nx and q[0] % nx == col


## 把场子扩大到 w×h，尽量不离开原处，也不碰到别的大场子
func _grow(a: int, w: int, h: int, big: Array) -> bool:
	var c := _mid_of(_room[a])
	var x := clampi(c.x - w / 2, 2, gw - 2 - w)
	var z := clampi(c.y - h / 2, 2, gh - 2 - h)
	var best := []
	var bd := 7
	for j in range(maxi(z - 4, 2), mini(z + 5, gh - 1 - h)):
		for i in range(maxi(x - 4, 2), mini(x + 5, gw - 1 - w)):
			var d := absi(i - x) + absi(j - z)
			if d < bd and big.all(func(o: int) -> bool: return not _cross([i, j, w, h], _room[o], 2)):
				bd = d
				best = [i, j, w, h]
	if best.is_empty():
		return false
	_room[a] = best
	return true


func _deg(a: int) -> int:
	var n := 0
	for q: Array in _link:
		n += int(a in q)
	return n


func _hops(a: int) -> Array:
	var d := []
	d.resize(nx * nz)
	d.fill(99)
	d[a] = 0
	var q := [a]
	while not q.is_empty():
		var x: int = q.pop_front()
		for l: Array in _link:
			if x in l:
				var y: int = l[0] if l[1] == x else l[1]
				if d[y] == 99:
					d[y] = d[x] + 1
					q.append(y)
	return d


# ───────────────────────── 场子与街道 ─────────────────────────

func _rooms() -> void:
	var dug := []
	for a in nx * nz:
		var main: bool = a in _main
		dug.append(main or _deg(a) > 1)              # 死胡同不挖
		if not dug[a]:
			continue
		var r: Array = _room[a]
		_dig(r[0], r[1], r[2], r[3], not main and _hit(30 if style == 0 else 16), 1 if a in _site else _r(2))
		yards.append(r + ["", a, _use(a)])
	for i in _link.size():
		if dug[_link[i][0]] and dug[_link[i][1]]:
			_road(_link[i][0], _link[i][1], i)


func _use(a: int) -> String:
	return "a" if a == _site[0] else ("b" if a == _site[1] else ("mid" if a == _mid else ("t" if a == _t else ("ct" if a == _ct else ""))))


func _road(a: int, b: int, id: int) -> void:
	var p: Array = _room[a]
	var q: Array = _room[b]
	var w := 2 + int(_hit([25, 45, 45, 45][style])) + _wide
	if style == 1 and b == a + nx and (a % nx == _mid % nx):
		w = 4
	var roof := w < 4 and _hit(32 if style == 0 else 18)
	var pave := _r(2)
	var x := b == a + 1                  # 横着走；竖着的把两个轴对调来算
	var u := int(not x)
	w = mini(w, mini(p[3 - u], q[3 - u]))
	var s0: int = p[1 - u] + _r(p[3 - u] - w + 1)
	var s1: int = q[1 - u] + _r(q[3 - u] - w + 1)
	if absi(s0 - s1) < 3:
		s1 = clampi(s0, q[1 - u], q[1 - u] + q[3 - u] - w)
	var t0: int = p[u] + p[2 + u]
	var t1: int = q[u]
	if t1 <= t0:
		return
	var tm := _rr(t0, maxi(t0, t1 - w))
	var bend := s0 != s1
	var segs := [[t0, s0, tm + w - t0, w], [tm, mini(s0, s1), w, absi(s0 - s1) + w], [tm, s1, t1 - tm, w]] if bend else [[t0, s0, t1 - t0, w]]
	for g: Array in segs:
		var c := g if x else [g[1], g[0], g[3], g[2]]
		if c[2] > 0 and c[3] > 0:
			_dig(c[0], c[1], c[2], c[3], roof, pave)
			roads.append([c[0], c[1], c[2], c[3], id, w])
	var l0 := tm - t0 if bend else t1 - t0
	var l1 := t1 - tm - w if bend else t1 - t0
	if roof:
		l0 = 0
		l1 = 0
	_mouth.append([a, t0, s0, 1, w, 1, l0] if x else [a, s0, t0, w, 1, 2, l0])
	_mouth.append([b, t1 - 1, s1, 1, w, 3, l1] if x else [b, s1, t1 - 1, w, 1, 0, l1])
	if not roof and _hit(50):            # 街口的拱门
		lintels.append([t0, s0, 0.8, w, 3.2 + _r(6) * 0.1, 5.2] if x else [s0, t0, w, 0.8, 3.2 + _r(6) * 0.1, 5.2])


## 垫高几个场子，每个路口修一道坡。一处不行就换一处
func _raise() -> String:
	var want: int = [1, 1, 1, 3][style] * nx * nz / 16
	var made := 0
	for a: int in _mix(range(nx * nz)):
		if made >= want or _use(a) in ["t", "ct", "gate"]:
			continue
		var r: Array = _room[a]
		if _cell[r[1] * gw + r[0]] != 1 or yards.all(func(y: Array) -> bool: return y[5] != a):
			continue
		var tall := 16 if _hit(50) else 12
		var l := 3 if tall == 16 else 2
		var ok := true
		var on := []                      # 坡道
		for m: Array in _mouth:
			if m[0] != a:
				continue
			var d: Vector2i = DIR[m[5]]
			ok = ok and m[6] >= l
			var rr := [m[1] + mini(d.x * (l - 1), 0), m[2] + mini(d.y * (l - 1), 0), l if d.x else m[3], l if d.y else m[4]]
			on.append(rr + [(m[5] + 2) % 4, tall / 10.0])
		if not ok or on.is_empty():
			continue
		# 四周除了坡道不能有别的口子，坡道两侧必须是墙
		var hot := {}
		for q: Array in on:
			for z in range(q[1], q[1] + q[3]):
				for x in range(q[0], q[0] + q[2]):
					hot[z * gw + x] = 1
		var rim := []
		for x in range(r[0], r[0] + r[2]):
			rim.append_array([Vector2i(x, r[1] - 1), Vector2i(x, r[1] + r[3])])
		for z in range(r[1], r[1] + r[3]):
			rim.append_array([Vector2i(r[0] - 1, z), Vector2i(r[0] + r[2], z)])
		for q: Array in on:
			var ax: bool = q[4] % 2 == 1
			for k in l:
				for e: int in [-1, q[3] if ax else q[2]]:
					rim.append(Vector2i(q[0] + k, q[1] + e) if ax else Vector2i(q[0] + e, q[1] + k))
		for c: Vector2i in rim:
			if _is(c.x, c.y) and not hot.has(c.y * gw + c.x):
				ok = false
				break
		if not ok:
			continue
		made += 1
		platforms.append([r[0], r[1], r[2], r[3], tall / 10.0])
		for z in range(r[1], r[1] + r[3]):
			for x in range(r[0], r[0] + r[2]):
				_lev[z * gw + x] = tall
		for q: Array in on:
			ramps.append(q)
			for z in range(q[1], q[1] + q[3]):
				for x in range(q[0], q[0] + q[2]):
					_lev[z * gw + x] = 255
		# 坡道上面的拱门抬高
		for q: Array in lintels:
			if on.any(func(o: Array) -> bool: return q[0] < o[0] + o[2] and o[0] < q[0] + q[2] and q[1] < o[1] + o[3] and o[1] < q[1] + q[3]):
				q[4] += tall / 10.0
				q[5] += tall / 10.0
	return "" if made > 0 or style != 3 else "垫不高"


## 厚楼里挖出能进的屋子：至少两扇门，通向绕很远才走得到的两条街
func _find_halls() -> void:
	for k in 260 * nx * nz / 16:
		if halls.size() >= 5 * nx * nz / 16:
			break
		var w := _rr(3, 5)
		var h := _rr(3, 5)
		var x := _rr(3, gw - 4 - w)
		var z := _rr(3, gh - 4 - h)
		var ok := true
		for j in range(z - 1, z + h + 1):
			for i in range(x - 1, x + w + 1):
				if _cell[j * gw + i] > 0:
					ok = false
					break
			if not ok:
				break
		if not ok:
			continue
		var outs := []
		for side in 4:
			var d: Vector2i = DIR[side]
			var along := w if d.x == 0 else h
			var t := _r(along)
			for q in along:
				var o := (t + q) % along
				var c := Vector2i(x + o, z - 1 if d.y < 0 else z + h) if d.x == 0 else Vector2i(x - 1 if d.x < 0 else x + w, z + o)
				var n := 0
				while n < 4 and not _is(c.x, c.y) and c.x > 2 and c.y > 2 and c.x < gw - 3 and c.y < gh - 3:
					c += d
					n += 1
				if n < 4 and _is(c.x, c.y) and _lev[c.y * gw + c.x] == 0:
					outs.append([c, d, n])
					break
		if outs.size() < 2:
			continue
		var far := 0
		for i in outs.size() - 1:
			var f := _flood(outs[i][0])
			for j in range(i + 1, outs.size()):
				var c: Vector2i = outs[j][0]
				far = maxi(far, f[c.y * gw + c.x] % 9999)
		if far < 16:
			continue
		_dig(x, z, w, h, true, 1)
		halls.append([x, z, w, h, 0])
		for q: Array in outs:
			for n: int in q[2]:
				var c: Vector2i = q[0] - q[1] * (n + 1)
				_dig(c.x, c.y, 1, 1, true, 1)
				doors.append([c.x, c.y, 1, 1, halls.size() - 1])


## 封死的门洞：两个包点各留一处，离包点 16 米以内，从外面炸进去至少少走 15 米；有合适的再留第三处
func _find_breaches() -> String:
	var l := _thin()
	for a: int in _site:
		if not _way_in(_room[a], l):
			return "包点边上没有值得炸的墙"
	for q: Array in _mix(l).slice(0, 8):
		if q[2] < 3 and _apart(q[0]) and _cell[q[0].y * gw + q[0].x] == 0:
			var n := _flood(q[3], q[4].y * gw + q[4].x)[q[4].y * gw + q[4].x]
			if n < 9999 and (n - 1 - q[2]) * 2 >= 20:
				_breach(q, (n - 1 - q[2]) * 2)
				break
	return ""


## 所有薄得能炸开的墙 [墙, 朝向, 厚几格, 这一面, 那一面]
func _thin() -> Array:
	var l := []
	for z in range(3, gh - 3):
		for x in range(3, gw - 3):
			if _cell[z * gw + x] > 0:
				continue
			for d: Vector2i in DIR:
				var s := Vector2i(d.y, d.x)
				var a := Vector2i(x, z) - d
				if not _is(a.x, a.y) or _lev[a.y * gw + a.x] != 0:
					continue
				var c := Vector2i(x, z)
				var deep := 0
				while deep < 4 and c.x > 1 and c.y > 1 and c.x < gw - 2 and c.y < gh - 2 and not (_is(c.x, c.y) or _is(c.x + s.x, c.y + s.y) or _is(c.x - s.x, c.y - s.y)):
					c += d
					deep += 1
				if deep in [1, 2, 3] and _is(c.x, c.y) and _lev[c.y * gw + c.x] == 0:
					l.append([Vector2i(x, z), d, deep, a, c])
	return l


## 给一个场子留一处能炸的墙：要么在墙上开（厚两三格的，后面那几格先凿通），要么把通进来的一条街砌断
func _way_in(r: Array, l: Array) -> bool:
	var mid := _open_near(r, _mid_of(r))
	var f := _flood(mid)
	var best := []
	var top := 0
	for q: Array in l:                      # a 在外面，c 在场子一侧
		var out := f[q[3].y * gw + q[3].x]
		var into := f[q[4].y * gw + q[4].x]
		var save: int = (out - into - 1 - q[2]) * 2
		if out >= 9999 or save < 16 or (q[0] - mid).length_squared() > 56 or not _apart(q[0]) or _cell[q[0].y * gw + q[0].x]:
			continue
		var k: int = mini(save, 40) - into * 3 - q[2] * 4 + (16 if _key(q[4]) else 0) + _r(8)
		if best.is_empty() or k > top:
			top = k
			best = [q, save]
	for m: Array in _mouth:                 # 街口
		var at := Vector2i(m[1], m[2])
		var d := Vector2i(int(m[4] > m[3]), int(m[3] > m[4]))       # 街往哪头走
		var s := Vector2i(d.y, d.x)
		var n := maxi(m[3], m[4])
		at += s * (n / 2)
		if (at - mid).length_squared() > 56 or not _apart(at) or _is(m[1] - s.x, m[2] - s.y) or _is(m[1] + s.x * n, m[2] + s.y * n):
			continue
		var ok := true
		for e in n:
			var j: int = (m[2] + s.y * e) * gw + m[1] + s.x * e
			ok = ok and _cell[j] > 0 and _lev[j] == 0 and _lev[j - d.y * gw - d.x] + _lev[j + d.y * gw + d.x] == 0
		if not ok:
			continue
		var was := _cell.duplicate()
		for e in n:
			_cell[(m[2] + s.y * e) * gw + m[1] + s.x * e] = 0
		var g := _flood(mid)
		_cell = was
		var j := at.y * gw + at.x
		var o := d.y * gw + d.x
		var out := maxi(g[j - o], g[j + o])
		var into := mini(g[j - o], g[j + o])
		var save := (out - into - 2) * 2
		var k: int = mini(save, 40) - into * 3 + _r(8)
		if out < 9999 and save >= 16 and (best.is_empty() or k > top):
			top = k
			best = [[at, d, 1, m], save]
	if best:
		_breach(best[0], best[1])
	return not best.is_empty()


func _apart(at: Vector2i) -> bool:
	return breaches.all(func(o: Array) -> bool: return absi(o[0] - at.x) + absi(o[1] - at.y) >= 7)


func _breach(q: Array, save: int) -> void:
	breaches.append([q[0].x, q[0].y, int(q[1].x == 0), save])
	if q.size() == 4:                          # 街口砌断，只有正中一格能炸
		var m: Array = q[3]
		for z in range(m[2], m[2] + m[4]):
			for x in range(m[1], m[1] + m[3]):
				_cell[z * gw + x] = 0
				if Vector2i(x, z) != q[0]:
					fill.append([x, z, 1, 1])
		lintels = lintels.filter(func(l: Array) -> bool: return not Rect2(l[0], l[1], l[2], l[3]).intersects(Rect2(m[1], m[2], m[3], m[4])))
	else:
		carve.append([q[0].x, q[0].y, 1, 1, 0, 1])
	for i in range(1, q[2]):
		var c: Vector2i = q[0] + q[1] * i
		_dig(c.x, c.y, 1, 1, false, 1)


## 要紧的地方：包点、中路、屋子里
func _key(c: Vector2i) -> bool:
	for r: Array in _main.filter(func(a: int) -> bool: return a not in [_t, _ct]).map(func(a: int) -> Array: return _room[a]) + halls:
		if c.x >= r[0] and c.y >= r[1] and c.x < r[0] + r[2] and c.y < r[1] + r[3]:
			return true
	return false


## 大场子中间立一座小楼，场子就成了绕着它的街。有的小楼能从外楼梯上屋顶
func _islands() -> void:
	var up := 1 + int(style == 3 or _hit(40))      # 能上的屋顶最多几处
	for a: int in _mix(_site + [_mid]):
		var r: Array = _room[a]
		if _lev[r[1] * gw + r[0]] == 0:
			if up > 0 and _terrace(r):
				up -= 1
				continue
			if a in _site and _hit(60):
				_stage(r)
		_house(r)


## 一眼能看穿五十米的街，中间凸出来一角
func _kinks() -> void:
	const LONG := 24
	for ax in 2:
		for a in (gh if ax == 0 else gw):
			var n := 0
			for b in (gw if ax == 0 else gh):
				if _cell[a * gw + b if ax == 0 else b * gw + a]:
					n += 1
					continue
				if n > LONG:
					var c := _kink(ax, a, b - n, n)
					if c.x >= 0:
						fill.append([c.x, c.y, 1, 1])
						_cell[c.y * gw + c.x] = 0
				n = 0


## 不能拿来立墙角的格子
func _keep(_c: Vector2i) -> bool:
	return false


## 这一条线上靠近正中、贴着墙、另一侧还走得过人的一格
func _kink(ax: int, a: int, b0: int, n: int) -> Vector2i:
	var d := Vector2i(1 - ax, ax)
	var s := Vector2i(ax, 1 - ax)
	var best := Vector2i(-1, -1)
	var bd := n / 3
	for b in range(b0 + 3, b0 + n - 3):
		var c := Vector2i(b, a) if ax == 0 else Vector2i(a, b)
		var off := absi(b - b0 - n / 2)
		if off >= bd or _lev[c.y * gw + c.x] != 0 or _keep(c):
			continue
		var free := true                 # 四周全空：立一根角楼
		for i in range(-1, 2):
			for j in range(-1, 2):
				free = free and _is(c.x + i, c.y + j) and _lev[(c.y + j) * gw + c.x + i] == 0
		if free:
			bd = off
			best = c
		for e: int in [-1, 1]:
			var w := c + s * e
			var o := c - s * e
			if not _is(w.x, w.y) and _is(o.x, o.y) and _is(o.x + d.x, o.y + d.y) and _is(o.x - d.x, o.y - d.y) and _lev[o.y * gw + o.x] == 0 and not _is(w.x + d.x, w.y + d.y) and not _is(w.x - d.x, w.y - d.y):
				bd = off
				best = c
				break
	return best


func _clear_box(x: int, z: int, w: int, h: int, r: Array) -> bool:
	if x < r[0] or z < r[1] or x + w > r[0] + r[2] or z + h > r[1] + r[3]:
		return false
	var l := _lev[r[1] * gw + r[0]]
	for j in range(z, z + h):
		for i in range(x, x + w):
			if _cell[j * gw + i] == 0 or _lev[j * gw + i] != l:
				return false
	return true


func _house(r: Array) -> void:
	if mini(r[2], r[3]) < 5:
		return
	var l := []
	for w in [2, 3, 4]:
		for h in [2, 3]:
			for z in range(r[1] + 1, r[1] + r[3] - h):
				for x in range(r[0] + 1, r[0] + r[2] - w):
					if _clear_box(x - 1, z - 1, w + 2, h + 2, r):
						l.append([x, z, w, h])
	if l.is_empty():
		return
	var most := 0
	for q: Array in l:
		most = maxi(most, q[2] * q[3])
	l = l.filter(func(q: Array) -> bool: return q[2] * q[3] >= most - 2)
	var q: Array = l[_r(l.size())]
	fill.append(q)
	for z in range(q[1], q[1] + q[3]):
		for x in range(q[0], q[0] + q[2]):
			_cell[z * gw + x] = 0


## 平顶小楼占 3×4 格，一侧是外楼梯。四个朝向都试
func _terrace(r: Array) -> bool:
	const HIGH := 2.6
	var l := []
	for way in 4:
		var w := 3 if way % 2 == 0 else 4
		var h := 7 - w
		for z in range(r[1] + 1, r[1] + r[3] - h):
			for x in range(r[0] + 1, r[0] + r[2] - w):
				if _clear_box(x - 1, z - 1, w + 2, h + 2, r):
					l.append([x, z, w, h, way])
	if l.is_empty():
		return false
	var q: Array = l[_r(l.size())]
	var x: int = q[0]
	var z: int = q[1]
	# 楼梯向上走到头是一整排屋顶，旁边两列也是屋顶
	var parts: Array = [
		[[x, z, 3, 1], [x + 1, z + 1, 2, 3], [x, z + 1, 1, 3]],
		[[x + 3, z, 1, 3], [x, z + 1, 3, 2], [x, z, 3, 1]],
		[[x, z + 3, 3, 1], [x, z, 2, 3], [x + 2, z, 1, 3]],
		[[x, z, 1, 3], [x + 1, z, 3, 2], [x + 1, z + 2, 3, 1]],
	][q[4]]
	for i in 3:
		var p: Array = parts[i]
		if i < 2:
			platforms.append(p + [HIGH])
		else:
			ramps.append(p + [q[4], HIGH])
		for j in range(p[1], p[1] + p[3]):
			for k in range(p[0], p[0] + p[2]):
				_lev[j * gw + k] = 26 if i < 2 else 255
	roofs.append([x, z, q[2], q[3], q[4]])
	return true


## 包点一角的高台和坡道
func _stage(r: Array) -> void:
	var left := _hit(50)
	var top := _hit(50)
	var x: int = r[0] if left else r[0] + r[2] - 3
	var z: int = r[1] if top else r[1] + r[3] - 3
	for j in range(z, z + 3):
		for i in range(x, x + 3):
			for d: Vector2i in DIR:
				var o := Vector2i(i, j) + d
				if not Rect2i(r[0], r[1], r[2], r[3]).has_point(o) and _is(o.x, o.y):
					return               # 不堵路口
	var q := [x + 3 if left else x - 2, z + (0 if top else 1), 2, 2, 3 if left else 1, 1.2]
	platforms.append([x, z, 3, 3, 1.2])
	ramps.append(q)
	for j in range(z, z + 3):
		for i in range(x, x + 3):
			_lev[j * gw + i] = 12
	for j in range(q[1], q[1] + 2):
		for i in range(q[0], q[0] + 2):
			_lev[j * gw + i] = 255


# ───────────────────────── 点位 ─────────────────────────

## 场子里离正中最近、四周空着的一格
func _open_near(r: Array, at: Vector2i, away := []) -> Vector2i:
	var best := Vector2i(-1, -1)
	var bd := 9999
	for z in range(r[1], r[1] + r[3]):
		for x in range(r[0], r[0] + r[2]):
			var i := z * gw + x
			if _cell[i] == 0 or _lev[i] == 255 or _lev[i] > 20:
				continue
			var open := 0
			for d: Vector2i in DIR:
				open += int(_is(x + d.x, z + d.y) and _lev[i + d.y * gw + d.x] == _lev[i])
			var s := (absi(x - at.x) + absi(z - at.y)) * 4 + (4 - open) * 3
			if away.any(func(o: Vector2i) -> bool: return absi(o.x - x) + absi(o.y - z) < 2):
				continue
			if s < bd:
				bd = s
				best = Vector2i(x, z)
	return best


func _points() -> String:
	for t in 2:
		var r: Array = _room[[_t, _ct][t]]
		for k in 10:
			spawn_pts[t].append([r[0] + 1.2 + (k % 5) * 1.9, r[1] + (1.6 if t else 3.6) + (k / 5) * (1.6 if t else -1.6)])
		buy_rects[t] = Rect2(r[0] * 2, r[1] * 2, r[2] * 2, r[3] * 2)
	var tc := _mid_of(_room[_t])
	var len := []
	for i in 2:
		var r: Array = _room[_site[i]]
		var c := _open_near(r, _mid_of(r))
		site_rects[i] = Rect2(r[0] * 2 + 1, r[1] * 2 + 1, r[2] * 2 - 2, r[3] * 2 - 2)
		site_centers[i] = [c.x + 0.5, c.y + 0.5]
		var got := [c]
		for o: Vector2i in [Vector2i(1, 1), Vector2i(3, 1), Vector2i(1, 3), Vector2i(3, 3), Vector2i(2, 1), Vector2i(2, 3)]:
			var p := _open_near(r, Vector2i(r[0] + r[2] * o.x / 4, r[1] + r[3] * o.y / 4), got)
			if p.x >= 0 and got.size() < 5:
				got.append(p)
		if got.size() < 4:
			return "没地方放炸药包"
		for p: Vector2i in got:
			plant_pts[i].append([p.x + 0.5, p.y + 0.5])
		# 进攻路线：走过的路加价，逼出不同的走法
		var cost := PackedInt32Array()
		cost.resize(gw * gh)
		var seen := []
		for k in 4:
			var w := _way(tc, c, cost)
			if w.is_empty():
				return "走不到"
			if k == 0:
				len.append(w.size())
			var same := false
			for s: Dictionary in seen:
				var n := 0
				for q in w:
					n += int(s.has(q))
				same = same or n * 100 > w.size() * 72
			var key := {}
			for q in w:
				key[q] = 1
				for o: int in [q, q - 1, q + 1, q - gw, q + gw]:
					cost[o] += 2
			if same or w.size() > len[i] * 2 or route_pts[i].size() >= 3:
				continue
			seen.append(key)
			var l := []
			for m in range(4, w.size() - 2, 5):
				l.append([w[m] % gw + 0.5, w[m] / gw + 0.5])
			l.append([c.x + 0.5, c.y + 0.5])
			route_pts[i].append(l)
		if route_pts[i].size() < 2:
			return "只有一条进攻路线"
	info.t = len
	return "" if mini(len[0], len[1]) >= 24 else "包点离得近"


## 小队从哪几处出发：离包点和中路都远，那边看不过来，彼此隔得远。第一处总是进攻方的场子
func _find_starts() -> String:
	var key: Array = [_open_near(_room[_site[0]], _mid_of(_room[_site[0]])), _open_near(_room[_site[1]], _mid_of(_room[_site[1]])), _open_near(_room[_mid], _mid_of(_room[_mid]))]
	var f: Array = key.map(func(c: Vector2i) -> PackedInt32Array: return _flood(c))
	var ok := func(x: int, z: int) -> bool:
		var i := z * gw + x
		if _lev[i] != 0 or _cell[i] == 0 or mini(f[0][i], f[1][i]) < 19 or f[2][i] < 11:
			return false
		for d: Vector2i in DIR:
			if _cell[i + d.y * gw + d.x] == 0 or _lev[i + d.y * gw + d.x] != 0:
				return false
		return key.all(func(c: Vector2i) -> bool: return not _see(Vector2i(x, z), c))
	var t: Array = _room[_t]
	var first := Vector2i(-1, -1)
	var bd := 9999
	for z in range(t[1] + 1, t[1] + t[3] - 1):
		for x in range(t[0] + 1, t[0] + t[2] - 1):
			var s := absi(x - t[0] - t[2] / 2) + absi(z - t[1] - t[3] / 2)
			if s < bd and ok.call(x, z):
				bd = s
				first = Vector2i(x, z)
	if first.x < 0:
		return "出发点被看见"
	var out := [first]
	var near := _flood(first)
	for k in 3:
		var best := Vector2i(-1, -1)
		var most := 15
		for z in range(3, gh - 3):
			for x in range(3, gw - 3):
				var d := near[z * gw + x]
				if d > most and d < 9999 and ok.call(x, z):
					most = d
					best = Vector2i(x, z)
		if best.x < 0:
			break
		out.append(best)
		var g := _flood(best)
		for i in near.size():
			near[i] = mini(near[i], g[i])
	starts = out.map(func(c: Vector2i) -> Array: return [c.x + 0.5, c.y + 0.5])
	return "" if out.size() >= 2 else "只有一处出发点"


# ───────────────────────── 掩体 ─────────────────────────

## 种类 -> [长, 宽]（米，朝向 0 时长边沿 x）
const SIZE := {
	crates = [3, 2], ruin = [3, 1], low = [3, 1], bags = [2, 1], car = [2, 5], box = [6, 3], stall = [3, 2], barrel = [1, 1],
	tree = [1, 1], well = [3, 3], pile = [3, 2], pots = [1, 1],
	shelf = [2, 1], table = [2, 1], bed = [2, 1], chest = [1, 1], jars = [1, 1],
}
## 场子的主题 -> [中间摆什么, 四周摆什么]
const THEMES := {
	market = [["stall", "stall", "stall"], ["stall", "crates", "pots", "low"]],
	well = [["well"], ["low", "ruin", "pots", "bags"]],
	garage = [["car", "car"], ["barrel", "crates", "low", "pile"]],
	garden = [["tree", "tree", "tree", "tree"], ["low", "pots", "ruin", "tree"]],
	yard = [["box", "crates"], ["crates", "pile", "barrel", "bags"]],
	ruin = [["ruin", "ruin", "ruin"], ["ruin", "low", "pile", "bags"]],
	post = [["bags", "bags", "car"], ["bags", "crates", "barrel", "low"]],
}
const USES := ["home", "shop", "store", "work"]
const FURNITURE := {
	home = ["bed", "chest", "table", "jars", "shelf", "bed"], shop = ["shelf", "shelf", "table", "shelf", "jars", "chest"],
	store = ["crates", "jars", "shelf", "chest", "jars", "pots"], work = ["table", "shelf", "chest", "table", "barrel", "shelf"],
}


func _place_covers() -> void:
	var W := gw * 2
	var H := gh * 2
	_occ.resize(W * H)
	for z in H:
		for x in W:
			var i := (z >> 1) * gw + (x >> 1)
			_occ[z * W + x] = 1 if _cell[i] == 0 else (2 if _lev[i] == 255 else 0)
	# 门洞、路口窄处、点位都得空着
	var keep := func(x: float, z: float, r: int) -> void:
		var cx := int(x * 2)
		var cz := int(z * 2)
		for j in range(cz - r, cz + r + 1):
			for i in range(cx - r, cx + r + 1):
				if _occ[j * W + i] == 0:
					_occ[j * W + i] = 2
	for z in range(1, gh - 1):
		for x in range(1, gw - 1):
			var i := z * gw + x
			if _cell[i] > 0 and (_cell[i - 1] == 0 and _cell[i + 1] == 0 or _cell[i - gw] == 0 and _cell[i + gw] == 0):
				keep.call(x + 0.5, z + 0.5, 1)
				for d: Vector2i in DIR:
					if _is(x + d.x, z + d.y):
						keep.call(x + d.x + 0.5, z + d.y + 0.5, 0)
	for b: Array in breaches:
		var d := Vector2i(1 - b[2], b[2])
		for s: int in [-1, 1]:
			keep.call(b[0] + d.x * s + 0.5, b[1] + d.y * s + 0.5, 1)
	for r: Array in ramps:                      # 坡道两头
		var d: Vector2i = DIR[r[4]]
		for k in (r[2] if d.x == 0 else r[3]):
			for e: int in [-1, r[3] if d.x == 0 else r[2]]:
				keep.call(r[0] + (k if d.x == 0 else e) + 0.5, r[1] + (e if d.x == 0 else k) + 0.5, 1)
	for p: Array in spawn_pts[0] + spawn_pts[1] + plant_pts[0] + plant_pts[1]:
		keep.call(p[0], p[1], 0)
	for p: Array in starts:
		keep.call(p[0], p[1], 2)
	_measure()
	_first_covers()
	# 主题：几个大场子各不一样
	var th := _mix(THEMES.keys())
	var big := _main.filter(func(a: int) -> bool: return a not in [_t, _ct])
	yards.sort_custom(func(a: Array, b: Array) -> bool: return a[5] in big and b[5] not in big or a[5] < b[5] and (a[5] in big) == (b[5] in big))
	for i in yards.size():
		var y: Array = yards[i]
		y[4] = _theme(y, th[i % th.size()])
		var c := Rect2i(y[0] * 2, y[1] * 2, y[2] * 2, y[3] * 2)
		var small: bool = y[2] * y[3] < 20
		for k: String in _stuff(y[4])[0].slice(0, 1 if small else 9):
			for t in 14:
				if _put(k, _rr(c.position.x, c.end.x), _rr(c.position.y, c.end.y), _r(4)):
					break
	# 屋里贴墙摆家具
	var us := _mix(USES.duplicate())
	for i in halls.size():
		var r: Array = halls[i]
		r[4] = us[i % us.size()]
		for k: String in FURNITURE[r[4]]:
			for t in 10:
				if _by_wall(k, Rect2i(r[0] * 2, r[1] * 2, r[2] * 2, r[3] * 2)):
					break
	# 街上隔一段靠墙放一件
	for c: Array in carve:
		if maxi(c[2], c[3]) >= 5 and mini(c[2], c[3]) >= 2 and not c[4]:
			for t in 6:
				if _by_wall(["crates", "bags", "low", "barrel", "pile", "pots", "stall"][_r(7)], Rect2i(c[0] * 2, c[1] * 2, c[2] * 2, c[3] * 2)):
					break
	# 哪里最空就往哪里放，直到没有离掩体 3 米半以上的地方
	for v in range(40, 10, -1):
		var i := _gap.find(v)
		while i >= 0:
			var x := i % W
			var z := i / W
			var l: Array = _stuff(_theme_at(x / 2, z / 2))[1]
			var done := false
			for t in 6:
				if _put(l[_r(l.size())], x + _rr(-1, 1), z + _rr(-1, 1), _r(4)):
					done = true
					break
			if not done and not _put("barrel", x, z, 0):
				_gap[i] = 0                      # 这里放不下，下次别再看它
			i = _gap.find(v)
	info.covers = covers.size()


func _first_covers() -> void:
	pass


func _theme(y: Array, k: String) -> String:
	return k if y[5] != _t else "post"


func _stuff(k: String) -> Array:
	return THEMES[k]


func _theme_at(x: int, z: int) -> String:
	var best := 9999
	var out := "ruin"
	for y: Array in yards:
		var d := absi(x - y[0] - y[2] / 2) + absi(z - y[1] - y[3] / 2)
		if d < best:
			best = d
			out = y[4]
	return out


func _dims(k: String) -> Array:
	return SIZE[k]


## 每个露天格子离最近的墙多远
func _measure() -> void:
	var W := gw * 2
	var H := gh * 2
	_gap.resize(W * H)
	for i in _occ.size():
		_gap[i] = 0 if _occ[i] == 1 or _cell[(i / W >> 1) * gw + (i % W >> 1)] != 1 else 60
	for z in range(1, H - 1):
		for x in range(1, W - 1):
			var i := z * W + x
			if _gap[i]:
				_gap[i] = mini(_gap[i], mini(mini(_gap[i - 1], _gap[i - W]) + 3, mini(_gap[i - W - 1], _gap[i - W + 1]) + 4))
	for z in range(H - 2, 0, -1):
		for x in range(W - 2, 0, -1):
			var i := z * W + x
			if _gap[i]:
				_gap[i] = mini(_gap[i], mini(mini(_gap[i + 1], _gap[i + W]) + 3, mini(_gap[i + W + 1], _gap[i + W - 1]) + 4))


## 以 (x, z) 为中心放一件，放得下才放。四周要么贴着东西，要么留出两米能走
func _put(k: String, x: int, z: int, face: int) -> bool:
	var W := gw * 2
	var s: Array = _dims(k)
	var w: int = s[face % 2]
	var h: int = s[1 - face % 2]
	x -= w / 2
	z -= h / 2
	if x < 4 or z < 4 or x + w > W - 4 or z + h > gh * 2 - 4:
		return false
	var l := _lev[(z >> 1) * gw + (x >> 1)]
	if l > 20 and k not in ["bags", "barrel", "pots"]:       # 屋顶上只放小件
		return false
	for j in range(z, z + h):
		for i in range(x, x + w):
			if _occ[j * W + i] or _lev[(j >> 1) * gw + (i >> 1)] != l:
				return false
	for i in range(x - 1, x + w + 1):
		if _occ[(z - 1) * W + i] != 1 and _occ[(z - 2) * W + i] == 1 or _occ[(z + h) * W + i] != 1 and _occ[(z + h + 1) * W + i] == 1:
			return false
	for j in range(z - 1, z + h + 1):
		if _occ[j * W + x - 1] != 1 and _occ[j * W + x - 2] == 1 or _occ[j * W + x + w] != 1 and _occ[j * W + x + w + 1] == 1:
			return false
	covers.append([k, x, z, w, h, face, _r(1000)])
	for j in range(z, z + h):
		for i in range(x, x + w):
			_occ[j * W + i] = 1
	for j in range(maxi(z - 9, 0), mini(z + h + 9, gh * 2)):
		for i in range(maxi(x - 9, 0), mini(x + w + 9, W)):
			var dx := maxi(maxi(x - i, i - x - w + 1), 0)
			var dz := maxi(maxi(z - j, j - z - h + 1), 0)
			_gap[j * W + i] = mini(_gap[j * W + i], 3 * maxi(dx, dz) + mini(dx, dz))
	return true


## 背靠着墙放
func _by_wall(k: String, c: Rect2i) -> bool:
	var W := gw * 2
	var s: Array = _dims(k)
	var face := _r(4)                    # 正面朝哪：0 南 1 东 2 北 3 西
	var w: int = s[face % 2]
	var h: int = s[1 - face % 2]
	var x := _rr(c.position.x, c.end.x - w)
	var z := _rr(c.position.y, c.end.y - h)
	match face:
		0: z = c.position.y
		1: x = c.position.x
		2: z = c.end.y - h
		3: x = c.end.x - w
	for i in (w if face % 2 == 0 else h):
		var o := Vector2i(x + i, z - 1 if face == 0 else z + h) if face % 2 == 0 else Vector2i(x - 1 if face == 1 else x + w, z + i)
		if _occ[o.y * W + o.x] != 1:
			return false
	return _put(k, x + w / 2, z + h / 2, face)


## 守位：靠着墙或掩体、看得见来路。每区都要够多，敌人才不会每次站在同一处
func _find_holds() -> String:
	hold_pts = _holds(_site + [_mid], 20)
	return "" if hold_pts else "守位少"


## 给每个场子找守位，最多 24 处；有一个不到 least 就返回空
func _holds(at_: Array, least: int) -> Array:
	const WANT := 24
	var W := gw * 2
	var out := []
	var at: Array = at_.map(func(a: int) -> Vector2i: return _open_near(_room[a], _mid_of(_room[a])))
	var f: Array = at.map(func(c: Vector2i) -> PackedInt32Array: return _flood(c))
	var from: Array = starts.map(func(p: Array) -> Vector2i: return Vector2i(int(p[0]), int(p[1])))
	for i in at.size():
		# 来路：离这一区 6 到 11 步的路口方向，各取一处
		var ins := []
		for z in range(2, gh - 2):
			for x in range(2, gw - 2):
				var d: int = f[i][z * gw + x]
				if d >= 5 and d <= 11 and _lev[z * gw + x] < 255 and ins.all(func(o: Vector2i) -> bool: return absi(o.x - x) + absi(o.y - z) > 5):
					ins.append(Vector2i(x, z))
		var l := []
		for z in range(4, gh * 2 - 4):
			for x in range(4, W - 4):
				var c := Vector2i(x >> 1, z >> 1)
				var ci := c.y * gw + c.x
				if _cell[ci] == 0 or _occ[z * W + x] == 1 or _lev[ci] == 255:
					continue
				var d: int = f[i][ci]
				if d > 13 or f.any(func(o: PackedInt32Array) -> bool: return o[ci] < d):
					continue
				var by := 0
				for o: int in [-W, 1, W, -1]:
					by += int(_occ[z * W + x + o] == 1)
				if by == 0 and _lev[ci] < 20:
					continue
				if (x + z) % 2 and by < 2:            # 稀一点，少算些
					continue
				if from.any(func(o: Vector2i) -> bool: return (o - c).length_squared() < 121 or _sight(o.x * 4 + 2, o.y * 4 + 2, x * 2 + 1, z * 2 + 1, _lev[ci] > 0)):
					continue
				var look := Vector2i(-1, -1)
				var far := 0
				var n := 0
				for q: Vector2i in ins:
					var m := absi(q.x - c.x) + absi(q.y - c.y)
					if m >= 4 and _see(c, q):
						n += 1
						if m > far:
							far = m
							look = q
				if n > 0:
					l.append([by * 12 - n * 4 - d + mini(far, 14) + (8 if _lev[ci] > 0 else 0) + _r(10), x, z, look])
		l.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0] or a[0] == b[0] and a[2] * W + a[1] < b[2] * W + b[1])
		var got := []
		for q: Array in l:
			if got.size() >= WANT:
				break
			if got.all(func(o: Array) -> bool: return absi(o[1] - q[1]) + absi(o[2] - q[2]) > 3):
				got.append(q)
		if got.size() < least:
			return []
		out.append(got.map(func(q: Array) -> Array: return [q[1] * 0.5 + 0.25, q[2] * 0.5 + 0.25, q[3].x + 0.5, q[3].y + 0.5]))
	return out


## 地标占一块实心地，挑街上最多地方抬头能看见的：视线前三分之一没有楼挡着，就越得过屋顶
func _find_tower() -> void:
	var eyes: Array[Vector2i] = []
	for z in range(1, gh, 2):
		for x in range(1, gw, 2):
			if _cell[z * gw + x] == 1:
				eyes.append(Vector2i(x, z))
	var best := 0
	for w in [3, 2]:
		for z in range(3, gh - 3 - w):
			for x in range(3, gw - 3 - w):
				var ok := true
				for j in range(z, z + w):
					for i in range(x, x + w):
						ok = ok and _cell[j * gw + i] == 0
				if not ok or breaches.any(func(b: Array) -> bool: return b[0] >= x - 1 and b[1] >= z - 1 and b[0] <= x + w and b[1] <= z + w):
					continue
				var c := Vector2i(x + 1, z + 1)
				var n := 0
				for e in eyes:
					var d := c - e
					var far := maxi(absi(d.x), absi(d.y))
					if far < 7 or far > 30:
						continue
					var hid := false
					for k in range(1, far * 3 / 8 + 1):
						hid = hid or _cell[(e.y + d.y * k / far) * gw + e.x + d.x * k / far] == 0
					n += int(not hid)
				if n > best:
					best = n
					tower = [x, z, w, w]
		if best > 0:
			return


# ───────────────────────── 转过来 ─────────────────────────

## 顺时针转 90 度，转 turn 次：进攻方不总在南边
func _rotate() -> void:
	for k in turn:
		var h := gh
		var rect := func(r: Array, at := 0) -> void:
			var o := [r[at], r[at + 1], r[at + 2], r[at + 3]]
			r[at] = h - o[1] - o[3]
			r[at + 1] = o[0]
			r[at + 2] = o[3]
			r[at + 3] = o[2]
		var spin := func(p: Array, at := 0) -> void:
			var x: float = p[at]
			p[at] = h - p[at + 1]
			p[at + 1] = x
		for l: Array in [carve, fill, platforms, ramps, lintels, halls, yards, roads, doors, roofs, [tower] if tower else []]:
			for r: Array in l:
				rect.call(r)
		for r: Array in ramps + roofs:
			r[4] = (r[4] + 1) % 4
		for b: Array in breaches:
			var x: int = b[0]
			b[0] = h - b[1] - 1
			b[1] = x
			b[2] = 1 - b[2]
		for c: Array in covers:
			var o := c.duplicate()
			c[1] = h * 2 - o[2] - o[4]
			c[2] = o[1]
			c[3] = o[4]
			c[4] = o[3]
			c[5] = (o[5] + 3) % 4
		for l: Array in spawn_pts + plant_pts + [site_centers, starts] + route_pts[0] + route_pts[1]:
			for p: Array in l:
				spin.call(p)
		for l: Array in hold_pts:
			for p: Array in l:
				spin.call(p)
				spin.call(p, 2)
		for l: Array in [site_rects, buy_rects]:
			for i in 2:
				var r: Rect2 = l[i]
				l[i] = Rect2(h * 2 - r.position.y - r.size.y, r.position.x, r.size.y, r.size.x)
		for i in 2:
			spawn_yaws[i] = wrapf(spawn_yaws[i] - PI / 2, -PI, PI)
		gh = gw
		gw = h


## 转好以后，这一格是不是路
func open_at(x: int, z: int) -> bool:
	return carve.any(func(r: Array) -> bool: return x >= r[0] and z >= r[1] and x < r[0] + r[2] and z < r[1] + r[3]) and not fill.any(func(r: Array) -> bool: return x >= r[0] and z >= r[1] and x < r[0] + r[2] and z < r[1] + r[3])


# ───────────────────────── 质量关 ─────────────────────────

## 只在挑种子时用：看格子就能判断的毛病
func _judge() -> String:
	var a := _mid_of(_room[_site[0]])
	var c: Array = [_room[_site[0]], _room[_site[1]], _room[_mid], _room[_t]].map(func(r: Array) -> Vector2i: return _open_near(r, _mid_of(r)))
	a = c[0]
	if _flood(a)[c[1].y * gw + c[1].x] < 18:
		return "两个包点挨着"
	if _see(a, c[1]):
		return "两个包点对望"
	# 一眼看穿的长街
	for z in gh:
		var n := 0
		for x in gw:
			n = n + 1 if _cell[z * gw + x] else 0
			if n > 25:
				return "街太直"
	for x in gw:
		var n := 0
		for z in gh:
			n = n + 1 if _cell[z * gw + x] else 0
			if n > 25:
				return "街太直"
	info.loops = _loops()
	if info.loops < 5:
		return "环路少"
	for b: Array in breaches:            # 尽头是能炸的墙，不算死路
		_cell[b[1] * gw + b[0]] = 1
	info.dead = _dead()
	for b: Array in breaches:
		_cell[b[1] * gw + b[0]] = 0
	if info.dead > 8:
		return "死路多"
	for q: Array in [[3, 0], [3, 1], [0, 1], [2, 0], [2, 1]]:
		if _ways(c[q[0]], c[q[1]]) < 2:
			return "只有一条走法"
	return ""


## 被路围住的楼有几片
func _loops() -> int:
	var n := 0
	var done := PackedByteArray()
	done.resize(gw * gh)
	for i in gw * gh:
		if _cell[i] or done[i]:
			continue
		var q := [i]
		done[i] = 1
		var edge := false
		while not q.is_empty():
			var o: int = q.pop_back()
			var x := o % gw
			var z := o / gw
			if x == 0 or z == 0 or x == gw - 1 or z == gh - 1:
				edge = true
			for dz in range(maxi(z - 1, 0), mini(z + 2, gh)):
				for dx in range(maxi(x - 1, 0), mini(x + 2, gw)):
					var y := dz * gw + dx
					if not done[y] and not _cell[y]:
						done[y] = 1
						q.append(y)
		n += int(not edge)
	return n


## 两地之间有几条不一样的走法，数到 2 为止
func _ways(a: Vector2i, b: Vector2i) -> int:
	var cost := PackedInt32Array()
	cost.resize(gw * gh)
	var used := PackedByteArray()
	used.resize(gw * gh)
	var first := _way(a, b, cost)
	var w := first
	for k in 4:
		for y in w:
			for o: int in [y, y - 1, y + 1, y - gw, y + gw]:
				used[o] = 1
				if absi(o % gw - a.x) + absi(o / gw - a.y) > 4 and absi(o % gw - b.x) + absi(o / gw - b.y) > 4:
					cost[o] += 4
		w = _way(a, b, cost)
		if w.size() > maxi(first.size() * 8 / 5, first.size() + 12):
			return 1
		var n := 0
		for y in w:
			n += used[y]
		if n * 10 <= w.size() * 6:
			return 2
	return 1


## 只有一个口子的地方占百分之几：在每处放一个圆盘堵住路，看有没有被隔开的一小片
func _dead() -> int:
	var all := 0
	for c in _cell:
		all += int(c > 0)
	var bad := PackedByteArray()
	bad.resize(gw * gh)
	var ring := []
	for z in range(-3, 4):
		for x in range(-3, 4):
			if x * x + z * z > 4 and x * x + z * z <= 13:
				ring.append(z * gw + x)
	for i in range(gw * 3, gw * (gh - 3)):
		if _cell[i] == 0 or (i % gw + i / gw) % 2:
			continue
		var cut := _cell.duplicate()
		for o: int in [0, 1, -1, 2, -2, gw, -gw, gw * 2, -gw * 2, gw + 1, gw - 1, 1 - gw, -1 - gw]:
			cut[i + o] = 0
		var parts := []
		for o: int in ring:                  # 圆盘外圈自己就连着的，不用再往外找
			if cut[i + o]:
				var q := [i + o]
				cut[i + o] = 0
				var k := 0
				while k < q.size():
					for y: int in [q[k] - gw, q[k] + 1, q[k] + gw, q[k] - 1]:
						if cut[y] and y - i in ring:
							cut[y] = 0
							q.append(y)
					k += 1
				parts.append(q)
		if parts.size() < 2:
			continue
		var seen := _cell.duplicate()
		for o: int in [0, 1, -1, 2, -2, gw, -gw, gw * 2, -gw * 2, gw + 1, gw - 1, 1 - gw, -1 - gw]:
			seen[i + o] = 0
		for p: Array in parts:
			var q := []
			if seen[p[0]]:
				seen[p[0]] = 0
				q.append(p[0])
			var k := 0
			while k < q.size():
				for y: int in [q[k] - gw, q[k] + 1, q[k] + gw, q[k] - 1]:
					if seen[y]:
						seen[y] = 0
						q.append(y)
				k += 1
			if k >= 4 and k * 3 < all:
				for y: int in q:
					bad[y] = 1
	return bad.count(1) * 100 / all


## 布局指纹：同一个种子在哪台机器上都该得到同一个数
func stamp() -> int:
	var h := 17
	for l: Array in _all():
		h = _digest(l, h)
	return h


func _all() -> Array:
	return [[gw, gh, turn, style], carve, fill, platforms, ramps, lintels, spawn_pts, site_centers, plant_pts, route_pts, hold_pts, starts, breaches, covers, halls, yards, roofs, tower]


func _digest(v: Variant, h: int) -> int:
	if v is Array:
		for x: Variant in v:
			h = _digest(x, h)
		return h * 31 % 2147483647
	if v is String or v is StringName:
		return (h * 131 + String(v).hash()) % 2147483647
	return (h * 131 + int(floor(v * 100.0 + 0.5)) + 7) % 2147483647
