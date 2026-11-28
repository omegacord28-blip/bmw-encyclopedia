shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, specular_schlick_ggx;

uniform float wtime = 0.0;
uniform vec4 shallow_color : source_color = vec4(0.12, 0.88, 0.80, 1.0);
uniform vec4 deep_color : source_color = vec4(0.0, 0.30, 0.62, 1.0);
uniform float clarity = 7.0;
uniform float wave_scale = 1.0;
uniform sampler2D normal_a : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D normal_b : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D foam_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;

varying vec3 wpos;

// Must match IslandWorld.wave_height() in world.gd
const vec2 D1 = vec2(0.9578, 0.2873);
const vec2 D2 = vec2(-0.3714, 0.9285);
const vec2 D3 = vec2(0.7071, -0.7071);

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float k1 = 6.28318 / 60.0; float k2 = 6.28318 / 38.0; float k3 = 6.28318 / 21.0;
	float p1 = dot(w.xz, D1) * k1 + wtime * 1.0;
	float p2 = dot(w.xz, D2) * k2 + wtime * 1.25;
	float p3 = dot(w.xz, D3) * k3 + wtime * 1.6;
	float dcam = length(w.xz - CAMERA_POSITION_WORLD.xz);
	float fade = 1.0 - smoothstep(120.0, 420.0, dcam);
	float h = (0.35 * sin(p1) + 0.22 * sin(p2) + 0.10 * sin(p3)) * fade;
	vec2 g = (0.35 * k1 * cos(p1) * D1 + 0.22 * k2 * cos(p2) * D2 + 0.10 * k3 * cos(p3) * D3) * fade;
	VERTEX.y += h * wave_scale;
	NORMAL = normalize(vec3(-g.x * wave_scale, 1.0, -g.y * wave_scale));
	wpos = w;
}

void fragment() {
	float d = texture(depth_tex, SCREEN_UV).r;
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, d);
	vec4 vw = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	vw.xyz /= vw.w;
	float depth = max(-vw.z + VERTEX.z, 0.0);

	vec2 uv1 = wpos.xz * 0.045 + vec2(wtime * 0.012, wtime * 0.008);
	vec2 uv2 = wpos.xz * 0.11 + vec2(-wtime * 0.018, wtime * 0.010);
	NORMAL_MAP = mix(texture(normal_a, uv1).rgb, texture(normal_b, uv2).rgb, 0.5);
	NORMAL_MAP_DEPTH = 0.9;

	float t = 1.0 - exp(-depth / clarity * 1.6);
	vec3 col = mix(shallow_color.rgb, deep_color.rgb, t);
	float alpha = mix(0.28, 0.97, pow(t, 0.8));

	// Foam: thin line at the shoreline + rolling bands that travel up the beach.
	float fn = texture(foam_tex, wpos.xz * 0.08 + vec2(wtime * 0.02, 0.0)).r;
	float edge = 1.0 - smoothstep(0.0, 0.9, depth);
	float roll = 0.5 + 0.5 * sin(depth * 2.2 - wtime * 1.7 + fn * 4.0);
	float band = smoothstep(0.4, 1.4, depth) * (1.0 - smoothstep(1.6, 3.6, depth));
	float foam = clamp(edge * (0.6 + fn * 0.8) + band * roll * smoothstep(0.45, 0.75, fn), 0.0, 1.0);

	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	col = mix(col, vec3(0.55, 0.78, 0.95), fres * 0.35);
	ALBEDO = mix(col, vec3(1.0), foam);
	ALPHA = clamp(max(alpha + fres * 0.25, foam * 0.92), 0.0, 1.0);
	ROUGHNESS = mix(0.06, 0.9, foam);
	SPECULAR = 0.8;
	METALLIC = 0.0;
}
