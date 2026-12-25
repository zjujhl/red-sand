class_name Expedition
extends RefCounted
## 一次小队远征：队员、关卡、强化与经过。只存在内存里，退出就结束。

const ROLES := {
	"assault": {name = "突击手", gun = "r4", nades = ["flash", "he"], text = "枪法最稳，愿意打头阵"},
	"sniper": {name = "神枪手", gun = "n96", nades = ["smoke"], text = "远处一枪一个，怕被近身"},
	"engineer": {name = "爆破手", gun = "c9", nades = ["he", "inc", "smoke"], text = "唯一带拆弹器的人：拆弹 5 秒，别人要 10 秒"},
	"lead": {name = "队长", gun = "", nades = ["flash", "he", "smoke"], text = "带队的人，武器自己挑"},
	"recruit": {name = "补充兵", gun = "v10", nades = [], text = "顶替阵亡队员的人，只有一把冲锋枪"},
	"medic": {name = "医护兵", gun = "v10", nades = ["smoke", "flash"], text = "身边的人会一直回血到满"},
}
const PERKS := {
	"drone": {name = "侦察无人机", text = "每 14 秒扫描一次，50 米内的敌人隔着墙也标出来，持续 4 秒。"},
	"quiet": {name = "消音器", text = "全队的枪声只传 18 米。动作快一点，整个据点都不知道你们来了。"},
	"mortar": {name = "迫击炮", text = "每关两次：把准星指向露天的地方，按 %s，三秒后炮弹落下。", key = "cmd3"},
	"medic": {name = "医护兵加入", text = "多一名队员。他在身边时，所有人会一直回血到满。"},
	"rush": {name = "越战越勇", text = "你每打倒一人回 20 点生命，之后 4 秒跑得更快。"},
}
const KINDS := {
	"raid": {name = "突袭", goal = "找到并击毙头目", text = "头目躲在 A 点或 B 点，身边有护卫。枪一响，附近的人都会围过来，拖久了还有增援。"},
	"hold": {name = "死守", goal = "守住据点", text = "敌人会一波一波压上来。别让他们占住据点，撑过所有进攻。"},
	"bomb": {name = "拆弹与撤离", goal = "拆掉炸药包，然后撤离", text = "先杀进包点拆弹，再赶到撤离点。追兵会越来越多，没上车的人就留下了。"},
}
const STAGES := ["raid", "hold", "bomb"]
const GUNS := ["r4", "c9", "s12", "n96"]
const DIFFS := ["简单", "普通", "困难"]

var diff := 1
var gun := "r4"
var stage := 0
var maps: Array = []
var captain := {}                # 队长的资料，格式同队员；队长每关都会回来
var members: Array = []          # {name, role, alive, kills, rank, died, who, by}：who 是哪位真人（身份），by 是他的名字
var recruits: Array = []         # 联机：自己的队员没了的人，之后以补充兵上场
var humans := 1                  # 几名真人，人多敌人也多
var perks: Array = []
var log: Array = []              # 每关 {kind, map, win, why, secs, kills, lost}
var over := false
var won := false
var _names := Game.NAMES.duplicate()

func _init(first_map := "town") -> void:
	_names.shuffle()
	var rest: Array = GameMap.LIST.map(func(m: Dictionary) -> String: return m.id).filter(func(id: String) -> bool: return id != first_map)
	rest.shuffle()
	maps = [first_map] + rest
	captain = _new("队长", "lead")
	for r: String in ["assault", "sniper", "engineer"]:
		_hire(r)

static func _new(who: String, role: String) -> Dictionary:
	return {name = who, role = role, alive = true, kills = 0, rank = 0, died = {}, who = "", by = ""}

func _hire(role: String) -> void:
	members.append(_new(_names.pop_back(), role))

# ---------- 联机：真人与队员 ----------

const SENT := ["diff", "gun", "stage", "maps", "captain", "members", "recruits", "humans", "perks", "log", "over", "won"]

## 发给其他人看的一份（不含身份）
func dump() -> Dictionary:
	var d := {}
	for k: String in SENT:
		d[k] = get(k)
	d = d.duplicate(true)
	for m: Dictionary in d.members + d.recruits + [d.captain]:
		m.erase("who")
	return d

static func from(d: Dictionary) -> Expedition:
	var r := Expedition.new()
	for k: String in SENT:
		if d.has(k):
			r.set(k, d[k])
	return r

## 这名玩家这一关是谁：自己的队员还在就是他；没了就是补充兵；新来的人接一名机器人队员。
## here 是现在房间里所有人的身份，走掉的人留下的队员可以给别人
func seat(token: String, who: String, here: Array, want := -1) -> Dictionary:
	for m: Dictionary in alive():
		if m.who == token:
			m.by = who
			return m
	var had := members.any(func(m: Dictionary) -> bool: return m.who == token)
	if not had:
		var free := alive().filter(func(m: Dictionary) -> bool: return m.who == "" or not m.who in here)
		if want >= 0 and want < members.size() and members[want] in free:
			free = [members[want]]
		if not free.is_empty():
			free[0].who = token
			free[0].by = who
			return free[0]
	for m: Dictionary in recruits:
		if m.who == token:
			m.alive = true
			m.by = who
			return m
	var r := _new("补充兵", "recruit")
	r.who = token
	r.by = who
	recruits.append(r)
	return r

## 队员的叫法：代号，由真人扮演的加上他的名字
static func label(m: Dictionary) -> String:
	if m.role in ["lead", "recruit"]:
		return m.by if m.by != "" else m.name
	return m.name + ("（%s）" % m.by if m.by != "" else "")

func kind() -> String:
	return STAGES[stage]

func map_id() -> String:
	return maps[stage]

func alive() -> Array:
	return members.filter(func(m: Dictionary) -> bool: return m.alive)

func has(p: String) -> bool:
	return p in perks

## 三个没拿过的强化
func offers() -> Array:
	var l: Array = PERKS.keys().filter(func(p: String) -> bool: return not p in perks)
	l.shuffle()
	return l.slice(0, 3)

func take(p: String) -> void:
	if p in perks:
		return
	perks.append(p)
	if p == "medic":
		_hire("medic")

## 一关打完：活下来的人升一级，枪法更好
func finish(win: bool, why: String, secs: float, kills: int, lost: Array) -> void:
	log.append({kind = kind(), map = map_id(), win = win, why = why, secs = secs, kills = kills, lost = lost})
	if not win or stage == STAGES.size() - 1:
		over = true
		won = win
		return
	for m: Dictionary in alive():
		m.rank += 1
	stage += 1

static func map_name(id: String) -> String:
	for m: Dictionary in GameMap.LIST:
		if m.id == id:
			return m.name
	return id

static func perk_text(p: String) -> String:
	var d: Dictionary = PERKS[p]
	return d.text % ("[" + Settings.key(d.key) + "]") if d.has("key") else d.text

## 地图上“出生点”这种叫法只适合对战
static func place(n: String) -> String:
	if n.contains("出生点"):
		return n.get_slice("·", 1) if n.contains("·") else ("出发点" if n.begins_with("T") else "后方营地")
	return n

## 队员是怎么死的，一句话
static func fate(m: Dictionary) -> String:
	if m.alive:
		return "活着回来了"
	var d: Dictionary = m.died
	var at := "第 %d 关" % (int(d.get("stage", 0)) + 1)
	if d.get("left", false):
		return at + "没赶上撤离，留在了" + Expedition.map_name(d.map)
	var s := at + ("在" + place(d.place) if str(d.get("place", "")) != "" else "")
	if str(d.get("by", "")) != "":
		var how: String = Weapons.d(d.w).name if Weapons.DATA.has(d.w) else "爆炸"
		if how.unicode_at(0) < 128:
			how = how.get_slice(" ", 0) + " "
		s += "被%s用%s%s打倒" % [d.by, " " if how.unicode_at(0) < 128 else "", how]
		s += "，爆头" if d.get("head", false) else ""
		if float(d.get("dist", 0.0)) > 1.0:
			s += "，隔着 %d 米" % roundi(d.dist)
	else:
		s += {"bomb": "被炸药包炸死", "fall": "摔死"}.get(d.get("w", ""), "被爆炸波及")
	return s
