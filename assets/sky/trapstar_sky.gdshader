shader_type sky;
render_mode use_debanding;

// Stylized sky for the day/night cycle. Every uniform is driven by DayNightCycle
// (scripts/world/day_night_cycle.gd). The shader never reads TIME, so Godot only
// re-renders the sky's reflection cubemap when the script pushes new values.

uniform vec3 top_color : source_color = vec3(0.38, 0.52, 0.72);
uniform vec3 horizon_color : source_color = vec3(0.70, 0.74, 0.76);
uniform vec3 ground_color : source_color = vec3(0.16, 0.15, 0.14);
uniform float horizon_curve : hint_range(0.05, 2.0) = 0.45;

uniform vec3 sun_dir = vec3(0.0, 0.7, 0.7); // points toward the sun
uniform vec3 sun_color : source_color = vec3(1.0, 0.92, 0.8);
uniform float sun_size : hint_range(0.001, 0.2) = 0.035;
uniform float sun_glow : hint_range(0.0, 2.0) = 0.6;

uniform vec3 moon_dir = vec3(0.0, -0.7, -0.7); // points toward the moon
uniform vec3 moon_color : source_color = vec3(0.86, 0.88, 0.95);
uniform float moon_size : hint_range(0.001, 0.2) = 0.03;
uniform float moon_visibility : hint_range(0.0, 1.0) = 1.0;

uniform float star_intensity : hint_range(0.0, 2.0) = 0.0;
uniform float star_density : hint_range(0.0, 1.0) = 0.06;
uniform float star_rotation = 0.0; // radians, turns the star field over the night

uniform sampler2D cloud_noise : filter_linear_mipmap, repeat_enable;
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.45;
uniform float cloud_softness : hint_range(0.01, 0.5) = 0.12;
uniform vec3 cloud_lit_color : source_color = vec3(0.95, 0.93, 0.9);
uniform vec3 cloud_shade_color : source_color = vec3(0.55, 0.57, 0.62);
uniform float cloud_scale = 0.35;
uniform vec2 cloud_offset = vec2(0.0); // scrolled by the script
uniform float anim_time = 0.0; // star twinkle, set by the script

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

vec3 rotate_y(vec3 v, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec3(c * v.x + s * v.z, v.y, -s * v.x + c * v.z);
}

float stars(vec3 dir) {
	// Tilt the field so it wheels around a pole above the northern horizon.
	vec3 d = rotate_y(dir, star_rotation);
	float total = 0.0;
	for (int layer = 0; layer < 2; layer++) {
		float cells = layer == 0 ? 90.0 : 170.0;
		vec3 p = d * cells;
		vec3 id = floor(p);
		float h = hash13(id + float(layer) * 17.0);
		if (h > 1.0 - star_density) {
			vec3 jitter = vec3(hash13(id + 3.1), hash13(id + 7.7), hash13(id + 11.3)) * 0.6 + 0.2;
			float dist = length(fract(p) - jitter);
			float size = mix(0.07, 0.16, hash13(id + 5.5)) * (layer == 0 ? 1.3 : 1.0);
			float twinkle = 0.75 + 0.25 * sin(anim_time * (1.5 + h * 3.0) + h * 40.0);
			total += smoothstep(size, 0.0, dist) * twinkle * mix(0.4, 1.0, hash13(id + 9.9));
		}
	}
	return total;
}

void sky() {
	vec3 dir = EYEDIR;
	float y = dir.y;

	// Base gradient: ground below the horizon, then horizon into the top color.
	float up_t = pow(clamp(y, 0.0, 1.0), horizon_curve);
	vec3 col = mix(horizon_color, top_color, up_t);
	col = mix(col, ground_color, smoothstep(0.0, -0.12, y));

	// Warm wash around the sun when it is low.
	float sun_dot = dot(dir, normalize(sun_dir));
	float low_sun = 1.0 - smoothstep(0.0, 0.45, abs(sun_dir.y));
	col += sun_color * pow(max(sun_dot, 0.0), 6.0) * sun_glow * (0.25 + 0.75 * low_sun) * smoothstep(-0.25, 0.0, sun_dir.y);

	if (!AT_CUBEMAP_PASS) {
		// Stars fade in at night, out near the horizon (city haze).
		if (star_intensity > 0.001 && y > 0.0) {
			col += vec3(0.9, 0.93, 1.0) * stars(dir) * star_intensity * smoothstep(0.02, 0.3, y);
		}
	}

	// Sun disk.
	float sun_disk = smoothstep(cos(sun_size), cos(sun_size * 0.85), sun_dot);
	col = mix(col, sun_color * 4.0, sun_disk * smoothstep(-0.03, 0.02, y));

	// Moon disk. The phase comes for free: the side facing the sun is lit.
	vec3 mc = normalize(moon_dir);
	vec3 m_right = normalize(cross(abs(mc.y) > 0.99 ? vec3(1.0, 0.0, 0.0) : vec3(0.0, 1.0, 0.0), mc));
	vec3 m_up = cross(mc, m_right);
	vec2 mxy = vec2(dot(dir, m_right), dot(dir, m_up)) / moon_size;
	float r2 = dot(mxy, mxy);
	if (dot(dir, mc) > 0.0 && r2 < 1.0 && moon_visibility > 0.001) {
		vec3 n = m_right * mxy.x + m_up * mxy.y - mc * sqrt(1.0 - r2);
		float lit = smoothstep(-0.06, 0.06, dot(n, normalize(sun_dir)));
		float maria = texture(cloud_noise, mxy * 0.35 + 0.5).r;
		vec3 surface = moon_color * mix(0.72, 1.05, smoothstep(0.35, 0.7, maria));
		float edge = smoothstep(1.0, 0.88, r2);
		vec3 moon_col = mix(col * 0.85 + moon_color * 0.02, surface * 1.6, lit);
		col = mix(col, moon_col, edge * moon_visibility * smoothstep(-0.02, 0.02, y));
	}

	// Flat cloud layer projected onto a dome above the city.
	if (y > 0.0 && cloud_coverage > 0.001) {
		vec2 uv = dir.xz / (y + 0.12) * cloud_scale;
		float n1 = texture(cloud_noise, uv * 0.18 + cloud_offset).r;
		float n2 = texture(cloud_noise, uv * 0.45 - cloud_offset * 1.7 + 0.37).r;
		float n = n1 * 0.7 + n2 * 0.3;
		float threshold = 1.0 - cloud_coverage;
		float density = smoothstep(threshold, threshold + cloud_softness, n);
		// Lighter on top, darker at the thick middle; tinted toward the sun.
		float thick = smoothstep(threshold, threshold + 0.35, n);
		vec3 ccol = mix(cloud_lit_color, cloud_shade_color, thick * 0.7);
		ccol += sun_color * pow(max(sun_dot, 0.0), 4.0) * 0.35 * smoothstep(-0.1, 0.1, sun_dir.y);
		density *= smoothstep(0.0, 0.18, y); // thin out toward the horizon
		col = mix(col, ccol, density * 0.92);
	}

	COLOR = col;
}
