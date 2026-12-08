shader_type spatial;
render_mode cull_back, diffuse_burley, specular_disabled;
// Paints a Kenney animated character from two skin textures and recolours it.
// The head (hair and face) comes from face_tex, everything else from outfit_tex.
// Colours are matched and replaced in sRGB, then converted to linear at the end.
// Each recolour keeps the original shading by scaling the new colour by how
// much lighter or darker each pixel is than the source colour.

uniform sampler2D face_tex : filter_nearest_mipmap, repeat_disable;
uniform sampler2D outfit_tex : filter_nearest_mipmap, repeat_disable;

// UV box of the head on the Kenney skin layout (x < max.x and y < max.y).
uniform vec2 head_max = vec2(0.622, 0.47);
// Boxes (min x, min y, max x, max y) around eyes, brows and mouth that hair
// recolouring leaves alone, for faces whose features share the hair colour.
uniform vec4 face_box = vec4(0.0);
uniform vec4 face_box2 = vec4(0.0);

uniform vec3 skin_src = vec3(0.961, 0.549, 0.416);
uniform vec3 skin_color = vec3(0.961, 0.549, 0.416);

uniform bool recolor_hair = false;
uniform vec3 hair_src = vec3(0.133, 0.059, 0.059);
uniform vec3 hair_color = vec3(0.133, 0.059, 0.059);

uniform bool recolor_top = false;
uniform vec3 top_src = vec3(1.0);
uniform vec3 top_color = vec3(1.0);
uniform float top_tolerance = 0.12;

uniform bool recolor_bottom = false;
uniform vec3 bottom_src = vec3(1.0);
uniform vec3 bottom_color = vec3(1.0);
uniform float bottom_tolerance = 0.12;

vec3 rgb2hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	float e = 1.0e-10;
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}

float luma(vec3 c) {
	return dot(c, vec3(0.299, 0.587, 0.114));
}

vec3 swap(vec3 px, vec3 src, vec3 dst) {
	float ratio = luma(px) / max(luma(src), 0.02);
	return clamp(dst * ratio, 0.0, 1.0);
}

bool in_box(vec2 uv, vec4 b) {
	return uv.x > b.x && uv.y > b.y && uv.x < b.z && uv.y < b.w;
}

vec3 to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

void fragment() {
	vec2 uv = UV;
	bool head = uv.x < head_max.x && uv.y < head_max.y;
	vec3 c = head ? texture(face_tex, uv).rgb : texture(outfit_tex, uv).rgb;

	vec3 hsv = rgb2hsv(c);
	bool is_skin = hsv.x > 0.03 && hsv.x < 0.065 && hsv.y > 0.35 && hsv.y < 0.62 && hsv.z > 0.75;
	if (is_skin) {
		c = clamp(skin_color * (c / skin_src), 0.0, 1.0);
	} else if (head) {
		bool in_face = in_box(uv, face_box) || in_box(uv, face_box2);
		if (recolor_hair && !in_face && distance(c, hair_src) < 0.09) {
			c = swap(c, hair_src, hair_color);
		}
	} else {
		bool torso = uv.x < head_max.x || (uv.x > 0.8 && uv.y < 0.72);
		bool legs = uv.x >= head_max.x && uv.y >= 0.72;
		if (recolor_top && torso && distance(c, top_src) < top_tolerance) {
			c = swap(c, top_src, top_color);
		} else if (recolor_bottom && legs && distance(c, bottom_src) < bottom_tolerance) {
			c = swap(c, bottom_src, bottom_color);
		}
	}

	ALBEDO = to_linear(c);
	ROUGHNESS = 1.0;
}
