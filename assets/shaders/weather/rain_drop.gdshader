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

// How much length and brightness vary from drop to drop (0 none).
uniform float variety = 0.6;
// Distance over which streaks thin out into the haze (the fog does the rest).
uniform float fade_far = 22.0;

varying vec3 wpos;
varying float age;
varying float seed;

void vertex() {
	vec3 c = MODEL_MATRIX[3].xyz;
	vec3 axis = normalize(fall_dir);
	vec3 to_cam = CAMERA_POSITION_WORLD - c;
	float dist = length(to_cam);
	// Looking straight along the fall direction the cross product vanishes: use any side.
	vec3 sx = cross(axis, to_cam);
	vec3 side = dot(sx, sx) > 1e-8 ? normalize(sx) : normalize(cross(axis, vec3(1.0, 0.0, 0.0)) + vec3(0.0, 0.0, 1e-4));
	// Far streaks get wider so they don't shimmer below a pixel.
	seed = INSTANCE_CUSTOM.y;
	float w = width * (1.0 + dist * 0.06) * mix(1.0, 0.6 + 0.8 * seed, variety);
	float len = streak * mix(1.0, 0.55 + 0.9 * fract(seed * 7.13), variety);
	wpos = c + side * VERTEX.x * w + axis * VERTEX.y * len;
	VERTEX = (VIEW_MATRIX * vec4(wpos, 1.0)).xyz;
	age = INSTANCE_CUSTOM.z;
	// A streak wholly under a roof collapses to a point: no pixels to shade and discard.
	// Streaks that cross the roof line still get cut per pixel in fragment().
	if (c.y + abs(axis.y) * len * 0.5 + 0.05 < wx_cover_height_lod(c.xz)) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	if (wpos.y < wx_cover_height(wpos.xz) + 0.03) {
		discard;
	}
	float across = 1.0 - abs(UV.x * 2.0 - 1.0);
	across *= across;
	float dist = length(CAMERA_POSITION_WORLD - wpos);
	float life = smoothstep(0.0, 0.08, age) * (1.0 - smoothstep(0.92, 1.0, age));
	ALBEDO = weather_light.rgb;
	float bright = mix(1.0, 0.35 + 0.65 * fract(seed * 3.71), variety);
	// Brightest in the middle of the streak, tapering at both ends like motion blur.
	float along = smoothstep(0.0, 0.35, UV.y) * (1.0 - smoothstep(0.75, 1.0, UV.y) * 0.6);
	ALPHA = opacity * bright * across * along * life * smoothstep(0.4, 1.2, dist)
			* (1.0 - 0.6 * smoothstep(fade_far * 0.4, fade_far, dist)) * weather_light.a;
}
