shader_type spatial;
// Map ground. Vertex alpha picks the surface: 0.9 yard/terrain and 0.7 park use grass (with
// patches of parkway dirt), 0.5 open lot, 0.4 overgrown vacant lot, 0.3 rail bed gravel,
// 0.2 truck-lot gravel. Anything else (1.0) keeps its plain vertex colour.
// Textures are projected from above in world space, `tile` metres per repeat.

uniform sampler2D grass_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D lot_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D lot_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D weeds_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D weeds_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D truck_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D truck_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D parkway_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D parkway_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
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
	float gloss = 0.6; // how glossy rain can make it
	if (id > 0.95) {
		ALBEDO = COLOR.rgb;
	} else if (id > 0.6) {
		// Break up visible repeats by blending in a rotated, larger copy.
		vec2 uv2 = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * uv * 0.37;
		float m = smoothstep(0.35, 0.65, texture(lot_albedo, uv * 0.11).g * 1.6 - 0.2);
		vec3 grass = mix(texture(grass_albedo, uv).rgb, texture(grass_albedo, uv2).rgb, 0.35)
				* (id > 0.8 ? 1.0 : 1.08);
		// worn dirt-and-grass patches, like a Chicago parkway, mostly in yards
		vec2 puv = world_pos.xz / 4.0;
		float wear = smoothstep(0.55, 0.75, m * 0.7 + texture(lot_albedo, uv * 0.047 + 0.31).r * 0.6)
				* (id > 0.8 ? 1.0 : 0.4);
		ALBEDO = mix(grass * mix(1.0, 0.92, m), texture(parkway_albedo, puv).rgb, wear);
		NORMAL_MAP = mix(texture(grass_normal, uv).rgb, texture(parkway_normal, puv).rgb, wear);
		gloss = mix(0.15, 0.4, wear);
	} else if (id > 0.45) {
		ALBEDO = texture(lot_albedo, uv).rgb;
		NORMAL_MAP = texture(lot_normal, uv).rgb;
		gloss = 0.85;
	} else if (id > 0.35) {
		vec2 wuv = world_pos.xz / 5.0;
		ALBEDO = texture(weeds_albedo, wuv).rgb;
		NORMAL_MAP = texture(weeds_normal, wuv).rgb;
		gloss = 0.3;
	} else if (id < 0.25) {
		vec2 tuv = world_pos.xz / 5.0;
		ALBEDO = texture(truck_albedo, tuv).rgb;
		NORMAL_MAP = texture(truck_normal, tuv).rgb;
	} else {
		vec2 g = world_pos.xz / gravel_tile;
		ALBEDO = texture(gravel_albedo, g).rgb;
		NORMAL_MAP = texture(gravel_normal, g).rgb;
	}
	// Grass soaks rain up, so far fewer puddles there; gravel drains a little too.
	float pud_ok = (id > 0.6 && id < 0.95) ? 0.35 : ((id > 0.25 && id < 0.35) ? 0.6 : 1.0);
	WEATHER_FRAGMENT_EX(1.0, pud_ok, 1.0, 0.0, gloss)
}
