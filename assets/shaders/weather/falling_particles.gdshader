shader_type particles;
// Rain or snow in a box that follows the camera (the emitter). Drops that drift
// out of the box wrap around to the other side, so walking never outruns it.
// WeatherFX sets the uniforms; the amount actually falling is GPUParticles3D.amount_ratio.

uniform float half_size = 16.0;
uniform float top = 14.0;
uniform float bottom = -6.0;
uniform vec3 fall_velocity = vec3(1.0, -11.0, 0.4);
// Side-to-side drift for snow, in metres per second.
uniform float sway = 0.0;
uniform float speed_jitter = 0.15;

float rnd(inout uint s) {
	s = s * 747796405u + 2891336453u;
	uint w = ((s >> ((s >> 28u) + 4u)) ^ s) * 277803737u;
	return float((w >> 22u) ^ w) / 4294967295.0;
}

void start() {
	uint s = NUMBER * 1664525u + INDEX * 1013904223u + RANDOM_SEED;
	vec3 o = EMISSION_TRANSFORM[3].xyz;
	if (RESTART_POSITION) {
		TRANSFORM = mat4(1.0);
		TRANSFORM[3].xyz = o + vec3((rnd(s) * 2.0 - 1.0) * half_size, mix(bottom, top, rnd(s)),
				(rnd(s) * 2.0 - 1.0) * half_size);
	}
	if (RESTART_VELOCITY) {
		VELOCITY = fall_velocity * (1.0 + (rnd(s) - 0.5) * speed_jitter);
	}
	// x: sway phase, y: size jitter, z: age 0..1
	CUSTOM = vec4(rnd(s) * 6.2832, rnd(s), 0.0, 0.0);
}

void process() {
	vec3 o = EMISSION_TRANSFORM[3].xyz;
	vec3 p = TRANSFORM[3].xyz;
	vec2 d = mod(p.xz - o.xz + half_size, 2.0 * half_size) - half_size;
	p.xz = o.xz + d;
	// Wrap in y with mod as well, so a teleport (many spans away) lands inside the box.
	float span = top - bottom;
	p.y = o.y + bottom + mod(p.y - (o.y + bottom), span);
	TRANSFORM[3].xyz = p;
	if (sway > 0.0) {
		VELOCITY.xz = fall_velocity.xz + vec2(sin(TIME * 1.3 + CUSTOM.x), cos(TIME * 0.9 + CUSTOM.x * 1.7)) * sway;
		VELOCITY.y = fall_velocity.y * (0.85 + 0.3 * CUSTOM.y);
	} else {
		// Follow wind changes after start(), keeping each drop's speed jitter.
		float k = VELOCITY.y / min(fall_velocity.y, -0.001);
		VELOCITY = fall_velocity * k;
	}
	CUSTOM.z = min(1.0, CUSTOM.z + DELTA / LIFETIME);
}
