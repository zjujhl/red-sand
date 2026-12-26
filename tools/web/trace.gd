extends Node
## 打包网页版用：逐张地图搭建一遍，记下各自读取了哪些素材。新镇子用手工图的素材包，
## 所以每种外观再搭十几座（各身打扮、各个时辰、各种地标都轮到），多读的算进那张图里。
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
		for id: String in [m.id] + _towns(m.id):
			var map := GameMap.create(id)
			add_child(map)
			map.build(2)
			map.free()
		out[m.id] = spy.seen.keys().filter(func(p: String) -> bool: return p.begins_with("res://assets/maps/"))
		out[m.id].append("res://assets/sfx/amb_%s.wav" % m.id)
	var f := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "\t"))
	f.close()
	get_tree().quit()

func _towns(pack: String) -> Array:
	var out := []
	for look: String in Towns.LOOKS:
		if Towns.LOOKS[look].pack != pack:
			continue
		var seen := {}
		for s: int in Seeds.LIST:
			var id := Towns.make(s, look)
			var kinds := ["打扮%d" % Towns.suit_of(id), Towns.time_of(id), Towns.mark_of(id)]
			if out.size() < 6 or not seen.has_all(kinds):
				out.append(id)
				for k: String in kinds:
					seen[k] = 1
	return out
