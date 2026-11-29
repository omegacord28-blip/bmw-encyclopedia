shader_type spatial;
render_mode blend_mix, cull_disabled, depth_draw_never, specular_schlick_ggx;
// QUALITY_DEFINES

uniform float wtime = 0.0;
uniform vec4 shallow_color : source_color = vec4(0.08, 0.82, 0.78, 1.0);
uniform vec4 mid_color : source_color = vec4(0.0, 0.56, 0.72, 1.0);
uniform vec4 deep_color : source_color = vec4(0.0, 0.17, 0.42, 1.0);
uniform vec4 sky_tint : source_color = vec4(0.62, 0.82, 0.97, 1.0);
uniform float clarity = 7.0;
uniform float wave_scale = 1.0;
uniform float day = 1.0;
uniform sampler2D normal_a : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D normal_b : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D foam_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;
#ifdef REFRACT
uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear_mipmap;
#endif

varying vec3 wpos;
varying float crest;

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
	crest = clamp(h / 0.6, 0.0, 1.0);
	wpos = w;
}

void fragment() {
	float d = texture(depth_tex, SCREEN_UV).r;
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, d);
	vec4 vw = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	vw.xyz /= vw.w;
	float depth = max(-vw.z + VERTEX.z, 0.0);
	float dist = length(wpos - CAMERA_POSITION_WORLD);

	vec2 uv1 = wpos.xz * 0.045 + vec2(wtime * 0.012, wtime * 0.008);
	vec2 uv2 = wpos.xz * 0.11 + vec2(-wtime * 0.018, wtime * 0.010);
	vec2 uv3 = wpos.xz * 0.012 + vec2(wtime * 0.004, -wtime * 0.003);
	vec3 na = texture(normal_a, uv1).rgb;
	vec3 nb = texture(normal_b, uv2).rgb;
	vec3 nc = texture(normal_a, uv3).rgb;
	NORMAL_MAP = normalize(mix(mix(na, nb, 0.5), nc, 0.3) * 2.0 - 1.0) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = mix(1.0, 0.45, smoothstep(40.0, 400.0, dist));

	// three-step absorption: turquoise shallows -> aqua -> deep blue
	float t1 = 1.0 - exp(-depth / clarity * 0.9);
	float t2 = 1.0 - exp(-depth / clarity * 0.25);
	vec3 col = mix(shallow_color.rgb, mid_color.rgb, t1);
	col = mix(col, deep_color.rgb, t2);
	col *= mix(0.25, 1.0, day);
	float alpha = mix(0.38, 0.97, pow(t1, 0.7));

	// foam: thin shoreline lace + rolling bands + a touch on wave crests
	float fn = texture(foam_tex, wpos.xz * 0.08 + vec2(wtime * 0.02, 0.0)).r;
	float fn2 = texture(foam_tex, wpos.xz * 0.23 - vec2(0.0, wtime * 0.03)).r;
	float edge = 1.0 - smoothstep(0.0, 0.32, depth);
	float roll = 0.5 + 0.5 * sin(depth * 2.4 - wtime * 1.7 + fn * 4.0);
	float band = smoothstep(0.3, 1.2, depth) * (1.0 - smoothstep(1.4, 3.2, depth));
	float lace = smoothstep(0.6, 0.7, fn * 0.6 + fn2 * 0.5);
	float foam = clamp(edge * (0.45 + lace * 0.6) + band * roll * lace * 0.5, 0.0, 1.0);
	foam += smoothstep(0.75, 1.0, crest) * smoothstep(0.6, 0.75, fn2) * 0.35 * (1.0 - smoothstep(60.0, 200.0, dist));
	foam = clamp(foam, 0.0, 1.0);

	// fresnel reflection of the sky
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	col = mix(col, sky_tint.rgb * mix(0.3, 1.0, day), fres * 0.35);

	float a_out = clamp(max(alpha + fres * 0.25, foam * 0.92), 0.0, 1.0);
	vec3 alb = mix(col * 0.5, vec3(0.9) * mix(0.35, 1.0, day), foam);
#ifdef REFRACT
	// refracted sea floor shows through as unlit light, the water itself covers the rest
	vec2 ruv = SCREEN_UV + (NORMAL_MAP.xy - 0.5) * 0.03 * (1.0 - t1) * (1.0 - smoothstep(20.0, 120.0, dist));
	vec3 refr = textureLod(screen_tex, ruv, 0.0).rgb;
	EMISSION = refr * mix(vec3(1.0), shallow_color.rgb * 1.25, 0.4) * (1.0 - a_out);
	ALBEDO = alb * a_out;
	ALPHA = 1.0;
#else
	ALBEDO = alb;
	ALPHA = a_out;
#endif
	ROUGHNESS = mix(0.03, 0.85, foam);
	SPECULAR = 0.9;
	METALLIC = 0.0;
}
