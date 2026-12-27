class_name Expedition
extends RefCounted
## 一次小队远征：队员、关卡、强化与经过。每打完一关存一次盘，退出后可以接着打。

const ROLES := {
	"assault": {name = "突击手", gun = "r4", nades = ["flash", "he"], text = "枪法最稳，愿意打头阵"},
	"sniper": {name = "神枪手", gun = "n96", nades = ["smoke"], text = "远处一枪一个，怕被近身"},
	"engineer": {name = "爆破手", gun = "c9", nades = ["he", "inc", "smoke"], text = "唯一带拆弹器的人：拆弹 5 秒，别人要 10 秒"},
	"lead": {name = "队长", gun = "", nades = ["flash", "he", "smoke"], text = "带队的人，武器自己挑"},
	"recruit": {name = "补充兵", gun = "v10", nades = [], text = "顶替阵亡队员的人，只有一把冲锋枪"},
	"medic": {name = "医护兵", gun = "v10", nades = ["smoke", "flash"], text = "身边的人会一直回血到满"},
}
## 真人自己挑的专长。枪另外挑，不跟着专长走
const SPECS := {
	"assault": {name = "突击手", text = "换子弹快四分之一"},
	"sniper": {name = "神枪手", text = "准星压住敌人半秒，就给全队标出他"},
	"engineer": {name = "爆破手", text = "拆弹快一倍，多带一颗手雷和一颗燃烧弹"},
	"medic": {name = "医护兵", text = "身边的人一直回血到满，救人快一倍"},
}
const KIT := ["flash", "he", "smoke"]          # 真人带的投掷物
## 三种打法，每种三样。带 key 的是道具：按键使用，每关有次数
const STYLES := {"sneak": "潜入", "trap": "陷阱", "storm": "强攻"}
const PERKS := {
	"quiet": {name = "消音器", style = "sneak", text = "你和机器人队员的枪声只传 18 米。动作快一点，整个据点都不知道你们来了。"},
	"sync": {name = "同步开火", style = "sneak", uses = 3, text = "每关三次：按 %s 标出最多三个敌人，队员各瞄一个，你一开枪同时动手。"},
	"decoy": {name = "诱饵", style = "sneak", uses = 2, text = "每关两次：按 %s 在准星处放假枪声，引开附近的守军，不会拉响警报。"},
	"mortar": {name = "迫击炮", style = "trap", uses = 2, text = "每关两次：把准星指向露天的地方，按 %s，三秒后炮弹落下。"},
	"charge": {name = "遥控炸药", style = "trap", uses = 3, text = "每关三包：按 %s 放在面前，再按一次引爆。守路口、断追兵都好用。"},
	"drone": {name = "侦察无人机", style = "trap", uses = 2, text = "每关两次：按 %s 扫描 60 米，隔着墙也标出敌人，持续 10 秒。"},
	"fire": {name = "火攻", style = "storm", text = "你和机器人队员每人多带两颗燃烧弹，而且不怕火。"},
	"rush": {name = "越战越勇", style = "storm", text = "你或机器人队员每打倒一个敌人，自己回 20 点生命，之后 4 秒跑得更快。"},
	"armor": {name = "重甲", style = "storm", text = "你和机器人队员受到的伤害减少五分之一。"},
}
## 同一种打法凑够两样、三样，再多给一点好处
const SETS := {
	"sneak": ["敌人要多看一会儿才认出你", "打还没发现你们的敌人，伤害翻倍"],
	"trap": ["每样道具每关多用一次", "被标出来的敌人多受三成伤害"],
	"storm": ["换子弹快五分之一", "每关一次，快倒下时撑住，留 30 点生命"],
}
const TOOLS := ["sync", "decoy", "mortar", "charge", "drone"]
const KINDS := {
	"raid": {name = "突袭", goal = "找到并击毙头目", text = "头目躲在 A 点或 B 点，身边有护卫。枪一响，附近的人都会围过来，拖久了还有增援。"},
	"hold": {name = "死守", goal = "守住据点", text = "先有 25 秒布置，之后敌人一波一波压上来，每波来之前会说从哪边来。别让他们占住据点。"},
	"bomb": {name = "拆弹与撤离", goal = "拆掉炸药包，然后撤离", text = "先杀进包点拆弹，再赶到撤离点。追兵会越来越多，没上车的人就留下了。"},
	"ambush": {name = "伏击", goal = "截住通讯员", text = "一名通讯员带着护卫穿过镇子。到他会经过的地方埋伏好。惊动了他，他会先躲一阵，再抄近路跑向终点等车。"},
	"loot": {name = "搜刮", goal = "抢补给，然后撤离", text = "镇上有三箱补给。拿到一箱就能走，每多拿一箱多一样奖励，但每拿一箱来的敌人也更多。"},
	"rescue": {name = "营救", goal = "救出被俘的人", text = "先解开他的绳子，再护着他走到撤离点。他要是死了，任务就失败。"},
	"hq": {name = "端掉指挥部", goal = "击毙指挥官，然后撤离", text = "最后一关。指挥官身边全是好手，得手之后剩下的人都会来追你们。"},
	"town": {name = "一镇一夜", goal = "击毙指挥官，天亮前撤走", text = "一整夜都在这座镇子里。先打哪处你来定，做完一处就挑一样强化、治好伤；也可以直接去找指挥官，只是他人手多、装备好。"},
}
const MODES := {"town": "一镇一夜", "": "五关远征"}
const LENGTH := 5
## 情报：改变敌人的打法和装备。risk 为 1 的奖励多一样
const INTEL := {
	"": {name = "没有异常", text = "", risk = 0},
	"calm": {name = "守军松懈", text = "敌人发现你们之后，要过一会儿才来得及喊人。", risk = 0},
	"armor": {name = "重甲守军", text = "每个敌人都有护甲和头盔。", risk = 1},
	"snipe": {name = "有神枪手", text = "几名敌人带着 N96，小心长通道。", risk = 1},
	"nades": {name = "弹药充足", text = "敌人人人带着投掷物。", risk = 1},
	"fast": {name = "增援很近", text = "敌人的增援来得更快。", risk = 1},
	"crowd": {name = "加派人手", text = "比平时多几名敌人。", risk = 1},
	"night": {name = "夜间行动", text = "谁都看不远。敌人打着手电；你开枪、开手电也会暴露。", risk = 1},
}
const GIFTS := {
	"perk": {name = "强化", text = "三选一"},
	"recruit": {name = "新队员", text = "多一个人"},
	"supply": {name = "补给", text = "治好所有的伤，下一关每人多带一颗手雷"},
	"person": {name = "救出的人", text = "加入小队"},
}
## 特殊敌人：每关一两名，打法各不相同
const FOES := {
	"radio": {name = "通讯兵", text = "背着天线。你们暴露后他会呼叫增援，要喊 8 秒。先打掉他，增援就不来了。"},
	"hunter": {name = "猎手", text = "狙击手。瞄准你时有一道红色激光，看见就躲。开完枪他会换地方。"},
	"shield": {name = "盾兵", text = "正面子弹打不动。打脚、绕到侧面、扔雷，或者等他换子弹。"},
}
## 最后一关的指挥官，出发时就定了
const BOSSES := {
	"tu": {name = "屠夫", short = "一身重甲，端着霰弹枪压过来", text = "一身重甲，端着霰弹枪朝你们压过来。拉开距离，边退边打。", armor = "他的重甲没了"},
	"ying": {name = "老鹰", short = "狙击手，在几个位置之间换着打", text = "狙击手，在几个位置之间换着打。他一换地方就追上去，近身他就慌。", armor = "他没有护甲"},
}
## 前几关能怎么削弱他。同样的只算一次，护卫可以一直减
const CUTS := {
	"guards": {name = "少两名护卫"},
	"armor": {name = "没有护甲"},
	"where": {name = "知道他在哪"},
	"chase": {name = "追兵减半"},
}
const CUT_OF := {"raid": "guards", "hold": "chase", "bomb": "chase", "ambush": "where", "loot": "armor", "rescue": "where"}
const MATES := 4                 # 队员最多几名（不算队长）
const GUNS := ["r4", "c9", "s12", "n96"]
const DIFFS := ["简单", "普通", "困难"]
## 加码：打赢一次普通或困难就解锁下一级，逐级叠加
const LADDER := [
	"敌人都有护甲",
	"每关多一名特殊敌人",
	"倒下的人只能等 15 秒",
	"敌人增援更快",
	"指挥官更耐打，多两名护卫",
]

var diff := 1
var ladder := 0                  # 加码到第几级
var daily := ""                  # 每日远征的日期；同一天所有人的路线、指挥官、队员都一样
var retries := 0                 # 每日远征：一关打到一半退出、又从头来了几次，每次扣 200 分
var practice := false            # 每日远征打过之后再练，不计成绩
var dice := RandomNumberGenerator.new()
var gun: String:                 # 队长的枪、强化，单机时就是你的
	get: return captain.gun
	set(x): captain.gun = x
var mode := ""                   # "" 五关远征；"town" 一镇一夜：只有一关，打一整夜
var stage := 0
var now := {}                    # 这一关 {kind, map, intel, gifts, who}
var cards: Array = []            # 下一关可以选的路线，格式同上
var due: bool:                   # 还有一样强化没挑
	get: return captain.due
	set(x): captain.due = x
var stock := false               # 补给：下一关每人多一颗手雷
var captain := {}                # 队长的资料，格式同队员；队长每关都会回来
var members: Array = []          # {name, role, alive, kills, rank, died, who, by}：who 是哪位真人（身份），by 是他的名字
var recruits: Array = []         # 联机：自己的队员没了的人，之后以补充兵上场
var humans := 1                  # 几名真人，人多敌人也多
var perks: Array:
	get: return captain.perks
	set(x): captain.perks = x
var boss := "tu"                 # 最后一关的指挥官
var cuts: Array = []             # 已经怎么削弱了他
var log: Array = []              # 每关 {kind, map, win, why, secs, kills, lost}
var over := false
var won := false
var _names := Game.NAMES.duplicate()

func _init(first_map := "town", day := "") -> void:
	daily = day
	_roll("start")
	_mix(_names)
	boss = _one(BOSSES.keys())
	captain = _new("队长", "lead")
	captain.gun = "r4"
	captain.spec = "assault"
	for r: String in ["assault", "sniper", "engineer"]:
		_hire(r)
	deal(first_map)
	choose(0 if INTEL[cards[0].intel].risk == 0 else 1, true)      # 默认走稳的那条

# ---------- 骰子：每日远征的每一步都从日期算出来 ----------

func _roll(what: String) -> void:
	if daily == "":
		dice.randomize()
	else:
		dice.seed = hash("%s %d %s" % [daily, stage, what])

func _one(l: Array) -> Variant:
	return l[dice.randi() % l.size()]

func _mix(l: Array) -> void:
	for i in range(l.size() - 1, 0, -1):
		var j := dice.randi() % (i + 1)
		var x: Variant = l[i]
		l[i] = l[j]
		l[j] = x

static func today() -> String:
	return Time.get_date_string_from_system()

func hard(n: int) -> bool:
	return ladder >= n

## 倒下的人等多久
func down_time() -> float:
	return 15.0 if hard(3) else 25.0

static func _new(who: String, role: String) -> Dictionary:
	return {name = who, role = role, alive = true, kills = 0, rank = 0, died = {}, who = "", by = "", hurt = false, saved = false, perks = [], due = false, offer = [], gun = "", spec = "", set_up = false}

func _hire(role: String) -> Dictionary:
	members.append(_new(_name(), role))
	return members[-1]

func _name() -> String:
	var used := members.map(func(m: Dictionary) -> String: return m.name)
	_names = _names.filter(func(n: String) -> bool: return not n in used)
	if _names.is_empty():
		return "新兵"
	var looks := alive().map(func(m: Dictionary) -> int: return look(m.name))
	for n: String in _names:                  # 队里长得不一样的人先来
		if looks.count(look(n)) == 0:
			_names.erase(n)
			return n
	return _names.pop_back()

## 每个名字固定一副长相、一种嗓音
static func look(n: String) -> int:
	return maxi(Game.NAMES.find(n), 0) % 3

## 关在敌人那里的陌生人，救出来就跟着你们干
func stranger() -> Dictionary:
	return _new(_name(), _missing())

## 队里缺什么人就来什么人
func _missing() -> String:
	var have := alive().map(func(m: Dictionary) -> String: return m.role)
	for r: String in ["medic", "engineer", "assault", "sniper"]:
		if not r in have:
			return r
	return "assault"

# ---------- 联机：真人与队员 ----------

const SENT := ["mode", "diff", "ladder", "daily", "practice", "retries", "places", "stage", "now", "cards", "stock", "captain", "members", "recruits", "humans", "boss", "cuts", "log", "over", "won"]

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
	if r.daily != "":                     # 之后补进来的人也按日期排
		r._names = Expedition.new("", r.daily)._names
	return r

# ---------- 存盘：单机、开房各一份 ----------

const FORMAT := 1

static func _file(slot: String) -> String:         # solo、room、daily
	return "user://expedition_%s.save" % slot

func save(online: bool) -> void:
	var slot := "room" if online else ("daily" if daily != "" else "solo")
	if practice:
		return
	if over:
		forget(slot)
		return
	var d := {}
	for k: String in SENT:
		d[k] = get(k)
	var text := var_to_str({format = FORMAT, version = Net.version, run = d})
	if Web.on:                                # 网页版写进 localStorage：存完马上关页面也不丢
		JavaScriptBridge.eval("(()=>{try{localStorage.setItem('%s',%s)}catch(e){}})()" % [_key(slot), JSON.stringify(text)])
		return
	var f := FileAccess.open(_file(slot), FileAccess.WRITE)
	if f:
		f.store_string(text)

static func _key(slot: String) -> String:
	return "red-sand-expedition-" + slot

static func _read(slot: String) -> String:
	if Web.on:
		return str(JavaScriptBridge.eval("(()=>{try{return localStorage.getItem('%s')||''}catch(e){return ''}})()" % _key(slot)))
	return FileAccess.get_file_as_string(_file(slot)) if FileAccess.file_exists(_file(slot)) else ""

static func forget(slot: String) -> void:
	if Web.on:
		JavaScriptBridge.eval("(()=>{try{localStorage.removeItem('%s')}catch(e){}})()" % _key(slot))
	if FileAccess.file_exists(_file(slot)):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_file(slot)))

## 上次没打完的那一轮；没有、坏了、或者是旧格式都返回 null
static func saved(slot: String) -> Expedition:
	var text := _read(slot)
	if text == "":
		return null
	var d: Variant = str_to_var(text)
	if not d is Dictionary or d.get("format", 0) != FORMAT or not d.get("run") is Dictionary or not d.run.has_all(SENT.filter(func(k: String) -> bool: return k not in ["mode", "ladder", "daily", "practice", "retries", "places"])):    # 0.14 以前的存档没有这几样
		return null
	return from(d.run)

## 一句话说明打到哪了
func progress() -> String:
	if mode == "town":
		var done: Array = now.get("town", {}).get("done", [])
		return "一镇一夜，做完 %d 处，%d 名队员，%s" % [done.size(), alive().size(), DIFFS[diff] + (" 加码 %d" % ladder if ladder > 0 else "")]
	return "第 %d 关，%d 名队员，%s" % [stage + 1, alive().size(), DIFFS[diff] + (" 加码 %d" % ladder if ladder > 0 else "")]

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
			settle(free[0])
			return free[0]
	for m: Dictionary in recruits:
		if m.who == token:
			m.alive = true
			m.by = who
			return m
	var r := _new("补充兵", "recruit")
	r.who = token
	r.by = who
	for m: Dictionary in members:             # 人倒下了，本事还在
		if m.who == token:
			r.perks = m.perks.duplicate()
			r.spec = spec(m)
	if r.perks.is_empty():
		r.perks = perks.duplicate()
	recruits.append(r)
	return r

## 中途来的人接过一名机器人队员：他已经有的强化一起接过来
func settle(m: Dictionary) -> void:
	m.set_up = false
	if m.perks.is_empty():
		m.perks = perks.duplicate()

## 这名玩家是谁；还没上过场则为空
func person(token: String) -> Dictionary:
	for m: Dictionary in recruits + members:
		if m.who == token and token != "":
			return m
	return {}

## 真人带来的枪和专长。专长开打之后就不再改
func equip(m: Dictionary, g: String, s: String) -> void:
	if g in GUNS:
		m.gun = g
	if m.set_up or m.role == "recruit" or not SPECS.has(s):
		return
	m.set_up = true
	m.spec = s
	if m.role != "lead":
		m.role = s

static func spec(m: Dictionary) -> String:
	return m.spec if m.role in ["lead", "recruit"] else m.role

static func style_n(l: Array, style: String) -> int:
	return l.filter(func(p: String) -> bool: return PERKS[p].style == style).size()

## 凑齐了哪几条套装好处
static func sets_of(l: Array) -> Array:
	var out := []
	for s: String in SETS:
		for i in 2:
			if style_n(l, s) >= i + 2:
				out.append([s, i, SETS[s][i]])
	return out

## 队员的叫法：代号，由真人扮演的加上他的名字
static func label(m: Dictionary) -> String:
	if m.role in ["lead", "recruit"]:
		return m.by if m.by != "" else m.name
	return m.name + ("（%s）" % m.by if m.by != "" else "")

func kind() -> String:
	return now.kind

func map_id() -> String:
	return now.map

func alive() -> Array:
	return members.filter(func(m: Dictionary) -> bool: return m.alive)

## 没赶上撤离、落在敌人手里的人
func captives() -> Array:
	return members.filter(func(m: Dictionary) -> bool: return not m.alive and m.died.get("left", false))

func has(p: String) -> bool:                 # 机器人队员跟队长一样
	return p in perks

## 越往后敌人越强：第一关 0，最后一关 2
func heat() -> float:
	return minf(step() * 0.5, 2.0)

## 打到第几步了：五关远征数关，一镇一夜数做完几处
func step() -> int:
	return stage if mode == "" else now.get("town", {}).get("done", []).size()

# ---------- 一镇一夜 ----------

## 新的一夜。loaded 是已经载入的图：外观挑同一套素材的，网页版不用等下载
static func night(loaded := "") -> Expedition:
	var r := Expedition.new(loaded if loaded != "" else "town")
	r.mode = "town"
	r.new_town(loaded)
	return r

func new_town(loaded := "") -> void:
	var looks: Array = Towns.LOOKS.keys()
	var same := looks.filter(func(l: String) -> bool: return Towns.LOOKS[l].pack == Towns.pack(loaded))
	if not same.is_empty() and Web.on:
		looks = same
	stage = 0
	cards = []
	cuts = []
	places = {}
	now = {kind = "town", map = Towns.big(_one(looks)), intel = "", gifts = [], foes = ["hunter", "shield"], cut = ""}

## 又欠每个人一样强化
func owe() -> void:
	for m: Dictionary in crew():
		m.owed = m.get("owed", 0) + 1
		_offer(m)

func _offer(m: Dictionary) -> void:
	if m.get("owed", 0) > 0 and m.offer.is_empty():
		m.offer = offers(m)
		m.due = not m.offer.is_empty()

func pick(p: String, m: Dictionary) -> void:
	take(p, m)
	m.owed = m.get("owed", 1) - 1
	_offer(m)

# ---------- 路线 ----------

var places := {}               # 第几关 -> 那一关两张卡各在哪

## 这一关去哪：两座没去过的新镇子，外观尽量不同；一轮里最多有一张卡是手工图。
## 第一关挑和 loaded（已经载入的图）同一套素材的，网页版不用等下载
func _places(loaded := "") -> Array:
	if places.has(stage):
		return places[stage]
	var been := []
	for l: Array in places.values():
		been.append_array(l)
	var looks: Array = Towns.LOOKS.keys()
	_mix(looks)
	if stage == 0 and looks.any(func(l: String) -> bool: return Towns.LOOKS[l].pack == Towns.pack(loaded)):
		looks = looks.filter(func(l: String) -> bool: return Towns.LOOKS[l].pack == Towns.pack(loaded))
	var out := []
	var tries := 0
	while out.size() < 2:
		tries += 1
		var id := Towns.make(_one(Seeds.LIST), looks[out.size() % looks.size()])
		var old: Array = (been + out).filter(Towns.is_town)
		if old.any(func(o: String) -> bool: return Towns.seed_of(o) == Towns.seed_of(id)):
			continue
		# 尽量不穿一样的打扮：一轮里每座都看得出是新地方
		if tries < 60 and old.any(func(o: String) -> bool: return Towns.look_of(o) == Towns.look_of(id) and Towns.suit_of(o) == Towns.suit_of(id)):
			continue
		if tries < 60 and out.size() == 1 and Towns.time_of(out[0]) == Towns.time_of(id):
			continue
		out.append(id)
	if stage > 0 and stage < LENGTH - 1 and been.all(Towns.is_town) and dice.randi() % 3 == 0:
		out[dice.randi() % 2] = _one(GameMap.LIST).id
	places[stage] = out
	return out

## 发下一关的路线卡：一张稳，一张险
func deal(loaded := "") -> void:
	if daily != "":
		_plan()
		return
	_roll("deal")
	var maps := _places(loaded)
	if stage >= LENGTH - 1:
		cards = [{kind = "hq", map = maps[0], intel = "", gifts = [], foes = ["shield", "radio"] + (["hunter"] if hard(2) else []), cut = ""}]
		return
	var pool := ["raid", "hold", "bomb", "ambush", "loot", "rescue"]
	if alive().size() >= MATES:
		pool.erase("rescue")
	pool.erase(now.get("kind", ""))
	_mix(pool)
	if not captives().is_empty() and "rescue" in pool:       # 有自己人在他们手里，总有一张是去救他
		pool.erase("rescue")
		pool.insert(dice.randi() % 2, "rescue")
	_cards(pool, maps)

## 每日远征：任务按日期排好，不看前面怎么选的，所以每个人看到的路都一样
func _plan() -> void:
	var at := stage
	stage = 0
	_roll("plan")
	stage = at
	var pool := ["raid", "hold", "bomb", "ambush", "loot"]
	_mix(pool)
	_roll("place")
	var maps := _places()
	_roll("deal")
	if stage >= LENGTH - 1:
		cards = [{kind = "hq", map = maps[0], intel = "", gifts = [], foes = ["shield", "radio"] + (["hunter"] if hard(2) else []), cut = ""}]
		return
	_cards([pool[stage * 2 % 5], pool[(stage * 2 + 1) % 5]], maps)

func _cards(pool: Array, maps: Array) -> void:
	cards = []
	var who := FOES.keys()
	_mix(who)
	for i in 2:
		var k: String = pool[i]
		var c := {kind = k, map = maps[i], intel = "", gifts = ["person" if k == "rescue" else "perk"]}
		if i == 1:
			var l: Array = INTEL.keys().filter(func(x: String) -> bool: return INTEL[x].risk == 1 and not (x == "fast" and k in ["hold", "ambush"]))
			c.intel = _one(l)
			c.gifts.append(_gift(c.gifts) if daily == "" else _one(["supply", "recruit"]))
		elif k not in ["hold", "ambush"] and dice.randf() < 0.5:
			c.intel = "calm"
		if k == "rescue":
			var cap := captives()
			c.who = cap[0].name if not cap.is_empty() else ""
		c.cut = cut_of(k)
		if not cards.is_empty() and cards[0].cut == c.cut:       # 两条路削弱的不一样才值得挑
			var rest := ["armor", "where", "chase"].filter(func(x: String) -> bool: return not x in cuts)
			if c.cut != "guards":
				c.cut = "guards"
			elif not rest.is_empty():
				c.cut = _one(rest)
		# 两张卡打头的特殊敌人不一样；死守没有通讯兵，敌人本来就一波波来
		var l := who.filter(func(f: String) -> bool: return not (f == "radio" and k == "hold"))
		if not cards.is_empty() and l[0] == cards[0].foes[0]:
			l.push_back(l.pop_front())
		c.foes = l.slice(0, (1 if stage < 2 else 2) + int(hard(2)))
		cards.append(c)
	_mix(cards)

func cut_of(k: String) -> String:
	var c: String = CUT_OF.get(k, "")
	return "guards" if c in cuts else c

func cut_text(c: String) -> String:
	return BOSSES[boss].armor if c == "armor" else CUTS[c].name

## 指挥官现在被削弱成什么样
func cuts_text() -> String:
	var l := []
	for c: String in CUTS:
		var n := cuts.count(c)
		if n > 0:
			l.append("少 %d 名护卫" % (n * 2) if c == "guards" else cut_text(c))
	return "，".join(l)

## 再加一样什么奖励
func _gift(have: Array) -> String:
	var l := []
	if not "perk" in have and not offers().is_empty():
		l.append("perk")
	if not "supply" in have:
		l.append("supply")
	if not "recruit" in have and alive().size() + int("person" in have) < MATES:
		l.append("recruit")
	if l.is_empty() and "perk" in have:         # 都给过了：直接再送一样强化
		var o := offers().filter(func(p: String) -> bool: return not "perk:" + p in have)
		return "perk:" + o[0] if not o.is_empty() else ""
	return _one(l) if not l.is_empty() else ""

## 走哪条路。peek 只是先看着（还能改），牌留着
func choose(i: int, peek := false) -> void:
	now = cards[clampi(i, 0, cards.size() - 1)].duplicate(true)
	if not peek:
		cards = []

## 三个没拿过的强化。已经走了某种打法，就至少有一样是同一路的
func offers(m := captain) -> Array:
	var own: Array = m.perks
	var l: Array = PERKS.keys().filter(func(p: String) -> bool: return not p in own and not (p == "sync" and humans > alive().size()))      # 全是真人时没有队员能同时开枪
	if daily != "":
		_roll("offer")
		l = PERKS.keys()                      # 先按日期洗好整副牌，再去掉已经有的
		_mix(l)
		l = l.filter(func(p: String) -> bool: return not p in own)
	else:
		_mix(l)
	var out := l.slice(0, 3)
	if not own.is_empty():
		var mine: Array = own.map(func(p: String) -> String: return PERKS[p].style)
		var same := l.filter(func(p: String) -> bool: return PERKS[p].style in mine)
		if not same.is_empty() and not out.any(func(p: String) -> bool: return p in same):
			out[0] = same[0]
	return out

func take(p: String, m := captain) -> void:
	m.due = false
	m.offer = []
	if p != "" and not p in m.perks:
		m.perks.append(p)

## 上一关在场的真人，单机就是队长一个
func crew() -> Array:
	return [captain] + (members + recruits).filter(func(m: Dictionary) -> bool: return m.by != "")

## 一关打完：活下来的人升一级，发奖励，亮出下一关的路线。got 是搜刮到几箱
func finish(win: bool, why: String, secs: float, kills: int, lost: Array, got := 1) -> void:
	var e := {kind = kind(), map = map_id(), win = win, why = why, secs = secs, kills = kills, lost = lost, gifts = []}
	log.append(e)
	stock = false
	if not win or mode != "" or stage >= LENGTH - 1:
		over = true
		won = win
		return
	if now.get("cut", "") != "":
		cuts.append(now.cut)
		e.cut = now.cut
	var medic := alive().any(func(m: Dictionary) -> bool: return m.role == "medic")
	for m: Dictionary in alive() + [captain]:
		if not is_same(m, captain):
			m.rank += 1
		m.hurt = m.saved and not medic            # 这一关被救起来过，下一关带着伤
		m.saved = false
	var gifts: Array = now.gifts.duplicate()
	for i in got - 1:
		gifts.append(_gift(gifts))
	for p: String in gifts:
		match p:
			"perk":
				for m: Dictionary in crew():
					m.due = true
			"supply":
				stock = true
				for m: Dictionary in alive() + [captain]:
					m.hurt = false
			"recruit":
				if alive().size() < MATES:
					e.new = _hire(_missing()).name
				elif daily != "":                    # 队伍满了，换成治伤的补给
					stock = true
					gifts[gifts.find("recruit")] = "supply"
					for m: Dictionary in alive() + [captain]:
						m.hurt = false
	for p: String in gifts:
		if p.begins_with("perk:"):
			for m: Dictionary in crew():          # 已经有这样的人换一样别的
				var q := p.get_slice(":", 1)
				var l := offers(m)
				if not q in m.perks:
					m.perks.append(q)
				elif not l.is_empty():
					m.perks.append(l[0])
	for m: Dictionary in crew():
		m.offer = offers(m) if m.due else []
		m.due = not m.offer.is_empty()
	e.gifts = gifts.filter(func(p: String) -> bool: return p != "")
	stage += 1
	deal()

static func perk_text(p: String) -> String:
	var d: Dictionary = PERKS[p]
	return d.text % ("[" + Settings.key("tool_" + p) + "]") if d.has("uses") else d.text

static func gift_text(l: Array) -> String:
	return " + ".join(l.filter(func(p: String) -> bool: return p != "").map(func(p: String) -> String: return GIFTS[p].name if GIFTS.has(p) else "强化“%s”" % PERKS[p.get_slice(":", 1)].name))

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
	var at := "第 %d 关" % (int(d.get("stage", 0)) + 1) if not d.get("night", false) else ""
	if d.get("left", false):
		return at + "没赶上撤离，在%s被俘" % Towns.title(d.map)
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

# ---------- 每日远征的成绩 ----------

## 过一关 1000 分，过得快最多再加 240；活着的队员每人 150，每打倒一人 10
func score() -> int:
	var n := 0
	for l: Dictionary in log:
		n += int(l.kills) * 10
		if l.win:
			n += 1000 + clampi(240 - int(l.secs), 0, 240)
	return maxi(0, n + alive().size() * 150 - retries * 200)

func result() -> Dictionary:
	var out := {day = daily, score = score(), stages = log.filter(func(l: Dictionary) -> bool: return l.win).size(), left = alive().size(), kills = 0, secs = 0}
	if mode == "town":                         # 做完一处也算过一关
		out.stages += now.get("town", {}).get("done", []).size()
	for l: Dictionary in log:
		out.kills += int(l.kills)
		out.secs += int(l.secs)
	return out

const DIGITS := "23456789ABCDEFGHJKLMNPQRSTUVWXYZ"          # 去掉容易看错的 0 O 1 I
const FIELDS := [["day", 14], ["score", 14], ["stages", 3], ["left", 3], ["kills", 8], ["secs", 13]]
const EPOCH := 1767225600        # 2026-01-01

static func _day_no(day: String) -> int:
	return int(Time.get_unix_time_from_datetime_string(day) - EPOCH) / 86400

static func _check(bits: int) -> int:
	return hash("red sand %d" % bits) & 0xff

## 成绩码 RSD-XXXXX-XXXXX-XXX：55 位成绩加 8 位校验。只防抄错，不防作假
static func code(r: Dictionary) -> String:
	var bits := 0
	for f: Array in FIELDS:
		bits = bits << int(f[1]) | clampi(_day_no(r.day) if f[0] == "day" else r[f[0]], 0, (1 << int(f[1])) - 1)
	var all := bits << 8 | _check(bits)
	var s := ""
	for i in 13:
		s = DIGITS[all & 31] + s
		all = all >> 5 & 0x07ffffffffffffff
	return "RSD-%s-%s-%s" % [s.left(5), s.substr(5, 5), s.right(3)]

## 从一段话里找出成绩码；不对则为空
static func read_code(text: String) -> Dictionary:
	var t := text.to_upper()
	var at := t.find("RSD-")
	if at < 0:
		return {}
	var s := t.substr(at + 4, 15).replace("-", "")
	if s.length() != 13:
		return {}
	var all := 0
	for ch in s:
		var n := DIGITS.find(ch)
		if n < 0:
			return {}
		all = all << 5 | n
	var bits := all >> 8 & 0x00ffffffffffffff
	if _check(bits) != all & 0xff:
		return {}
	var out := {}
	for i in range(FIELDS.size() - 1, -1, -1):
		out[FIELDS[i][0]] = bits & (1 << int(FIELDS[i][1])) - 1
		bits = bits >> int(FIELDS[i][1])
	out.day = Time.get_date_string_from_unix_time(EPOCH + out.day * 86400)
	return out

static func result_text(r: Dictionary) -> String:
	return "%d 分，%s，用时 %d 分 %02d 秒，打倒 %d 人，%d 名队员活着" % [r.score, "五关全过" if r.stages >= LENGTH else "过了 %d 关" % r.stages, r.secs / 60, int(r.secs) % 60, r.kills, r.left]
