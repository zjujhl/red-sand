class_name RtcPeer extends MultiplayerPeerExtension
## 网页版联机用的连接：接口与 ENet 相同，实际收发在 web/src/rtc.js（WebRTC）。

var js: JavaScriptObject
var _id := 1
var _up := false                # 加入者：已连上房主
var _in: Array = []             # [来源, 内容]
var _to := 0
var _mode := MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _ch := 0
var _live := {}

static func make(id: int) -> RtcPeer:
	var p := RtcPeer.new()
	p.js = JavaScriptBridge.get_interface("RS_RTC")
	p._id = id
	return p

func rtt(id: int) -> int:
	return int(js.rtt(id))

func patience(id: int, long: bool) -> void:
	js.patience(id, long)

func _poll() -> void:
	for e: String in str(js.events()).split(",", false):
		var id := int(e.substr(1))
		if e[0] == "c":
			_live[id] = true
			_up = true
			peer_connected.emit(id)
		elif _live.has(id):
			_live.erase(id)
			if _id != 1:
				_up = false
			peer_disconnected.emit(id)
	var o: JavaScriptObject = js.take()
	if o == null:
		return
	var b := JavaScriptBridge.js_buffer_to_packed_byte_array(o)
	var at := 0
	while at + 8 <= b.size():
		var n := b.decode_u32(at + 4)
		_in.append([b.decode_u32(at), b.slice(at + 8, at + 8 + n)])
		at += 8 + n

func _get_available_packet_count() -> int:
	return _in.size()

func _get_packet_script() -> PackedByteArray:
	return PackedByteArray() if _in.is_empty() else _in.pop_front()[1]

func _get_packet_peer() -> int:
	return 0 if _in.is_empty() else _in[0][0]

func _put_packet_script(b: PackedByteArray) -> Error:
	js.send(_to, Marshalls.raw_to_base64(b), _mode == MultiplayerPeer.TRANSFER_MODE_RELIABLE)
	return OK

func _get_unique_id() -> int:
	return _id

func _is_server() -> bool:
	return _id == 1

func _is_server_relay_supported() -> bool:
	return false

func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	return MultiplayerPeer.CONNECTION_CONNECTED if _id == 1 or _up else MultiplayerPeer.CONNECTION_CONNECTING

func _disconnect_peer(id: int, _force: bool) -> void:
	js.cut(id)

func _close() -> void:
	js.close()
	_live.clear()
	_up = false

func _set_target_peer(id: int) -> void:
	_to = id

func _set_transfer_mode(m: MultiplayerPeer.TransferMode) -> void:
	_mode = m

func _get_transfer_mode() -> MultiplayerPeer.TransferMode:
	return _mode

func _set_transfer_channel(c: int) -> void:
	_ch = c

func _get_transfer_channel() -> int:
	return _ch

func _get_packet_channel() -> int:
	return 0

func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	return MultiplayerPeer.TRANSFER_MODE_RELIABLE

func _get_max_packet_size() -> int:
	return 1 << 24

func _set_refuse_new_connections(_on: bool) -> void:
	pass

func _is_refusing_new_connections() -> bool:
	return false
