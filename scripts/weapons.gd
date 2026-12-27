class_name Weapons
## 武器数据表。伤害、射速等数值在这里统一调。

enum Slot { PRIMARY, SECONDARY, KNIFE, NADE, BOMB }

const U := 0.0254  # 1 游戏单位 = 1 英寸

# team: 0=仅T 1=仅CT -1=都可购买
# spread 单位是度：[站立, 蹲下, 跑动附加, 空中附加, 每发附加, 恢复秒数]
# pen: 护甲穿透比；range: 每 12.7m 的伤害保留比例；wall: 可穿透厚度(米)
const DATA := {
	"knife": {name = "匕首", slot = Slot.KNIFE, price = 0, team = -1, dmg = 40, rpm = 120, auto = true, mag = 0, reserve = 0, reload = 0.0,
		speed = 250, pen = 0.85, range = 1.0, spread = [0, 0, 0, 0, 0, 0.1], reward = 1500, draw = 0.5, wall = 0.0, snd = "knife_swing", kick = [0.0, 0.0]},
	"g9": {name = "G9 手枪", slot = Slot.SECONDARY, price = 200, team = 0, dmg = 30, rpm = 400, auto = false, mag = 20, reserve = 120, reload = 2.2,
		speed = 240, pen = 0.47, range = 0.86, spread = [0.42, 0.32, 1.1, 5.0, 0.55, 0.28], reward = 300, draw = 0.6, wall = 0.25, snd = "shot_g9", kick = [0.45, 0.12]},
	"u45": {name = "U45 手枪", slot = Slot.SECONDARY, price = 200, team = 1, dmg = 35, rpm = 352, auto = false, mag = 12, reserve = 36, reload = 2.2,
		speed = 240, pen = 0.505, range = 0.91, spread = [0.34, 0.26, 1.4, 5.5, 0.6, 0.3], reward = 300, draw = 0.6, wall = 0.25, snd = "shot_u45", kick = [0.55, 0.12]},
	"hawk": {name = "猎鹰 .50", slot = Slot.SECONDARY, price = 700, team = -1, dmg = 53, rpm = 230, auto = false, mag = 7, reserve = 35, reload = 2.2,
		speed = 230, pen = 0.93, range = 0.84, spread = [0.28, 0.2, 3.6, 9.0, 2.6, 0.55], reward = 300, draw = 0.7, wall = 0.6, snd = "shot_hawk", kick = [2.3, 0.4]},
	"v10": {name = "V10 冲锋枪", slot = Slot.PRIMARY, price = 1200, team = -1, dmg = 27, rpm = 857, auto = true, mag = 30, reserve = 120, reload = 2.1,
		speed = 240, pen = 0.6, range = 0.86, spread = [0.6, 0.48, 1.0, 4.5, 0.18, 0.32], reward = 600, draw = 0.7, wall = 0.3, snd = "shot_v10", kick = [0.34, 0.2]},
	"s12": {name = "S12 霰弹枪", slot = Slot.PRIMARY, price = 1500, team = -1, dmg = 21, pellets = 8, cone = 2.7, rpm = 72, auto = false, mag = 7, reserve = 32, reload = 0.56, shell = true,
		speed = 222, pen = 0.6, range = 0.66, spread = [0.4, 0.3, 1.2, 3.5, 0.6, 0.4], reward = 900, draw = 0.8, wall = 0.12, snd = "shot_s12", kick = [2.4, 0.3]},
	"k47": {name = "K47 突击步枪", slot = Slot.PRIMARY, price = 2700, team = 0, dmg = 36, rpm = 600, auto = true, mag = 30, reserve = 90, reload = 2.5,
		speed = 215, pen = 0.775, range = 0.98, spread = [0.26, 0.18, 4.4, 10.0, 0.22, 0.38], reward = 300, draw = 0.9, wall = 0.7, snd = "shot_k47", kick = [0.62, 0.42]},
	"r4": {name = "R4 突击步枪", slot = Slot.PRIMARY, price = 2900, team = 1, dmg = 33, rpm = 666, auto = true, mag = 30, reserve = 90, reload = 3.0,
		speed = 225, pen = 0.7, range = 0.97, spread = [0.24, 0.16, 3.8, 9.5, 0.19, 0.36], reward = 300, draw = 0.9, wall = 0.6, snd = "shot_r4", kick = [0.5, 0.33]},
	"n96": {name = "N96 狙击枪", slot = Slot.PRIMARY, price = 4750, team = -1, dmg = 115, rpm = 41, auto = false, mag = 5, reserve = 30, reload = 3.6,
		speed = 200, speed_zoom = 100, pen = 0.975, range = 0.99, spread = [3.2, 2.6, 6.0, 14.0, 1.0, 0.4], spread_zoom = [0.05, 0.04, 7.0, 14.0, 0.5, 0.4],
		zoom = [40.0, 12.0], reward = 100, draw = 1.2, wall = 0.9, snd = "shot_n96", kick = [2.6, 0.2]},
	"he": {name = "高爆手雷", slot = Slot.NADE, price = 300, team = -1, speed = 245, draw = 0.5, reward = 300, max = 1},
	"flash": {name = "闪光弹", slot = Slot.NADE, price = 200, team = -1, speed = 245, draw = 0.5, reward = 300, max = 2},
	"smoke": {name = "烟雾弹", slot = Slot.NADE, price = 300, team = -1, speed = 245, draw = 0.5, reward = 300, max = 1},
	"bomb": {name = "炸药包", slot = Slot.BOMB, price = 0, team = 0, speed = 250, draw = 0.5, reward = 300},
	"molly": {name = "燃烧瓶", slot = Slot.NADE, price = 400, team = 0, speed = 245, draw = 0.6, reward = 300, max = 1, fire = true},
	"inc": {name = "燃烧弹", slot = Slot.NADE, price = 500, team = 1, speed = 245, draw = 0.5, reward = 300, max = 1, fire = true},
	"c9": {name = "C9 冲锋枪", slot = Slot.PRIMARY, price = 1900, team = -1, dmg = 30, rpm = 720, auto = true, mag = 32, reserve = 96, reload = 2.6,
		speed = 230, speed_zoom = 165, pen = 0.68, range = 0.93, spread = [0.46, 0.36, 1.5, 6.0, 0.17, 0.33], spread_zoom = [0.20, 0.15, 2.4, 8.0, 0.15, 0.33],
		zoom = [44.0], reward = 600, draw = 0.8, wall = 0.35, snd = "shot_c9", kick = [0.42, 0.22]},
	"m80": {name = "M80 机枪", slot = Slot.PRIMARY, price = 5200, team = -1, dmg = 34, rpm = 680, auto = true, mag = 100, reserve = 200, reload = 5.2,
		speed = 195, pen = 0.75, range = 0.98, spread = [0.62, 0.24, 5.2, 11.0, 0.10, 0.34], reward = 300, draw = 1.3, wall = 0.8, snd = "shot_m80", kick = [0.44, 0.34]},
}

## 武器编号（联机时用一个字节表示）
static var IDS: Array = DATA.keys()

const NADES := ["he", "flash", "smoke", "molly", "inc"]
const GEAR := {
	"kevlar": {name = "防弹衣", price = 650},
	"helmet": {name = "防弹衣+头盔", price = 1000},
	"kit": {name = "拆弹器", price = 400},
}

static var _patterns := {}

static func d(id: String) -> Dictionary:
	return DATA[id]

static func default_pistol(team: int) -> String:
	return "g9" if team == 0 else "u45"

## 固定弹道：第 n 发时子弹相对准星的累计偏移（度，x 向右，y 向上）
static func pattern(id: String) -> PackedVector2Array:
	if _patterns.has(id):
		return _patterns[id]
	var k: Array = DATA[id].kick
	var up: float = k[0]
	var side: float = k[1]
	var out := PackedVector2Array()
	var p := Vector2.ZERO
	var phase: float = {"k47": 0.4, "r4": 2.4, "v10": 1.2, "c9": 3.3, "m80": 5.1}.get(id, 0.0)
	for i in 40:
		out.append(p)
		if i < 9:
			# 前 9 发主要上抬，先快后慢
			p.y += up * lerpf(1.35, 0.55, i / 9.0) * (0.55 if i == 0 else 1.0)
			p.x += side * 0.28 * sin(i * 0.9 + phase)
		else:
			# 之后左右横扫，高度基本保持
			p.y += up * 0.06 * sin(i * 1.7)
			p.x += side * 1.15 * sin((i - 9) * 0.42 + phase)
	_patterns[id] = out
	return out

## 单把枪的实例状态
class Inst:
	var id: String
	var ammo: int
	var reserve: int
	func _init(i: String) -> void:
		id = i
		ammo = DATA[i].get("mag", 0)
		reserve = DATA[i].get("reserve", 0)
	func data() -> Dictionary:
		return DATA[id]
