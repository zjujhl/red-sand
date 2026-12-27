class_name Towns
extends RefCounted
## 新镇子的名册：编号形如 g1-种子-外观（1 是布局算法的版本），大镇子是 n1-种子-外观。编号就是整座镇子，
## 存档、联机、每日远征都只传它。对战、训练仍只用 GameMap.LIST 里的手工图。

## pack 是网页版要下载哪张手工图的素材包，ink 是屋门招牌的字色
const LOOKS := {
	sand = {name = "沙漠", pack = "town", script = "res://scripts/maps/gen.gd", suits = ["泥灰老墙", "白墙蓝窗", "土坯寨子", "玫瑰墙", "红砖坊", "彩墙"], ink = Color(0.16, 0.12, 0.10)},
	snow = {name = "雪岭", pack = "frost", script = "res://scripts/maps/gen_frost.gd", suits = ["老原木", "白灰墙", "红漆木屋", "彩漆木屋", "灰石寨", "新松木"], ink = Color(0.80, 0.78, 0.72)},
}
const TIMES := {noon = "正午", dusk = "黄昏", dawn = "清晨"}
const STYLES := ["窄巷老城", "一条长街", "大集市", "高低错落"]

const NAMES := {
	sand = ["枣盐驼沙石风铜陶井羊麦灰赤青杏榴鹰狐棘苇砾云泥甘", "泉口寨营集关坡原湾堡渡岗窑屯埠沟台谷桥滩梁门"],
	snow = ["霜雪冰松杉白寒银鹿熊狼鸦钟桦云雾灰石鹰羊柴月柏獾", "岭峰谷坡湖溪口营堡林渡台关崖原坳桥垭窝冲泉"],
}


static func make(s: int, look: String) -> String:
	return "g%d-%d-%s" % [TownPlan.VER, s, look]


## 挑一座大镇子，n 对名单取模
static func big(look: String, n := randi()) -> String:
	return "n%d-%d-%s" % [BigPlan.BIG_VER, Seeds.BIG[posmod(n, Seeds.BIG.size())], look]


static func is_big(id: String) -> bool:
	return id.begins_with("n") and is_town(id)


## 大战役的战场
static func war(look := "sand", n := randi()) -> String:
	return "w%d-%d-%s" % [WarPlan.WAR_VER, Seeds.WAR[posmod(n, Seeds.WAR.size())], look]


## 全部战场
static func wars(look := "sand") -> Array:
	return Seeds.WAR.map(func(s: int) -> String: return "w%d-%d-%s" % [WarPlan.WAR_VER, s, look])


static func is_war(id: String) -> bool:
	return id.begins_with("w") and is_town(id)


static func is_town(id: String) -> bool:
	var l := id.split("-")
	return l.size() == 3 and l[0] in ["g%d" % TownPlan.VER, "n%d" % BigPlan.BIG_VER, "w%d" % WarPlan.WAR_VER] and LOOKS.has(l[2]) and l[1].is_valid_int() and l[1] == str(int(l[1])) and int(l[1]) in _list(id)


static func _list(id: String) -> Array[int]:
	return Seeds.BIG if id.begins_with("n") else (Seeds.WAR if id.begins_with("w") else Seeds.LIST)


## 排好布局
static func plan(id: String) -> TownPlan:
	var p: TownPlan = BigPlan.new() if id.begins_with("n") else (WarPlan.new() if id.begins_with("w") else TownPlan.new())
	p.build(seed_of(id))
	return p


## 两张名单的布局和挑种子的机器排得一不一样，空串为一样。联机、每日远征都靠它
static func check() -> String:
	var out := ""
	for l: Array in [["g", Seeds.LIST, Seeds.STAMP], ["n", Seeds.BIG, Seeds.BIG_STAMP], ["w", Seeds.WAR, Seeds.WAR_STAMP]]:
		var h := 0
		for s: int in l[1]:
			h = (h * 31 + plan("%s-%d" % [l[0], s]).stamp()) & 0x7fffffff
		if h != l[2]:
			out += "%s 指纹 %d，应为 %d " % [l[0], h, l[2]]
	return out


## 本机认得这张图：手工图或名单里的镇子
static func known(id: String) -> bool:
	return is_town(id) or GameMap.LIST.any(func(m: Dictionary) -> bool: return m.id == id)


static func seed_of(id: String) -> int:
	return int(id.get_slice("-", 1))


static func look_of(id: String) -> String:
	return id.get_slice("-", 2)


## 要用哪张手工图的素材
static func pack(id: String) -> String:
	return LOOKS[look_of(id)].pack if is_town(id) else id


## 镇名，和种子绑定；手工图就是它自己的名字
static func title(id: String) -> String:
	for m: Dictionary in GameMap.LIST:
		if m.id == id:
			return m.name
	if not is_town(id):
		return id
	var n: Array = NAMES[look_of(id)]
	var i := _list(id).find(seed_of(id))
	return n[0][i % n[0].length()] + n[1][(i / n[0].length() + i * 3) % n[1].length()] + ("城" if is_big(id) or is_war(id) else "镇")


## 什么时辰；同一座镇子总是一样。大镇子从黄昏打到深夜
static func time_of(id: String) -> String:
	if is_big(id):
		return "dusk"
	if is_war(id):
		return "noon"
	return TIMES.keys()[(seed_of(id) / 4 + LOOKS.keys().find(look_of(id))) % TIMES.size()]


## 一身打扮的编号，见各外观脚本的 SUITS
static func suit_of(id: String) -> int:
	var s := seed_of(id)
	return (s * 7 + s / 13) % LOOKS[look_of(id)].suits.size()


## 正中的地标，见 Landmarks
static func mark_of(id: String) -> String:
	var l: Array = Landmarks.FOR[look_of(id)]
	var s := seed_of(id)
	return l[(s * 3 + s / 7) % l.size()]


## “沙漠黄昏”
static func look_name(id: String) -> String:
	return LOOKS[look_of(id)].name + TIMES[time_of(id)]


## 一句话说明长什么样
static func note(id: String) -> String:
	return "%s，%s，%s，抬头能看见%s" % [look_name(id), LOOKS[look_of(id)].suits[suit_of(id)], STYLES[seed_of(id) % STYLES.size()], Landmarks.NAMES[mark_of(id)]]


# ───────────────────────── 布局搬进地图 ─────────────────────────

const YARDS := {
	sand = {
		market = ["集市", "布市", "香料市", "骆驼市"], well = ["水井场", "甜井", "老井台"], garage = ["修车场", "车马店", "停车场"],
		garden = ["椰枣园", "棕榈园", "石榴园"], yard = ["货场", "盐场", "卸货场"], ruin = ["塌楼", "旧城墙", "老宅院"], post = ["哨卡", "检查站", "岗楼前"],
	},
	snow = {
		market = ["冬集", "圣诞市", "皮货市", "鱼市"], well = ["喷泉场", "老井台", "小广场"], garage = ["停车坪", "雪橇场", "车马店"],
		garden = ["冷杉林", "松树园", "墓园"], yard = ["原木场", "锯木场", "煤场"], ruin = ["柴垛场", "采石场", "羊圈"], post = ["哨卡", "雪墙", "岗亭前"],
	},
}
const HALLS := {
	sand = {home = ["石匠家", "老宅", "民宅", "祖屋"], shop = ["茶馆", "布庄", "药铺", "面包房"], store = ["粮仓", "货仓", "地窖", "油坊"], work = ["铁匠铺", "陶坊", "染坊", "裁缝铺"]},
	snow = {home = ["猎人小屋", "牧人家", "老木屋", "护林站"], shop = ["酒馆", "面包房", "皮货店", "杂货铺"], store = ["干草仓", "奶酪窖", "柴房", "粮仓"], work = ["木匠铺", "铁匠铺", "钟表铺", "雪橇铺"]},
}
const STREETS := {
	sand = ["驼铃街", "铜匠街", "朝圣街", "香料街", "长街", "盐商街", "织工街", "星月街", "河滩街", "骆驼街", "旧税街", "金匠街"],
	snow = ["冷杉街", "雪橇街", "长街", "矿工街", "猎人街", "修道院街", "木匠街", "驿站街", "山口街", "冰河街", "磨坊街", "老兵街"],
}
const ALLEYS := {
	sand = ["水井巷", "风铃巷", "猫巷", "磨刀巷", "陶罐巷", "枣树巷", "驴巷", "暗巷", "油灯巷", "石阶巷", "鸽子巷", "窄巷", "晾衣巷", "酱菜巷", "后墙巷", "羊圈巷", "药渣巷", "木梯巷", "回声巷", "断墙巷", "灰墙巷", "铁门巷", "井绳巷", "盲巷"],
	snow = ["冰凌巷", "柴火巷", "壁炉巷", "雪堆巷", "松针巷", "鹿角巷", "暗巷", "风口巷", "石阶巷", "乌鸦巷", "窄巷", "蜡烛巷", "酒桶巷", "后墙巷", "羊圈巷", "铃铛巷", "木梯巷", "回声巷", "断墙巷", "烟囱巷", "铁门巷", "滑板巷", "狐狸巷", "盲巷"],
}
const GATES := ["北门", "东门", "南门", "西门"]
const PLACES := {radio = "电台", armory = "军火库", jail = "俘虏营", power = "配电房", hq = "指挥部"}


static func fit(m: GameMap, p: TownPlan) -> void:
	m.plan = p
	m.gw = p.gw
	m.gh = p.gh
	for k: String in ["carve", "fill", "platforms", "ramps", "lintels", "spawn_pts", "spawn_yaws", "buy_rects", "site_rects", "site_centers", "plant_pts", "route_pts", "hold_pts"]:
		m.set(k, p.get(k).duplicate())
	for b: Array in p.breaches:                 # 封死的门洞上面还是墙
		m.lintels.append([b[0], b[1] + 0.05, 1, 0.9, Breach.HIGH, 4.6] if b[2] else [b[0] + 0.05, b[1], 0.9, 1, Breach.HIGH, 4.6])
	m.start_pts = p.starts
	m.buttresses = []
	m.weak_pts = [[], [], []]
	if p is BigPlan:
		m.place_pts = p.place_pts
	if p is BigPlan or p is WarPlan:
		m.lamp_shade = 12.0
		m.model_chunk = Vector2(13.5, 14.5)
		m.reach = [[44.0, 50.0, 56.0], [16.0, 22.0, 30.0], [48.0, 54.0, 60.0], [36.0, 40.0, 46.0], [30.0, 36.0, 44.0]]      # 镇子大，远处的小物件不画
	m.areas = _areas(p, m.map_id)
	m.signs = _signs(p, m.areas, LOOKS[look_of(m.map_id)].ink)
	if p is BigPlan:
		for q: Array in p.places:
			var name_: String = m.areas.filter(func(r: Array) -> bool: return r.slice(1) == q.slice(1, 5))[0][0]
			m.places.append({k = q[0], name = name_, at = m._c(q[10] + 0.5, q[11] + 0.5), look = m._c(q[5] + q[7] * 0.5, q[6] + q[8] * 0.5) + Vector3.UP * 1.5,
				rect = Rect2(q[1] * 2, q[2] * 2, q[3] * 2, q[4] * 2), core = Rect2(q[5] * 2, q[6] * 2, q[7] * 2, q[8] * 2), yaw = q[9] * PI / 2})


## 给每处起名字：不影响布局，所以另用一串随机数
static func _areas(p: TownPlan, id: String) -> Array:
	var g := RandomNumberGenerator.new()
	g.seed = p.turn * 100 + p.carve.size() + p.covers.size() * 1000
	var look := look_of(id)
	var used := {}
	var one := func(l: Array) -> String:
		var i := g.randi() % l.size()
		for k in l.size():
			var n: String = l[(i + k) % l.size()]
			if not used.has(n):
				used[n] = 1
				return n
		return l[i]
	var out := []
	for h: Array in p.halls:
		var n: String = one.call(HALLS[look][h[4]])
		out.append([n, h[0], h[1], h[2], h[3]])
		for d: Array in p.doors:
			if d[4] == p.halls.find(h):
				out.append([n, d[0], d[1], 1, 1])
	for r: Array in p.roofs:
		out.append(["屋顶", r[0], r[1], r[2], r[3]])
	for y: Array in p.yards:
		var n: String
		if PLACES.has(y[6]):
			n = PLACES[y[6]]
		elif y[6] == "gate":
			n = GATES[3 if y[0] < 4 else (1 if y[0] + y[2] > p.gw - 4 else (0 if y[1] < 4 else 2))]
		else:
			n = GATES[(p.turn + (2 if y[6] == "t" else 0)) % 4] if y[6] in ["t", "ct"] else one.call(YARDS[look][y[4]])
		if y[6] in ["a", "b"]:
			n = "%s 点·%s" % [y[6].to_upper(), n]
		out.append([n, y[0], y[1], y[2], y[3]])
	if p is WarPlan:                            # 田野按战壕、营地叫
		for i in range(7, 11):
			var q: Array = p.sectors[i]
			out.append([["西战壕", "中战壕", "东战壕", "营地"][i - 7], q[0], q[1] + (4 if i < 10 else 0), q[2], q[3] - (4 if i < 10 else 0)])
	var way := {}
	if p.tower:                                 # 离地标最近的街跟着它叫
		var mark: String = Landmarks.NAMES[mark_of(id)]
		var best := 9999
		var on := []
		for r: Array in p.roads:
			var d := absi(2 * r[0] + r[2] - 2 * p.tower[0] - p.tower[2]) + absi(2 * r[1] + r[3] - 2 * p.tower[1] - p.tower[3])
			if d < best:
				best = d
				on = r
		if on:
			way[on[4]] = mark + ("街" if on[5] > 2 else "巷")
	for r: Array in p.roads:
		if not way.has(r[4]):
			way[r[4]] = one.call(STREETS[look] if r[5] > 2 + p._wide else ALLEYS[look])
		out.append([way[r[4]], r[0], r[1], r[2], r[3]])
	for b: Array in p.breaches:
		out.append(["破墙口", b[0], b[1], 1, 1])
	return out


## 包点墙上和地上的大字，屋门上的招牌
static func _signs(p: TownPlan, areas: Array, ink: Color) -> Array:
	var out := []
	for d: Array in p.doors:
		var h: Array = p.halls[d[4]]
		var o := Vector2i(int(d[0] >= h[0] + h[2]) - int(d[0] < h[0]), int(d[1] >= h[1] + h[3]) - int(d[1] < h[1]))      # 门开向哪边
		var name_ := ""
		for a: Array in areas:
			if a[1] == h[0] and a[2] == h[1]:
				name_ = a[0]
				break
		if o.x * o.y == 0 and p.open_at(d[0] + o.x, d[1] + o.y):
			out.append([name_, Vector3(d[0] + 0.5 + o.x * 0.5, 0, d[1] + 0.5 + o.y * 0.5) * 2.0 + Vector3.UP * 3.95, atan2(o.x, o.y), 0.75, ink, false])
	for y: Array in p.yards:
		var i := ["a", "b"].find(y[6])
		if i < 0 and not PLACES.has(y[6]):
			continue
		var word: String = PLACES[y[6]] if i < 0 else "AB"[i]
		var col: Color = GameMap.SIGN_RED if i < 1 else GameMap.SIGN_BLUE
		var lift := 0.0
		for r: Array in p.platforms:
			if r[0] == y[0] and r[1] == y[1] and r[2] == y[2]:
				lift = r[4]
		for side in 4:                          # 四面墙各找一段够宽的
			var d: Vector2i = TownPlan.DIR[side]
			var n: int = y[2] if d.x == 0 else y[3]
			for k in range(1, n - 1):
				var c := Vector2i(y[0] + k, y[1] - 1 if d.y < 0 else y[1] + y[3]) if d.x == 0 else Vector2i(y[0] - 1 if d.x < 0 else y[0] + y[2], y[1] + k)
				if not p.open_at(c.x, c.y) and not p.open_at(c.x + absi(d.y), c.y + absi(d.x)):
					var q := Vector3(c.x + 1, 0, c.y + int(d.y < 0)) if d.x == 0 else Vector3(c.x + int(d.x < 0), 0, c.y + 1)
					out.append([word, q * 2.0 + Vector3.UP * (3.8 + lift), [0.0, -PI / 2, PI, PI / 2][side], 2.4 if i >= 0 else 1.1, col, false])
					break
		if i < 0:
			continue
		var s: Array = p.site_centers[i]
		out.append([word, Vector3(s[0] * 2, lift, s[1] * 2), 0.0, 2.6, col, true])
	return out
