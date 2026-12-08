shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, shadows_disabled;
// A rain streak: a thin quad along the fall direction, turned to face the camera.
// Hidden under roofs and awnings using the weather cover map.
#include "res://assets/shaders/weather.gdshaderinc"

global uniform vec4 weather_light;
uniform vec3 fall_dir = vec3(0.0, -1.0, 0.0);
uniform float width = 0.010;
uniform float streak = 0.55;
uniform float opacity = 0.42;

varying vec3 wpos;
varying float age;

void vertex() {
	vec3 c = MODEL_MATRIX[3].xyz;
	vec3 axis = normalize(fall_dir);
	vec3 to_cam = CAMERA_POSITION_WORLD - c;
	float dist = length(to_cam);
	vec3 side = normalize(cross(axis, to_cam));
	// Far streaks get wider so they don't shimmer below a pixel.
	float w = width * (1.0 + dist * 0.06);
	wpos = c + side * VERTEX.x * w + axis * VERTEX.y * streak;
	VERTEX = (VIEW_MATRIX * vec4(wpos, 1.0)).xyz;
	age = INSTANCE_CUSTOM.z;
}

void fragment() {
	if (wpos.y < wx_cover_height(wpos.xz) + 0.03) {
		discard;
	}
	float across = 1.0 - abs(UV.x * 2.0 - 1.0);
	float dist = length(CAMERA_POSITION_WORLD - wpos);
	float life = smoothstep(0.0, 0.08, age) * (1.0 - smoothstep(0.92, 1.0, age));
	ALBEDO = weather_light.rgb;
	ALPHA = opacity * across * (0.25 + 0.75 * UV.y) * life * smoothstep(0.5, 1.6, dist) * weather_light.a;
}
