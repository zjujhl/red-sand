class_name Voice
## 敌人喊话与队员报点：从说话的人头上发出来，隔墙会闷、远了听不见。录音在 assets/sfx/vo_嗓音_台词_序号.ogg，
## 由 tools/voice/gen_voice.py 生成。只在房主（或单机）上决定说不说，其他人跟着放。

## 台词 -> [嗓音, 几种说法]；嗓音 0 表示三个普通嗓音都有，按人分配
const LINES := {
	"spot": [0, 3], "nade": [0, 2], "reload": [0, 1], "down": [0, 2], "push": [0, 2],
	"press": [0, 2], "flank": [0, 2], "hurt": [0, 2], "wall": [0, 2],       # 压制、绕侧、受伤后撤、炸墙
	"call": [1, 2], "called": [1, 1],                       # 通讯兵
	"block": [2, 2], "laser": [3, 1], "courier": [1, 1],    # 盾兵、猎手、通讯员
	"boss_tu": [4, 4], "boss_ying": [5, 3],                 # 屠夫、老鹰
}
## 敌人的话配字幕用的文字，与 tools/voice/gen_voice.py 里念的一致
const TEXT := {
	"spot": ["发现敌人！", "在那边！", "这里有人！"], "nade": ["吃我一雷！", "扔雷了！"], "reload": ["掩护我，换弹！"],
	"down": ["倒了一个！", "我们的人倒了！"], "push": ["压上去！", "别让他们跑了！"],
	"press": ["压住他！", "别让他露头！"], "flank": ["我从侧面绕！", "包抄他们！"], "hurt": ["我中弹了！", "往后撤！"],
	"wall": ["炸墙！退后！", "把墙炸开！"],
	"call": ["呼叫增援！", "快派人来！"], "called": ["增援马上到！"], "block": ["就这点本事？", "推上去！"],
	"laser": ["看到你了。"], "courier": ["快走！"],
	"boss_tu": ["过来啊！", "就凭你们？", "我还没倒下！", "都给我上！"], "boss_ying": ["别动。", "换个地方。", "你跑不掉。"],
}
## 小队队员的话，三个嗓音（6-8）都有。text 与无线电文字逐字对应的才列在 SAME_TEXT 里，按文字选说法
const MATE := {
	"brief": 1, "see": 3, "chief": 1, "kill": 3, "down": 1, "lost": 1, "save": 1, "thanks": 1,
	"defuse": 1, "reload": 1, "nade": 1, "roger": 2, "go": 1, "clear": 1, "leave": 1,
}
const SAME_TEXT := {"放倒一个": 0, "解决了": 1, "倒了一个": 2}
const URGENT := ["down", "lost", "save", "chief"]      # 敌人正喊着也要说
const EACH := 4.0                # 同一个人隔这么久才再开口
const SAME := 3.0                # 同一句话
const LONG := 1.6                # 一句话大约多长：同时最多两个人在说

static var _t := {}              # 说话的人 / 台词 -> 上次的时刻
static var _busy: Array[float] = []
static var _cast := {}           # cid -> 嗓音
static var _last := {}           # 台词 -> 上次用的说法
static var _game: Game

## 说一句。返回有没有真的说出口
static func say(c: Character, key: String, reach := 38.0) -> bool:
	if not LINES.has(key) or not _ready_for(c):
		return false
	var now := c.game.clock
	var must := key.begins_with("call") or key.begins_with("boss")
	if _busy.size() >= 2 or now - _t.get(c.cid, -99.0) < EACH or not must and now - _t.get(key, -99.0) < SAME:
		return false
	var l: Array = LINES[key]
	var who: int = l[0] if l[0] > 0 else _cast.get(c.cid, c.cid % 3 + 1)
	_cast[c.cid] = who if who < 4 else _cast.get(c.cid, c.cid % 3 + 1)
	var n := randi() % int(l[1])
	if l[1] > 1 and n == _last.get(key, -1):
		n = (n + 1) % int(l[1])
	_last[key] = n
	_t[c.cid] = now
	_t[key] = now
	_busy.append(now + LONG)
	Sfx.at(clip(who, key, n), c.head_pos(), reach, 2.0, 0.02)
	return true

## 小队的机器人说一句；真人不替他开口。有人在喊时让一让，急事除外。text 为同时显示的无线电文字
static func mate(c: Character, key: String, text := "") -> bool:
	if not MATE.has(key) or not _ready_for(c) or c.is_player:
		return false
	var now := c.game.clock
	if _busy.size() >= (2 if key in URGENT else 1) or now - _t.get(c.cid, -99.0) < 2.0 or now - _t.get("m_" + key, -99.0) < SAME:
		return false
	var i := Game.NAMES.find(c.display_name)
	_t[c.cid] = now
	_t["m_" + key] = now
	_busy.append(now + LONG)
	Sfx.at(clip(6 + (i if i >= 0 else c.cid) % 3, "m_" + key, SAME_TEXT.get(text, randi() % int(MATE[key]))), c.head_pos(), 60.0, 2.0, 0.02)
	return true

static func _ready_for(c: Character) -> bool:
	if c == null or not is_instance_valid(c) or c.game == null or c.game.mirror:
		return false
	if c.game != _game:                    # 新的一局
		_game = c.game
		_t.clear()
		_busy.clear()
		_cast.clear()
	_busy = _busy.filter(func(x: float) -> bool: return x > _game.clock)
	return true

static func clip(who: int, key: String, n: int) -> String:
	return "vo_%d_%s%d" % [who, key, n + 1]

## 录音名字 -> 敌人喊的这句话；队员的话无线电里已经有文字，返回空
static func text(n: String) -> String:
	var k := n.get_slice("_", 2) if n.count("_") == 2 else n.substr(5)
	var i := k.right(1).to_int() - 1
	return TEXT.get(k.left(-1), [""])[maxi(i, 0)] if TEXT.has(k.left(-1)) else ""

## 全部录音的名字
static func clips() -> PackedStringArray:
	var out: PackedStringArray = []
	for k: String in LINES:
		for w: int in ([1, 2, 3] if LINES[k][0] == 0 else [LINES[k][0]]):
			for i in int(LINES[k][1]):
				out.append(clip(w, k, i))
	for k: String in MATE:
		for w in 3:
			for i in int(MATE[k]):
				out.append(clip(6 + w, "m_" + k, i))
	return out
