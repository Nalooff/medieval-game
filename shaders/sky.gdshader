shader_type sky;
// Ciel dynamique : dégradé jour/nuit, crépuscule, soleil, lune, étoiles, nuages procéduraux.
// Les uniforms sont pilotés par SkyController (scripts/world/sky_controller.gd).

uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);      // direction VERS le soleil
uniform vec3 day_top : source_color = vec3(0.16, 0.34, 0.74);
uniform vec3 day_horizon : source_color = vec3(0.62, 0.75, 0.92);
uniform vec3 night_top : source_color = vec3(0.004, 0.008, 0.03);
uniform vec3 night_horizon : source_color = vec3(0.03, 0.04, 0.09);
uniform vec3 twilight_color : source_color = vec3(1.0, 0.45, 0.2);
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.35;
uniform float cloud_dark : hint_range(0.0, 1.0) = 0.0;   // orage : nuages sombres
uniform float cloud_speed = 0.01;
uniform float flash = 0.0;                                // éclair

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float hash31(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.1, 0.2, 0.3));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(17.1, 3.7);
		a *= 0.5;
	}
	return v;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float elev = sun_dir.y;
	float day = smoothstep(-0.14, 0.2, elev);                 // 0 nuit .. 1 jour
	float twilight = 1.0 - smoothstep(0.0, 0.38, abs(elev + 0.03));   // fort quand le soleil est bas
	float sun_dot = dot(dir, sun_dir);

	vec3 top = mix(night_top, day_top, day);
	vec3 hor = mix(night_horizon, day_horizon, day);
	float toward_sun = pow(max(sun_dot, 0.0), 3.0);
	hor = mix(hor, twilight_color, clamp(twilight * (0.25 + 0.75 * toward_sun), 0.0, 1.0));

	float t = pow(clamp(dir.y, 0.0, 1.0), 0.5);
	vec3 col = mix(hor, top, t);

	// Dessous de l'horizon : on assombrit vers une teinte "sol"
	if (dir.y < 0.0) {
		col = mix(hor, hor * 0.35, smoothstep(0.0, -0.25, dir.y));
	}

	// Étoiles
	float star_vis = (1.0 - day) * smoothstep(0.0, 0.15, dir.y);
	if (star_vis > 0.0) {
		vec3 cell = floor(dir * 260.0);
		float s = hash31(cell);
		float tw = 0.7 + 0.3 * sin(TIME * 2.0 + s * 40.0);
		col += vec3(1.0) * step(0.9975, s) * tw * star_vis;
	}

	// Soleil
	float sun_disc = smoothstep(0.99955, 0.99985, sun_dot);
	float sun_glow = pow(max(sun_dot, 0.0), 220.0) * 0.6 + pow(max(sun_dot, 0.0), 12.0) * 0.12;
	vec3 sun_col = mix(vec3(1.0, 0.55, 0.25), vec3(1.0, 0.96, 0.85), smoothstep(0.0, 0.35, elev));
	float sun_vis = smoothstep(-0.05, 0.05, dir.y + 0.02);
	col += sun_col * (sun_disc * 8.0 + sun_glow) * sun_vis * step(-0.1, elev);

	// Lune (opposée au soleil)
	vec3 moon_dir = -sun_dir;
	float moon_dot = dot(dir, moon_dir);
	float moon_disc = smoothstep(0.9993, 0.9996, moon_dot);
	col += vec3(0.8, 0.85, 1.0) * moon_disc * 1.5 * (1.0 - day) * step(0.0, moon_dir.y);
	col += vec3(0.35, 0.4, 0.6) * pow(max(moon_dot, 0.0), 60.0) * 0.25 * (1.0 - day);

	// Nuages (projection sur un plan)
	if (dir.y > 0.01) {
		vec2 uv = dir.xz / (dir.y + 0.12);
		vec2 drift = vec2(TIME * cloud_speed, TIME * cloud_speed * 0.35);
		float n = fbm(uv * 0.55 + drift);
		float detail = fbm(uv * 1.9 - drift * 1.6);
		n = n * 0.75 + detail * 0.25;
		float thresh = 1.0 - cloud_coverage;
		float density = smoothstep(thresh, thresh + 0.22, n);
		density *= smoothstep(0.01, 0.2, dir.y);                    // fondu à l'horizon

		float light = 0.25 + 0.75 * day;
		vec3 lit = mix(vec3(0.95, 0.96, 1.0), twilight_color, twilight * 0.55) * light;
		vec3 shade = mix(vec3(0.55, 0.6, 0.68), vec3(0.18, 0.19, 0.22), cloud_dark) * light;
		float edge = clamp((n - thresh) * 3.0, 0.0, 1.0);
		vec3 ccol = mix(lit, shade, edge * (0.4 + 0.6 * cloud_dark));
		ccol += vec3(0.6, 0.7, 1.0) * flash * 2.0;                  // éclair dans les nuages
		col = mix(col, ccol, density * 0.92);
	}

	COLOR = col + vec3(0.8, 0.85, 1.0) * flash * 0.35;
}
