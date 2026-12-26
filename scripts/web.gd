extends Node
## 网页版专用：素材包按地图下载、鼠标锁定、全屏。Windows 版里什么也不做。
## 网页一侧的实现在 web/src/loader.js。

var js: JavaScriptObject
var on := false
var first := ""             # 启动时已经载入的地图
var _mounted := {}

func _init() -> void:
	if not OS.has_feature("web"):
		return
	js = JavaScriptBridge.get_interface("RS")
	on = js != null
	for a in OS.get_cmdline_user_args():
		if a.begins_with("webmap="):
			first = a.trim_prefix("webmap=")
	if on:
		_mount(first)

func _mount(id: String) -> void:
	for n: String in str(js.packs(id)).split(",", false):
		if not _mounted.has(n):
			_mounted[n] = ProjectSettings.load_resource_pack("/packs/%s.pck" % n)

func has_map(id: String) -> bool:
	return not on or str(js.status(id)) == ""

## 提前开始下载，不等待
func want(id: String) -> void:
	if on:
		js.setMap(id)
		js.need(id)

## 只是先下载好，不记成“选中的地图”
func ahead(id: String) -> void:
	if on:
		js.need(id)

## 取得某张地图的素材；say 会不断收到进度文字。返回错误说明，成功为 ""
func fetch(id: String, say: Callable) -> String:
	if not on:
		return ""
	js.need(id)
	while true:
		var s := str(js.status(id))
		if s == "":
			break
		if s.begins_with("!"):
			return s.substr(1)
		say.call(s)
		await get_tree().process_frame
	_mount(id)
	js.setMap(id)
	return ""

## 鼠标锁定被浏览器解除（玩家按了 Esc、切走窗口）
func lost_mouse() -> bool:
	return on and bool(js.takeLost())

func _process(_dt: float) -> void:
	if not on:
		set_process(false)
		return
	var box := get_viewport().gui_get_focus_owner() as LineEdit
	if box:
		var t := str(js.takePaste()).strip_edges()
		if t != "":
			if box.has_selection():
				box.delete_text(box.get_selection_from_column(), box.get_selection_to_column())
			box.insert_text_at_caret(t)

## 引擎会吞掉所有按键，浏览器收不到 F5；不在对局里时替它刷新（改键时按下的 F5 先被菜单用掉，到不了这里）
func _unhandled_key_input(ev: InputEvent) -> void:
	if on and ev is InputEventKey and ev.physical_keycode == KEY_F5 and ev.is_pressed() and not ev.is_echo():
		js.reload()

func copy(text: String) -> void:
	if on:
		js.copy(text)
	else:
		DisplayServer.clipboard_set(text)
