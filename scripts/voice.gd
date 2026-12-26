class_name Voice
## 敌人喊话：从说话的人头上发出来，隔墙会闷、远了听不见。录音在 assets/sfx/vo_嗓音_台词_序号.ogg，
## 由 tools/voice/gen_voice.py 生成。只在房主（或单机）上决定说不说，其他人跟着放。

## 台词 -> [嗓音, 几种说法]；嗓音 0 表示三个普通嗓音都有，按人分配
const LINES := {
	"spot": [0, 3], "nade": [0, 2], "reload": [0, 1], "down": [0, 2], "push": [0, 2],
	"call": [1, 2], "called": [1, 1],                       # 通讯兵
	"block": [2, 2], "laser": [3, 1], "courier": [1, 1],    # 盾兵、猎手、通讯员
	"boss_tu": [4, 4], "boss_ying": [5, 3],                 # 屠夫、老鹰
}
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
	if c == null or not is_instance_valid(c) or c.game == null or c.game.mirror or not LINES.has(key):
		return false
	if c.game != _game:                    # 新的一局
		_game = c.game
		_t.clear()
		_busy.clear()
		_cast.clear()
	var now := c.game.clock
	var must := key.begins_with("call") or key.begins_with("boss")
	_busy = _busy.filter(func(x: float) -> bool: return x > now)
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

static func clip(who: int, key: String, n: int) -> String:
	return "vo_%d_%s%d" % [who, key, n + 1]

## 全部录音的名字
static func clips() -> PackedStringArray:
	var out: PackedStringArray = []
	for k: String in LINES:
		for w: int in ([1, 2, 3] if LINES[k][0] == 0 else [LINES[k][0]]):
			for i in int(LINES[k][1]):
				out.append(clip(w, k, i))
	return out
