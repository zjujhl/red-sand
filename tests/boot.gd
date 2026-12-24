extends Node
## 网页测试包的入口：scene=名字 决定跑哪个测试场景（导出模板不能从命令行指定场景）
func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("scene="):
			get_tree().change_scene_to_file.call_deferred("res://tests/%s.tscn" % a.substr(6))
			return
	get_tree().change_scene_to_file.call_deferred("res://scenes/main.tscn")
