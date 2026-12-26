class_name Cmd
## 一个物理帧的操作输入。玩家和机器人都只产生 Cmd，联机时同步的也是它。
var move := Vector2.ZERO   # x 右 y 前
var yaw := 0.0
var pitch := 0.0
var jump := false
var crouch := false
var walk := false
var fire := false
var fire2 := false
var reload := false
var use := false
var lamp := true           # 手电开着，只在夜间行动里有用
var sel := 0               # 换武器：Weapons.IDS 序号 + 1，0 表示不换

# 以下只在联机时使用
var seq := 0               # 命令序号，同时是散布的随机种子
var epoch := 0             # 第几次重生；旧生命的命令作废
var view := 0.0            # 发出命令时画面对应的房主时刻（帧），用于延迟补偿

const SIZE := 23

func write(b: StreamPeerBuffer) -> void:
	b.put_u32(seq)
	b.put_u8(epoch & 255)
	b.put_u8(int(jump) | int(crouch) << 1 | int(walk) << 2 | int(fire) << 3 | int(fire2) << 4 | int(reload) << 5 | int(use) << 6 | int(lamp) << 7)
	b.put_8(roundi(clampf(move.x, -1.0, 1.0) * 127.0))
	b.put_8(roundi(clampf(move.y, -1.0, 1.0) * 127.0))
	b.put_u8(sel)
	b.put_float(yaw)
	b.put_float(pitch)
	b.put_float(view)
	b.put_u16(0)

static func read(b: StreamPeerBuffer) -> Cmd:
	var c := Cmd.new()
	c.seq = b.get_u32()
	c.epoch = b.get_u8()
	var f := b.get_u8()
	c.jump = f & 1
	c.crouch = f & 2
	c.walk = f & 4
	c.fire = f & 8
	c.fire2 = f & 16
	c.reload = f & 32
	c.use = f & 64
	c.lamp = f & 128
	c.move.x = b.get_8() / 127.0
	c.move.y = b.get_8() / 127.0
	c.sel = b.get_u8()
	c.yaw = b.get_float()
	c.pitch = b.get_float()
	c.view = b.get_float()
	b.get_u16()
	if not is_finite(c.yaw) or not is_finite(c.pitch) or not is_finite(c.view):   # 不信任网络数据
		c.yaw = 0.0
		c.pitch = 0.0
		c.view = 0.0
	c.yaw = wrapf(c.yaw, -PI, PI)
	c.pitch = clampf(c.pitch, -1.55, 1.55)
	if c.sel > Weapons.IDS.size():
		c.sel = 0
	return c

## 经过一次编解码，保证本地预测用的数值与房主收到的完全一致
func wire() -> Cmd:
	var b := StreamPeerBuffer.new()
	write(b)
	b.seek(0)
	return Cmd.read(b)
