extends Node
## 打包网页版用：逐张地图搭建一遍，记下各自读取了哪些素材。
## 用法：godot --headless --path . res://tools/web/trace.tscn -- 输出.json

class Spy extends ResourceFormatLoader:
	var seen := {}
	func _get_recognized_extensions() -> PackedStringArray:
		return ["glb", "jpg", "png", "res", "scn", "ctex", "wav"]
	func _recognize_path(path: String, _type: StringName) -> bool:
		seen[path] = true
		return false

func _ready() -> void:
	var spy := Spy.new()
	ResourceLoader.add_resource_format_loader(spy, true)
	var out := {}
	for m: Dictionary in GameMap.LIST:
		spy.seen = {}
		var map := GameMap.create(m.id)
		add_child(map)
		map.build(2)
		map.free()
		out[m.id] = spy.seen.keys().filter(func(p: String) -> bool: return p.begins_with("res://assets/maps/"))
		out[m.id].append("res://assets/sfx/amb_%s.wav" % m.id)
	var f := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "\t"))
	f.close()
	get_tree().quit()
