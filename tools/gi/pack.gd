extends Node3D
func _ready():
	for a in OS.get_cmdline_user_args():
		var p=a.split(","); var id=p[0]; var nx=int(p[1]); var ny=int(p[2]); var nz=int(p[3])
		for l in ["r","g","b"]:
			var b=FileAccess.get_file_as_bytes("%s/%s_%s.f16"%[OS.get_environment("OUT"),id,l])
			print(ResourceSaver.save(Image.create_from_data(nx,ny*nz,false,Image.FORMAT_RGBAH,b),"res://assets/maps/gi/%s_%s.res"%[id,l],ResourceSaver.FLAG_COMPRESS))
	get_tree().quit()
