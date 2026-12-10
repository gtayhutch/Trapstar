shader_type sky;
render_mode use_debanding, use_half_res_pass;

// Physically based sky for the day/night cycle.
//
//  * Atmosphere: single scattering through a 100 km Earth atmosphere (Rayleigh,
//    Mie haze, ozone), lit by the sun or the moon, plus city light pollution.
//  * Clouds: a raymarched volumetric layer (tileable Perlin-Worley 3D noise) with
//    sun/moon self-shadowing, multiple-scattering approximation and silver
//    linings, plus a thin high cirrus layer. Weather moves the layer down and
//    thickens it into overcast and storm decks.
//  * Sharp things (sun disk, moon, stars) are drawn at full resolution; the
//    atmosphere and clouds run in the half-resolution pass. Cloud transmittance
//    travels in HALF_RES_COLOR.a so clouds hide the sun, moon and stars.
//
// Every uniform is driven by DayNightCycle (scripts/world/day_night_cycle.gd).
// The shader never reads TIME, so Godot only re-renders the reflection probe when
// the script pushes new values (5 times a second).
// Units: kilometres. +Y up.

// --- Light sources ---------------------------------------------------------
uniform vec3 sun_dir = vec3(0.0, 0.7, 0.7); // points toward the sun
uniform float sun_intensity = 22.0;
uniform float sun_disk_size : hint_range(0.002, 0.05) = 0.0093; // angular radius, radians (real sun 0.0047)
uniform vec3 moon_dir = vec3(0.0, -0.7, -0.7);
uniform float moon_phase_lit : hint_range(0.0, 1.0) = 1.0; // 0 new, 1 full (lit fraction)
uniform float moon_size : hint_range(0.005, 0.08) = 0.022;
uniform float moon_intensity = 0.05; // moonlight scattered in the sky, relative to the sun's
uniform float exposure = 0.055; // scales the whole sky into the scene's light range

// --- Atmosphere ------------------------------------------------------------
uniform float haze : hint_range(0.2, 6.0) = 1.4; // Mie aerosol amount (city haze)
uniform float multi_scatter : hint_range(0.0, 1.0) = 0.35;
uniform vec3 night_sky_color : source_color = vec3(0.016, 0.022, 0.045);
uniform vec3 city_glow_color : source_color = vec3(0.88, 0.76, 0.66);
uniform float city_glow = 0.0; // light pollution, 0 by day
uniform float sky_shade : hint_range(0.0, 1.0) = 1.0; // sunlight left under an overcast deck
// Clear-sky colour straight up (lights the clouds). The same for every pixel, so
// DayNightCycle computes it on the CPU (scripts/world/sky_zenith.gd) once per refresh.
uniform vec3 zenith_color = vec3(0.3, 0.45, 0.8);

// --- Clouds ----------------------------------------------------------------
uniform sampler3D cloud_noise_3d : filter_linear, repeat_enable;
uniform sampler2D cloud_map : filter_linear_mipmap, repeat_enable; // 2D weather/coverage noise
uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.45;
uniform float cloud_base_km = 1.5;
uniform float cloud_top_km = 3.4;
uniform float cloud_density = 1.0;
uniform float cloud_stratus : hint_range(0.0, 1.0) = 0.0; // 0 cumulus, 1 flat overcast deck
uniform float cloud_darkness : hint_range(0.0, 1.0) = 0.0; // storm: soaks up more light
uniform vec2 cloud_offset = vec2(0.0); // wind drift in km, moved by the script
uniform int cloud_steps = 40;
uniform int cloud_light_steps = 5;
uniform float cirrus_coverage : hint_range(0.0, 1.0) = 0.35;
uniform float lightning_flash = 0.0;
uniform vec3 lightning_dir = vec3(0.3, 0.4, 0.5);

// --- Night -----------------------------------------------------------------
uniform float star_intensity : hint_range(0.0, 4.0) = 0.0;
uniform float star_rotation = 0.0;
uniform sampler2D moon_albedo : source_color, filter_linear_mipmap;
uniform bool has_moon_albedo = false;
uniform sampler2D star_map : source_color, filter_linear_mipmap;
uniform bool has_star_map = false;
uniform float star_map_strength = 1.0;

const float RE = 6360.0;
const float RA = 6460.0;
const float CAM_H = 0.2;
const vec3 BETA_R = vec3(5.802e-3, 13.558e-3, 33.1e-3);
const vec3 BETA_O = vec3(0.650e-3, 1.881e-3, 0.085e-3);
const float BETA_M = 3.996e-3;
const float BETA_M_EXT = 4.40e-3;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

// Distance from a point at height h (above RE) along d to the shell at height hs.
// Returns -1 if the shell is not hit going forward.
float shell(float h, vec3 d, float hs) {
	float r = RE + h;
	float b = r * d.y;
	float c = (h - hs) * (2.0 * RE + h + hs);
	float disc = b * b - c;
	if (disc < 0.0) return -1.0;
	float s = sqrt(disc);
	float t = -b + s;
	if (c > 0.0) {
		// Outside the shell: nearest hit in front.
		t = -b - s;
	}
	return t;
}

float phase_r(float mu) {
	return 3.0 / (16.0 * PI) * (1.0 + mu * mu);
}

float phase_hg(float mu, float g) {
	float g2 = g * g;
	return (1.0 - g2) / (4.0 * PI * pow(max(1.0 + g2 - 2.0 * g * mu, 1e-4), 1.5));
}

float phase_m(float mu) {
	float g = 0.78;
	float g2 = g * g;
	return 3.0 / (8.0 * PI) * (1.0 - g2) * (1.0 + mu * mu) / ((2.0 + g2) * pow(max(1.0 + g2 - 2.0 * g * mu, 1e-4), 1.5));
}

vec3 densities(float h) {
	return vec3(exp(-h / 8.0), exp(-h / 1.2) * haze, max(0.0, 1.0 - abs(h - 25.0) / 15.0));
}

vec3 extinction(vec3 dens) {
	return BETA_R * dens.x + BETA_M_EXT * dens.y + BETA_O * dens.z;
}

// Transmittance from a point (at radius vector p) toward the light, Earth shadow included.
vec3 light_trans(vec3 p, vec3 l, int steps) {
	float r = length(p);
	float h = r - RE;
	float mu = dot(p / r, l);
	float mu_hor = -sqrt(max(0.0, 1.0 - (RE / r) * (RE / r)));
	float lit = smoothstep(mu_hor - 0.012, mu_hor + 0.004, mu);
	if (lit <= 0.0) return vec3(0.0);
	vec3 ld = l;
	// Rotate into a frame where p is "up" so shell() can be used.
	float t_top = shell(h, vec3(0.0, mu, 0.0) + vec3(sqrt(max(0.0, 1.0 - mu * mu)), 0.0, 0.0), RA - RE);
	t_top = max(t_top, 0.0);
	vec3 od = vec3(0.0);
	float prev = 0.0;
	for (int i = 1; i <= steps; i++) {
		float f = float(i) / float(steps);
		float t = t_top * f * f;
		float tm = 0.5 * (t + prev);
		vec3 q = p + ld * tm;
		od += extinction(densities(length(q) - RE)) * (t - prev);
		prev = t;
	}
	return exp(-od) * lit;
}

// In-scattered light along a view ray from the camera, lit by light direction l.
// Returns (scattered radiance per unit light intensity), and view transmittance.
vec3 atmosphere(vec3 d, vec3 l, int steps, int lsteps, out vec3 view_trans) {
	vec3 o = vec3(0.0, RE + CAM_H, 0.0);
	float t_max = shell(CAM_H, d, RA - RE);
	float mu = dot(d, l);
	vec3 sum_r = vec3(0.0);
	vec3 sum_m = vec3(0.0);
	vec3 sum_ms = vec3(0.0);
	vec3 od = vec3(0.0);
	float prev = 0.0;
	for (int i = 1; i <= steps; i++) {
		float f = float(i) / float(steps);
		float t = t_max * f * f;
		float dt = t - prev;
		vec3 p = o + d * (0.5 * (t + prev));
		prev = t;
		vec3 dens = densities(length(p) - RE);
		vec3 ext = extinction(dens) * dt;
		vec3 tv = exp(-(od + ext * 0.5));
		od += ext;
		vec3 tl = light_trans(p, l, lsteps);
		vec3 w = tv * tl * dt;
		sum_r += w * dens.x;
		sum_m += w * dens.y;
		// Light scattered more than once: a soft, isotropic glow that keeps twilight
		// and shaded skies from going black.
		sum_ms += tv * dt * (dens.x * BETA_R + dens.y * BETA_M) * dot(tl, vec3(0.333));
	}
	view_trans = exp(-od);
	return sum_r * BETA_R * phase_r(mu) + sum_m * BETA_M * phase_m(mu) + sum_ms * multi_scatter / (4.0 * PI);
}

// Clear-sky radiance for a direction, both lights plus night glow, already exposed.
vec3 clear_sky(vec3 d, int steps, int lsteps, float shade, out vec3 view_trans) {
	vec3 vt;
	vec3 col = atmosphere(d, normalize(sun_dir), steps, lsteps, vt) * sun_intensity;
	if (moon_dir.y > -0.1 && moon_intensity * moon_phase_lit > 0.0) {
		vec3 vt2;
		col += atmosphere(d, normalize(moon_dir), max(steps / 2, 4), 2, vt2) * sun_intensity * moon_intensity * moon_phase_lit;
	}
	view_trans = vt;
	col *= exposure * shade;
	// Airglow and starlight keep the night sky a deep blue instead of black.
	float up = max(d.y, 0.0);
	col += night_sky_color * mix(1.0, 0.75, up);
	// City light pollution: a warm dome strongest near the horizon.
	col += city_glow_color * city_glow * (0.12 + 0.88 * exp(-up * 7.0)) * 0.11;
	return col;
}

// --- Clouds ------------------------------------------------------------------

float remap(float x, float a, float b, float c, float d) {
	return c + (x - a) / max(b - a, 1e-4) * (d - c);
}

float cloud_density_at(vec3 p, float h01, float detail) {
	// p in km, world space with the camera at the origin.
	vec2 wp = p.xz + cloud_offset;
	float wm = texture(cloud_map, wp / 38.0).r * 0.65 + texture(cloud_map, wp / 11.0 + 0.31).r * 0.35;
	float cov = clamp(cloud_coverage + (wm - 0.5) * mix(1.1, 0.5, cloud_coverage), 0.0, 1.0);
	// Height profile: rounded cumulus (flat base, domed top) vs a flat deck.
	float cum = smoothstep(0.0, 0.09, h01) * smoothstep(1.0, 0.35, h01);
	float strat = smoothstep(0.0, 0.05, h01) * smoothstep(1.0, 0.75, h01);
	float prof = mix(cum, strat, cloud_stratus);
	// Domed tops: coverage thins the higher parts of each cloud first.
	float c = cov * mix(1.0, 0.82, h01 * (1.0 - cloud_stratus));
	// The 3D noise can lift `base` at most to `prof`, and density needs base > 1 - c, so
	// where the 2D coverage rules a cloud out, skip the 3D texture reads. Exact, not an
	// approximation: the result would be 0 anyway.
	if (c <= 0.0 || prof <= 1.0 - c) {
		return 0.0;
	}
	vec3 q = vec3(wp.x, p.y, wp.y) / 7.5 + vec3(0.0, cloud_offset.x * 0.004, 0.0);
	vec4 n = textureLod(cloud_noise_3d, q, 0.0);
	float lf = n.g * 0.625 + n.b * 0.25 + n.a * 0.125;
	float base = remap(n.r, -(1.0 - lf) * 0.55, 1.0, 0.0, 1.0);
	base *= prof;
	float d = clamp(remap(base, 1.0 - c, 1.0, 0.0, 1.0), 0.0, 1.0) * c;
	if (detail > 0.01 && d > 0.0) {
		vec4 dn = textureLod(cloud_noise_3d, q * 2.6 + vec3(0.17, 0.0, 0.41), 0.0);
		float dfbm = dn.g * 0.6 + dn.b * 0.3 + dn.a * 0.1;
		// Wispy at the base, billowy higher up.
		float dmod = mix(dfbm, 1.0 - dfbm, clamp(h01 * 4.0, 0.0, 1.0));
		d = clamp(remap(d, dmod * 0.28 * detail, 1.0, 0.0, 1.0), 0.0, 1.0);
	}
	return d;
}

// Raymarches the cloud layer. rgb = light reaching the eye from the clouds (exposed),
// a = transmittance through them. `sky_col` is the clear sky behind, used for haze.
vec4 clouds(vec3 d, vec3 amb_sky, int steps, int lsteps, float jitter) {
	if (d.y < -0.02 || cloud_coverage <= 0.001) return vec4(0.0, 0.0, 0.0, 1.0);
	float t0 = shell(CAM_H, d, cloud_base_km);
	float t1 = shell(CAM_H, d, cloud_top_km);
	if (t0 < 0.0 || t1 < 0.0) return vec4(0.0, 0.0, 0.0, 1.0);
	float far = 90.0;
	if (t0 > far) return vec4(0.0, 0.0, 0.0, 1.0);
	t1 = min(t1, t0 + mix(8.0, 16.0, clamp(d.y * 4.0, 0.0, 1.0)));
	float thick = cloud_top_km - cloud_base_km;

	vec3 sd = normalize(sun_dir);
	vec3 md = normalize(moon_dir);
	bool use_sun = sd.y > -0.12;
	vec3 ld = use_sun ? sd : md;
	vec3 o = vec3(0.0, RE + CAM_H, 0.0);
	vec3 mid = o + vec3(0.0, cloud_base_km + thick * 0.5 - CAM_H, 0.0);
	vec3 sun_t = light_trans(mid, sd, 4) * sun_intensity;
	vec3 moon_t = light_trans(mid, md, 3) * sun_intensity * moon_intensity * moon_phase_lit * 0.35;
	vec3 light_col = (use_sun ? sun_t : moon_t) * exposure;
	if (use_sun) {
		// Twilight hand-over: the moon takes over as the sun's light leaves the clouds.
		light_col += moon_t * exposure * (1.0 - smoothstep(-0.12, 0.0, sd.y));
	}
	// Ambient: sky light from above, ground/city bounce from below.
	vec3 amb_top = amb_sky * 0.9 + light_col * 0.03;
	vec3 amb_bot = amb_top * 0.22 + light_col * 0.025 * max(sd.y, 0.0);
	// City lights glow up into the cloud bases (not shaded by the cloud above).
	vec3 glow_below = city_glow_color * city_glow * 0.08;
	vec3 flash = vec3(0.85, 0.88, 1.0) * lightning_flash * 1.8;

	float mu = dot(d, ld);
	// Dual-lobe phase: strong forward scattering (silver linings) plus some back glow.
	float ph = mix(phase_hg(mu, 0.75), phase_hg(mu, -0.25), 0.3);
	float ph2 = mix(phase_hg(mu, 0.38), phase_hg(mu, -0.15), 0.3);

	float sigma = mix(45.0, 80.0, cloud_darkness) * cloud_density; // extinction per km at density 1
	float seg = (t1 - t0) / float(steps);
	float t = t0 + seg * jitter;
	float trans = 1.0;
	vec3 col = vec3(0.0);
	float t_first = -1.0;
	float step_len = seg;
	for (int i = 0; i < steps; i++) {
		vec3 p = o + d * t;
		float h = length(p) - RE;
		float h01 = clamp((h - cloud_base_km) / thick, 0.0, 1.0);
		vec3 wp = p - vec3(0.0, RE, 0.0);
		float dens = cloud_density_at(wp, h01, 1.0 - smoothstep(5.0, 14.0, t));
		if (dens > 0.004) {
			if (t_first < 0.0) t_first = t;
			// Light march toward the light source.
			float od_l = 0.0;
			float ls = 0.06 * thick / 2.0;
			float lt = ls * 0.5;
			for (int j = 0; j < lsteps; j++) {
				vec3 lp = p + ld * lt;
				float lh = length(lp) - RE;
				float lh01 = (lh - cloud_base_km) / thick;
				if (lh01 > 1.0) break;
				od_l += cloud_density_at(lp - vec3(0.0, RE, 0.0), clamp(lh01, 0.0, 1.0), j < 2 ? 1.0 : 0.0) * ls;
				lt += ls;
				ls *= 2.0;
			}
			od_l *= sigma;
			// Multiple scattering (3 octaves) and the "powder" darkening of cloud edges facing us.
			float beer = exp(-od_l) * ph + exp(-od_l * 0.35) * 0.45 * ph2 + exp(-od_l * 0.12) * 0.2 / (4.0 * PI);
			float powder = 1.0 - exp(-dens * sigma * 0.6);
			vec3 direct = light_col * beer * mix(0.6, 1.0, powder) * 4.0 * PI * 0.9;
			vec3 amb = mix(amb_bot, amb_top, pow(h01, 0.7)) * mix(0.55, 1.0, h01);
			// Light that soaks down through the cloud above this point (two-stream diffuse
			// transmission): thick decks get dark bases, but never black.
			float tau = (1.0 - h01) * thick * sigma * cloud_coverage * 0.5;
			amb = (amb + light_col * max(sd.y, 0.0) * mix(0.25, 0.6, cloud_stratus) * (1.0 - h01)) / (1.0 + 0.11 * tau);
			amb += glow_below * (1.0 - h01) * (1.0 - h01);
			vec3 lum = direct + amb + flash * (1.0 - h01 * 0.5);
			// Overcast and storm decks: thicker and thinner patches across the base.
			float patch = texture(cloud_map, (wp.xz + cloud_offset) / 9.0 + 0.53).r * 0.65
				+ texture(cloud_map, (wp.xz + cloud_offset) / 2.7 + 0.21).r * 0.35;
			lum *= mix(1.0, 0.25 + 1.5 * smoothstep(0.2, 0.8, patch), max(cloud_stratus, cloud_darkness) * (1.0 - h01 * 0.5));
			float s = dens * sigma;
			float tr = exp(-s * step_len);
			col += trans * lum * (1.0 - tr);
			trans *= tr;
			if (trans < 0.01) {
				trans = 0.0;
				break;
			}
		}
		t += step_len;
	}
	if (t_first < 0.0) return vec4(0.0, 0.0, 0.0, 1.0);
	// Aerial perspective: far clouds melt into the horizon haze.
	float haze_amt = 1.0 - exp(-t_first / mix(32.0, 18.0, haze / 6.0));
	haze_amt = max(haze_amt, smoothstep(far * 0.6, far, t_first));
	float alpha = (1.0 - trans) * (1.0 - haze_amt);
	vec3 cloud_rgb = col / max(1.0 - trans, 1e-4);
	return vec4(cloud_rgb * alpha, 1.0 - alpha);
}

// Thin ice clouds at ~9 km, drawn as a textured sheet.
vec4 cirrus(vec3 d, vec3 amb) {
	if (d.y <= 0.01 || cirrus_coverage <= 0.001) return vec4(0.0, 0.0, 0.0, 1.0);
	float t = shell(CAM_H, d, 9.0);
	vec3 p = vec3(0.0, RE + CAM_H, 0.0) + d * t;
	vec2 uv = p.xz / 60.0 + cloud_offset * 0.012;
	vec2 suv = vec2(uv.x * 0.6 + uv.y * 0.3, uv.y * 2.2 - uv.x * 0.4);
	float n = texture(cloud_map, suv).r * 0.6 + texture(cloud_map, suv * 3.1 + 0.4).r * 0.3
		+ texture(cloud_map, uv * 9.0).r * 0.1;
	float a = smoothstep(1.0 - cirrus_coverage * 0.75, 1.15 - cirrus_coverage * 0.5, n) * 0.55;
	a *= smoothstep(0.01, 0.12, d.y) * (1.0 - cloud_stratus);
	vec3 sd = normalize(sun_dir);
	vec3 lc = light_trans(p, sd, 3) * sun_intensity * exposure;
	vec3 c = lc * (phase_hg(dot(d, sd), 0.6) * 4.0 * PI * 0.35 + 0.1) + amb * 1.2
		+ city_glow_color * city_glow * 0.04;
	return vec4(c * a, 1.0 - a);
}

// --- Sharp objects -----------------------------------------------------------

vec3 rotate_y(vec3 v, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec3(c * v.x + s * v.z, v.y, -s * v.x + c * v.z);
}

vec3 star_field(vec3 dir) {
	// Tilted so the sky wheels around Polaris (42 deg up in the north, -Z).
	// Tilt first (Polaris onto +Y), then spin around it.
	float lat = radians(48.0);
	vec3 d = vec3(dir.x, dir.y * cos(lat) - dir.z * sin(lat), dir.y * sin(lat) + dir.z * cos(lat));
	d = rotate_y(d, star_rotation);
	if (has_star_map) {
		vec2 uv = vec2(atan(d.x, -d.z) / (2.0 * PI) + 0.5, acos(clamp(d.y, -1.0, 1.0)) / PI);
		return texture(star_map, uv).rgb * star_map_strength;
	}
	vec3 total = vec3(0.0);
	for (int layer = 0; layer < 3; layer++) {
		float cells = layer == 0 ? 70.0 : (layer == 1 ? 140.0 : 260.0);
		vec3 p = d * cells;
		vec3 id = floor(p);
		float h = hash13(id + float(layer) * 17.0);
		float keep = layer == 0 ? 0.035 : (layer == 1 ? 0.05 : 0.06);
		if (h > 1.0 - keep) {
			vec3 jitter = vec3(hash13(id + 3.1), hash13(id + 7.7), hash13(id + 11.3)) * 0.6 + 0.2;
			float dist = length(fract(p) - jitter);
			// Few bright stars, many faint ones (magnitude-like spread).
			float mag = pow(hash13(id + 9.9), 6.0) * (layer == 0 ? 5.0 : 1.4) + 0.12;
			float size = layer == 0 ? 0.11 : 0.13;
			float tint_t = hash13(id + 5.5);
			vec3 tint = tint_t < 0.2 ? vec3(1.0, 0.82, 0.62) : (tint_t > 0.85 ? vec3(0.75, 0.85, 1.0) : vec3(1.0, 0.97, 0.93));
			total += tint * mag * exp(-dist * dist / (size * size) * 3.0);
		}
	}
	return total;
}

float moon_noise(vec2 p) {
	return texture(cloud_map, p * 0.22 + 0.13).r * 0.6 + texture(cloud_map, p * 0.7 + 0.71).r * 0.3
		+ texture(cloud_map, p * 2.3).r * 0.1;
}

// Moon disk colour (exposed). Returns alpha in .a.
vec4 moon_disk(vec3 dir, vec3 bg) {
	vec3 mc = normalize(moon_dir);
	vec3 m_right = normalize(cross(vec3(0.0, 1.0, 0.0), mc));
	if (abs(mc.y) > 0.99) m_right = vec3(1.0, 0.0, 0.0);
	vec3 m_up = cross(mc, m_right);
	vec2 mxy = vec2(dot(dir, m_right), dot(dir, m_up)) / moon_size;
	float r2 = dot(mxy, mxy);
	if (dot(dir, mc) <= 0.0 || r2 > 1.2) return vec4(0.0);
	float r2c = min(r2, 1.0);
	// Outward normal of the visible (Earth-facing) hemisphere.
	vec3 n = m_right * mxy.x + m_up * mxy.y - mc * sqrt(1.0 - r2c);
	// Phase: light from the sun's side; the shadowed side keeps faint earthshine.
	vec3 sd = normalize(sun_dir);
	// Fake the sun's position relative to the moon from the phase so the terminator reads
	// right even when both are below the horizon.
	float ndl = dot(n, sd);
	float lit = smoothstep(-0.02, 0.08, ndl);
	vec3 albedo;
	if (has_moon_albedo) {
		albedo = texture(moon_albedo, mxy * vec2(0.5, -0.5) + 0.5).rgb;
	} else {
		float m = moon_noise(mxy);
		float maria = smoothstep(0.45, 0.62, m);
		float crater = texture(cloud_noise_3d, vec3(mxy * 0.9, 0.37)).a;
		albedo = vec3(0.82, 0.8, 0.77) * mix(1.0, 0.62, maria) * mix(0.92, 1.08, crater);
	}
	float limb = 0.75 + 0.25 * sqrt(1.0 - r2c);
	vec3 col = albedo * limb * (lit * 2.4 + 0.015);
	float edge = smoothstep(1.0, 0.93, r2);
	return vec4(col, edge);
}

void sky() {
	vec3 dir = EYEDIR;
	// Below the horizon: look at the horizon haze instead (the city hides the ground).
	vec3 vdir = normalize(vec3(dir.x, max(dir.y, 0.0015), dir.z));

	if (AT_HALF_RES_PASS) {
		vec3 vt;
		vec3 col = clear_sky(vdir, 14, 5, sky_shade, vt);
		vec3 zenith = zenith_color;
		vec4 ci = cirrus(vdir, zenith);
		col = col * ci.a + ci.rgb;
		// Ray start jitter, locked to the sky (not the screen) so the grain doesn't
		// swim over the clouds when the camera turns.
		vec2 oct = dir.xz / (abs(dir.x) + abs(dir.y) + abs(dir.z));
		float jitter = hash12(floor(oct * 1400.0) + (dir.y < 0.0 ? 7.0 : 0.0));
		vec4 cl = clouds(dir, zenith, cloud_steps, cloud_light_steps, jitter);
		col = col * cl.a + cl.rgb;
		COLOR = col;
		ALPHA = cl.a * ci.a;
	} else if (AT_CUBEMAP_PASS) {
		vec3 vt;
		vec3 col = clear_sky(vdir, 8, 3, sky_shade, vt);
		vec3 zenith = zenith_color;
		vec4 cl = clouds(dir, zenith, 10, 2, 0.5);
		col = col * cl.a + cl.rgb;
		col = mix(col, col * vec3(0.32, 0.3, 0.28), smoothstep(0.0, -0.15, dir.y));
		COLOR = col;
	} else {
		vec3 col = HALF_RES_COLOR.rgb;
		float cloud_t = smoothstep(0.04, 1.0, HALF_RES_COLOR.a);
		float above = smoothstep(-0.01, 0.01, dir.y);
		// View extinction for the sharp objects (they redden and fade near the horizon).
		float elev = degrees(asin(clamp(vdir.y, 0.0, 1.0)));
		float airmass = 1.0 / (vdir.y + 0.50572 * pow(elev + 6.07995, -1.6364)); // Kasten-Young
		vec3 ext = exp(-(BETA_R * 8.0 + BETA_M_EXT * 1.2 * haze + BETA_O * 15.0 * 0.5) * min(airmass, 40.0));

		if (star_intensity > 0.001 && dir.y > 0.0) {
			col += star_field(dir) * star_intensity * ext * cloud_t * smoothstep(0.0, 0.25, dir.y);
		}
		vec4 moon = moon_disk(dir, col);
		if (moon.a > 0.0) {
			// Halo + disk. The disk is not part of the scattering, so add it here.
			col = mix(col, col * 0.2 + moon.rgb * ext, moon.a * cloud_t * above);
		}
		// Sun disk with limb darkening.
		vec3 sd = normalize(sun_dir);
		float cos_a = dot(dir, sd);
		float ang = acos(clamp(cos_a, -1.0, 1.0));
		if (ang < sun_disk_size * 1.2) {
			float r = clamp(ang / sun_disk_size, 0.0, 1.0);
			float limb = 1.0 - 0.6 * (1.0 - sqrt(max(0.0, 1.0 - r * r)));
			float disk = smoothstep(1.0, 0.92, ang / sun_disk_size);
			vec3 sun_col = vec3(1.0, 0.97, 0.92) * ext * sun_intensity * exposure * 60.0 * limb;
			col += sun_col * disk * cloud_t * above;
		}
		COLOR = col;
	}
}
