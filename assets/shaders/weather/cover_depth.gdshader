shader_type spatial;
render_mode unshaded, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, fog_disabled;
// Turns the weather cover camera's depth buffer into a height map: each pixel
// stores the height of the highest surface straight below the camera.
// Only does anything for that camera (orthographic, at cam_y); WeatherFX shows
// the quad just for the frame the cover map renders.

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform float cam_y = 0.0;
uniform float base_y = -20.0;
uniform float range_y = 120.0;

void vertex() {
	POSITION = vec4(VERTEX.xy * 2.0, 1.0, 1.0);
}

void fragment() {
	if (PROJECTION_MATRIX[3][3] < 0.5 || abs(CAMERA_POSITION_WORLD.y - cam_y) > 0.5) {
		discard;
	}
	float d = texture(depth_tex, SCREEN_UV).r;
	vec4 v = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
	float h = cam_y + v.z / v.w;
	ALBEDO = vec3(clamp((h - base_y) / range_y, 0.0, 1.0));
	ALPHA = 1.0;
}
