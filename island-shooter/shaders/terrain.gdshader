shader_type spatial;
// QUALITY_DEFINES
// Photo-textured island ground (CC0 textures from Poly Haven):
// beach sand, grass, jungle floor, rock (tri-planar on slopes) and laterite dirt roads.
// Vertex colour alpha carries the road mask.

uniform sampler2D sand_alb : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D sand_nrm : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D grass_alb : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D grass_nrm : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D forest_alb : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D forest_nrm : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D rock_alb : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D rock_nrm : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D road_alb : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D road_nrm : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D detail_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D caustic_tex : repeat_enable, filter_linear_mipmap;
uniform float wtime = 0.0;
uniform float caustic_strength = 0.55;
uniform float sun_up = 1.0;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = NORMAL;
}

vec3 tri_w(vec3 n) {
	vec3 bw = pow(abs(n), vec3(4.0));
	return bw / (bw.x + bw.y + bw.z);
}

vec3 tri_rock_alb(vec3 p, vec3 n, float s) {
	vec3 bw = tri_w(n);
	return texture(rock_alb, p.zy * s).rgb * bw.x + texture(rock_alb, p.xz * s).rgb * bw.y + texture(rock_alb, p.xy * s).rgb * bw.z;
}

vec3 tri_rock_nrm(vec3 p, vec3 n, float s) {
	vec3 bw = tri_w(n);
	return texture(rock_nrm, p.zy * s).rgb * bw.x + texture(rock_nrm, p.xz * s).rgb * bw.y + texture(rock_nrm, p.xy * s).rgb * bw.z;
}

void fragment() {
	float h = wpos.y;
	float slope = 1.0 - clamp(wnrm.y, 0.0, 1.0);
	float macro = texture(detail_tex, wpos.xz * 0.012).r;
	float macro2 = texture(detail_tex, wpos.xz * 0.004 + vec2(0.3)).r;

	// ---- blend weights
	float w_sand = 1.0 - smoothstep(1.9 + macro * 0.8, 3.4 + macro, h);
	float w_rock = smoothstep(0.30, 0.48, slope + (macro - 0.5) * 0.1);
	w_rock = max(w_rock, smoothstep(40.0, 50.0, h) * 0.8);
	float jungle = smoothstep(12.0, 24.0, h + (macro2 - 0.5) * 16.0) * 0.6;
	float w_forest = jungle * (1.0 - w_sand);
	float w_grass = (1.0 - jungle) * (1.0 - w_sand);
	float w_road = COLOR.a * (1.0 - smoothstep(0.4, 0.7, slope));
	w_sand *= (1.0 - w_rock);
	w_grass *= (1.0 - w_rock);
	w_forest *= (1.0 - w_rock);
	float rest = 1.0 - w_road;
	w_sand *= rest; w_grass *= rest; w_forest *= rest; w_rock *= rest;

	vec2 uv = wpos.xz;
	vec3 alb = vec3(0.0);
	vec3 nrm = vec3(0.0);
	if (w_sand > 0.004) {
		alb += texture(sand_alb, uv * 0.22).rgb * w_sand;
		nrm += texture(sand_nrm, uv * 0.22).rgb * w_sand;
	}
	if (w_grass > 0.004) {
		vec3 g = mix(texture(grass_alb, uv * 0.3).rgb, texture(grass_alb, uv * 0.11 + vec2(0.37)).rgb, smoothstep(0.35, 0.65, macro));
		alb += g * vec3(0.82, 1.08, 0.7) * w_grass;
		nrm += texture(grass_nrm, uv * 0.3).rgb * w_grass;
	}
	if (w_forest > 0.004) {
		alb += mix(texture(forest_alb, uv * 0.25).rgb, texture(grass_alb, uv * 0.3).rgb, 0.35) * vec3(0.85, 0.95, 0.8) * w_forest;
		nrm += texture(forest_nrm, uv * 0.25).rgb * w_forest;
	}
	if (w_rock > 0.004) {
#ifdef LOW_Q
		alb += texture(rock_alb, uv * 0.15).rgb * w_rock;
		nrm += vec3(0.5, 0.5, 1.0) * w_rock;
#else
		alb += tri_rock_alb(wpos, wnrm, 0.15) * w_rock;
		nrm += tri_rock_nrm(wpos, wnrm, 0.15) * w_rock;
#endif
	}
	if (w_road > 0.004) {
		alb += texture(road_alb, uv * 0.28).rgb * w_road;
		nrm += texture(road_nrm, uv * 0.28).rgb * w_road;
	}
	float wsum = w_sand + w_grass + w_forest + w_rock + w_road;
	alb /= max(wsum, 0.001);
	nrm /= max(wsum, 0.001);

	// large-scale brightness / hue variation hides tiling
	alb *= mix(0.82, 1.12, macro);
	alb = mix(alb, alb * vec3(1.06, 1.0, 0.86), macro2 * w_grass);

	// wet sand along the waterline
	float wet = (1.0 - smoothstep(0.1, 0.85, h)) * step(-0.6, h);
	alb *= mix(1.0, 0.6, wet);

	// caustics on the shallow sea floor
	float under = smoothstep(0.15, -0.25, h) * (1.0 - smoothstep(1.0, 9.0, -h));
	if (under > 0.001) {
		float c1 = texture(caustic_tex, uv * 0.11 + vec2(wtime * 0.035, wtime * 0.021)).r;
		float c2 = texture(caustic_tex, uv * 0.14 + vec2(-wtime * 0.027, wtime * 0.031)).r;
		float c = pow(clamp(1.0 - min(c1, c2) * 1.6, 0.0, 1.0), 5.0);
		alb *= mix(vec3(1.0), vec3(0.55, 0.82, 0.8), under);
		alb += vec3(0.55, 0.85, 0.95) * c * caustic_strength * under * sun_up;
	}
	ALBEDO = alb;
	float dist = length(wpos - CAMERA_POSITION_WORLD);
#ifdef LOW_Q
	NORMAL_MAP = vec3(0.5, 0.5, 1.0);
#else
	NORMAL_MAP = nrm;
	NORMAL_MAP_DEPTH = 1.0 - smoothstep(80.0, 300.0, dist) * 0.7;
#endif
	ROUGHNESS = mix(0.95, 0.35, wet);
	SPECULAR = mix(0.3, 0.6, wet);
}
