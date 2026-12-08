shader_type particles;
render_mode disable_velocity, disable_force;
// Rain splashes: each one lands at a random spot around the camera, on top of
// whatever is highest there (ground, roof, awning) according to the cover map.
#include "res://assets/shaders/weather.gdshaderinc"

uniform float radius = 12.0;
// Used when the cover map is off: splashes go this far below the camera.
uniform float eye_height = 1.65;

float rnd(inout uint s) {
	s = s * 747796405u + 2891336453u;
	uint w = ((s >> ((s >> 28u) + 4u)) ^ s) * 277803737u;
	return float((w >> 22u) ^ w) / 4294967295.0;
}

void start() {
	uint s = NUMBER * 2654435761u + INDEX * 40503u + RANDOM_SEED;
	vec3 o = EMISSION_TRANSFORM[3].xyz;
	float a = rnd(s) * 6.2832;
	float r = radius * sqrt(rnd(s)) + 0.8;
	vec2 xz = o.xz + vec2(cos(a), sin(a)) * r;
	float h = wx_cover_height(xz);
	if (h < -1e5) {
		h = o.y - eye_height;
	}
	TRANSFORM = mat4(1.0);
	TRANSFORM[3].xyz = vec3(xz.x, h + 0.015, xz.y);
	CUSTOM = vec4(rnd(s), 0.0, 0.0, 0.0);
}

void process() {
	CUSTOM.z = min(1.0, CUSTOM.z + DELTA / LIFETIME);
}
