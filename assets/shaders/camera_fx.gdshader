shader_type canvas_item;
// Full-screen camera effects drawn over the 3D view, under the HUD:
// vignette, film grain and slight colour fringing toward the edges.
// Driven by SceneLook from data/config/look.tres.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear, repeat_disable;
uniform float vignette : hint_range(0.0, 1.0) = 0.28;
uniform float grain : hint_range(0.0, 0.2) = 0.03;
uniform float aberration : hint_range(0.0, 0.01) = 0.0012;

float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 d = uv - 0.5;
	// Aspect-correct distance from the centre, 1.0 at the corners.
	float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	// Distance in screen heights, so the falloff is round; divided by the corner's.
	vec2 da = vec2(d.x * aspect, d.y);
	float r2 = dot(da, da) / (0.25 * (aspect * aspect + 1.0));

	vec3 col;
	if (aberration > 0.0) {
		vec2 off = d * aberration * r2 * 2.0;
		col.r = texture(screen_tex, uv - off).r;
		col.g = texture(screen_tex, uv).g;
		col.b = texture(screen_tex, uv + off).b;
	} else {
		col = texture(screen_tex, uv).rgb;
	}

	col *= 1.0 - vignette * smoothstep(0.15, 1.0, r2);

	if (grain > 0.0) {
		// New noise each frame, stronger in the darks like real film.
		float t = floor(TIME * 24.0);
		float n = hash(FRAGCOORD.xy + vec2(t * 17.0, t * 31.0)) - 0.5;
		float lum = dot(col, vec3(0.2126, 0.7152, 0.0722));
		col += n * grain * (1.0 - 0.6 * lum);
	}
	COLOR = vec4(max(col, vec3(0.0)), 1.0);
}
