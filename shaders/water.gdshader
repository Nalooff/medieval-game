shader_type spatial;
// Eau (lac / rivière) : couleur selon la profondeur, normales procédurales animées, écume sur les
// rives, réfraction légère. Un seul grand plan à WATER_LEVEL ; le terrain le recouvre là où il est plus haut.
render_mode cull_back, depth_draw_opaque, specular_schlick_ggx;

uniform sampler2D depth_tex : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D screen_tex : hint_screen_texture, repeat_disable, filter_linear_mipmap;

uniform vec3 shallow_color : source_color = vec3(0.12, 0.38, 0.36);
uniform vec3 deep_color : source_color = vec3(0.02, 0.10, 0.18);
uniform float absorb = 0.35;             // vitesse à laquelle la couleur devient "profonde"
uniform float clarity_k = 0.55;          // transparence (plus grand = plus opaque)
uniform vec2 flow = vec2(0.0, 0.6);      // direction/vitesse du courant (m/s)
uniform float wave_scale = 0.18;
uniform float wind_choppiness = 0.4;     // 0..1
global uniform float day_level;          // 0 nuit .. 1 jour (global, piloté par SkyController)
global uniform vec3 sky_reflect;         // couleur du ciel à l'horizon (global, piloté par SkyController)

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
			mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

float wave_height(vec2 p, float t) {
	float h = 0.0;
	h += vnoise(p * 0.8 + flow * t) * 0.5;
	h += vnoise(p * 1.9 - flow * t * 1.3 + 7.1) * 0.25;
	h += vnoise(p * 4.3 + vec2(t * 0.4, -t * 0.7)) * 0.12 * (0.4 + wind_choppiness);
	return h;
}

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz * wave_scale * 5.0;
	float t = TIME * 0.35;
	float e = 0.06;
	float hx = wave_height(p + vec2(e, 0.0), t) - wave_height(p - vec2(e, 0.0), t);
	float hz = wave_height(p + vec2(0.0, e), t) - wave_height(p - vec2(0.0, e), t);
	vec3 n_world = normalize(vec3(-hx * 2.2, 1.0, -hz * 2.2));
	NORMAL = normalize((VIEW_MATRIX * vec4(n_world, 0.0)).xyz);

	// Profondeur de la colonne d'eau sous la surface
	float depth_raw = texture(depth_tex, SCREEN_UV).r;
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, depth_raw);
	vec4 view = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	view.xyz /= view.w;
	float thick = max(0.0, (-view.z) - (-VERTEX.z));

	// Réfraction : on décale les UV de l'écran selon la normale
	vec2 offset = n_world.xz * 0.035 * clamp(thick, 0.0, 1.5);
	vec3 refr = textureLod(screen_tex, SCREEN_UV + offset, 0.0).rgb;

	float depth_mix = 1.0 - exp(-thick * absorb);
	vec3 water_col = mix(shallow_color, deep_color, depth_mix) * (0.15 + 0.85 * day_level);
	float clarity = exp(-thick * clarity_k);
	vec3 under = mix(water_col, refr, clarity);

	// Écume sur les rives + petites crêtes
	float shore = 1.0 - smoothstep(0.0, 0.55, thick);
	float foam_n = vnoise(world_pos.xz * 2.5 + flow * TIME * 0.8);
	float foam = shore * smoothstep(0.35, 0.8, foam_n + shore * 0.35);
	under += vec3(0.9) * foam * day_level;

	// Reflet du ciel (Fresnel) : plus l'angle est rasant, plus la surface reflète le ciel
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
	under = mix(under, sky_reflect * (0.25 + 0.75 * day_level), clamp(0.04 + fres * 0.85, 0.0, 0.9));

	ALBEDO = vec3(0.0);
	EMISSION = under;
	ROUGHNESS = 0.03;
	SPECULAR = 0.9;
	METALLIC = 0.0;
	ALPHA = smoothstep(0.0, 0.12, thick);   // bord adouci là où l'eau touche le sol
}
