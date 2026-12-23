extends Node3D
func _ready():
	var id=OS.get_environment("MAP"); var m=GameMap.create(id); add_child(m); m.build(1)
	var v=PackedFloat32Array(); var nn=PackedFloat32Array(); var c=PackedFloat32Array()
	for lod in [0,3]:
		for mi in m._batch_nodes[lod]:
			var key=mi.name.split("_")[1]; 
			if key in ["glow","cold","leaf"]: continue
			var a=mi.mesh.surface_get_arrays(0)
			var cols=a[Mesh.ARRAY_COLOR]; var vs=a[Mesh.ARRAY_VERTEX]; var ns=a[Mesh.ARRAY_NORMAL]
			for i in range(0,vs.size(),3):
				for k in 3:
					v.append(vs[i+k].x);v.append(vs[i+k].y);v.append(vs[i+k].z)
				nn.append(ns[i].x);nn.append(ns[i].y);nn.append(ns[i].z)
				var col=cols[i]
				if id=="town" and key in ["ground","plaster"]: var k=(.68 if key=="ground" else .77); col=Color(col.r*k,col.g*k,col.b*k,col.a)
				if id=="town" and key=="ground": col=col.lerp(Color(.355,.275,.2),col.a*.6)
				if id=="town" and key=="plaster" and col.a>0: col=col.lerp(Color(.42,.25,.16),.12)
				c.append(col.r);c.append(col.g);c.append(col.b)
	for e in [["v",v],["n",nn],["c",c]]:
		var f=FileAccess.open("%s/%s_%s.bin"%[OS.get_environment("OUT"),id,e[0]],FileAccess.WRITE); f.store_buffer(e[1].to_byte_array()); f.close()
	var L=[]
	for k in m.get_children():
		if k is OmniLight3D: L.append([k.position.x,k.position.y,k.position.z,k.light_color.r*k.light_energy,k.light_color.g*k.light_energy,k.light_color.b*k.light_energy,k.omni_range,k.omni_attenuation])
	var sm=m.environment.sky.sky_material; var d=m.sun.basis.z; var sc=m.sun.light_color.srgb_to_linear()*m.sun.light_energy
	var g=func(p): var x=sm.get_shader_parameter(p); return [x.x,x.y,x.z]
	var f=FileAccess.open("%s/%s.json"%[OS.get_environment("OUT"),id],FileAccess.WRITE)
	f.store_string(JSON.stringify({size=[m.size_m().x,GameMap.GI_HEIGHT,m.size_m().y],sun=[d.x,d.y,d.z],sunc=[sc.r,sc.g,sc.b],lamps=L,cap=sm.get_shader_parameter("cap"),gain=sm.get_shader_parameter("gain"),yaw=sm.get_shader_parameter("yaw"),tint=g.call("tint"),ground=g.call("ground"),haze=g.call("haze"),haze_k=sm.get_shader_parameter("haze_k")}))
	f.close(); print("tris ",nn.size()/3); get_tree().quit()
