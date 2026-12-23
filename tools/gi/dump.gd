extends Node3D
func _ready():
	var id=OS.get_environment("MAP"); var m=GameMap.create(id); add_child(m); m.build(1)
	var v=PackedFloat32Array(); var nn=PackedFloat32Array(); var c=PackedFloat32Array()
	for lod in [0,3]:
		for mi in m._batch_nodes[lod]:
			var key=mi.name.split("_")[1]; 
			if key in ["glow","cold","leaf","led","ice"] and not (id=="frost" and key=="glow"): continue
			var a=mi.mesh.surface_get_arrays(0)
			var cols=a[Mesh.ARRAY_COLOR]; var vs=a[Mesh.ARRAY_VERTEX]; var ns=a[Mesh.ARRAY_NORMAL]
			for i in range(0,vs.size(),3):
				for k in 3:
					v.append(vs[i+k].x);v.append(vs[i+k].y);v.append(vs[i+k].z)
				nn.append(ns[i].x);nn.append(ns[i].y);nn.append(ns[i].z)
				var col=cols[i]
				if key=="glow":     # 高窗：自身发光，颜色加 10 作标记（窗外是傍晚的天光）
					var ar=(vs[i+1]-vs[i]).cross(vs[i+2]-vs[i]).length()*.5
					if ar<.3 or cols[i].b<cols[i].r: v.resize(v.size()-9); nn.resize(nn.size()-3); continue
					c.append(10+col.r); c.append(10+col.g); c.append(10+col.b); continue
				if id=="frost":
					if key=="ground" and ns[i].y>.7: col=Color(.62,.65,.69).lerp(Color(.36,.36,.37),col.a*.6)
					elif key!="snow" and ns[i].y>.6 and not m.is_roofed(int(vs[i].x/2.0),int(vs[i].z/2.0)): col=Color(.76,.80,.86)
				if id=="town" and key in ["ground","plaster"]: var k=(.68 if key=="ground" else .77); col=Color(col.r*k,col.g*k,col.b*k,col.a)
				if id=="town" and key=="ground": col=col.lerp(Color(.355,.275,.2),col.a*.6)
				if id=="town" and key=="plaster" and col.a>0: col=col.lerp(Color(.42,.25,.16),.12)
				c.append(col.r);c.append(col.g);c.append(col.b)
	# 远景（合并后的带索引网格）：参与反弹与遮挡天光，但不投实时阴影，烘焙时也不挡太阳
	var near=nn.size()/3
	var tk=m._far_mat.get_shader_parameter("tint_k"); tk=1.0 if tk==null else float(tk)
	for mi in m._sky_nodes:
		var a=mi.mesh.surface_get_arrays(0); var vs=a[Mesh.ARRAY_VERTEX]; var ns=a[Mesh.ARRAY_NORMAL]; var cols=a[Mesh.ARRAY_COLOR]; var id4=a[Mesh.ARRAY_CUSTOM0]; var ix=a[Mesh.ARRAY_INDEX]
		for i in range(0,ix.size(),3):
			for k in 3:
				var p=vs[ix[i+k]]; v.append(p.x);v.append(p.y);v.append(p.z)
			var q=ix[i]; var n3=(vs[ix[i+2]]-vs[q]).cross(vs[ix[i+1]]-vs[q]).normalized()
			if n3.dot(ns[q])<0: n3=-n3
			nn.append(n3.x);nn.append(n3.y);nn.append(n3.z)
			var col=cols[q]; var kind=roundi(col.a*15.0); var w=Color(id4[q*4],id4[q*4+1],id4[q*4+2])
			if kind==0 or kind==1: col=Color(w.r*col.r*tk,w.g*col.g*tk,w.b*col.b*tk)
			elif kind==9: col=Color(col.r*tk,col.g*tk,col.b*tk)
			elif kind==5 or kind==7: col=Color(.08,.08,.08)
			c.append(col.r);c.append(col.g);c.append(col.b)
	for e in [["v",v],["n",nn],["c",c]]:
		var f=FileAccess.open("%s/%s_%s.bin"%[OS.get_environment("OUT"),id,e[0]],FileAccess.WRITE); f.store_buffer(e[1].to_byte_array()); f.close()
	var L=[]
	for k in m.get_children():
		if k is OmniLight3D: L.append([k.position.x,k.position.y,k.position.z,k.light_color.r*k.light_energy,k.light_color.g*k.light_energy,k.light_color.b*k.light_energy,k.omni_range,k.omni_attenuation])
	var sm=m.environment.sky.sky_material; var d=m.sun.basis.z; var sc=m.sun.light_color.srgb_to_linear()*m.sun.light_energy
	var g=func(p): var x=sm.get_shader_parameter(p); return [x.x,x.y,x.z]
	var f=FileAccess.open("%s/%s.json"%[OS.get_environment("OUT"),id],FileAccess.WRITE)
	f.store_string(JSON.stringify({near=near,glow=m.gi_glow,size=[m.size_m().x,GameMap.GI_HEIGHT,m.size_m().y],sun=[d.x,d.y,d.z],sunc=[sc.r,sc.g,sc.b],lamps=L,cap=sm.get_shader_parameter("cap"),gain=sm.get_shader_parameter("gain"),yaw=sm.get_shader_parameter("yaw"),tint=g.call("tint"),ground=g.call("ground"),haze=g.call("haze"),haze_k=sm.get_shader_parameter("haze_k")}))
	f.close(); print("tris ",nn.size()/3); get_tree().quit()
