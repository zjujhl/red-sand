class_name Recorder
extends RefCounted
## 录像：把房主本来就会发给大家的那条流留最近一小段，挑出这一局最精彩的一击存成片段。
## 片段自带起点的全部现状，拿到哪台机器上都能原样重放。

const VER := 1                   # 片段格式变了就加一；对不上的不放
const STEP := 4                  # 每几帧记一份位置
const KEY := 192                 # 每几帧记一份全部现状
const KEEP := 1024               # 留最近多少帧
const LEAD := 176                # 从这一击之前多久放起
const TAIL := 112                # 放到之后多久
const CHAIN := 320               # 这么久之内的连续击倒算一串
const SKIP := ["title", "banner", "notice", "over", "rec", "died", "radio", "lost", "sc", "hit", "chat"]       # 只给人看的提示，不用录

var host: NetHost
var best := {}                   # 最精彩的一击：{score, clip}
var _keys: Array = []            # [时刻, 全部现状]
var _frames: Array = []          # [时刻, 所有角色]
var _evs: Array = []             # [时刻, 事件]
var _next := {}                  # 正等着录完后半段的那一击
var _runs := {}                  # 谁 -> 最近几次击倒的时刻

func _init(h: NetHost) -> void:
	host = h
	h.game.killed.connect(_on_kill)

func event(e: Array) -> void:
	if not e[0] in SKIP:
		_evs.append([Net.tick, e.duplicate(true)])

func wants() -> bool:
	return Net.tick % STEP == 0

func tick(body: PackedByteArray) -> void:
	if _keys.is_empty() or Net.tick - _keys[-1][0] >= KEY:
		_keys.append([Net.tick, host.full_state(0)])
	_frames.append([Net.tick, body])
	while _frames.size() > 1 and _frames[0][0] < Net.tick - KEEP:
		_frames.pop_front()
	while _keys.size() > 1 and _keys[1][0] < Net.tick - KEEP:
		_keys.pop_front()
	while not _evs.is_empty() and _evs[0][0] < Net.tick - KEEP - KEY:
		_evs.pop_front()
	if not _next.is_empty() and Net.tick >= _next.at + TAIL:
		cut()

## 后半段录够了，或者这一局结束了：存下来
func cut() -> void:
	if _next.is_empty():
		return
	var n := _next
	_next = {}
	var from: int = maxi(n.from, _frames[0][0]) if not _frames.is_empty() else 0
	var key: Array = []
	for k: Array in _keys:
		if k[0] <= from:
			key = k
	if key.is_empty():
		key = _keys[0]
		from = maxi(from, key[0])
	var g := host.game
	best = {score = n.score, clip = {v = VER, map = g.map_id, key = key[1], at = n.at, from = from, to = _frames[-1][0], by = n.by, who = n.who, tags = n.tags, weapon = n.weapon, name = n.name, loser = n.loser,
		frames = _frames.filter(func(f: Array) -> bool: return f[0] >= from - STEP * 2), evs = _evs.filter(func(e: Array) -> bool: return e[0] > key[0])}}

## 片段压成一份，好发给朋友；没有值得放的就是空的
func packed() -> PackedByteArray:
	cut()
	return pack(best.clip) if not best.is_empty() else PackedByteArray()

static func pack(clip: Dictionary) -> PackedByteArray:
	var raw := var_to_bytes(clip)
	var out := PackedByteArray()
	out.resize(4)
	out.encode_u32(0, raw.size())
	out.append_array(raw.compress(FileAccess.COMPRESSION_ZSTD))
	return out

## 不对的、版本不同的一律当作没有
static func unpack(b: PackedByteArray) -> Dictionary:
	if b.size() < 8 or b.decode_u32(0) > 8000000:
		return {}
	var raw := b.slice(4).decompress(b.decode_u32(0), FileAccess.COMPRESSION_ZSTD)
	if raw.is_empty():
		return {}
	var c: Variant = bytes_to_var(raw)
	return c if c is Dictionary and c.get("v", 0) == VER else {}

# ---------- 哪一击最精彩 ----------

func _on_kill(i: Dictionary) -> void:
	var a: Character = i.attacker
	var v: Character = i.victim
	var g := host.game
	if a == null or a == v or a.team == v.team or g.state == Game.State.OVER or _frames.is_empty():
		return
	var humans := g.chars.filter(func(c: Character) -> bool: return c.is_player)
	if g.exped and a.team != 1 or not g.exped and not g.dm and not humans.is_empty() and not a.is_player and humans.all(func(c: Character) -> bool: return c.team != a.team):
		return                                # 只放自己这边的
	if g.dm and not a.is_player and not humans.is_empty():
		return
	var run: Array = _runs.get_or_add(a.cid, [])
	run.append(Net.tick)
	while run[0] < Net.tick - CHAIN:
		run.pop_front()
	var out := rate(i, run.size())
	var s: float = out[0]
	if s < maxf(best.get("score", 0.0), _next.get("score", 0.0)):
		return
	if not _next.is_empty() and _next.by != a.cid:
		cut()
	_next = {score = s, at = Net.tick, from = maxi(mini(run[0] - 64, Net.tick - LEAD), Net.tick - CHAIN - 96), by = a.cid, who = v.cid, tags = out[1], weapon = i.weapon, name = a.display_name, loser = v.display_name}

## [分数, 写在画面上的几个词]
func rate(i: Dictionary, chain: int) -> Array:
	var a: Character = i.attacker
	var v: Character = i.victim
	var g := host.game
	var s := 10.0 + (25.0 if a.is_player else 0.0)
	var tags := []
	if chain >= 2:
		s += [14.0, 30.0, 50.0, 75.0][mini(chain, 5) - 2]
		tags.append("%s连杀" % ["", "", "双", "三", "四", "五"][mini(chain, 5)] if chain < 6 else "%d 连杀" % chain)
	if g.exped and v == (g as ExpGame).chief:
		s += 25.0
		tags.append("击毙" + v.display_name)
	elif v.special != "":
		s += 8.0
	if i.head:
		s += 8.0
		tags.append("爆头")
	if i.wall:
		s += 12.0
		tags.append("穿墙")
	var d := a.global_position.distance_to(v.global_position)
	if d > 28.0 and WeaponModel.GUNS.has(i.weapon) and not i.weapon in Weapons.NADES:
		s += 6.0 if d < 45.0 else 12.0
		tags.append("%d 米" % int(d))
	if i.weapon == "knife":
		s += 20.0
		tags.append("近身")
	if not a.grounded:
		s += 8.0
		tags.append("空中")
	if a.hp <= 25 and a.alive:
		s += 8.0
		tags.append("残血")
	if not g.exped and not g.dm and g.team_chars(v.team).filter(func(c: Character) -> bool: return c.alive and c != v).is_empty():
		s += 8.0
	return [s, tags.slice(0, 3)]
