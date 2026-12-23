extends Node3D
## 命中盒与模型是否重合：对比 Character.head_pos 等与骨骼位置
class Doll extends Character:
	func _ready() -> void: pass
	func _physics_process(_d: float) -> void: pass
func _ready() -> void:
	var worst := 0.0
	for look in [[0, 0], [1, 0], [1, 2]]:
		var m := CharacterModel.new(); add_child(m); m.build(look[0], look[1])
		for id in ["k47", "g9", "knife"]:
			m.set_weapon(id)
			for cr in [0.0, 1.0]:
				for pt in [-0.5, 0.0, 0.4]:
					for sp in [0.0, 5.5]:
						var c := Doll.new(); add_child(c); c.cur = id; c.on_ground = true; c.crouch = cr; c.pitch = pt; c.velocity = Vector3(0, 0, -sp)
						var hs := Vector3.ZERO; var cs := Vector3.ZERO
						for k in 64:
							m.animate(c, 0.0156)
							var h: Transform3D = m.global_transform * m._body.transform * m.rig.pose[m.rig.ix["head"]]
							var top: Transform3D = m.global_transform * m._body.transform
							hs += h.origin + (h.basis * m.rig.rest[m.rig.ix["head"]].basis.inverse()) * Vector3(0, 0.062, -0.022)
							cs += top * m.rig.pose[m.rig.ix["spine_03"]].origin
						hs /= 64; cs /= 64
						var e := hs - c.head_pos()
						worst = maxf(worst, e.length())
						if id != "knife" and look == [0, 0]:
							print("%s cr%d pt%+.1f sp%.1f 头 %s 盒差 %s 胸 %s" % [id, cr, pt, sp, hs.snappedf(0.001), e.snappedf(0.001), cs.snappedf(0.001)])
						c.free()
		m.free()
	print("最大头部偏差 %.3f m" % worst)
	if worst > 0.07: push_error("命中盒偏差过大")
	get_tree().quit(1 if worst > 0.07 else 0)
