extends Node
## 规则单元测试：godot --headless --path . res://tests/unit.tscn -- map=town|port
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
	var id := "town"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("map="):
			id = a.substr(4)
	var map := GameMap.create(id)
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
	# --- 火 ---
	fresh()
	t = g.chars[0]; ct = g.chars[2]
	var mate := g.chars[1]
	t.money = 5000; ct.money = 5000
	ok(g.buy(t, "inc") == "本方不可购买" and g.buy(t, "molly") == "" and g.buy(t, "molly") == "携带数量已满", "燃烧瓶仅进攻方、最多一个")
	ok(g.buy(ct, "molly") == "本方不可购买" and g.buy(ct, "inc") == "", "燃烧弹仅防守方")
	g.state = Game.State.LIVE
	var fp: Vector3 = g.floor_at(g.map.spawns(0)[0] + Vector3.UP)
	for c in g.chars:
		c.global_position = fp + Vector3(0, 0, 0)
	g.chars[3].global_position = fp + Vector3(0, 40, 0)
	ct.armor = 100
	var nd := Nade.new()
	nd.id = "molly"; nd.thrower = t; nd.game = g; nd.uid = 5
	g.add_child(nd)
	nd.global_position = fp + Vector3.UP * 0.1
	g.nade_pop(nd)
	ok(g.fires.size() == 1 and g.fires[0].pts.size() >= 12, "落地起火，蔓延 %d 处" % (g.fires[0].pts.size() if g.fires.size() else 0))
	var flat := true
	for q: Vector3 in g.fires[0].pts:
		if g.floor_at(q + Vector3.UP * 0.1).distance_to(q) > 0.05 or Vector2(q.x - fp.x, q.z - fp.z).length() > Game.FIRE_R + 0.3:
			flat = false
	ok(flat, "火焰都贴在地面上且不超出范围")
	var burn := func(sec: float) -> void:
		for k in int(sec * 64):
			g.clock += 1.0 / 64.0
			g._tick += 1
			g._burn_tick()
	burn.call(1.0)
	ok(ct.hp > 70 and ct.hp < 90, "踩火第一秒较轻 hp=%d" % ct.hp)
	var h1 := ct.hp
	burn.call(1.0)
	ok(h1 - ct.hp >= 36 and h1 - ct.hp <= 44 and ct.armor == 100, "之后每秒约 40 点且无视护甲，扣了 %d" % (h1 - ct.hp))
	ok(mate.hp == 100 and t.hp < 100, "队友无伤，扔的人自己会被烧")
	ok(g.fire_dist(ct.global_position, ct) < 0.3 and g.fire_dist(mate.global_position, mate) == INF, "只对会被烧到的人算危险")
	var sk := Nade.new()
	sk.id = "smoke"; sk.thrower = ct; sk.game = g; sk.uid = 6
	g.add_child(sk)
	sk.global_position = fp + Vector3.UP * 0.1
	g.nade_pop(sk)
	ok(g.fires.is_empty(), "烟雾弹灭火")
	var n2 := Nade.new()
	n2.id = "inc"; n2.thrower = ct; n2.game = g; n2.uid = 7
	g.add_child(n2)
	n2.global_position = fp + Vector3(1, 0.1, 0)
	g.nade_pop(n2)
	ok(g.fires.is_empty(), "落在烟雾里烧不起来")
	g.smokes.clear()
	g.nade_pop(n2)
	g.clock += Game.FIRE_TIME + 0.1
	g._smoke_fire_tick()
	ok(g.fires.is_empty(), "到时间自行熄灭")
	for n: Node in [nd, sk, n2]:
		n.queue_free()
	# --- C9：开镜连发不掉镜 ---
	fresh()
	t = g.chars[0]
	t.money = 5000
	ok(g.buy(t, "c9") == "" and t.cur == "c9", "买 C9")
	g.state = Game.State.LIVE
	t.draw_t = 0.0
	t.cmd.fire2 = true
	t._weapon_tick(1.0 / 64.0, false)
	ok(t.zoom == 1 and t.spread() < 0.25, "右键开镜，散布变小 %.2f" % t.spread())
	t.cmd.fire2 = false
	t._weapon_tick(1.0 / 64.0, false)
	t._shoot(Weapons.d("c9"))
	ok(t.zoom == 1 and t._rezoom == 0, "连发时保持开镜")
	t.cmd.fire2 = true
	t._weapon_tick(1.0 / 64.0, false)
	ok(t.zoom == 0, "再按一次关镜")
	t.cmd.fire2 = false
	ok(Weapons.IDS.find("bomb") == 12 and Weapons.IDS.size() < 128, "武器编号没有错位")
	ok(t.pack_state().size() == Character.STATE_SIZE, "联机状态长度 %d" % t.pack_state().size())
	# --- 霰弹枪 ---
	fresh()
	t = g.chars[0]; ct = g.chars[2]
	g.state = Game.State.LIVE
	t.money = 5000
	ok(g.buy(t, "s12") == "" and t.inst().ammo == 7, "买霰弹枪")
	var sp0: Vector3 = g.map.spawns(0)[0]
	t.global_position = sp0
	var fw := Basis(Vector3.UP, t.yaw) * Vector3.FORWARD
	ct.global_position = sp0 + fw * 3.0
	ct.armor = 0
	t.draw_t = 0.0; t.next_fire = 0.0; t.pitch = -0.08
	t._shoot(Weapons.d("s12"))
	ok(t.inst().ammo == 6 and (not ct.alive or ct.hp <= 40), "近距离一枪重伤 hp=%d" % ct.hp)
	t.next_fire = 0.0; t.reload_t = 0.0; t.inst().ammo = 4
	var r0: int = t.inst().reserve
	t.start_reload()
	for k in 40:
		t._weapon_tick(1.0 / 64.0, false)
	ok(t.inst().ammo == 5 and t.inst().reserve == r0 - 1 and t.reload_t > 0.0, "逐发装填")
	for k in 160:
		t._weapon_tick(1.0 / 64.0, false)
	ok(t.inst().ammo == 7 and t.reload_t <= 0.0, "装满停止")
	# --- 接管队友 ---
	fresh(3)
	g.state = Game.State.LIVE
	var p := g.chars[0]
	var b := g.chars[1]
	p.is_player = true; g.player = p
	ok(not g.take_over(p, b), "活着不能接管")
	b.hp = 57; b.money = 900; b.give("k47"); b.has_bomb = true; b.inst().ammo = 11
	var bp := b.global_position
	p.alive = false
	ok(g.take_over(p, b) and p.alive and not b.alive, "接管队友")
	ok(p.hp == 57 and p.cur == "k47" and p.inst().ammo == 11 and p.has_bomb and not b.has_bomb and p.global_position.distance_to(bp) < 0.1, "继承血量、武器、弹药、炸药包与位置")
	ok(g.alive_count(0) == 2, "存活人数正确")
	# --- 指令 ---
	var br: TeamBrain = g.brain[0]
	ok(g.chars[2].controller == null, "测试机器人无控制器")
	# 下命令的人倒了，“原地防守”就作废；包掉在箱子上也捡得到
	g._make_bot(g.chars[2])
	g.chars[2].controller.on_spawn()
	br.command(p, "hold")
	ok(g.chars[2].controller._obey(0.01), "原地防守")
	p.alive = false
	ok(not g.chars[2].controller._obey(0.01) and br.order.is_empty(), "下命令的人倒了就各打各的")
	b = g.chars[2]
	b.global_position = map.spawns(0)[0]
	for c in g.chars:
		c.has_bomb = false
	g._clear_bomb()
	var top := b.global_position + Vector3(0.95, 1.25, 0)
	g.bomb = {state = "dropped", node = g._bomb_node(top, 0.0), pos = top, t = 0.0}
	g._bomb_tick(0.1)
	ok(b.has_bomb, "站在箱子边捡得到箱子上的炸药包")
	# --- 赛制与加时 ---
	fresh(1)
	g.set_length(5)
	ok(g.target == 5 and g.next_swap == 4, "先赢 5 回合：第 4 回合后换边")
	g.round_no = 4
	g.score = [4, 3]
	g.state = Game.State.LIVE
	g._end_round(1 if not g.swapped else 0, "elim")
	ok(g.score == [4, 4] and g.target == 8 and g.next_swap == 4, "4:4 进入加时 %s 目标 %d" % [str(g.score), g.target])
	g.round_no = 8
	g.next_swap = 8
	g._start_round()
	ok(g.next_swap == 11 and g.chars[0].money == 10000, "加时每 3 回合换边，资金 10000")
	g.free()
	g = Game.new()
	add_child(g)
	g.setup(map)
	g.start_intro()
	g.score = [2, 1]
	g.round_no = 4
	g.state = Game.State.LIVE
	g._end_round(1 if not g.swapped else 0, "elim")
	ok(g.score == [2, 2] and g.target == 3, "新手试玩不打加时 %s 目标 %d" % [str(g.score), g.target])
	# --- 阵亡信息与命中提示 ---
	fresh(2)
	g.state = Game.State.LIVE
	var me: Character = g.chars[0]
	var foes := g.team_chars(1 - me.team)
	g.player = me
	var reps := []
	var got := []
	g.died.connect(func(r: Dictionary) -> void: reps.append(r))
	g.dealt.connect(func(a: int, hd: bool, kl: bool) -> void: got.append([a, hd, kl]))
	g.clock = 5.0
	g.damage(foes[0], me, 30, "k47", 1, Vector3.FORWARD)
	g.damage(foes[0], me, 10, "k47", 1, Vector3.FORWARD)      # 同一时刻的弹丸
	g.clock = 6.0
	g.damage(foes[1], me, 400, "k47", 0, Vector3.FORWARD)
	ok(got == [[30, false, false], [10, false, false], [100, true, true]], "命中提示 %s" % str(got))
	g.damage(me, foes[1], 20, "g9", 1, Vector3.FORWARD)
	g.clock = 7.0
	g.damage(me, foes[0], 400, "n96", 0, Vector3.FORWARD, true)
	ok(reps.size() == 1 and reps[0].by == foes[0].cid and reps[0].w == "n96" and reps[0].head and reps[0].wall and reps[0].hp == 60, "阵亡信息 %s" % str(reps))
	ok(reps[0].rows == [[foes[0].cid, 40, 1, 80, 1], [foes[1].cid, 100, 1, 20, 1]], "互相伤害 %s" % str(reps[0].rows))
	# --- 掉线的人回到原位 ---
	fresh(3)
	var seat: Character = g.chars[4]
	seat.kills = 7
	var other: Character = g.join(77, "新人", -1, [0, 1, 2, 4, 5])
	ok(other.cid == 3, "新人避开留着的位置 %d" % other.cid)
	ok(g.join(78, "旧人", 4) == seat and seat.is_player and seat.kills == 7 and seat.peer == 78, "回到原位，战绩还在")
	g.leave(77)
	g.leave(78)
	# 界面字体是子集：界面里用到的字都要在里面
	var font: Font = load("res://assets/fonts/ui.ttf")
	var miss := {}
	for f in ["res://CREDITS.md", "res://assets/CREDITS_maps.md"] + Array(DirAccess.get_files_at("res://scripts")).filter(func(x: String) -> bool: return x.ends_with(".gd")).map(func(x: String) -> String: return "res://scripts/" + x):
		for ch in FileAccess.get_file_as_string(f):
			if ch.unicode_at(0) > 127 and ch != "Ł" and not font.has_char(ch.unicode_at(0)):
				miss[ch] = f
	ok(miss.is_empty(), "字体缺字 %s" % str(miss))
	print("unit: %d 项, 失败 %d" % [n, fails])
	get_tree().quit(1 if fails else 0)
