extends Node
## 局域网联机：搜索房间、连接、房间状态、消息收发。
## 房主的机器运行完整规则；加入者只发操作（Cmd）和请求，收状态与事件。

signal lobby_changed
signal rooms_changed
signal connected
signal lost(reason: String)                 # 连接失败、被拒绝、掉线、房间关闭
signal chat(who: String, team: int, text: String)
signal match_begin                          # 载入地图
signal match_init(data: Dictionary)         # 加入者：完整现状，可以进场
signal match_back                           # 回到房间

const PORT := 24680
const FIND_PORTS: Array[int] = [24690, 24691, 24692]
const MAGIC := "RedSand"
const MAX_PLAYERS := 10
const MAX_PARTY := 4           # 远征一队最多几名真人
const CH_MSG := 1
const CH_FAST := 2
const TICK := 1.0 / 64.0
const MAX_ASK := 4096          # 加入者发来的单条消息上限（字节）
const HELLO_TIME := 8.0        # 连上后多久内必须报到

enum Mode { OFF, HOST, CLIENT }

var mode := Mode.OFF
var version: String = ProjectSettings.get_setting("application/config/version")
var peer: MultiplayerPeer  # Windows 版为 ENet；网页版为 RtcPeer
var port := PORT
var run: Expedition        # 房主：正在打的远征，跨关保留
var lobby := {}            # {room, map, dm, minutes, per_team, diff, bots, started, players:[{peer, name, team, ready, ping}]}
var rooms := {}            # "ip:port" -> {ip, port, room, map, dm, n, started, v, t}
var host: NetHost          # 房主正在进行的对局
var client: NetGame        # 加入者正在进行的对局
var skip := 0              # 正在执行该玩家的命令：他已自行预测的声音与特效不再发给他
var driving := 0           # 正在执行谁的命令
var clip := PackedByteArray()     # 房主发来的精彩一击，见 Recorder
var tick := 0              # 房主时间，单位为物理帧，跨对局递增
var joined_ip := ""
var retry_to := ""         # 比赛中意外掉线时，可以重连的地址
var refused := false       # 最近一次断开是房主拒绝或移出，不必重试

var _udp: PacketPeerUDP    # 房主：应答搜索；其他人：发出搜索
var _finding := false
var _find_t := 0.0
var _ping_t := 0.0
var _links := {}           # 当前连着的编号 -> 尚未报到的时长（秒）
var _budget := {}          # 编号 -> 还能处理几条请求（每秒补充，防止刷消息拖慢房主）
var _steps := {}           # 编号 -> 还能收几包操作（正常每秒 64 包）
var _tokens := {}          # 房主：编号 -> 身份
var _banned := {}          # 房主：被移出的身份，房间关闭前不能再进
var _heard := {}           # 房主：编号 -> 最近收到消息的毫秒
var _addr := ""
var _up := false           # 加入者：房主已载入完
var _in := false           # 加入者：自己已载入完
var _old: ENetMultiplayerPeer     # 刚关闭的连接：再保持片刻，丢包时重发告别消息
var _old_t := 0.0
var _waiting := 0.0        # 等待连接或等待房主接纳的剩余时间
var _greeted := false

# 模拟较差的网络，仅测试使用
var sim_lag := 0.0         # 单程毫秒
var sim_jitter := 0.0
var sim_loss := 0.0
var _late: Array = []
var _late_order := 0.0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = -1000

func active() -> bool:
	return mode != Mode.OFF

func is_host() -> bool:
	return mode == Mode.HOST

func my_id() -> int:
	return peer.get_unique_id() if peer else 0

func me() -> Dictionary:
	return player(my_id())

func player(id: int) -> Dictionary:
	for p: Dictionary in lobby.get("players", []):
		if p.peer == id:
			return p
	return {}

## 房主：这名玩家的身份，用来认出掉线又回来的人
func token(id: int) -> String:
	return "host" if id == 1 else _tokens.get(id, "#%d" % id)

func has_token(t: String) -> bool:
	return lobby.get("players", []).any(func(p: Dictionary) -> bool: return token(p.peer) == t)

## 以下内容不在加入者的预测范围内，所有人都要收到。用法：var s := unskip() … skip = s
func unskip() -> int:
	var s := skip
	skip = 0
	return s

# ---------- 开房与加入 ----------

func clean_name(s: String, fallback := "玩家") -> String:
	var o := ""
	for ch in s.substr(0, 64).strip_edges():
		if ch.unicode_at(0) >= 32 and ch.unicode_at(0) != 127:
			o += ch
	o = o.substr(0, 12).strip_edges()
	return o if o != "" else fallback

func _unique(n: String) -> String:
	var used: Array = lobby.players.map(func(p: Dictionary) -> String: return p.name)
	var r := n
	var i := 2
	while r in used:
		r = "%s(%d)" % [n.substr(0, 9), i]
		i += 1
	return r

## 返回空串表示成功
func open_room() -> String:
	close()
	if Web.on:
		peer = RtcPeer.make(1)
	else:
		var e := ENetMultiplayerPeer.new()
		var err := ERR_CANT_CREATE
		for i in 5:
			port = PORT + i
			err = e.create_server(port, 32, 3)       # 多留空位，未报到的连接不至于占满房间
			if err == OK:
				break
		if err != OK:
			return "无法创建房间：端口 %d 被占用" % PORT
		peer = e
	peer.peer_connected.connect(_on_link)
	peer.peer_disconnected.connect(_on_gone)
	mode = Mode.HOST
	var n := clean_name(Settings.player_name)
	lobby = {room = n + " 的房间", map = Settings.map_id, dm = Settings.net_dm, first_to = Settings.first_to, minutes = Settings.dm_minutes, per_team = Settings.bots_per_team, diff = Settings.difficulty,
		bots = Settings.net_bots, started = false, exped = false, exp = {}, votes = {}, players = [{peer = 1, name = n, team = mini(Settings.team, 1), ready = true, ping = 0, slot = 0}]}
	run = null
	if Settings.net_exp:
		set_exped(true)
	if not Web.on:
		_udp = PacketPeerUDP.new()
		for p in FIND_PORTS:
			if _udp.bind(p) == OK:
				break
	lobby_changed.emit()
	return ""

func join_room(address: String) -> String:
	close()
	if Web.on:
		return _join_code(address)
	address = address.strip_edges().replace("：", ":")
	var at := address.split(":")
	var p := PORT
	if at.size() == 2:
		if not at[1].is_valid_int() or int(at[1]) < 1 or int(at[1]) > 65535:
			return "端口不正确"
		p = int(at[1])
	if at.size() > 2 or not at[0].is_valid_ip_address():
		return "请输入房主的 IP 地址，例如 192.168.1.5"
	var e := ENetMultiplayerPeer.new()
	if e.create_client(at[0], p, 3) != OK:
		return "无法连接 " + address
	peer = e
	joined_ip = at[0]
	_addr = address
	_begin_join(12.0)            # 房主可能正在载入地图，几秒内答不了话
	return ""

## 网页版：填入房主发来的邀请码；随后把 my_code() 发回给房主，等他填入
func _join_code(text: String) -> String:
	var js := JavaScriptBridge.get_interface("RS_RTC")
	var why := str(js.join(text))
	if why != "":
		return why
	peer = RtcPeer.make(int(js.myId()))
	_begin_join(1800.0)
	return ""

func _begin_join(wait: float) -> void:
	peer.peer_connected.connect(_on_link)
	peer.peer_disconnected.connect(_on_gone)
	mode = Mode.CLIENT
	retry_to = ""
	refused = false
	_greeted = false
	_waiting = wait

## 离开或关闭房间
func close() -> void:
	_end_old()
	if peer:
		if peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED and not _links.is_empty():
			if mode == Mode.HOST:
				_post(["bye", "房主关闭了房间"], 0)
			peer.peer_connected.disconnect(_on_link)
			peer.peer_disconnected.disconnect(_on_gone)
			if peer is ENetMultiplayerPeer:
				if mode == Mode.HOST:
					peer.host.flush()
					peer.refuse_new_connections = true
				else:
					peer.disconnect_peer(1)
				_old = peer
				_old_t = 1.0
			else:
				peer.close()
		else:
			peer.close()
	peer = null
	run = null
	mode = Mode.OFF
	host = null
	client = null
	lobby = {}
	_late.clear()
	_links.clear()
	_budget.clear()
	_steps.clear()
	_tokens.clear()
	_banned.clear()
	_heard.clear()
	skip = 0
	driving = 0
	stop_find()

func _end_old() -> void:
	if _old and _old.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED:
		_old.close()
	_old = null

func _fail(why: String, again := "") -> void:
	close()
	retry_to = again
	lost.emit(why)

func _on_link(id: int) -> void:
	_links[id] = 0.0
	_budget[id] = 60.0
	_steps[id] = 256.0
	if peer is not ENetMultiplayerPeer:
		return
	var q: ENetPacketPeer = peer.get_peer(id)
	if q:
		q.throttle_configure(5000, 2, 0)      # 延迟抖动时 ENet 默认会成批丢弃不可靠消息，快照就断了

func _on_gone(id: int) -> void:
	_links.erase(id)
	_budget.erase(id)
	_steps.erase(id)
	_heard.erase(id)
	if mode == Mode.CLIENT:
		_fail.call_deferred("与房主的连接已断开", _addr if lobby.get("started", false) and not Web.on else "")
		return
	_drop.call_deferred(id)

func _drop(id: int, how := "离开了") -> void:
	var p := player(id)
	if p.is_empty():
		return
	lobby.players.erase(p)
	lobby.votes.erase(id)
	if host:
		host.on_leave(id, _tokens.get(id, ""))
	_tokens.erase(id)
	say_system("%s %s" % [p.name, how])
	push_lobby()

## 房主把人移出房间；房间关闭前他不能再进来
func kick(id: int) -> void:
	if mode != Mode.HOST or id == 1 or player(id).is_empty():
		return
	if _tokens.get(id, "") != "":
		_banned[_tokens[id]] = true
	_direct(["no", "你被房主移出了房间"], id)
	_drop(id, "被房主移出了房间")
	_cut(id)

## 留一点时间让最后的消息送到，再断开
func _cut(id: int) -> void:
	get_tree().create_timer(0.5, true).timeout.connect(func() -> void:
		if mode == Mode.HOST and peer and player(id).is_empty() and _links.has(id):
			peer.disconnect_peer(id))

# ---------- 房间（房主） ----------

func push_lobby() -> void:
	if mode != Mode.HOST:
		return
	_post(["lobby", lobby], 0)
	lobby_changed.emit()

func set_option(k: String, v: Variant) -> void:
	lobby[k] = v
	push_lobby()

func count(team: int) -> int:
	return lobby.players.filter(func(p: Dictionary) -> bool: return p.team == team).size()

func all_ready() -> bool:
	return lobby.get("players", []).all(func(p: Dictionary) -> bool: return p.ready)

## 人数上限：对战 10 人，远征 4 人
func limit() -> int:
	return MAX_PARTY if lobby.get("exped", false) else MAX_PLAYERS

# ---------- 远征 ----------

## 房主：切换到远征或切回对战。人太多时不能切，返回原因
func set_exped(on: bool) -> String:
	if on and lobby.players.size() > MAX_PARTY:
		return "远征最多 %d 人" % MAX_PARTY
	if on != lobby.exped:
		var i := 0
		for p: Dictionary in lobby.players:
			p.team = 1 if on else i % 2
			p.slot = i
			i += 1
	lobby.exped = on
	Settings.net_exp = on
	lobby.map = Settings.map_id
	if on:
		if run == null:
			new_run()
		lobby.map = run.map_id()
	push_lobby()
	return ""

## 换一队新人
func new_run() -> void:
	var old := run
	run = Expedition.night(lobby.map) if Settings.exp_mode == "town" else Expedition.new(Settings.map_id)
	run.diff = old.diff if old else Settings.difficulty
	run.ladder = old.ladder if old else 0
	run.gun = Settings.exp_gun
	run.captain.spec = Settings.exp_spec
	share_run()

## 房主：把整轮进度放进房间信息，大家看到同样的页面
func share_run() -> void:
	lobby.exp = run.dump()
	lobby.votes = {}
	seat_all()

## 每个人是哪名队员：编号 -> ["captain" / "members" / "recruits", 第几个]
func seat_all() -> void:
	var out := {}
	for p: Dictionary in lobby.players:
		if p.peer == 1:
			out[1] = ["captain", 0]
			continue
		var m := run.person(token(p.peer))
		for k: String in ["recruits", "members"]:
			for i in run.get(k).size():
				if is_same(run.get(k)[i], m) and not out.has(p.peer):
					out[p.peer] = [k, i]
	lobby.exp.seats = out

## 这个人的资料（公开的那份）；还没上过场则为空
func person(id: int) -> Dictionary:
	var at: Array = lobby.exp.get("seats", {}).get(id, [])
	if at.is_empty():
		return {}
	return lobby.exp.captain if at[0] == "captain" else lobby.exp[at[0]][at[1]]

func mine() -> Dictionary:
	return person(my_id())

## 自己挑的枪和专长，告诉房主
func set_loadout(g: String, s: String) -> void:
	Settings.exp_gun = g
	Settings.exp_spec = s
	Settings.save()
	if mode == Mode.HOST:
		_set_loadout(1, g, s)
	elif active():
		send(["load", g, s])

func _set_loadout(id: int, g: String, s: String) -> void:
	var p := player(id)
	if p.is_empty() or not g in Expedition.GUNS or not Expedition.SPECS.has(s):
		return
	p.gun = g
	p.spec = s
	if id == 1 and run:
		run.gun = g
		if run.stage == 0 and not run.captain.set_up:
			run.captain.spec = s
	push_lobby()

## 出发前：每个人选的强化生效。没来得及选的给第一样
func settle_votes() -> void:
	for p: Dictionary in lobby.players:
		var m := run.captain if p.peer == 1 else run.person(token(p.peer))
		if not m.is_empty() and m.due:
			var v: String = lobby.votes.get(p.peer, {}).get("perk", "")
			run.take(v if v in m.offer else m.offer[0], m)
	for m: Dictionary in run.crew() + run.members:    # 已经走了的人
		if m.due:
			run.take(m.offer[0], m)

## 房主：接着上次没打完的那一轮
func resume_run() -> void:
	var r := Expedition.saved("room")
	if r == null:
		return
	run = r
	Settings.exp_mode = run.mode
	lobby.map = run.map_id()
	for p: Dictionary in lobby.players:         # 上次一起打的人还是原来的队员
		var i := run.members.find_custom(func(m: Dictionary) -> bool: return m.who != "" and m.who == token(p.peer))
		if i >= 0 and i < 3:
			for o: Dictionary in lobby.players:
				if o.get("slot", 0) == i + 1:
					o.slot = p.slot
			p.slot = i + 1
	share_run()
	push_lobby()

## 选自己扮演哪名队员（开打之前）
func set_slot(i: int) -> void:
	if mode == Mode.HOST:
		return
	send(["slot", i])

func _set_slot(id: int, i: int) -> void:
	var p := player(id)
	if p.is_empty() or id == 1 or not lobby.exped or lobby.started or i < 1 or i > 3 or lobby.players.any(func(o: Dictionary) -> bool: return o.get("slot", 0) == i):
		return
	p.slot = i
	push_lobby()

## 投票。what 是强化的名字，或 "road0" / "road1"
func vote(what: String) -> void:
	if mode == Mode.HOST:
		_vote(1, what)
	else:
		send(["vote", what])

func _vote(id: int, what: String) -> void:
	if not lobby.exped or not lobby.started and lobby.exp.get("stage", 0) == 0:
		return
	var road := what.begins_with("road")
	if road and what.trim_prefix("road") in range(lobby.exp.get("cards", []).size()).map(func(i: int) -> String: return str(i)) or not road and what in person(id).get("offer", []):
		var v: Dictionary = lobby.votes.get_or_add(id, {})
		v["road" if road else "perk"] = what
		push_lobby()

## 还差谁没投完
func voted(id: int) -> bool:
	var v: Dictionary = lobby.votes.get(id, {})
	return (not person(id).get("due", false) or v.has("perk")) and (lobby.exp.get("cards", []).size() < 2 or v.has("road"))

## 票数最多的；平票听房主的。kind 是 "perk" 或 "road"
func winner(kind := "perk") -> String:
	var n := {}
	for id: int in lobby.votes:
		if lobby.votes[id].has(kind):
			n[lobby.votes[id][kind]] = n.get(lobby.votes[id][kind], 0) + 1
	if n.is_empty():
		return ""
	var top: int = n.values().max()
	var mine: String = lobby.votes.get(1, {}).get(kind, "")
	if n.get(mine, 0) == top:
		return mine
	return n.find_key(top)

func start_match() -> void:
	if mode != Mode.HOST:
		return
	if lobby.exped:
		if run == null or run.over:
			new_run()
		elif run.mode == "":
			settle_votes()
			if run.cards.size() > 0 and run.stage > 0:
				run.choose(maxi(0, int(winner("road").trim_prefix("road"))))
			share_run()
		lobby.map = run.map_id()
	lobby.started = true
	host = null
	for p: Dictionary in lobby.players:
		p.loaded = false
		_patience(p.peer, true)
	push_lobby()
	_post(["begin"], 0)
	match_begin.emit()

func all_loaded() -> bool:
	return lobby.players.all(func(p: Dictionary) -> bool: return p.get("loaded", false))

func end_match() -> void:
	host = null
	lobby.started = false
	if lobby.exped:
		new_run()
		lobby.map = run.map_id()
	for p: Dictionary in lobby.players:
		p.ready = p.peer == 1
		_patience(p.peer, false)
	_post(["back"], 0)
	push_lobby()
	match_back.emit()

## 载入地图会卡住几秒，期间放宽掉线判定
func _patience(id: int, long: bool) -> void:
	if peer == null or not _links.has(id):
		return
	if peer is RtcPeer:
		peer.patience(id, long)
		return
	var q: ENetPacketPeer = peer.get_peer(id)
	if q:
		if long:
			q.set_timeout(64, 45000, 60000)
		else:
			q.set_timeout(32, 6000, 12000)

# ---------- 房间（所有人） ----------

func set_team(t: int) -> void:
	if mode == Mode.HOST:
		_set_team(1, t)
	else:
		send(["team", t])

func _set_team(id: int, t: int) -> void:
	var p := player(id)
	if p.is_empty() or lobby.exped or lobby.started or p.team == t or count(t) >= 5:
		return
	p.team = t
	push_lobby()

func set_ready(on: bool) -> void:
	send(["ready", on])

func say(text: String) -> void:
	text = clean_text(text)
	if text == "":
		return
	if mode == Mode.HOST:
		_relay(1, text)
	else:
		send(["chat", text])

func clean_text(s: String) -> String:
	return s.substr(0, 320).replace("\n", " ").replace("\r", " ").replace("\t", " ").strip_edges().substr(0, 80)

func _relay(id: int, text: String) -> void:
	var p := player(id)
	if p.is_empty():
		return
	var t: int = p.team
	if host and host.game.by_peer(id):
		t = host.game.by_peer(id).team
	_post(["chat", p.name, t, text], 0)
	chat.emit(p.name, t, text)

func say_system(text: String) -> void:
	_post(["chat", "", -1, text], 0)
	chat.emit("", -1, text)

## 地图已载入
func loaded() -> void:
	if mode == Mode.HOST:
		var p := me()
		p.loaded = true
		_post(["up"], 0)
	else:
		_in = true
		send(["loaded"])
		_calm()

## 加入者：双方都不会再卡住了，恢复正常的掉线判定；房主此时崩溃也能很快发现
func _calm() -> void:
	if _in and _up:
		_patience(1, false)

## 本机在局域网中的地址
func addresses() -> Array[String]:
	var a: Array[String] = []
	for ip in IP.get_local_addresses():
		if ip.contains(":") or ip.begins_with("127.") or ip.begins_with("169.254."):
			continue
		if ip.begins_with("192.168."):
			a.push_front(ip)
		else:
			a.append(ip)
	return a

# ---------- 收发 ----------

## 发给房主
func send(m: Array) -> void:
	if mode == Mode.CLIENT:
		_post(m, 1)

## 可靠消息；to 为 0 时发给所有人
func _post(m: Array, to: int) -> void:
	var b := PackedByteArray([0])
	b.append_array(var_to_bytes(m))
	_send(b, to, true)

func post_raw(b: PackedByteArray, to: int, reliable: bool) -> void:
	_send(b, to, reliable)

func _send(b: PackedByteArray, to: int, reliable: bool) -> void:
	if peer == null or peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	if sim_lag > 0.0 or sim_loss > 0.0:
		if not reliable and randf() < sim_loss:
			return
		var at := Time.get_ticks_msec() + sim_lag + randf() * sim_jitter + (sim_lag * 2.0 if reliable and randf() < sim_loss else 0.0)
		if reliable:
			at = maxf(at, _late_order)
			_late_order = at
		_late.append([at, b, to, reliable])
		return
	_put(b, to, reliable)

func _put(b: PackedByteArray, to: int, reliable: bool) -> void:
	if mode == Mode.HOST:
		if to == 0:
			for p: Dictionary in lobby.players:
				if p.peer != 1:
					_put(b, p.peer, reliable)
			return
		if not _links.has(to):
			return
	peer.set_target_peer(to)
	peer.transfer_channel = CH_MSG if reliable else CH_FAST
	peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE if reliable else MultiplayerPeer.TRANSFER_MODE_UNRELIABLE
	peer.put_packet(b)

func _process(dt: float) -> void:
	_find_tick(dt)

func _physics_process(dt: float) -> void:
	tick += 1
	if _old:
		_old_t -= dt
		if _old_t <= 0.0 or _old.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
			_end_old()
		else:
			_old.poll()
			while _old.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED and _old.get_available_packet_count() > 0:
				_old.get_packet()
	if peer == null:
		return
	peer.poll()
	if peer == null:
		return
	if not _late.is_empty():
		var now := Time.get_ticks_msec()
		for l: Array in _late.filter(func(x: Array) -> bool: return x[0] <= now):
			_put(l[1], l[2], l[3])
		_late = _late.filter(func(x: Array) -> bool: return x[0] > now)
	var st := peer.get_connection_status()
	if mode == Mode.CLIENT:
		if st == MultiplayerPeer.CONNECTION_CONNECTED and not _greeted:
			_greeted = true
			_waiting = 15.0
			_patience(1, false)
			send(["id", Settings.net_token])      # 单独发，旧版房主会忽略它，仍能答复版本不一致
			send(["hello", version, clean_name(Settings.player_name)])
		if client and client.state != Game.State.OVER and Time.get_ticks_msec() - client.last_rx > 60000:      # 连接还在，但房主的程序已经卡死
			_fail("房主很久没有响应，已离开房间")
			return
		if _waiting > 0.0:
			_waiting -= dt
			if _waiting <= 0.0 or st == MultiplayerPeer.CONNECTION_DISCONNECTED:
				_fail("等了太久，没有连上房主。请重新要一张邀请码" if Web.on else "连接不上房主。请确认两台电脑在同一个网络，并且房主的防火墙允许了本游戏")
				return
	while peer and peer.get_available_packet_count() > 0:
		var from := peer.get_packet_peer()
		var b := peer.get_packet()
		if b.is_empty() or mode == Mode.HOST and not _allow(from, b):
			continue
		match b[0]:
			0:
				var m: Variant = bytes_to_var(b.slice(1))
				if m is Array and not m.is_empty() and m[0] is String:
					if mode == Mode.HOST:
						_from_client(from, m)
					elif from == 1:
						_from_host(m)
			1:
				if host:
					host.on_cmds(from, b)
			2:
				if client:
					client.on_snapshot(b)
			3:
				if client:
					client.on_events(b)
	if mode == Mode.HOST:
		for id: int in _links.keys():
			_budget[id] = minf(_budget[id] + 30.0 * dt, 60.0)
			_steps[id] = minf(_steps.get(id, 256.0) + 160.0 * dt, 256.0)
			if player(id).is_empty():
				_links[id] += dt
				if _links[id] > HELLO_TIME:       # 连上却不报到
					_links.erase(id)
					peer.disconnect_peer(id)
		_ping_t -= dt
		if _ping_t <= 0.0:
			_ping_t = 1.0
			for p: Dictionary in lobby.players:
				if _links.has(p.peer):
					p.ping = peer.rtt(p.peer) if peer is RtcPeer else int(peer.get_peer(p.peer).get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))

## 房主：过大或过于频繁的消息直接丢弃
func _allow(from: int, b: PackedByteArray) -> bool:
	if b.size() > MAX_ASK or not _links.has(from):
		return false
	_heard[from] = Time.get_ticks_msec()
	if b[0] == 0:
		if _budget[from] < 1.0:
			return false
		_budget[from] -= 1.0
	else:
		if _steps.get(from, 0.0) < 1.0:
			return false
		_steps[from] -= 1.0
	return true

func _is(m: Array, types: Array) -> bool:
	if m.size() != types.size() + 1:
		return false
	for i in types.size():
		if typeof(m[i + 1]) != types[i]:
			return false
	return true

func _from_client(from: int, m: Array) -> void:
	var p := player(from)
	if p.is_empty():
		if m[0] == "hello" and _is(m, [TYPE_STRING, TYPE_STRING]):
			_welcome(from, m[1], m[2])
		elif m[0] == "id" and _is(m, [TYPE_STRING]) and m[1].length() == 32:
			_tokens[from] = m[1]
		return
	match m[0]:
		"team":
			if _is(m, [TYPE_INT]) and m[1] in [0, 1]:
				_set_team(from, m[1])
		"slot":
			if _is(m, [TYPE_INT]):
				_set_slot(from, m[1])
		"load":
			if _is(m, [TYPE_STRING, TYPE_STRING]):
				_set_loadout(from, m[1], m[2])
		"vote":
			if _is(m, [TYPE_STRING]):
				_vote(from, m[1])
		"ready":
			if _is(m, [TYPE_BOOL]) and p.ready != m[1]:
				p.ready = m[1]
				push_lobby()
		"chat":
			var now := Time.get_ticks_msec()
			if _is(m, [TYPE_STRING]) and now - int(p.get("said", -9999)) > 400:      # 防刷屏
				p.said = now
				var t := clean_text(m[1])
				if t != "":
					_relay(from, t)
		"loaded":
			if lobby.started and not p.get("loaded", false):
				p.loaded = true
				_patience(from, false)
				if host:
					host.on_loaded(from)
		_:
			if host:
				host.on_request(from, m)

func _welcome(from: int, v: String, n: String) -> void:
	var why := ""
	var tk: String = _tokens.get(from, "")
	# 同一个人掉线后很快回来，旧连接还没超时：先让旧的离开，把位置空出来
	if tk != "" and lobby.started:
		for o: Dictionary in lobby.players.duplicate():
			if _tokens.get(o.peer, "") == tk and o.get("loaded", false) and Time.get_ticks_msec() - int(_heard.get(o.peer, 0)) > 1500:
				_drop(o.peer)
				_cut(o.peer)
	if _banned.has(tk):
		why = "你已被房主移出这个房间"
	elif v != version:
		why = "版本不一致：房主是 %s，你是 %s" % [version, v.substr(0, 12)]
	elif lobby.players.size() >= limit():
		why = "房间已满"
	if why != "":
		_direct(["no", why], from)
		_cut(from)
		return
	n = _unique(clean_name(n))
	var slot := 1
	while lobby.players.any(func(o: Dictionary) -> bool: return o.get("slot", 0) == slot):
		slot += 1
	if lobby.exped and run and tk != "":       # 上次扮演谁，这次还是谁
		var i := run.members.find_custom(func(m: Dictionary) -> bool: return m.who == tk)
		if i >= 0 and i < 3 and not lobby.players.any(func(o: Dictionary) -> bool: return o.get("slot", 0) == i + 1):
			slot = i + 1
	lobby.players.append({peer = from, name = n, team = 1 if lobby.exped or count(0) > count(1) else 0, ready = false, ping = 0, loaded = false, slot = slot})
	if lobby.exped and run:
		seat_all()
	_patience(from, lobby.started)
	_direct(["yes"], from)
	push_lobby()
	say_system("%s %s" % [n, "重新连接上了" if host and host.seat_of(tk) >= 0 else "加入了房间"])
	if lobby.started:
		_direct(["begin"], from)
		if me().get("loaded", false):
			_direct(["up"], from)

func _direct(m: Array, to: int) -> void:
	_post(m, to)

func _from_host(m: Array) -> void:
	match m[0]:
		"yes":
			_waiting = 0.0
			send(["load", Settings.exp_gun, Settings.exp_spec])
			connected.emit()
		"no":
			refused = true
			_fail(str(m[1]))
		"bye":
			refused = true
			_fail(str(m[1]))
		"lobby":
			if m[1] is Dictionary and m[1].has_all(["room", "map", "dm", "minutes", "first_to", "per_team", "diff", "bots", "started", "players", "exped", "exp", "votes"]):
				lobby = m[1]
				lobby_changed.emit()
		"chat":
			if _is(m, [TYPE_STRING, TYPE_INT, TYPE_STRING]):
				chat.emit(m[1], clampi(m[2], -1, 1), m[3])
		"begin":
			client = null
			_in = false
			_up = false
			_patience(1, true)
			match_begin.emit()
		"up":
			_up = true
			_calm()
		"init":
			if m[1] is Dictionary:
				_patience(1, false)
				match_init.emit(m[1])
		"clip":
			if m.size() == 2 and m[1] is PackedByteArray:
				clip = m[1]
		"back":
			client = null
			_patience(1, false)
			match_back.emit()

# ---------- 搜索房间 ----------

func start_find() -> void:
	if mode != Mode.OFF or Web.on:
		return
	stop_find()
	_udp = PacketPeerUDP.new()
	if _udp.bind(0) != OK:
		_udp = null
		return
	_udp.set_broadcast_enabled(true)
	_finding = true
	_find_t = 0.0
	rooms.clear()

func stop_find() -> void:
	if mode == Mode.HOST:         # 此时端口用于应答搜索
		return
	_finding = false
	if _udp:
		_udp.close()
		_udp = null

func _find_tick(dt: float) -> void:
	if _udp == null:
		return
	if mode == Mode.HOST:
		var left := 32                  # 每帧最多答复这么多，防止被刷
		while _udp and left > 0 and _udp.get_available_packet_count() > 0:
			left -= 1
			var q := _udp.get_packet()
			if q.get_string_from_utf8() != MAGIC + "?":
				continue
			_udp.set_dest_address(_udp.get_packet_ip(), _udp.get_packet_port())
			_udp.put_packet((MAGIC + "!" + JSON.stringify({room = lobby.room, map = lobby.map, dm = lobby.dm, exp = lobby.exped, n = lobby.players.size(), started = lobby.started, v = version, port = port})).to_utf8_buffer())
		return
	if not _finding:
		return
	_find_t -= dt
	if _find_t <= 0.0:
		_find_t = 1.0
		var to := {"255.255.255.255": 1, "127.0.0.1": 1}
		for ip in addresses():                    # 有多块网卡时，全局广播只走其中一块
			to[ip.get_slice(".", 0) + "." + ip.get_slice(".", 1) + "." + ip.get_slice(".", 2) + ".255"] = 1
		for ip: String in to:
			for p in FIND_PORTS:
				_udp.set_dest_address(ip, p)
				_udp.put_packet((MAGIC + "?").to_utf8_buffer())
	var ch := false
	while _udp.get_available_packet_count() > 0:
		var s := _udp.get_packet().get_string_from_utf8()
		var ip := _udp.get_packet_ip()
		if not s.begins_with(MAGIC + "!"):
			continue
		var d: Variant = JSON.parse_string(s.substr(MAGIC.length() + 1))
		if not d is Dictionary or not d.has_all(["room", "map", "dm", "n", "started", "v", "port"]):
			continue
		# 同一房间可能经由本机地址和网卡地址各答复一次
		if ip == "127.0.0.1" and rooms.values().any(func(r: Dictionary) -> bool: return r.port == int(d.port) and r.ip in addresses()):
			continue
		if ip in addresses():
			rooms.erase("127.0.0.1:%d" % int(d.port))
		var k := "%s:%d" % [ip, int(d.port)]
		var r := {ip = ip, port = int(d.port), room = str(d.room).substr(0, 20), map = str(d.map), dm = bool(d.dm), exp = bool(d.get("exp", false)), n = int(d.n), started = bool(d.started), v = str(d.v).substr(0, 12), t = Time.get_ticks_msec()}
		if rooms.has(k):
			var o: Dictionary = rooms[k]
			o.t = r.t
			ch = ch or o.hash() != r.hash()
		else:
			ch = true
		rooms[k] = r
	for k: String in rooms.keys():
		if Time.get_ticks_msec() - rooms[k].t > 3500:
			rooms.erase(k)
			ch = true
	if ch:
		rooms_changed.emit()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_EXIT_TREE:
		close()
