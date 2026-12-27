shader_type spatial;
render_mode unshaded, skip_vertex_transform, cull_disabled, depth_draw_never, shadows_disabled, blend_add;
// 断了的电线隔一会儿迸一阵火花。全靠时间算位置，不用脚本
varying float life;

float h(float x) { return fract(sin(x * 12.9898) * 43758.5453); }

vec3 at(vec3 v, float t) { return v * t + vec3(0.0, -4.9 * t * t, 0.0); }

void vertex() {
	float id = float(INSTANCE_ID);
	float beat = TIME / 1.7;
	float n = floor(beat);
	float t = fract(beat) * 1.7 - h(n) * 0.5;          // 每一阵开始得有早有晚
	t -= h(id + n) * 0.12;
	life = 1.0 - t / (0.35 + 0.35 * h(id * 1.7 + n));
	float a = h(id + n * 3.1) * 6.2832;
	vec3 v = vec3(cos(a), 0.0, sin(a)) * (0.6 + 2.2 * h(id * 2.3 + n)) + vec3(0.0, 0.8 + 2.4 * h(id * 3.7 + n), 0.0);
	vec4 p = VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz + at(v, t), 1.0);
	vec4 q = VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz + at(v, t + 0.035), 1.0);
	vec2 d = normalize(q.xy - p.xy + vec2(1e-4));
	p.xy += d * VERTEX.y * 0.10 + vec2(-d.y, d.x) * VERTEX.x * 0.014;
	VERTEX = t > 0.0 && life > 0.0 ? p.xyz : vec3(0.0, 0.0, 10.0);
}

void fragment() {
	ALBEDO = mix(vec3(1.0, 0.35, 0.08), vec3(0.85, 0.92, 1.0), life) * 5.0 * life;
}
