shader_type spatial;
// Feuillage / aiguilles d'arbres (MultiMesh) : oscillation selon la hauteur + vent global,
// surface irrégulière (bosses de feuilles), fausse occlusion ambiante et lumière traversant les feuilles.
render_mode cull_back, diffuse_burley, specular_disabled;

global uniform float wind_strength;

uniform vec3 leaf_color : source_color = vec3(0.14, 0.30, 0.09);
uniform vec3 leaf_tip_color : source_color = vec3(0.28, 0.44, 0.14);
uniform float sway_height = 10.0;     // hauteur de référence de l'arbre (m)
uniform float lumpiness = 0.22;       // amplitude des bosses de feuillage (m)

varying float hgt;
varying float tint;
varying vec3 wpos;
varying float ao;

float hash31(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float vnoise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(mix(hash31(i), hash31(i + vec3(1, 0, 0)), f.x), mix(hash31(i + vec3(0, 1, 0)), hash31(i + vec3(1, 1, 0)), f.x), f.y);
	float b = mix(mix(hash31(i + vec3(0, 0, 1)), hash31(i + vec3(1, 0, 1)), f.x), mix(hash31(i + vec3(0, 1, 1)), hash31(i + vec3(1, 1, 1)), f.x), f.y);
	return mix(a, b, f.z);
}

void vertex() {
	hgt = clamp(VERTEX.y / sway_height, 0.0, 1.0);
	// Bosses : on déplace chaque sommet le long de sa normale selon un bruit 3D (en espace objet)
	float bump = vnoise3(VERTEX * 1.7) * 0.7 + vnoise3(VERTEX * 4.1) * 0.3;
	VERTEX += NORMAL * (bump - 0.5) * lumpiness;
	// Plus le sommet est bas et tourné vers le bas / le centre, plus il est sombre
	ao = clamp(0.55 + 0.45 * NORMAL.y + 0.5 * bump, 0.0, 1.0);
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	tint = fract(sin(dot(floor(wpos.xz * 0.2), vec2(12.9898, 78.233))) * 43758.5453);
	float amp = (0.03 + wind_strength * 0.18) * hgt * hgt;
	VERTEX.x += sin(TIME * 1.3 + wpos.x * 0.2 + wpos.z * 0.15) * amp;
	VERTEX.z += cos(TIME * 1.1 + wpos.z * 0.2) * amp * 0.7;
}

void fragment() {
	// Détail fin des feuilles (taches claires / sombres) en espace monde
	float d = vnoise3(wpos * 3.2) * 0.6 + vnoise3(wpos * 9.0) * 0.4;
	vec3 c = mix(leaf_color, leaf_tip_color, clamp(hgt * 0.8 + d * 0.5, 0.0, 1.0));
	c *= 0.82 + tint * 0.3;
	c *= 0.55 + 0.45 * ao;
	ALBEDO = c;
	ROUGHNESS = 0.8;
	// Lumière qui traverse les feuilles (vue à contre-jour)
	BACKLIGHT = c * vec3(0.6, 0.8, 0.3) * 0.55;
}
