shader_type spatial;
// Map ground. Vertex alpha picks the surface: 0.9 yard/terrain and 0.7 park use grass,
// 0.5 vacant lot, 0.3 rail bed gravel. Anything else (1.0) keeps its plain vertex colour.
// Textures are projected from above in world space, `tile` metres per repeat.

uniform sampler2D grass_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D lot_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D lot_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float tile = 6.0;
uniform float gravel_tile = 3.0;

#include "res://assets/shaders/weather.gdshaderinc"

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float id = COLOR.a;
	vec2 uv = world_pos.xz / tile;
	ROUGHNESS = 0.95;
	if (id > 0.95) {
		ALBEDO = COLOR.rgb;
	} else if (id > 0.6) {
		// Break up visible repeats by blending in a rotated, larger copy.
		vec2 uv2 = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * uv * 0.37;
		float m = smoothstep(0.35, 0.65, texture(lot_albedo, uv * 0.11).g * 1.6 - 0.2);
		ALBEDO = mix(texture(grass_albedo, uv).rgb, texture(grass_albedo, uv2).rgb, 0.35)
				* (id > 0.8 ? 1.0 : 1.08) * mix(1.0, 0.92, m);
		NORMAL_MAP = texture(grass_normal, uv).rgb;
	} else if (id > 0.4) {
		ALBEDO = texture(lot_albedo, uv).rgb;
		NORMAL_MAP = texture(lot_normal, uv).rgb;
	} else {
		vec2 g = world_pos.xz / gravel_tile;
		ALBEDO = texture(gravel_albedo, g).rgb;
		NORMAL_MAP = texture(gravel_normal, g).rgb;
	}
	// Grass soaks rain up, so fewer puddles there.
	WEATHER_FRAGMENT(1.0, (id > 0.6 && id < 0.95) ? 0.35 : 1.0, 1.0)
}
