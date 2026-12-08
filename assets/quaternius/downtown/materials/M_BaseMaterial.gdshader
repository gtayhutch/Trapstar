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
uniform float detail_normal_intensity : hint_range(0.0, 1.0) = 1.0;
// Normal maps are imported as two-channel RGTC, so blue is rebuilt from red/green.
vec3 unpack_normal(vec4 c) {
    vec2 xy = c.rg * 2.0 - 1.0;
    return vec3(xy, sqrt(max(0.0, 1.0 - dot(xy, xy))));
}

void fragment() {
    vec3 base = texture(albedo, UV).rgb * color_tint.rgb;
    float wear_mask = texture(wear_texture, UV).r;
    float vertex_wear = (1.0 - COLOR.g) * (1.0 - COLOR.b);
    float wear_amount = wear_mask * vertex_wear;
    vec3 worn = base * wear_color.rgb;
    ALBEDO = use_wear_color ? mix(base, worn, wear_amount) : base;
    vec3 orm_tex = texture(orm, UV).rgb;
    AO = orm_tex.r;
    ROUGHNESS = orm_tex.g;
    METALLIC = orm_tex.b;
    vec3 t = unpack_normal(texture(base_normal, UV));
    if (use_detail_normal) {
        vec3 u = unpack_normal(texture(detail_normal, UV2));
        u = mix(vec3(0.0, 0.0, 1.0), u, detail_normal_intensity);
        u = u * vec3(-1.0, -1.0, 1.0);
        t = t + vec3(0.0, 0.0, 1.0);
        vec3 blended = t * dot(t, u) - u * t.z;
        NORMAL_MAP = normalize(blended) * 0.5 + 0.5;
    } else {
        NORMAL_MAP = texture(base_normal, UV).rgb;  // the renderer rebuilds z itself
    }
}