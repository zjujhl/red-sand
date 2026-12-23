// 预烘焙的间接光体积：每通道一张三维贴图，存 L0 与 L1 球谐（天空光 + 日光反弹）。
uniform sampler3D gi_r : repeat_disable, filter_linear;
uniform sampler3D gi_g : repeat_disable, filter_linear;
uniform sampler3D gi_b : repeat_disable, filter_linear;
uniform vec3 gi_size = vec3(80.0, 9.6, 88.0);
uniform float gi_on = 0.0;
uniform float gi_gain = 1.0;
uniform float gi_floor = 0.0;

// gn 为几何法线（取样点外推，避免采到墙里），sn 为着色法线。so 返回环境反射遮蔽。
vec4 gi(vec3 p, vec3 gn, vec3 sn, out float so) {
	so = 1.0;
	if (gi_on < 0.5) return vec4(0.0);
	vec3 q = (p + gn * 0.55) / gi_size;
	vec2 e = max(max(-q.xz, q.xz - 1.0) * gi_size.xz, vec2(0.0));
	float k = 1.0 - smoothstep(0.0, 6.0, max(e.x, e.y));
	if (k <= 0.0) return vec4(0.0);
	vec4 r = textureLod(gi_r, q, 0.0);
	vec4 g = textureLod(gi_g, q, 0.0);
	vec4 b = textureLod(gi_b, q, 0.0);
	vec3 l = max(vec3(r.x + dot(r.yzw, sn), g.x + dot(g.yzw, sn), b.x + dot(b.yzw, sn)), vec3(r.x, g.x, b.x) * 0.12);
	so = mix(1.0, clamp(dot(vec3(r.x, g.x, b.x), vec3(0.4)) * 1.9 + 0.08, 0.0, 1.0), k);
	return vec4(l * gi_gain + gi_floor, k);
}
