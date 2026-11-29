shader_type sky;

uniform sampler2D cloud_tex : repeat_enable, filter_linear;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform float day = 1.0;
uniform float sunset = 0.0;
uniform float cloud_cover = 0.55;
uniform float gloom = 0.0;
uniform vec3 top_day : source_color = vec3(0.05, 0.30, 0.80);
uniform vec3 hor_day : source_color = vec3(0.62, 0.84, 0.98);
uniform vec3 top_night : source_color = vec3(0.02, 0.035, 0.11);
uniform vec3 hor_night : source_color = vec3(0.07, 0.10, 0.22);
uniform vec3 sunset_col : source_color = vec3(1.0, 0.42, 0.15);
uniform vec3 sunset_high : source_color = vec3(0.95, 0.55, 0.45);

float hash13(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float clouds(vec2 uv) {
	float n = texture(cloud_tex, uv).r * 0.55 + texture(cloud_tex, uv * 2.7 + vec2(0.37)).r * 0.3 + texture(cloud_tex, uv * 6.1 + vec2(0.71, 0.2)).r * 0.15;
	return n;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	vec3 sd3 = normalize(sun_dir);
	float sd = max(dot(dir, sd3), 0.0);
	float h = clamp(dir.y, 0.0, 1.0);
	vec3 top = mix(top_night, top_day, day);
	vec3 hor = mix(hor_night, hor_day, day);
	// sunset: warm horizon on the sun side, pink band higher up
	float sun_side = pow(dot(normalize(dir.xz + 0.0001), normalize(sd3.xz + 0.0001)) * 0.5 + 0.5, 3.0);
	hor = mix(hor, sunset_col, clamp(sunset * (0.25 + 0.75 * sun_side), 0.0, 1.0));
	vec3 mid = mix(hor, top, 0.5);
	mid = mix(mid, sunset_high, sunset * 0.35 * sun_side);
	vec3 col = mix(hor, mid, smoothstep(0.0, 0.25, h));
	col = mix(col, top, smoothstep(0.2, 0.9, h));
	if (dir.y < 0.0) {
		col = mix(hor, hor * vec3(0.72, 0.86, 0.95), clamp(-dir.y * 5.0, 0.0, 1.0));
	}
	col *= 1.0 - 0.35 * gloom;
	float above = smoothstep(-0.06, 0.04, sun_dir.y);
	// sun disc, corona and Mie glow
	col += vec3(1.0, 0.92, 0.75) * smoothstep(0.9993, 0.9997, sd) * 14.0 * above;
	col += vec3(1.0, 0.82, 0.55) * pow(sd, 64.0) * 0.8 * above;
	col += mix(vec3(1.0, 0.75, 0.5), vec3(1.0, 0.5, 0.2), sunset) * pow(sd, 5.0) * (0.12 + 0.3 * sunset) * above;
	// moon (opposite the sun) and stars
	float night = 1.0 - day;
	float md = max(dot(dir, -sd3), 0.0);
	col += vec3(0.85, 0.9, 1.0) * smoothstep(0.9985, 0.9992, md) * 2.5 * night;
	col += vec3(0.4, 0.5, 0.8) * pow(md, 200.0) * 0.6 * night;
	if (night > 0.05 && dir.y > 0.0) {
		vec3 q = floor(dir * 260.0);
		float s = step(0.9965, hash13(q)) * (0.5 + 0.5 * hash13(q + 7.0));
		col += vec3(s) * night * clamp(dir.y * 3.0, 0.0, 1.0) * (1.0 - gloom);
	}
	if (!AT_CUBEMAP_PASS && dir.y > 0.01) {
		// high cirrus streaks
		vec2 cuv = dir.xz / (dir.y + 0.06) * 0.08 + vec2(TIME * 0.002, 0.0);
		float ci = texture(cloud_tex, vec2(cuv.x * 0.4, cuv.y * 2.5)).r;
		ci = smoothstep(0.55, 0.85, ci) * 0.35 * smoothstep(0.03, 0.3, dir.y);
		col = mix(col, mix(vec3(0.95), sunset_col, sunset * 0.6) * mix(0.15, 1.0, day), ci);
		// lit cumulus layer
		vec2 uv = dir.xz / (dir.y + 0.14) * 0.32 + vec2(TIME * 0.0035, TIME * 0.0012);
		float n = clouds(uv);
		float c = smoothstep(1.0 - cloud_cover, 1.0 - cloud_cover + 0.18, n);
		float n_sun = clouds(uv + normalize(sd3.xz + 0.0001) * 0.03);
		float lit = clamp(0.55 + (n - n_sun) * 6.0, 0.0, 1.0);
		vec3 lit_col = mix(vec3(1.0), vec3(1.0, 0.72, 0.45), sunset);
		vec3 shade_col = mix(vec3(0.55, 0.62, 0.72), vec3(0.55, 0.38, 0.42), sunset);
		vec3 cc = mix(shade_col, lit_col, lit) * mix(0.12, 1.0, day);
		cc += lit_col * pow(sd, 8.0) * 0.6 * above * (1.0 - smoothstep(0.5, 0.9, n));
		cc *= 1.0 - 0.45 * gloom;
		c *= smoothstep(0.01, 0.16, dir.y);
		col = mix(col, cc, c * 0.94);
	}
	COLOR = col;
}
