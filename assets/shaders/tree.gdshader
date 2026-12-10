// Trees from TreeGen: bark (vertex COLOR.a = 0) and leaf-cluster cards (COLOR.a = 1) in
// one surface. Leaves are alpha cut-out, two-sided, lit with soft crown normals and a bit
// of light coming through from behind. Wind sways the whole tree and flutters the cards;
// it picks up when it rains. tree_season (set by the Weather autoload) turns leaves
// yellow, orange or red in fall (hue per species in INSTANCE_CUSTOM.a), drops them card
// by card into winter, and brings them back fresh and light green in spring.
shader_type spatial;
render_mode cull_disabled;
#include "res://assets/shaders/weather.gdshaderinc"

global uniform vec3 tree_season;

uniform sampler2D leaf_atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2DArray bark_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray bark_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float ref_height = 12.0;
uniform float wind_base = 0.05;
uniform float wind_rain = 0.12;
uniform float translucency = 0.45;

varying float v_leaf;
varying vec4 v_col;
varying vec4 v_tint;
varying vec2 v_extra; // x = bark layer, y = card kind (0 crown, 1 fallen leaves, 2 weeds)

void vertex() {
	v_leaf = COLOR.a;
	v_col = COLOR;
	v_tint = INSTANCE_CUSTOM;
	v_extra = UV2;
	vec3 wp = MODEL_MATRIX[3].xyz;
	float ph = dot(wp.xz, vec2(0.13, 0.21));
	float strength = wind_base + wind_rain * weather_rain;
	// whole tree bends, more toward the top
	float hy = clamp(VERTEX.y / ref_height, 0.0, 1.2);
	float bend = hy * hy * strength;
	VERTEX.x += bend * (sin(TIME * 0.8 + ph) * 0.7 + sin(TIME * 1.9 + ph * 1.7) * 0.3);
	VERTEX.z += bend * 0.6 * sin(TIME * 0.7 + ph * 1.3);
	// leaf cards flutter at their free end
	if (COLOR.a > 0.5) {
		float f = COLOR.g * (0.04 + strength * 0.5);
		float t = TIME * (3.0 + COLOR.b * 2.0) + COLOR.b * 6.283 + ph;
		VERTEX += vec3(sin(t), sin(t * 1.3 + 1.0) * 0.6, cos(t * 0.9)) * f;
		// Cards that are bare for the season (the same test as in fragment()) collapse to a
		// point, so they cost nothing in the colour pass or the shadow cascades.
		float kind = UV2.y;
		float rnd = COLOR.b;
		bool gone = kind < 0.5 ? rnd >= tree_season.x
				: (kind < 1.5 ? rnd > (1.0 - tree_season.x) * (1.0 - tree_season.z) * 1.1 : false);
		if (gone) {
			VERTEX = vec3(0.0);
		}
	}
}

void fragment() {
	// keep the authored normals on both sides (Godot flips them on back faces)
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
	if (v_leaf > 0.5) {
		float rnd = v_col.b;
		float rnd2 = fract(rnd * 7.31 + 0.17);
		float kind = v_extra.y;
		// crown leaves fall (and grow back) card by card; fallen leaves pile up underneath
		// as they drop and are gone once spring comes; weeds stay all year
		if (kind < 0.5) {
			if (rnd >= tree_season.x) {
				discard;
			}
		} else if (kind < 1.5) {
			if (rnd > (1.0 - tree_season.x) * (1.0 - tree_season.z) * 1.1) {
				discard;
			}
		}
		// Sample only after the season test: bare cards never touch the textures.
		vec4 leaf = texture(leaf_atlas, UV);
		vec3 green = leaf.rgb * v_tint.rgb;
		// fall colour: yellow -> orange -> red by species hue, each card turning on its own day
		float hue = clamp(v_tint.a + (rnd2 - 0.5) * 0.35, 0.0, 1.0);
		vec3 fall = hue < 0.5 ? mix(vec3(0.75, 0.55, 0.06), vec3(0.8, 0.3, 0.04), hue * 2.0)
				: mix(vec3(0.8, 0.3, 0.04), vec3(0.55, 0.06, 0.05), hue * 2.0 - 1.0);
		float lum = dot(leaf.rgb, vec3(0.3, 0.59, 0.11)) * 2.4;
		float turned = smoothstep(rnd2 - 0.15, rnd2 + 0.15, tree_season.y * 1.15);
		// crown cards turn; fallen leaves are already brown in the atlas; weeds stay green
		vec3 col = kind < 0.5 ? mix(green, fall * lum, turned) : (kind < 1.5 ? leaf.rgb : green);
		// spring: fresh yellow-green
		col = mix(col, leaf.rgb * vec3(1.15, 1.3, 0.75), tree_season.z * 0.6);
		ALBEDO = col * v_col.r;
		// mipmaps average the cut-out edges away; boost alpha with distance to keep crowns full
		vec2 px = UV * vec2(textureSize(leaf_atlas, 0));
		float mip = max(0.0, 0.5 * log2(max(dot(dFdx(px), dFdx(px)), dot(dFdy(px), dFdy(px)))));
		ALPHA = clamp(leaf.a * (1.0 + mip * 0.35), 0.0, 1.0);
		NORMAL_MAP = vec3(0.5, 0.5, 1.0);
		ROUGHNESS = 0.85;
		SPECULAR = 0.15;
		BACKLIGHT = ALBEDO * translucency;
	} else {
		ALBEDO = texture(bark_albedo, vec3(UV, v_extra.x)).rgb * v_col.rgb;
		ALPHA = 1.0;
		NORMAL_MAP = texture(bark_normal, vec3(UV, v_extra.x)).rgb;
		NORMAL_MAP_DEPTH = 1.2;
		ROUGHNESS = 0.92;
		SPECULAR = 0.25;
	}
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	WEATHER_FRAGMENT(0.6, 0.0, 1.0)
}
