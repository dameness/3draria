// Formas translúcidas (Glass Wall): o alfa vem do sprite (moldura opaca, miolo ~30%). Mesma luz dos blocos (cor do vértice:
// r = céu, g = tocha). Superfície à parte da malha do chunk, como a água (ver chunk_mesher.gd, glass_out).
shader_type spatial;
render_mode unshaded, blend_mix, cull_back, depth_draw_never;

uniform sampler2D atlas : source_color, filter_nearest;
uniform float daylight = 1.0;
uniform vec3 sky_tint = vec3(1.0);

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec4 t = texture(atlas, UV);
	vec3 sky = COLOR.r * daylight * sky_tint;
	vec3 torch = COLOR.g * vec3(1.0, 0.8, 0.55);
	float glint = smoothstep(0.9, 1.0, sin((wpos.x + wpos.z) * 1.3 + wpos.y * 0.6 - TIME * 0.7));   // reflexo que passa devagar
	ALBEDO = t.rgb * max(max(sky, torch), vec3(0.04)) + vec3(0.25) * glint * daylight;
	ALPHA = clamp(t.a + 0.2 * glint, 0.0, 1.0);
}
