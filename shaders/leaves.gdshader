shader_type spatial;
// Feuillage texturé (cartes de feuilles Quaternius) pour MultiMesh : découpe alpha, teinte réglable,
// variation de teinte par zone, balancement au vent (même vent global que foliage.gdshader),
// lumière traversant les feuilles.
render_mode cull_disabled, diffuse_burley, specular_disabled;

global uniform float wind_strength;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0);
uniform float alpha_cut = 0.5;
uniform float sway_height = 6.0;   // hauteur de référence (m, espace objet)
uniform float sway_amount = 1.0;   // 0 = rigide (buissons bas : mettre une petite valeur)

varying float hgt;
varying float zone;

void vertex() {
	hgt = clamp(VERTEX.y / sway_height, 0.0, 1.0);
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	zone = fract(sin(dot(floor(wp.xz * 0.15), vec2(12.9898, 78.233))) * 43758.5453);
	float amp = (0.02 + wind_strength * 0.14) * hgt * hgt * sway_amount;
	VERTEX.x += sin(TIME * 1.3 + wp.x * 0.2 + wp.z * 0.15 + VERTEX.y * 0.8) * amp;
	VERTEX.z += cos(TIME * 1.1 + wp.z * 0.2 + VERTEX.y * 0.6) * amp * 0.7;
}

void fragment() {
	vec4 t = texture(albedo_tex, UV);
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	ALPHA = t.a;
	vec3 c = t.rgb * tint * (0.82 + zone * 0.34);
	c *= 0.7 + 0.3 * hgt;   // base des arbres un peu plus sombre (fausse occlusion)
	ALBEDO = c;
	ROUGHNESS = 0.8;
	BACKLIGHT = c * vec3(0.55, 0.75, 0.3) * 0.5;
}
