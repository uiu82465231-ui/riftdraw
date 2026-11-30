shader_type spatial;
render_mode cull_disabled;
// Glowing arcane river: scrolling interference bands + emissive cyan.

uniform vec3 deep : source_color = vec3(0.02, 0.18, 0.24);
uniform vec3 glow : source_color = vec3(0.20, 0.90, 1.00);
uniform float energy = 1.2;

void fragment() {
	float a = sin(UV.y * 55.0 - TIME * 2.2 + sin(UV.x * 9.0) * 1.5) * 0.5 + 0.5;
	float b = sin(UV.y * 23.0 + TIME * 1.1 + UV.x * 14.0) * 0.5 + 0.5;
	float edge = smoothstep(0.0, 0.25, UV.x) * smoothstep(1.0, 0.75, UV.x);
	ALBEDO = deep;
	EMISSION = glow * energy * (0.25 + 0.55 * a * b) * (0.45 + 0.55 * edge);
	METALLIC = 0.3;
	ROUGHNESS = 0.08;
	SPECULAR = 0.8;
}
