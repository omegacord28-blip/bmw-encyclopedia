shader_type spatial;
// Island ground: vertex colour = biome, plus procedural detail, wet sand, sand ripples,
// grass variation and animated caustics on the shallow sea floor.

uniform sampler2D detail_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D detail_nrm : hint_normal, repeat_enable, filter_linear_mipmap;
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

void fragment() {
	vec3 base = pow(COLOR.rgb, vec3(2.2));
	float dist = length(wpos - CAMERA_POSITION_WORLD);
	float near = 1.0 - smoothstep(60.0, 260.0, dist);
	float d1 = texture(detail_tex, wpos.xz * 0.035).r;
	float d2 = texture(detail_tex, wpos.xz * 0.21).r;
	float d3 = texture(detail_tex, wpos.xz * 1.3).r;
	float detail = d1 * 0.45 + mix(0.5, d2, 0.8) * 0.35 + mix(0.5, d3, near) * 0.2;
	float h = wpos.y;
	float slope = 1.0 - clamp(wnrm.y, 0.0, 1.0);
	float sand = (1.0 - smoothstep(2.0, 3.4, h)) * step(-0.3, h) * (1.0 - smoothstep(0.25, 0.4, slope));
	float grass = smoothstep(2.6, 4.5, h) * (1.0 - smoothstep(0.25, 0.35, slope));

	vec3 col = base * mix(0.72, 1.28, detail);
	// grass: warm dry patches and darker lush patches
	vec3 dry = vec3(0.42, 0.40, 0.12);
	col = mix(col, col * mix(vec3(0.85, 1.0, 0.8), vec3(1.25, 1.12, 0.75), smoothstep(0.45, 0.7, d1)), grass * 0.6);
	col = mix(col, dry * (0.8 + 0.4 * d2), grass * smoothstep(0.62, 0.8, d1) * 0.35);
	// sand: fine grain sparkle-free variation
	col = mix(col, col * (0.92 + 0.16 * d3), sand);
	// wet sand band along the waterline
	float wet = (1.0 - smoothstep(0.1, 0.85, h)) * step(-0.6, h);
	col *= mix(1.0, 0.62, wet);

	// normals: ripples on sand, generic bumps elsewhere
	vec3 n_rip = texture(detail_nrm, vec2(wpos.x * 0.6, wpos.z * 2.2)).rgb;
	vec3 n_gen = texture(detail_nrm, wpos.xz * 0.45).rgb;
	NORMAL_MAP = mix(n_gen, n_rip, sand);
	NORMAL_MAP_DEPTH = mix(0.5, 1.1, sand) * near;

	// caustics on the shallow sea floor
	float under = smoothstep(0.15, -0.25, h) * (1.0 - smoothstep(1.0, 9.0, -h));
	if (under > 0.001) {
		float c1 = texture(caustic_tex, wpos.xz * 0.11 + vec2(wtime * 0.035, wtime * 0.021)).r;
		float c2 = texture(caustic_tex, wpos.xz * 0.14 + vec2(-wtime * 0.027, wtime * 0.031)).r;
		float c = pow(clamp(1.0 - min(c1, c2) * 1.6, 0.0, 1.0), 5.0);
		col += vec3(0.55, 0.85, 0.95) * c * caustic_strength * under * sun_up;
		col *= mix(vec3(1.0), vec3(0.5, 0.82, 0.8), under);
	}
	ALBEDO = col;
	ROUGHNESS = mix(0.95, 0.3, wet);
	SPECULAR = mix(0.25, 0.65, wet);
}
