extends SceneTree
## 输出引擎及其内含组件的许可全文
func _init() -> void:
	print("本游戏使用 Godot Engine 制作。以下是引擎、引擎内含组件与安装程序所用组件的许可。\n")
	print("==== Godot Engine ====\n\n", Engine.get_license_text(), "\n")
	print("==== 引擎内含组件 ====\n")
	for c: Dictionary in Engine.get_copyright_info():
		print("-- ", c.name)
		for p: Dictionary in c.parts:
			for x: String in p.copyright:
				print("   Copyright ", x)
			print("   License: ", p.license)
	var l := Engine.get_license_info()
	for k: String in l:
		print("\n==== ", k, " ====\n\n", l[k])
	quit()
