class_name NetControl
extends Node
## 房主机器上的远程玩家：按到达顺序逐条执行他的命令。

var c: Character
var ack := 0
var q: Array[Cmd] = []
var _credit := 8.0
var _fat := 0
var last_rx := 0           # 最近一次收到命令的时刻（帧）

func push(list: Array[Cmd]) -> void:
	last_rx = Net.tick
	for m in list:
		if m.seq > ack and (q.is_empty() or m.seq > q[-1].seq):
			q.append(m)
	if q.size() > 64:
		q = q.slice(-64)

## 每条命令对应加入者的一个物理帧。网络抖动后允许补跑，但总量不超过真实时间，防止加速
func drive(dt: float) -> void:
	_credit = minf(_credit + 1.0, 24.0)
	while not q.is_empty() and q[0].epoch != c.epoch & 255:      # 上一条命的操作
		ack = q.pop_front().seq
	_fat = _fat + 1 if q.size() >= 2 else 0
	var n := 1
	if q.size() > 8:
		n = 4
	elif q.size() > 3 or _fat > 32:      # 积压久了就消化掉，降低延迟
		n = 2
		_fat = 0
	if q.is_empty() and Net.tick - last_rx > 16:      # 断流：原地停下
		c.velocity = Vector3.ZERO
		c.cmd.use = false             # 不然会一直按着键救人
	while n > 0 and _credit >= 1.0 and not q.is_empty() and c.alive:
		var m: Cmd = q.pop_front()
		ack = m.seq
		n -= 1
		_credit -= 1.0
		c.cmd = m
		c.view = clampf(m.view, Net.tick - 32.0, Net.tick)
		Net.skip = c.peer
		Net.driving = c.peer
		c.step(dt)
		Net.skip = 0
		Net.driving = 0

func idle() -> void:
	while not q.is_empty():
		ack = q.pop_front().seq

func on_spawn() -> void:
	pass
