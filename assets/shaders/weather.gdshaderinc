// Shared weather layer: wet surfaces, puddles with rain ripples, and snow that
// settles on upward-facing surfaces. Driven by global shader uniforms that the
// Weather autoload and WeatherFX node set (see project.godot [shader_globals]).
//
// Use from a spatial shader:
//   #include "res://assets/shaders/weather.gdshaderinc"
//   ...at the end of fragment():
//   WEATHER_FRAGMENT(porous, puddles_ok, snow_ok)          // shader writes NORMAL_MAP
//   WEATHER_FRAGMENT_NO_NORMAL(porous, puddles_ok, snow_ok) // shader does not
//   WEATHER_FRAGMENT_EX(porous, puddles_ok, snow_ok, pool, gloss) // see weather_apply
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

// The same for vertex(): no derivatives there, so read the top mip.
float wx_cover_height_lod(vec2 xz) {
	if (weather_cover_rect.w <= 0.0) {
		return -1e6;
	}
	vec2 uv = (xz - weather_cover_rect.xy) / weather_cover_rect.z;
	if (uv.x <= 0.002 || uv.y <= 0.002 || uv.x >= 0.998 || uv.y >= 0.998) {
		return -1e6;
	}
	return weather_cover_range.x + textureLod(weather_cover_map, uv, 0.0).r * weather_cover_range.y;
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

// How water sits on a surface, built up in layers the way it does on a real street:
//  1. Wet: porous surfaces darken and lose some roughness. They soak and dry in
//     patches, and stay rougher than water (wet asphalt is satin, not a mirror).
//  2. Cracks: the dark crevices of the texture fill first and turn glossy.
//  3. Puddles: water collects in low spots only. A slow noise field stands in for
//     the ground's dips, `pool` (0..1) adds the gutter along a curb or an alley's
//     centre drain, and the water level rises with weather_puddles. Even after a
//     storm most open pavement stays clear; gutters fill in broken runs.
// gloss (0..1): how far wet can take the roughness down (grass and dirt stay dull).
void weather_apply(vec3 wpos, vec3 wn, float porous, float puddles_ok, float snow_ok, float pool,
		float gloss, float t, inout vec3 wx_albedo, inout float wx_rough, inout float wx_metal,
		inout vec3 wx_nmap, inout float wx_spec) {
	if (weather_wet + weather_snow < 0.002) {
		return;
	}
	float expo = wx_exposure(wpos, wn);
	float up = clamp(wn.y, 0.0, 1.0);
	float flat_ground = smoothstep(0.93, 0.99, up);

	// --- 1. Wet. High spots of a patch field dry first, so drying looks patchy.
	// The noise is skipped while only snow is falling.
	float w = 0.0;
	if (weather_wet > 0.002) {
		float patches = wx_fbm(wpos.xz * 0.31 + vec2(7.3, 1.9));
		float soak = clamp((weather_wet * 1.15 - patches * 0.45) / 0.55, 0.0, 1.0);
		float streak = wx_noise(vec2((wpos.x + wpos.z) * 2.6, wpos.y * 0.25));
		float wall_wet = mix(0.35 + 0.4 * streak, 1.0, up);
		w = clamp(soak * expo * wall_wet, 0.0, 1.0);
	}
	float lum = dot(wx_albedo, vec3(0.3, 0.59, 0.11));

	// --- 3 first (it feeds the wet ring). Low spots: ~11 m dips plus finer shape.
	// Only flat, open ground that may pool pays for the puddle noise (walls, roofs' edges,
	// leaves and grass skip it).
	float can_pool = step(0.001, puddles_ok) * flat_ground * expo * (1.0 - weather_snow)
			* step(0.004, weather_puddles);
	float pud = 0.0;
	if (can_pool > 0.001) {
		float low = (wx_fbm(wpos.xz * 0.09 + vec2(31.0, 17.0)) + 0.35 * wx_fbm(wpos.xz * 0.47 + 5.0)) / 1.35;
		low += pool * 0.16;
		// puddles_ok below 1 raises the bar (sidewalks drain to the street, grass soaks it up).
		float level = mix(0.86, 0.66, weather_puddles) + (1.0 - puddles_ok) * 0.16;
		pud = smoothstep(level, level + 0.018, low) * can_pool;
		// Saturated, darker ground just around a puddle's edge.
		float shore = smoothstep(level - 0.05, level, low) * can_pool;
		w = max(w, shore * expo);
	}

	wx_albedo *= mix(1.0, 0.58, w * porous);
	float wet_rough = mix(0.5, 0.3, up) + (wx_noise(wpos.xz * 5.3) - 0.5) * 0.12;
	wet_rough = mix(max(wx_rough * 0.7, 0.55), wet_rough, gloss);
	wx_rough = mix(wx_rough, min(wx_rough, wet_rough), w);
	wx_metal = mix(wx_metal, 0.0, w * 0.5);

	// --- 2. Cracks and pits (dark texels on flat ground) hold a film of water.
	float crev = clamp((0.3 - lum) * 4.0, 0.0, 1.0) * w * flat_ground * gloss * porous;
	wx_rough = mix(wx_rough, 0.08, crev * 0.7);

	// --- 3. Standing water: dark, smooth, with rain rings.
	wx_albedo *= mix(1.0, 0.5, pud);
	wx_rough = mix(wx_rough, 0.025, pud);
	wx_metal = mix(wx_metal, 0.0, pud);
	// Rain rings only on standing water while it rains.
	vec2 rip = (weather_detail > 0.5 && pud > 0.001 && weather_rain > 0.001) ? wx_ripples(wpos.xz, t) : vec2(0.0);
	vec3 puddle_n = normalize(vec3(rip * 0.22 * weather_rain, 1.0)) * 0.5 + 0.5;
	wx_nmap = mix(wx_nmap, puddle_n, pud);
	// Water films over the bumps of wet pavement a little.
	wx_nmap = mix(wx_nmap, vec3(0.5, 0.5, 1.0), w * flat_ground * gloss * 0.3 * (1.0 - pud));

	// A water film reflects less than bare stone (F0 0.02 against 0.04), which keeps wet
	// pavement from turning into a bright mirror of the sky.
	wx_spec = mix(wx_spec, 0.25, w * gloss * 0.8 * (1.0 - pud));
	// Standing water is smooth enough that its sheen reads anyway: keep it a little brighter.
	wx_spec = mix(wx_spec, 0.4, pud);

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

// Gutter weight from the ground mesher's vertex colour (GroundMesher): r = half width / 20 m
// (1.0 = no data), a = side-to-side position across the street or alley, -1..1 as 0..1.
// mode 1: water runs to the curbs. mode 2: to an alley's centre drain.
float weather_pool(vec4 vcol, int mode) {
	if (mode == 0 || vcol.r > 0.99) {
		return 0.0;
	}
	float half_w = vcol.r * 20.0;
	float lat = abs(vcol.a * 2.0 - 1.0) * half_w;
	if (mode == 1) {
		return 1.0 - smoothstep(0.15, 1.1, half_w - lat);
	}
	return 1.0 - smoothstep(0.2, 0.9, lat);
}

#define WEATHER_FRAGMENT_EX(POROUS, PUDDLES_OK, SNOW_OK, POOL, GLOSS) { \
	vec3 wx_wpos = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz; \
	vec3 wx_wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz); \
	vec3 wx_alb = ALBEDO; float wx_r = ROUGHNESS; float wx_m = METALLIC; vec3 wx_nm = NORMAL_MAP; float wx_s = SPECULAR; \
	weather_apply(wx_wpos, wx_wn, POROUS, PUDDLES_OK, SNOW_OK, POOL, GLOSS, TIME, wx_alb, wx_r, wx_m, wx_nm, wx_s); \
	ALBEDO = wx_alb; ROUGHNESS = wx_r; METALLIC = wx_m; NORMAL_MAP = wx_nm; SPECULAR = wx_s; \
}

#define WEATHER_FRAGMENT(POROUS, PUDDLES_OK, SNOW_OK) WEATHER_FRAGMENT_EX(POROUS, PUDDLES_OK, SNOW_OK, 0.0, 1.0)

#define WEATHER_FRAGMENT_NO_NORMAL(POROUS, PUDDLES_OK, SNOW_OK) { \
	vec3 wx_wpos = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz; \
	vec3 wx_wn = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz); \
	vec3 wx_alb = ALBEDO; float wx_r = ROUGHNESS; float wx_m = METALLIC; vec3 wx_nm = vec3(0.5, 0.5, 1.0); float wx_s = SPECULAR; \
	weather_apply(wx_wpos, wx_wn, POROUS, PUDDLES_OK, SNOW_OK, 0.0, 1.0, TIME, wx_alb, wx_r, wx_m, wx_nm, wx_s); \
	ALBEDO = wx_alb; ROUGHNESS = wx_r; METALLIC = wx_m; SPECULAR = wx_s; \
}
