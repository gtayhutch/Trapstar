shader_type spatial;
render_mode cull_disabled;
// Quaternius Ultimate Animated Character Pack people, all parts merged into one surface.
// Vertex color rgb is the part's original color (sRGB); alpha * 10 is a slot code:
// 0 keep, 1 skin, 2 shirt, 3 pants, 4 hair. Each person sets the slot colors per instance.

instance uniform vec4 skin_tone : source_color = vec4(0.55, 0.38, 0.27, 1.0);
instance uniform vec4 shirt_color : source_color = vec4(0.0);
instance uniform vec4 pants_color : source_color = vec4(0.0);
instance uniform vec4 hair_color : source_color = vec4(0.0);

varying flat int slot;
varying vec3 base_color;

void vertex() {
	slot = int(round(COLOR.a * 10.0));
	base_color = pow(COLOR.rgb, vec3(2.2));
}

void fragment() {
	vec3 c = base_color;
	if (slot == 1) {
		c = skin_tone.rgb;
	} else if (slot == 2 && shirt_color.a > 0.5) {
		c = shirt_color.rgb;
	} else if (slot == 3 && pants_color.a > 0.5) {
		c = pants_color.rgb;
	} else if (slot == 4 && hair_color.a > 0.5) {
		c = hair_color.rgb;
	}
	ALBEDO = c;
	ROUGHNESS = 0.85;
	SPECULAR = 0.3;
}
