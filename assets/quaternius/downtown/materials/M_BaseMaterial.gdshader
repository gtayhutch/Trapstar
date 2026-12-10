shader_type spatial;
uniform sampler2D albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D base_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm : hint_roughness_g, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D wear_texture : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 color_tint : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 wear_color : source_color = vec4(0.292, 0.292, 0.292, 1.0);
uniform bool use_wear_color = true;
uniform bool use_detail_normal = true;
uniform vec2 uv_scale = vec2(1.0, 1.0);
uniform float detail_normal_intensity : hint_range(0.0, 1.0) = 1.0;
// Weather layer (assets/shaders/weather.gdshaderinc).
uniform float weather_porous : hint_range(0.0, 1.0) = 1.0;
uniform float weather_puddles_ok : hint_range(0.0, 1.0) = 0.0;
uniform float weather_snow_ok : hint_range(0.0, 1.0) = 1.0;
// How glossy it can get when wet (1 pavement and stone, lower for dull surfaces).
uniform float weather_gloss : hint_range(0.0, 1.0) = 1.0;
// Ground only: 1 street asphalt (water runs to the curbs), 2 alley (centre drain).
// Reads the gutter data GroundMesher writes into the vertex colour.
uniform int weather_pool_mode = 0;
#include "res://assets/shaders/weather.gdshaderinc"
// Normal maps are imported as two-channel RGTC, so blue is rebuilt from red/green.
vec3 unpack_normal(vec4 c) {
    vec2 xy = c.rg * 2.0 - 1.0;
    return vec3(xy, sqrt(max(0.0, 1.0 - dot(xy, xy))));
}

void fragment() {
    vec2 uv = UV * uv_scale;
    vec3 base = texture(albedo, uv).rgb * color_tint.rgb;
    float wear_mask = texture(wear_texture, uv).r;
    float vertex_wear = (1.0 - COLOR.g) * (1.0 - COLOR.b);
    float wear_amount = wear_mask * vertex_wear;
    vec3 worn = base * wear_color.rgb;
    ALBEDO = use_wear_color ? mix(base, worn, wear_amount) : base;
    vec3 orm_tex = texture(orm, uv).rgb;
    AO = orm_tex.r;
    ROUGHNESS = orm_tex.g;
    METALLIC = orm_tex.b;
    if (use_detail_normal) {
        vec3 t = unpack_normal(texture(base_normal, uv));
        vec3 u = unpack_normal(texture(detail_normal, UV2));
        u = mix(vec3(0.0, 0.0, 1.0), u, detail_normal_intensity);
        u = u * vec3(-1.0, -1.0, 1.0);
        t = t + vec3(0.0, 0.0, 1.0);
        vec3 blended = t * dot(t, u) - u * t.z;
        NORMAL_MAP = normalize(blended) * 0.5 + 0.5;
    } else {
        NORMAL_MAP = texture(base_normal, uv).rgb;  // the renderer rebuilds z itself
    }
    float wx_pool = weather_pool(COLOR, weather_pool_mode);
    WEATHER_FRAGMENT_EX(weather_porous, weather_puddles_ok, weather_snow_ok, wx_pool, weather_gloss)
}
