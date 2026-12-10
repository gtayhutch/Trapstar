shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, shadows_disabled;
// A soft round snowflake facing the camera, hidden under cover.
#include "res://assets/shaders/weather.gdshaderinc"

global uniform vec4 weather_light;
uniform float size = 0.035;
uniform float opacity = 0.9;

varying vec3 wpos;
varying float age;

void vertex() {
	vec3 c = MODEL_MATRIX[3].xyz;
	float dist = length(CAMERA_POSITION_WORLD - c);
	float s = size * (0.6 + 0.8 * INSTANCE_CUSTOM.y) * (1.0 + dist * 0.03);
	wpos = c + (INV_VIEW_MATRIX[0].xyz * VERTEX.x + INV_VIEW_MATRIX[1].xyz * VERTEX.y) * s;
	VERTEX = (VIEW_MATRIX * vec4(wpos, 1.0)).xyz;
	age = INSTANCE_CUSTOM.z;
	// A flake wholly under cover collapses to a point (see rain_drop.gdshader).
	if (c.y + s + 0.05 < wx_cover_height_lod(c.xz)) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	if (wpos.y < wx_cover_height(wpos.xz) + 0.03) {
		discard;
	}
	float r = length(UV - 0.5) * 2.0;
	float dist = length(CAMERA_POSITION_WORLD - wpos);
	float life = smoothstep(0.0, 0.05, age) * (1.0 - smoothstep(0.95, 1.0, age));
	ALBEDO = min(weather_light.rgb * 1.15, vec3(1.0));
	ALPHA = opacity * (1.0 - smoothstep(0.35, 1.0, r)) * life * smoothstep(0.25, 0.8, dist) * weather_light.a;
}
