// Shared weather layer: wet surfaces, puddles with rain ripples, and snow that
// settles on upward-facing surfaces. Driven by global shader uniforms that the
// Weather autoload and WeatherFX node set (see project.godot [shader_globals]).
//
// Use from a spatial shader:
//   #include "res://assets/shaders/weather.gdshaderinc"
//   ...at the end of fragment():
//   WEATHER_FRAGMENT(porous, puddles_ok, snow_ok)          // shader writes NORMAL_MAP
//   WEATHER_FRAGMENT_NO_NORMAL(porous, puddles_ok, snow_ok) // shader does not
// porous: 0 glass/metal .. 1 brick/concrete/asphalt (how much wet darkens it).
// puddles_ok: 1 on walkable ground materials (roads, sidewalks, lots).
// snow_ok: 0 to keep snow off (interiors, glass).
//
// Cover map: a top-down height map rendered around the player by WeatherFX.
// Anything below the highest surface above it (under a roof, awning or the
// elevated track) stays dry and clear of snow.

global uniform float weather_wet;
global uniform float weather_puddles;
global uniform float weather_snow;
global uniform float weather_rain;
global uniform float weather_detail;
global uniform sampler2D weather_cover_map : filter_linear, repeat_disable;
// xy = world x/z of the map's min corner, z = size in metres, w = 1 when valid.
global uniform vec4 weather_cover_rect;
// x = height the map's 0 maps to, y = height range in metres.
global uniform vec4 weather_cover_range;

float wx_hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float wx_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(wx_hash(i), wx_hash(i + vec2(1.0, 0.0)), f.x),
			mix(wx_hash(i + vec2(0.0, 1.0)), wx_hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float wx_fbm(vec2 p) {
	return 0.5 * wx_noise(p) + 0.3 * wx_noise(p * 2.03 + 17.1) + 0.2 * wx_noise(p * 4.07 + 3.7);
}

// Height of the highest surface above world x/z, or -1e6 when outside the map.
float wx_cover_height(vec2 xz) {
	if (weather_cover_rect.w <= 0.0) {
		return -1e6;
	}
	vec2 uv = (xz - weather_cover_rect.xy) / weather_cover_rect.z;
	if (uv.x <= 0.002 || uv.y <= 0.002 || uv.x >= 0.998 || uv.y >= 0.998) {
		return -1e6;
	}
	return weather_cover_range.x + texture(weather_cover_map, uv).r * weather_cover_range.y;
}

// 1 under open sky, 0 under cover. Walls look out along their normal, so a
// facade gets wet unless something hangs over the pavement in front of it.
float wx_exposure(vec3 wpos, vec3 wn) {
	float h = wx_cover_height(wpos.xz + wn.xz * 0.7);
	return smoothstep(-0.45, -0.12, wpos.y - h);
}

// Expanding rings from rain drops, as a tangent-space xy offset.
vec2 wx_ripple_layer(vec2 p, float t) {
	vec2 cell = floor(p);
	vec2 f = fract(p) - 0.5;
	float ph = wx_hash(cell);
	vec2 c = (vec2(wx_hash(cell + 3.1), wx_hash(cell + 7.7)) - 0.5) * 0.5;
	float age = fract(t * 1.3 + ph);
	vec2 d = f - c;
	float r = length(d);
	float x = (r - age * 0.42) * 38.0;
	float ring = sin(clamp(x, -3.1416, 3.1416)) * (1.0 - age) * (1.0 - smoothstep(2.5, 3.1416, abs(x)));
	return d / max(r, 1e-4) * ring;
}

vec2 wx_ripples(vec2 xz, float t) {
	return wx_ripple_layer(xz * 3.1, t) + wx_ripple_layer(xz * 3.7 + 11.3, t * 0.93 + 0.37);
}

void weather_apply(vec3 wpos, vec3 wn, float porous, float puddles_ok, float snow_ok, float t,
		inout vec3 wx_albedo, inout float wx_rough, inout float wx_metal, inout vec3 wx_nmap) {
	if (weather_wet + weather_snow < 0.002) {
		return;
	}
	float expo = wx_exposure(wpos, wn);
	float up = clamp(wn.y, 0.0, 1.0);

	// --- Wet: darker, glossier. Walls get less than the ground, in streaks.
	float streak = wx_noise(vec2((wpos.x + wpos.z) * 2.6, wpos.y * 0.25));
	float wall_wet = mix(0.35 + 0.4 * streak, 1.0, up);
	float w = clamp(weather_wet * expo * wall_wet, 0.0, 1.0);
	wx_albedo *= mix(1.0, 0.52, w * porous);
	wx_rough = mix(wx_rough, mix(0.32, 0.12, up), w);

	// --- Puddles on flat walkable ground.
	float pud_noise = wx_fbm(wpos.xz * 0.21);
	float pud_th = 0.7 - weather_puddles * 0.12;
	float pud = smoothstep(pud_th, pud_th + 0.06, pud_noise) * weather_puddles * puddles_ok
			* smoothstep(0.93, 0.99, up) * expo;
	pud *= 1.0 - weather_snow;
	wx_albedo *= mix(1.0, 0.6, pud);
	wx_rough = mix(wx_rough, 0.02, pud);
	wx_metal = mix(wx_metal, 0.0, max(pud, w * 0.5));
	vec3 flat_n = vec3(0.5, 0.5, 1.0);
	vec2 rip = weather_detail > 0.5 ? wx_ripples(wpos.xz, t) : vec2(0.0);
	vec3 puddle_n = normalize(vec3(rip * 0.22 * weather_rain, 1.0)) * 0.5 + 0.5;
	wx_nmap = mix(wx_nmap, puddle_n, pud);
	// Rain ripples on wet open ground outside puddles too, faintly.
	wx_nmap.xy += rip * 0.025 * weather_rain * w * up * (1.0 - pud) * puddles_ok;

	// --- Snow: settles where the surface faces up, patchy while it builds.
	float s = weather_snow * snow_ok * expo;
	if (s > 0.001) {
		float n = wx_fbm(wpos.xz * 0.55 + wpos.y * 0.13);
		float fine = wx_noise(wpos.xz * 9.0 + wpos.y * 3.0);
		float th = mix(1.25, 0.3, s);
		float cover = smoothstep(th, th + 0.16, up * 0.82 + n * 0.32 + fine * 0.06);
		// Thin dusting on steep ledges once it is deep.
		cover = max(cover, smoothstep(0.55, 0.9, s) * smoothstep(0.35, 0.6, up) * 0.6);
		vec3 snow_col = vec3(0.82, 0.85, 0.9) * (0.86 + 0.12 * n + 0.06 * fine);
		wx_albedo = mix(wx_albedo, snow_col, cover);
		wx_rough = mix(wx_rough, 0.82, cover);
		wx_metal = mix(wx_metal, 0.0, cover);
		vec3 snow_n = normalize(vec3((vec2(wx_noise(wpos.xz * 4.0), wx_noise(wpos.zx * 4.0 + 5.0)) - 0.5) * 0.25, 1.0)) * 0.5 + 0.5;
		wx_nmap = mix(wx_nmap, snow_n, cover);
	}
}

#define WEATHER_FRAGMENT(POROUS, PUDDLES_OK, SNOW_OK) { \
	vec3 wx_wpos = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz; \
	vec3 wx_wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz); \
	vec3 wx_alb = ALBEDO; float wx_r = ROUGHNESS; float wx_m = METALLIC; vec3 wx_nm = NORMAL_MAP; \
	weather_apply(wx_wpos, wx_wn, POROUS, PUDDLES_OK, SNOW_OK, TIME, wx_alb, wx_r, wx_m, wx_nm); \
	ALBEDO = wx_alb; ROUGHNESS = wx_r; METALLIC = wx_m; NORMAL_MAP = wx_nm; \
}

#define WEATHER_FRAGMENT_NO_NORMAL(POROUS, PUDDLES_OK, SNOW_OK) { \
	vec3 wx_wpos = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz; \
	vec3 wx_wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz); \
	vec3 wx_alb = ALBEDO; float wx_r = ROUGHNESS; float wx_m = METALLIC; vec3 wx_nm = vec3(0.5, 0.5, 1.0); \
	weather_apply(wx_wpos, wx_wn, POROUS, PUDDLES_OK, SNOW_OK, TIME, wx_alb, wx_r, wx_m, wx_nm); \
	ALBEDO = wx_alb; ROUGHNESS = wx_r; METALLIC = wx_m; \
}
