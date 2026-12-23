extends Node
## 规则单元测试：godot --headless --path . res://tests/unit.tscn
var fails := 0
var n := 0
var g: Game

func ok(cond: bool, what: String) -> void:
	n += 1
	if not cond:
		fails += 1
		print("FAIL ", what)

func fresh(per := 2) -> void:
	if g:
		g.free()
	g = Game.new()
	add_child(g)
	g.setup(get_child(0))
	g.start_match(0, per, 1, false)
	for c in g.chars:
		c.controller = null
		c.cmd.fire = false

func _ready() -> void:
	seed(3)
	var map := GameMap.new()
	add_child(map)
	map.build(0)
	await get_tree().physics_frame
	# --- 经济与购买 ---
	fresh()
	var t := g.chars[0]
	var ct := g.chars[2]
	ok(t.money == 800 and ct.has_item("u45") and t.has_item("g9"), "开局 800 与默认手枪")
	ok(g.buy(t, "k47") == "资金不足", "买不起步枪")
	t.money = 5000
	ok(g.buy(t, "r4") == "本方不可购买", "阵营限制")
	ok(g.buy(t, "k47") == "" and t.money == 2300 and t.cur == "k47", "买 K47")
	ok(g.buy(t, "helmet") == "" and t.armor == 100 and t.helmet and t.money == 1300, "买头盔")
	ok(g.buy(t, "flash") == "" and g.buy(t, "flash") == "" and g.buy(t, "flash") != "", "闪光最多 2 个")
	ok(g.buy(t, "kit") != "" and g.price_of(t, "kevlar") == 650, "T 不能买拆弹器")
	g.buy_left = 0.0
	ok(g.buy(t, "he") != "", "购买时间已过")
	# --- 伤害 ---
	g.state = Game.State.LIVE
	ct.armor = 0
	g.damage(ct, t, 36, "k47", 1, Vector3.FORWARD)
	ok(ct.hp == 64, "无甲 36 伤害")
	ct.hp = 100
	ct.armor = 100
	g.damage(ct, t, 36, "k47", 1, Vector3.FORWARD)
	ok(ct.hp == 73 and ct.armor < 100, "有甲减伤 hp=%d" % ct.hp)
	ct.hp = 100
	ct.helmet = false
	g.damage(ct, t, 144, "k47", 0, Vector3.FORWARD)
	ok(not ct.alive and t.kills == 1, "爆头击杀")
	ok(g.items.size() >= 1, "死亡掉枪")
	# --- 射线命中部位 ---
	var ct2 := g.chars[3]
	ct2.global_position = Vector3(40, 0, 40)
	ct2.yaw = 0.0
	ct2.crouch = 0.0
	for p: Array in [[1.68, 0], [1.3, 1], [1.02, 2], [0.4, 3]]:
		var r := ct2.ray_hit(Vector3(40, p[0], 50), Vector3(40, p[0], 30))
		ok(not r.is_empty() and r.group == p[1], "命中部位 y=%.2f -> %s" % [p[0], str(r)])
	ok(ct2.ray_hit(Vector3(41, 1.3, 50), Vector3(41, 1.3, 30)).is_empty(), "偏 1 米不命中")
	# --- 全灭结束 ---
	g.damage(ct2, t, 500, "k47", 1, Vector3.FORWARD)
	g._check_elim()
	ok(g.state == Game.State.POST and g.score == [1, 0], "全灭后 T 得分")
	ok(g.chars[2].money == 800 + 1900, "首败奖励 1900，实际 %d" % g.chars[2].money)
	# --- 下包与拆包 ---
	fresh()
	g.state = Game.State.LIVE
	t = g.chars[0]
	ct = g.chars[2]
	for c in g.chars:
		c.has_bomb = c == t
	t.global_position = map.plant_spots(0)[0]
	ok(g.can_plant(t), "包点内可安放")
	t.has_bomb = false
	g.plant(t)
	ok(g.bomb.state == "planted" and g.bomb.site == 0, "已安放在 A")
	for c in [g.chars[0], g.chars[1]]:
		g.damage(c, ct, 500, "r4", 1, Vector3.FORWARD)
	g._check_elim()
	ok(g.state == Game.State.LIVE, "已下包时 T 全灭不结束")
	ct.global_position = g.bomb.pos + Vector3(0.6, 0, 0)
	ok(g.can_defuse(ct) and is_equal_approx(ct.defuse_need(), 10.0), "可拆包，无钳 10 秒")
	g.defused(ct)
	ok(g.score == [0, 1] and g.history[-1].reason == "defuse", "拆包后 CT 得分")
	# --- 爆炸 ---
	fresh()
	g.state = Game.State.LIVE
	t = g.chars[0]
	t.global_position = map.plant_spots(1)[0]
	g.plant(t)
	g.bomb.t = 0.001
	g._bomb_tick(0.1)
	ok(g.history.size() == 1 and g.history[0].reason == "bomb", "爆炸后 T 得分")
	# --- 换边、赛点、加时 ---
	fresh(1)
	for r in 24:
		g.state = Game.State.LIVE
		ok(g.swapped == (r >= 12), "第 %d 回合换边状态" % (r + 1))
		g._end_round(r % 2, "elim")
		if maxi(g.score[0], g.score[1]) >= g.target:
			break
		g._start_round()
	ok(g.score == [12, 12] and g.target == 16 and not g.swapped, "12:12 进入加时 %s target=%d swapped=%s" % [str(g.score), g.target, g.swapped])
	ok(g.chars[0].money >= 10000, "加时起始资金")
	# --- 弹道 ---
	var pat := Weapons.pattern("k47")
	ok(pat[0] == Vector2.ZERO and pat[8].y > 3.0 and absf(pat[20].y - pat[12].y) < 1.0, "K47 弹道先上抬后横扫 %s" % str(pat[8]))
	# --- 穿透 ---
	g.state = Game.State.LIVE
	print("unit: %d 项, 失败 %d" % [n, fails])
	get_tree().quit(1 if fails else 0)
