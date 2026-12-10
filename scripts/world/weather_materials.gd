class_name WeatherMaterials
extends RefCounted
## Gives plain StandardMaterial3D surfaces the shared weather layer
## (assets/shaders/weather.gdshaderinc), so props, kit pieces and code-built
## meshes get wet and snowed on like the facades and streets do.
##
## Each StandardMaterial3D is turned once into a ShaderMaterial running a
## cut-down copy of Godot's standard shader (TEMPLATE) plus the weather call.
## Results are cached per material, and materials with the same features share
## one Shader, so every variant compiles once. Materials using features the
## template lacks (rim, clearcoat, detail, and so on) are left as they are.
##
## Skipped: unshaded, transparent and emissive materials (glass, lamp bulbs,
## signs that scripts animate) and any material with meta "weather_skip".
## A node (or any ancestor) in group "weather_skip" is left alone too.

const SKIP_GROUP := &"weather_skip"

static var _converted := {} # material instance id -> Material (ShaderMaterial or the original)
static var _shaders := {} # patched code -> Shader
static var enabled := true


## Patches every mesh under `root`.
static func patch_tree(root: Node) -> void:
	if not enabled or root == null:
		return
	_patch_node(root)
	for n in root.find_children("*", "GeometryInstance3D", true, false):
		_patch_node(n)


static func patch_node(n: Node) -> void:
	if enabled:
		_patch_node(n)


static func _patch_node(n: Node) -> void:
	if not (n is GeometryInstance3D) or _skipped(n):
		return
	var gi := n as GeometryInstance3D
	if gi.material_override:
		gi.material_override = convert_material(gi.material_override)
	if gi is MeshInstance3D:
		var mi := gi as MeshInstance3D
		if mi.mesh == null:
			return
		for s in mi.get_surface_override_material_count():
			var m := mi.get_surface_override_material(s)
			if m:
				mi.set_surface_override_material(s, convert_material(m))
		_patch_mesh(mi.mesh)
	elif gi is MultiMeshInstance3D:
		var mm := (gi as MultiMeshInstance3D).multimesh
		if mm and mm.mesh:
			_patch_mesh(mm.mesh)


static func _skipped(n: Node) -> bool:
	var p := n
	while p:
		if p.is_in_group(SKIP_GROUP):
			return true
		p = p.get_parent()
	return false


## Mesh resources are shared, so their surface materials are swapped in place once.
static func _patch_mesh(mesh: Mesh) -> void:
	if mesh.has_meta(&"weather_patched"):
		return
	mesh.set_meta(&"weather_patched", true)
	for s in mesh.get_surface_count():
		var m := mesh.surface_get_material(s)
		if m:
			var c := convert_material(m)
			if c != m:
				mesh.surface_set_material(s, c)


## The weather version of `mat`, or `mat` itself when it can't or shouldn't change.
static func convert_material(mat: Material) -> Material:
	if mat == null:
		return null
	var id := mat.get_instance_id()
	if _converted.has(id):
		return _converted[id]
	var out: Material = mat
	if mat is StandardMaterial3D or mat is ORMMaterial3D:
		if _wants_weather(mat as BaseMaterial3D):
			var sm := _to_shader_material(mat as BaseMaterial3D)
			if sm:
				out = sm
	_converted[id] = out
	_converted[out.get_instance_id()] = out
	return out


static func _wants_weather(m: BaseMaterial3D) -> bool:
	if m.has_meta(&"weather_skip"):
		return false
	if m.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
		return false
	if m.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED \
			and m.transparency != BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
		return false
	if m.emission_enabled:
		return false
	if m.billboard_mode != BaseMaterial3D.BILLBOARD_DISABLED:
		return false
	return true


static func _supported(m: BaseMaterial3D) -> bool:
	if m.detail_enabled or m.rim_enabled or m.clearcoat_enabled or m.anisotropy_enabled \
			or m.heightmap_enabled or m.subsurf_scatter_enabled or m.backlight_enabled \
			or m.refraction_enabled or m.proximity_fade_enabled or m.grow or m.use_point_size \
			or m.fixed_size or m.no_depth_test or m.ao_on_uv2 or m.texture_repeat == false \
			or m.distance_fade_mode != BaseMaterial3D.DISTANCE_FADE_DISABLED \
			or m.albedo_texture_msdf or m.use_particle_trails:
		return false
	return m.shading_mode == BaseMaterial3D.SHADING_MODE_PER_PIXEL


static func _to_shader_material(m: BaseMaterial3D) -> ShaderMaterial:
	if not _supported(m):
		return null
	var key := _shader_key(m)
	var sh: Shader = _shaders.get(key)
	if sh == null:
		sh = Shader.new()
		sh.code = _shader_code(m)
		_shaders[key] = sh
	var sm := ShaderMaterial.new()
	sm.shader = sh
	sm.render_priority = m.render_priority
	sm.resource_name = m.resource_name
	sm.set_shader_parameter("albedo", m.albedo_color)
	sm.set_shader_parameter("texture_albedo", m.albedo_texture)
	sm.set_shader_parameter("roughness", m.roughness)
	sm.set_shader_parameter("texture_roughness", m.roughness_texture)
	sm.set_shader_parameter("roughness_channel", _channel(m.roughness_texture_channel))
	sm.set_shader_parameter("metallic", m.metallic)
	sm.set_shader_parameter("specular", m.metallic_specular)
	sm.set_shader_parameter("texture_metallic", m.metallic_texture)
	sm.set_shader_parameter("metallic_channel", _channel(m.metallic_texture_channel))
	sm.set_shader_parameter("texture_normal", m.normal_texture)
	sm.set_shader_parameter("normal_scale", m.normal_scale)
	sm.set_shader_parameter("texture_ao", m.ao_texture)
	sm.set_shader_parameter("ao_channel", _channel(m.ao_texture_channel))
	sm.set_shader_parameter("ao_light_affect", m.ao_light_affect)
	sm.set_shader_parameter("uv1_scale", m.uv1_scale)
	sm.set_shader_parameter("uv1_offset", m.uv1_offset)
	sm.set_shader_parameter("uv1_blend_sharpness", m.uv1_triplanar_sharpness)
	sm.set_shader_parameter("alpha_scissor_threshold", m.alpha_scissor_threshold)
	if m is ORMMaterial3D:
		# One packed texture: occlusion in R, roughness in G, metallic in B.
		var orm: Texture2D = (m as ORMMaterial3D).orm_texture
		if orm:
			# Godot's ORM shader uses the packed values as they are (no metallic/roughness
			# multiplier), so don't scale them by the material's unused 0.0 metallic.
			sm.set_shader_parameter("metallic", 1.0)
			sm.set_shader_parameter("roughness", 1.0)
		sm.set_shader_parameter("texture_roughness", orm)
		sm.set_shader_parameter("roughness_channel", Vector4(0, 1, 0, 0))
		sm.set_shader_parameter("texture_metallic", orm)
		sm.set_shader_parameter("metallic_channel", Vector4(0, 0, 1, 0))
		sm.set_shader_parameter("texture_ao", orm)
		sm.set_shader_parameter("ao_channel", Vector4(1, 0, 0, 0))
	sm.set_shader_parameter("weather_porous", _porosity(m))
	sm.set_shader_parameter("weather_puddles_ok", _puddles_ok(m))
	return sm


static func _channel(c: int) -> Vector4:
	match c:
		BaseMaterial3D.TEXTURE_CHANNEL_RED: return Vector4(1, 0, 0, 0)
		BaseMaterial3D.TEXTURE_CHANNEL_GREEN: return Vector4(0, 1, 0, 0)
		BaseMaterial3D.TEXTURE_CHANNEL_BLUE: return Vector4(0, 0, 1, 0)
		BaseMaterial3D.TEXTURE_CHANNEL_ALPHA: return Vector4(0, 0, 0, 1)
	return Vector4(0.333333, 0.333333, 0.333333, 0)


## Which shader variant a material needs.
## Whether the material has its own roughness / metallic map (an ORM texture counts).
static func _has_rough_tex(m: BaseMaterial3D) -> bool:
	return m.roughness_texture != null or (m is ORMMaterial3D and (m as ORMMaterial3D).orm_texture != null)


static func _has_metal_tex(m: BaseMaterial3D) -> bool:
	return m.metallic_texture != null or (m is ORMMaterial3D and (m as ORMMaterial3D).orm_texture != null)


static func _shader_key(m: BaseMaterial3D) -> String:
	return "%d|%d|%d|%d|%d|%d|%d|%d|%d|%d|%d" % [int(_has_rough_tex(m)), int(_has_metal_tex(m)),
		m.texture_filter, m.cull_mode, int(m.uv1_triplanar), int(m.uv1_world_triplanar),
		int(m.normal_enabled), int(m.ao_enabled), int(m.vertex_color_use_as_albedo),
		int(m.vertex_color_is_srgb), int(m.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR)]


## A cut-down StandardMaterial3D shader (the features the game's materials use)
## with the weather layer on top. Mirrors Godot's own generated code.
static func _shader_code(m: BaseMaterial3D) -> String:
	var filters := ["filter_nearest", "filter_linear", "filter_nearest_mipmap", "filter_linear_mipmap",
		"filter_nearest_mipmap_anisotropic", "filter_linear_mipmap_anisotropic"]
	var f: String = filters[clampi(m.texture_filter, 0, 5)]
	var cull: String = ["cull_back", "cull_front", "cull_disabled"][clampi(m.cull_mode, 0, 2)]
	var tri := m.uv1_triplanar
	var defs := ""
	if tri:
		defs += "#define TRIPLANAR\n"
		if m.uv1_world_triplanar:
			defs += "#define TRIPLANAR_WORLD\n"
	if m.normal_enabled:
		defs += "#define USE_NORMAL\n"
	if m.ao_enabled:
		defs += "#define USE_AO\n"
	if m.vertex_color_use_as_albedo:
		defs += "#define USE_VCOLOR\n"
		if m.vertex_color_is_srgb:
			defs += "#define VCOLOR_SRGB\n"
	if m.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR:
		defs += "#define USE_SCISSOR\n"
	# Unbound maps would sample a 1x1 white texture three times over (triplanar): skip them.
	if _has_rough_tex(m):
		defs += "#define USE_ROUGHNESS_TEX\n"
	if _has_metal_tex(m):
		defs += "#define USE_METALLIC_TEX\n"
	return TEMPLATE.replace("{DEFS}", defs).replace("{FILTER}", f).replace("{CULL}", cull)


const TEMPLATE := """shader_type spatial;
render_mode blend_mix, depth_draw_opaque, {CULL}, diffuse_burley, specular_schlick_ggx;
{DEFS}#include "res://assets/shaders/weather.gdshaderinc"

uniform vec4 albedo : source_color = vec4(1.0);
uniform sampler2D texture_albedo : source_color, {FILTER}, repeat_enable;
uniform float roughness : hint_range(0.0, 1.0) = 1.0;
uniform sampler2D texture_roughness : hint_default_white, {FILTER}, repeat_enable;
uniform vec4 roughness_channel = vec4(1.0, 0.0, 0.0, 0.0);
uniform float metallic : hint_range(0.0, 1.0) = 0.0;
uniform float specular : hint_range(0.0, 1.0) = 0.5;
uniform sampler2D texture_metallic : hint_default_white, {FILTER}, repeat_enable;
uniform vec4 metallic_channel = vec4(1.0, 0.0, 0.0, 0.0);
#ifdef USE_NORMAL
uniform sampler2D texture_normal : hint_roughness_normal, {FILTER}, repeat_enable;
uniform float normal_scale = 1.0;
#endif
#ifdef USE_AO
uniform sampler2D texture_ao : hint_default_white, {FILTER}, repeat_enable;
uniform vec4 ao_channel = vec4(1.0, 0.0, 0.0, 0.0);
uniform float ao_light_affect = 0.0;
#endif
uniform vec3 uv1_scale = vec3(1.0);
uniform vec3 uv1_offset = vec3(0.0);
uniform float uv1_blend_sharpness = 1.0;
uniform float alpha_scissor_threshold = 0.5;
uniform float weather_porous = 1.0;
uniform float weather_puddles_ok = 0.0;

#ifdef TRIPLANAR
varying vec3 uv1_triplanar_pos;
varying vec3 uv1_power_normal;
#endif

void vertex() {
#ifdef USE_VCOLOR
#ifdef VCOLOR_SRGB
	COLOR.rgb = mix(pow((COLOR.rgb + vec3(0.055)) * (1.0 / (1.0 + 0.055)), vec3(2.4)), COLOR.rgb * (1.0 / 12.92), lessThan(COLOR.rgb, vec3(0.04045)));
#endif
#endif
#ifdef TRIPLANAR
#ifdef TRIPLANAR_WORLD
	vec3 normal = MODEL_NORMAL_MATRIX * NORMAL;
	TANGENT = vec3(0.0, 0.0, -1.0) * abs(normal.x) + vec3(1.0, 0.0, 0.0) * abs(normal.y) + vec3(1.0, 0.0, 0.0) * abs(normal.z);
	TANGENT = inverse(MODEL_NORMAL_MATRIX) * normalize(TANGENT);
	BINORMAL = vec3(0.0, 1.0, 0.0) * abs(normal.x) + vec3(0.0, 0.0, -1.0) * abs(normal.y) + vec3(0.0, 1.0, 0.0) * abs(normal.z);
	BINORMAL = inverse(MODEL_NORMAL_MATRIX) * normalize(BINORMAL);
	uv1_power_normal = pow(abs(normal), vec3(uv1_blend_sharpness));
	uv1_triplanar_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz * uv1_scale + uv1_offset;
#else
	TANGENT = vec3(0.0, 0.0, -1.0) * abs(NORMAL.x) + vec3(1.0, 0.0, 0.0) * abs(NORMAL.y) + vec3(1.0, 0.0, 0.0) * abs(NORMAL.z);
	TANGENT = normalize(TANGENT);
	BINORMAL = vec3(0.0, 1.0, 0.0) * abs(NORMAL.x) + vec3(0.0, 0.0, -1.0) * abs(NORMAL.y) + vec3(0.0, 1.0, 0.0) * abs(NORMAL.z);
	BINORMAL = normalize(BINORMAL);
	uv1_power_normal = pow(abs(NORMAL), vec3(uv1_blend_sharpness));
	uv1_triplanar_pos = VERTEX * uv1_scale + uv1_offset;
#endif
	uv1_power_normal /= dot(uv1_power_normal, vec3(1.0));
	uv1_triplanar_pos *= vec3(1.0, -1.0, 1.0);
#else
	UV = UV * uv1_scale.xy + uv1_offset.xy;
#endif
}

#ifdef TRIPLANAR
vec4 triplanar_texture(sampler2D p_sampler, vec3 p_weights, vec3 p_triplanar_pos) {
	vec4 samp = vec4(0.0);
	samp += texture(p_sampler, p_triplanar_pos.xy) * p_weights.z;
	samp += texture(p_sampler, p_triplanar_pos.xz) * p_weights.y;
	samp += texture(p_sampler, p_triplanar_pos.zy * vec2(-1.0, 1.0)) * p_weights.x;
	return samp;
}
#define TEX(s) triplanar_texture(s, uv1_power_normal, uv1_triplanar_pos)
#else
#define TEX(s) texture(s, UV)
#endif

void fragment() {
	vec4 albedo_tex = TEX(texture_albedo);
#ifdef USE_VCOLOR
	albedo_tex *= COLOR;
#endif
	ALBEDO = albedo.rgb * albedo_tex.rgb;
#ifdef USE_METALLIC_TEX
	METALLIC = dot(TEX(texture_metallic), metallic_channel) * metallic;
#else
	METALLIC = metallic;
#endif
#ifdef USE_ROUGHNESS_TEX
	ROUGHNESS = dot(TEX(texture_roughness), roughness_channel) * roughness;
#else
	ROUGHNESS = roughness;
#endif
	SPECULAR = specular;
#ifdef USE_SCISSOR
	ALPHA = albedo.a * albedo_tex.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor_threshold;
#endif
#ifdef USE_AO
	AO = dot(TEX(texture_ao), ao_channel);
	AO_LIGHT_AFFECT = ao_light_affect;
#endif
#ifdef USE_NORMAL
	NORMAL_MAP = TEX(texture_normal).rgb;
	NORMAL_MAP_DEPTH = normal_scale;
	WEATHER_FRAGMENT(weather_porous, weather_puddles_ok, 1.0)
#else
	WEATHER_FRAGMENT_NO_NORMAL(weather_porous, weather_puddles_ok, 1.0)
#endif
}
"""


## Metal and very smooth surfaces barely darken when wet.
static func _porosity(m: BaseMaterial3D) -> float:
	if m.has_meta(&"weather_porous"):
		return float(m.get_meta(&"weather_porous"))
	var metal := m.metallic if not _has_metal_tex(m) else 0.5
	return clampf(1.0 - metal * 0.7, 0.2, 1.0) * (0.6 if m.roughness < 0.3 else 1.0)


static func _puddles_ok(m: BaseMaterial3D) -> float:
	if m.has_meta(&"weather_puddles"):
		return float(m.get_meta(&"weather_puddles"))
	return 0.0


## Forgets every conversion (tests and scene reloads).
static func clear_cache() -> void:
	_converted.clear()
	_shaders.clear()
