shader_type spatial;
render_mode cull_disabled;
// Procedural ground / stone: two-tone value noise + darkening outside the playable map (edge shadowing).

uniform vec3 color_a : source_color = vec3(0.09, 0.19, 0.10);
uniform vec3 color_b : source_color = vec3(0.17, 0.29, 0.13);
uniform float scale = 1.3;
uniform vec2 map_half = vec2(8.0, 5.0);
uniform float edge_dark = 0.35;
uniform float cobble = 0.0;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	float n = noise(wpos.xz * scale) * 0.6 + noise(wpos.xz * scale * 4.0) * 0.4;
	vec3 c = mix(color_a, color_b, n);
	if (cobble > 0.0) {
		vec2 g = fract(wpos.xz * 9.0 + vec2(floor(wpos.z * 9.0) * 0.5, 0.0));
		float mortar = smoothstep(0.0, 0.08, g.x) * smoothstep(0.0, 0.08, g.y);
		c *= mix(1.0 - cobble, 1.0, mortar);
	}
	float edge = max(abs(wpos.x) - map_half.x, abs(wpos.z) - map_half.y);
	c *= clamp(1.0 - max(edge, 0.0) * edge_dark, 0.22, 1.0);
	ALBEDO = c;
	ROUGHNESS = 0.92;
}
