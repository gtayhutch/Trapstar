shader_type canvas_item;
// Menu backdrop overlay: vignette, film grain and a dark band on the left so
// the menu text stays readable. With show_placeholder on it also paints a
// stand-in night sky with a sodium streetlight glow, for when no background
// image has been added yet.

uniform bool show_placeholder = true;
uniform float left_shade : hint_range(0.0, 1.0) = 0.75;
uniform float vignette : hint_range(0.0, 2.0) = 0.9;
uniform float grain : hint_range(0.0, 0.3) = 0.06;
uniform vec4 glow_color : source_color = vec4(0.96, 0.58, 0.18, 1.0);
uniform vec2 glow_center = vec2(0.72, 0.62);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 uv = UV;
	// Width over height: multiply a UV x distance by it to get screen heights.
	float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	vec3 base = vec3(0.0);
	float base_a = 0.0;
	if (show_placeholder) {
		vec3 top = vec3(0.035, 0.04, 0.06);
		vec3 bottom = vec3(0.02, 0.018, 0.017);
		base = mix(top, bottom, smoothstep(0.0, 1.0, uv.y));
		vec2 d = (uv - glow_center) * vec2(aspect / 1.6, 1.0);
		float g = exp(-dot(d, d) * 9.0);
		base += glow_color.rgb * g * 0.55;
		// Rooftop line: a blocky skyline silhouette across the lower third.
		float col = floor(uv.x * 38.0);
		float h = 0.62 + 0.08 * hash(vec2(col, 3.0)) + 0.05 * step(0.8, hash(vec2(col, 7.0)));
		float roof = step(h, uv.y);
		base = mix(base, vec3(0.012, 0.011, 0.012), roof * 0.92);
		// A few lit windows.
		vec2 cell = floor(uv * vec2(152.0, 90.0));
		float lit = step(0.985, hash(cell)) * roof * step(h + 0.03, uv.y);
		base += glow_color.rgb * lit * 0.35;
		base_a = 1.0;
	}
	float shade = left_shade * (1.0 - smoothstep(0.0, 0.55, uv.x));
	vec2 v = (uv - 0.5) * vec2(1.0, 0.85);
	float vig = clamp(dot(v, v) * vignette * 2.2, 0.0, 1.0);
	float darkness = clamp(shade + vig - shade * vig, 0.0, 1.0);
	float n = (hash(uv * 900.0 + fract(TIME * 13.0)) - 0.5) * grain;
	if (show_placeholder) {
		vec3 c = base * (1.0 - darkness) + n;
		COLOR = vec4(c, 1.0);
	} else {
		// Overlay only: black at `darkness`, then grain on top (white specks
		// for n > 0, black for n < 0), composited into one premultiplied-free
		// colour so the image underneath keeps its own detail.
		float g = abs(n);
		float a = darkness + g - darkness * g;
		vec3 rgb = a > 0.0 ? vec3(step(0.0, n) * g / a) : vec3(0.0);
		COLOR = vec4(rgb, a);
	}
}
