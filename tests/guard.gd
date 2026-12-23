extends Node
## 房主遇到异常连接时仍然可用。godot --headless --path . res://tests/guard.tscn
var fails := 0
var changes := 0

func ok(c: bool, w: String) -> void:
	print(("ok   " if c else "FAIL ") + w)
	fails += int(not c)

func dial() -> ENetMultiplayerPeer:
	var p := ENetMultiplayerPeer.new()
	p.create_client("127.0.0.1", Net.port, 3)
	return p

func put(p: ENetMultiplayerPeer, b: PackedByteArray) -> void:
	p.set_target_peer(1)
	p.transfer_channel = Net.CH_MSG
	p.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
	p.put_packet(b)

func msg(m: Array) -> PackedByteArray:
	var b := PackedByteArray([0])
	b.append_array(var_to_bytes(m))
	return b

func run(list: Array, t: float) -> float:
	var worst := 0.0
	var e := Time.get_ticks_msec() + int(t * 1000.0)
	while Time.get_ticks_msec() < e:
		for p: ENetMultiplayerPeer in list:
			if p.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
				continue
			p.poll()
			while p.get_available_packet_count() > 0:
				p.get_packet()
		var a := Time.get_ticks_usec()
		await get_tree().physics_frame
		worst = maxf(worst, (Time.get_ticks_usec() - a) / 1000.0)
	return worst

func on(p: ENetMultiplayerPeer) -> bool:
	return p.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED

func _ready() -> void:
	Settings.map_id = "town"
	ok(Net.open_room() == "", "创建房间")
	Net.lobby_changed.connect(func() -> void: changes += 1)
	var dead: Array = range(14).map(func(_i: int) -> ENetMultiplayerPeer: return dial())
	await run(dead, 1.0)
	ok(dead.all(on), "14 个连接占位不报到")
	var good := dial()
	await run(dead + [good], 0.6)
	put(good, msg(["hello", Net.version, "好人\n" + "长".repeat(900)]))
	await run(dead + [good], 0.5)
	ok(Net.lobby.players.size() == 2 and Net.lobby.players[1].name == "好人" + "长".repeat(10), "正常玩家仍能加入，名字已截短")
	await run(dead + [good], 8.5)
	ok(not dead.any(on) and on(good), "占位的连接被断开，正常玩家保留")
	var bad := dial()
	await run([good, bad], 0.6)
	put(bad, msg(["hello", Net.version, "a".repeat(3000000)]))
	var w := await run([good, bad], 1.5)
	ok(Net.lobby.players.size() == 2 and w < 300.0, "3MB 的名字不会卡住房主，最长一帧 %.0f 毫秒" % w)
	changes = 0
	for i in 3000:
		put(good, msg(["ready", i % 2 == 0]))
	w = await run([good, bad], 1.5)
	ok(changes < 200 and w < 300.0, "刷 3000 次准备只处理 %d 次" % changes)
	await run([good, bad], 2.5)
	put(good, msg(["ready", true]))
	await run([good, bad], 0.4)
	ok(Net.lobby.players[1].ready, "停手后恢复正常")
	for b: PackedByteArray in [PackedByteArray([0]), PackedByteArray([0, 255, 1, 2]), PackedByteArray([1]), PackedByteArray([1, 255, 0]), PackedByteArray([9, 9]), msg([]), msg([5]), msg(["team", "x"]), msg(["team", 7]), msg(["chat", 3]), msg(["loaded", {}]), msg(["buy"])]:
		put(good, b)
	await run([good, bad], 0.5)
	ok(on(good) and Net.lobby.players.size() == 2, "乱码不影响房间")
	Settings.quality = 5
	Settings.fov = NAN
	Settings.map_id = "nope"
	Settings._check()
	ok(Settings.quality == 2 and Settings.fov == 60.0 and Settings.map_id == "town", "越界设置被修正")
	good.close()
	bad.close()
	Net.close()
	print("guard: 失败 ", fails)
	get_tree().quit(1 if fails else 0)
