shader_type spatial;
// Touffes d'herbe (MultiMesh). La couleur vient d'un dégradé base -> pointe (COLOR.r = hauteur
// relative dans la touffe) et le vent fait osciller le sommet des brins.
render_mode cull_disabled, diffuse_burley, specular_disabled;

global uniform float wind_strength;

uniform vec3 color_base : source_color = vec3(0.09, 0.20, 0.05);
uniform vec3 color_tip : source_color = vec3(0.42, 0.58, 0.17);
uniform float tint_variation = 0.25;

varying float h;
varying float tint;

void vertex() {
	h = COLOR.r;
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	tint = fract(sin(dot(floor(wp.xz * 0.35), vec2(12.9898, 78.233))) * 43758.5453);
	float gust = sin(TIME * 1.8 + wp.x * 0.35 + wp.z * 0.27) + 0.5 * sin(TIME * 3.1 + wp.x * 0.9);
	float amp = 0.05 + wind_strength * 0.22;
	VERTEX.x += gust * amp * h * h;
	VERTEX.z += cos(TIME * 1.4 + wp.z * 0.4) * amp * 0.6 * h * h;
}

void fragment() {
	vec3 c = mix(color_base, color_tip, h);
	c *= 1.0 - tint_variation * 0.5 + tint * tint_variation;
	// Quelques touffes fleuries (blanc, jaune, violet) pour casser l'uniformité
	if (tint > 0.955 && h > 0.8) {
		vec3 flower = tint > 0.985 ? vec3(0.95, 0.85, 0.25) : (tint > 0.97 ? vec3(0.92, 0.92, 0.95) : vec3(0.6, 0.4, 0.8));
		c = mix(c, flower, smoothstep(0.8, 0.95, h));
	}
	ALBEDO = c;
	ROUGHNESS = 0.9;
	BACKLIGHT = c * vec3(0.5, 0.7, 0.25) * 0.5;
	// Normale vers le haut : l'herbe est éclairée comme le sol (évite les touffes sombres)
	NORMAL = (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz;
}
