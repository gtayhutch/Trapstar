shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, skip_vertex_transform, shadows_disabled;
// Rain splash. mode 0: a ring spreading flat on the surface. mode 1: a small
// spray of droplets jumping up, facing the camera.

global uniform vec4 weather_light;
uniform int mode = 0;
uniform float opacity = 0.45;

varying float age;
varying float seed;

void vertex() {
	vec3 c = MODEL_MATRIX[3].xyz;
	age = INSTANCE_CUSTOM.z;
	seed = INSTANCE_CUSTOM.x;
	vec3 wpos;
	if (mode == 0) {
		float s = mix(0.04, 0.22, sqrt(age)) * (0.7 + 0.6 * seed);
		wpos = c + vec3(VERTEX.x, 0.0, VERTEX.y) * s;
	} else {
		vec3 right = normalize(vec3(INV_VIEW_MATRIX[0].x, 0.0, INV_VIEW_MATRIX[0].z));
		float h = mix(0.02, 0.07, sin(age * 3.1416)) * (0.6 + 0.6 * seed);
		wpos = c + right * VERTEX.x * 0.06 + vec3(0.0, (VERTEX.y + 0.5) * h, 0.0);
	}
	VERTEX = (VIEW_MATRIX * vec4(wpos, 1.0)).xyz;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float a;
	if (mode == 0) {
		float r = length(p);
		a = smoothstep(0.55, 0.8, r) * (1.0 - smoothstep(0.85, 1.0, r)) * (1.0 - age);
	} else {
		// A few droplets thrown up and out, not a regular comb of columns.
		vec2 q = vec2(p.x * 3.0 + seed * 11.0, UV.y * 2.0 + age * 1.5);
		float drops = smoothstep(0.72, 0.95, fract(sin(dot(floor(q), vec2(12.9898, 78.233))) * 43758.5453))
				* (1.0 - smoothstep(0.15, 0.45, length(fract(q) - 0.5)));
		a = drops * (1.0 - abs(p.x)) * (1.0 - UV.y * 0.5) * (1.0 - age);
	}
	ALBEDO = weather_light.rgb * 1.1;
	ALPHA = a * opacity * weather_light.a;
}
