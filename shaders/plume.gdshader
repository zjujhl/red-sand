shader_type spatial;
render_mode skip_vertex_transform, cull_disabled, depth_draw_never, shadows_disabled;
// 一直冒着的烟柱：每个面片按时间循环上升、变大、散开，不用脚本。受光照，所以夜里也是暗的
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform vec3 tint = vec3(0.05);
uniform vec3 hot = vec3(0.0);        // 底下的火光映上来
uniform float high = 14.0;
uniform float size = 3.0;
uniform float dense = 0.7;
uniform float count = 16.0;
varying float age;
varying float seed;

void vertex() {
	seed = fract(sin(float(INSTANCE_ID) * 12.9898 + 0.7) * 43758.5453);
	age = fract(TIME * 0.085 + float(INSTANCE_ID) / count);
	vec3 o = MODEL_MATRIX[3].xyz;
	o += vec3(sin(seed * 40.0) * 0.4 + age * age * 4.5, age * high, cos(seed * 40.0) * 0.4 + age * age * 1.8);
	float s = size * (0.30 + 1.0 * age) * (0.8 + 0.4 * seed);
	float a = seed * 6.28 + age * 1.4 * (seed - 0.5);
	vec2 p = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * VERTEX.xy * s;
	vec4 c = VIEW_MATRIX * vec4(o, 1.0);
	c.xy += p;
	VERTEX = c.xyz;
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 0.8, 0.0, 0.0)).xyz + vec3(0.0, 0.0, 0.6));
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float r = length(q);
	float n = texture(noise_tex, UV * 0.5 + vec2(seed, seed * 1.7 - TIME * 0.02)).r;
	float body = smoothstep(1.0, 0.2, r + (n - 0.5) * 1.1) * smoothstep(1.0, 0.8, r);
	ALBEDO = tint * (0.8 + 0.5 * n);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	EMISSION = hot * (1.0 - smoothstep(0.0, 0.22, age)) * body;
	ALPHA = body * dense * smoothstep(0.0, 0.10, age) * pow(1.0 - age, 1.3);
}
