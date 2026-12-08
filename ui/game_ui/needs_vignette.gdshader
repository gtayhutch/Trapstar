shader_type canvas_item;
// Screen edge effect for the needs system: dark edges and slow blinks when
// tired, a pulsing red edge when hurt. Both 0 to 1, pushed by NeedsHud.

uniform float tired : hint_range(0.0, 1.0) = 0.0;
uniform float hurt : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 uv = UV - 0.5;
	float d = length(uv * vec2(1.0, 0.7));
	float edge = smoothstep(0.2, 0.62, d);
	// Tired: edges close in, and past halfway the eyes droop now and then.
	float droop = tired > 0.5 ? pow(max(sin(TIME * 0.7), 0.0), 24.0) * (tired - 0.5) * 2.0 : 0.0;
	float dark = clamp(edge * (0.2 + 0.6 * tired) * step(0.001, tired) + droop * smoothstep(0.0, 0.5, abs(uv.y) + 0.15), 0.0, 0.95);
	float beat = 0.8 + 0.2 * sin(TIME * 5.0);
	float red = edge * (0.3 + 0.5 * hurt) * step(0.001, hurt) * beat;
	float a = 1.0 - (1.0 - dark) * (1.0 - red);
	vec3 col = mix(vec3(0.0), vec3(0.55, 0.0, 0.02), red / max(a, 0.001));
	COLOR = vec4(col, a);
}
