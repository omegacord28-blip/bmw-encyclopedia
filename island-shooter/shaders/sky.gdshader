shader_type sky;

uniform sampler2D cloud_tex : repeat_enable, filter_linear;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform float day = 1.0;
uniform float sunset = 0.0;
uniform float cloud_cover = 0.55;
uniform float gloom = 0.0;
uniform vec3 top_day : source_color = vec3(0.07, 0.34, 0.84);
uniform vec3 hor_day : source_color = vec3(0.60, 0.82, 0.97);
uniform vec3 top_night : source_color = vec3(0.02, 0.035, 0.11);
uniform vec3 hor_night : source_color = vec3(0.07, 0.10, 0.22);
uniform vec3 sunset_col : source_color = vec3(1.0, 0.45, 0.18);

float hash13(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	vec3 sd3 = normalize(sun_dir);
	float sd = max(dot(dir, sd3), 0.0);
	float h = clamp(dir.y, 0.0, 1.0);
	vec3 top = mix(top_night, top_day, day);
	vec3 hor = mix(hor_night, hor_day, day);
	hor = mix(hor, sunset_col, clamp(sunset * (0.15 + 0.85 * pow(sd, 3.0)), 0.0, 1.0));
	vec3 col = mix(hor, top, pow(h, 0.45));
	if (dir.y < 0.0) {
		col = mix(hor, hor * vec3(0.7, 0.85, 0.95), clamp(-dir.y * 5.0, 0.0, 1.0));
	}
	col *= 1.0 - 0.35 * gloom;
	float above = smoothstep(-0.06, 0.04, sun_dir.y);
	col += vec3(1.0, 0.92, 0.75) * smoothstep(0.9994, 0.9998, sd) * 12.0 * above;
	col += vec3(1.0, 0.8, 0.5) * pow(sd, 48.0) * 0.55 * above;
	col += vec3(1.0, 0.75, 0.5) * pow(sd, 6.0) * 0.12 * above;

	// stars
	float night = 1.0 - day;
	if (night > 0.05 && dir.y > 0.0) {
		vec3 q = floor(dir * 220.0);
		float s = step(0.9965, hash13(q));
		col += vec3(s) * night * clamp(dir.y * 3.0, 0.0, 1.0) * 0.9;
	}

	if (!AT_CUBEMAP_PASS && dir.y > 0.01) {
		vec2 uv = dir.xz / (dir.y + 0.14) * 0.32 + vec2(TIME * 0.0035, TIME * 0.0012);
		float n = texture(cloud_tex, uv).r * 0.65 + texture(cloud_tex, uv * 2.9 + vec2(0.37)).r * 0.35;
		float c = smoothstep(1.0 - cloud_cover, 1.0 - cloud_cover + 0.2, n);
		c *= smoothstep(0.01, 0.18, dir.y);
		vec3 cc = mix(vec3(0.10, 0.12, 0.20), vec3(1.0, 1.0, 1.0), day);
		cc *= (0.82 + 0.35 * pow(sd, 4.0)) * (1.0 - 0.45 * gloom);
		cc = mix(cc, sunset_col * 1.1, sunset * 0.5);
		cc *= mix(0.78, 1.0, 1.0 - smoothstep(0.55, 1.0, n));
		col = mix(col, cc, c * 0.92);
	}
	COLOR = col;
}
