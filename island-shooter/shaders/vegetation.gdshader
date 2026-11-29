shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, specular_disabled;

// Wind sway for palms, trees, bushes, ferns. Works with MultiMesh instances.
// Vertex colour: rgb = albedo (sRGB-ish), a = leaf flutter weight.
uniform float sway = 0.38;
uniform float speed = 1.3;
uniform float height_ref = 10.0;
uniform vec3 wind = vec3(1.0, 0.0, 0.35);
varying vec3 tint;

void vertex() {
	vec3 wp = MODEL_MATRIX[3].xyz;
	float hsh = fract(sin(dot(wp.xz, vec2(12.9898, 78.233))) * 43758.5453);
	tint = mix(vec3(0.80), vec3(1.14), hsh);
	float w = clamp(VERTEX.y / height_ref, 0.0, 1.0);
	w = w * w;
	float ph = TIME * speed + wp.x * 0.05 + wp.z * 0.04 + hsh * 6.28;
	float g = sin(ph) * 0.6 + sin(ph * 2.1 + 1.3) * 0.25 + 0.4;
	vec3 off = wind * g * sway * w * height_ref * 0.12;
	float s2 = max(dot(MODEL_MATRIX[0].xyz, MODEL_MATRIX[0].xyz), 0.0001);
	VERTEX += (vec4(off, 0.0) * MODEL_MATRIX).xyz / s2;
	VERTEX.y += sin(TIME * 4.5 + VERTEX.x * 3.0 + hsh * 6.0) * 0.07 * COLOR.a * clamp(VERTEX.y / height_ref + 0.2, 0.0, 1.0);
}

void fragment() {
	ALBEDO = pow(COLOR.rgb, vec3(2.2)) * tint;
	ROUGHNESS = 0.95;
	BACKLIGHT = vec3(0.35, 0.45, 0.12) * COLOR.a;
}
