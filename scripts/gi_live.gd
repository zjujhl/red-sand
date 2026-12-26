class_name GiLive
extends RefCounted
## 新镇子没有事先烘好的间接光：载入时让显卡现算。
## 把地图压成半米一格的高度图，着色器从每个采样点向四周放光线，算出和离线烘焙一样格式的体积贴图。
## 每帧只画几行，按上一帧用了多久调整，所以载入画面不会卡死；算不完就用算到的那一遍，
## 一遍都算不完就留着均匀的环境光（GameMap.gi_flat）。

const RAYS := [24, 40, 64]           # 按画质
const PASSES := [2, 3, 3]            # 光弹几次
const ENOUGH := 7000                 # 毫秒：超过就不再多弹一次
const GIVE_UP := 25000
const BLIND := 2000                 # 这么久没画过一帧（窗口最小化了），不等了
static var took := 0.0              # 上一次算了几秒


## say 收到 0 到 1 的进度
static func bake(m: GameMap, host: Node, quality: int, say := Callable()) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var t0 := Time.get_ticks_msec()
	var root := host.get_tree().root
	var nx := m.gw * 2
	var ny := GameMap.GI_LAYERS
	var nz := m.gh * 2
	var vp := SubViewport.new()
	vp.size = Vector2i(nx * 3, ny * nz)
	vp.use_hdr_2d = true
	vp.disable_3d = true
	vp.transparent_bg = true
	vp.render_target_clear_mode = SubViewport.CLEAR_MODE_NEVER
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/gi_live.gdshader")
	var r := ColorRect.new()
	r.size.x = vp.size.x
	r.material = sm
	vp.add_child(r)
	host.add_child(vp)
	var hc := _height(m)
	sm.set_shader_parameter("hgt", ImageTexture.create_from_image(hc[0]))
	sm.set_shader_parameter("alb", ImageTexture.create_from_image(hc[1]))
	sm.set_shader_parameter("dims", Vector3(nx, ny, nz))
	sm.set_shader_parameter("rays", RAYS[quality])
	sm.set_shader_parameter("top", m.gi_top)
	var sky: ShaderMaterial = m.environment.sky.sky_material
	for k: String in ["sky_tex", "cap", "gain", "yaw", "tint", "ground", "haze", "haze_k"]:
		sm.set_shader_parameter(k, sky.get_shader_parameter(k))
	var sc := m.sun.light_color.srgb_to_linear() * m.sun.light_energy
	sm.set_shader_parameter("sun_dir", m.sun.global_basis.z)
	sm.set_shader_parameter("sun_col", Vector3(sc.r, sc.g, sc.b))
	var was := root.disable_3d               # 载入画面后面的三维不用画
	root.disable_3d = true
	var im: Image
	var step := maxi(vp.size.y / 30, 1)
	var drawn := [false]
	var mark := func() -> void: drawn[0] = true
	RenderingServer.frame_post_draw.connect(mark)
	var blind := false
	for b: int in PASSES[quality]:
		sm.set_shader_parameter("bounce", float(b))
		if im:
			sm.set_shader_parameter("prev", ImageTexture.create_from_image(im))
		var y := 0
		while y < vp.size.y:
			var t := Time.get_ticks_msec()
			if blind or t - t0 > GIVE_UP:
				break
			r.position.y = y
			r.size.y = step
			y += step
			vp.render_target_update_mode = SubViewport.UPDATE_ONCE
			drawn[0] = false
			while not drawn[0] and not blind:
				await host.get_tree().process_frame
				blind = not drawn[0] and Time.get_ticks_msec() - t > BLIND
			t = Time.get_ticks_msec() - t
			step = clampi(step * 3 / 2 if t < 30 else (step * 2 / 3 if t > 70 else step), 8, vp.size.y / 6)
			if say.is_valid():
				say.call((b + minf(y / float(vp.size.y), 1.0)) / PASSES[quality])
		if blind or y < vp.size.y:
			break
		im = vp.get_texture().get_image()
		if Time.get_ticks_msec() - t0 > ENOUGH:
			break
	RenderingServer.frame_post_draw.disconnect(mark)
	took = (Time.get_ticks_msec() - t0) / 1000.0
	root.disable_3d = was
	vp.queue_free()
	if im == null or im.is_empty() or not is_instance_valid(m):
		return
	im.convert(Image.FORMAT_RGBAH)
	var slices: Array[Image] = []
	for z in nz:
		slices.append(im.get_region(Rect2i(0, z * ny, nx * 3, ny)))
	var tex := ImageTexture3D.new()
	tex.create(Image.FORMAT_RGBAH, nx * 3, ny, nz, false, slices)
	m.set_gi(tex)


## [高度图, 颜色图]，半米一格。高度图：r 从地面起的实心高度，g、b 悬在空中的一层的底和顶
static func _height(m: GameMap) -> Array:
	var w := m.gw * 4
	var h := m.gh * 4
	var a := Image.create(w, h, false, Image.FORMAT_RGBAF)
	var c := Image.create(w, h, false, Image.FORMAT_RGBAF)
	var level := func(r: Array, ramp: bool) -> void:
		for z in range(r[1] * 4, (r[1] + r[3]) * 4):
			for x in range(r[0] * 4, (r[0] + r[2]) * 4):
				a.set_pixel(x, z, Color(m.floor_height(Vector3(x + 0.5, 0, z + 0.5) * 0.5) if ramp else maxf(r[4], a.get_pixel(x, z).r), 0, 0))
	for z in m.gh:
		for x in m.gw:
			if m.is_floor(x, z):
				c.fill_rect(Rect2i(x * 4, z * 4, 4, 4), m.gi_ground.lerp(m.gi_paved, m._paved[z * m.gw + x]))
	for r: Array in m.platforms:
		level.call(r, false)
	for r: Array in m.ramps:
		level.call(r, true)
	for b: Dictionary in m._blocks:
		var r := Rect2i(b.x * 4, b.z * 4, b.w * 4, b.h * 4)
		if b.get("roofed", false):
			a.fill_rect(r, Color(0, GameMap.ROOF_Y, b.y))
		else:
			a.fill_rect(r, Color(b.y, 0, 0))
			c.fill_rect(r, Color(b.tint.r * 0.74, b.tint.g * 0.72, b.tint.b * 0.70))
	for r: Array in m.gi_lids:
		a.fill_rect(Rect2i(r[0] * 4, r[1] * 4, r[2] * 4, r[3] * 4), Color(0, r[4], r[5]))
	for r: Array in m.lintels:
		a.fill_rect(Rect2i(roundi(r[0] * 4), roundi(r[1] * 4), maxi(1, roundi(r[2] * 4)), maxi(1, roundi(r[3] * 4))), Color(0, r[4], r[5]))
	for p: Array in m._prop_rects:
		var o: Vector3 = p[0]
		var s: Vector3 = p[1]
		var turn := absf(sin(p[2]))
		var hx := lerpf(s.x, s.z, turn) * 0.5
		var hz := lerpf(s.z, s.x, turn) * 0.5
		for z in range(maxi(roundi((o.z - hz) * 2), 0), mini(roundi((o.z + hz) * 2), h)):
			for x in range(maxi(roundi((o.x - hx) * 2), 0), mini(roundi((o.x + hx) * 2), w)):
				var q := a.get_pixel(x, z)
				if o.y - s.y * 0.5 < q.r + 0.4:
					q.r = maxf(q.r, o.y + s.y * 0.5)
					a.set_pixel(x, z, q)
					c.set_pixel(x, z, Color(0.25, 0.17, 0.10))
	return [a, c]
