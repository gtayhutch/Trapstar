class_name LookConfig
extends Resource
## Tunables for SceneLook: tone mapping, colour grade, bloom, ambient occlusion,
## fog, global illumination and camera effects. Edit res://data/config/look.tres.
##
## Time-of-day colours (sky, sun, ambient and fog colour) stay in day_night.tres.
## Weather keeps its own wetness and snow look in weather.tres. This file is the
## "camera and film" layer on top of both.

@export_group("Tone mapping")
## 0 linear, 1 Reinhard, 2 Filmic, 3 ACES, 4 AgX. AgX keeps saturated lights
## (sodium lamps, neon) from going flat white and holds colour better than Filmic.
@export_range(0, 4) var tonemapper: int = Environment.TONE_MAPPER_AGX
@export_range(0.25, 4.0, 0.01) var exposure: float = 1.15
## AgX only. Higher is punchier.
@export_range(0.5, 2.0, 0.01) var agx_contrast: float = 1.1
## Non-AgX tone mappers: scene brightness that maps to white.
@export var white: float = 6.0

@export_group("Colour grade")
## Global contrast and saturation after tone mapping.
@export_range(0.5, 1.5, 0.01) var contrast: float = 1.0
@export_range(0.0, 2.0, 0.01) var saturation: float = 1.15
## Split toning: multiplies dark and bright tones. Cool shadows, warm highlights.
@export var shadow_tint := Color(0.97, 0.99, 1.03)
@export var highlight_tint := Color(1.04, 1.0, 0.94)
## How much the strongest greens are pulled toward grey (0 = untouched).
## Takes the video-game shine off grass and leaves.
@export_range(0.0, 1.0, 0.01) var green_desaturation: float = 0.25
## Lifts pure black a touch, like film and older city photos.
@export_range(0.0, 0.1, 0.002) var black_lift: float = 0.012
## Size of the 3D lookup table the grade is baked into.
@export_range(8, 64) var lut_size: int = 32

@export_group("Ambient light")
## How much of the ambient light comes from the sky (lit from above, darker
## from below) instead of the flat day/night colour.
@export_range(0.0, 1.0, 0.01) var ambient_sky_contribution: float = 0.55

@export_group("Bloom")
@export_range(0.0, 2.0, 0.01) var glow_intensity: float = 0.55
@export_range(0.0, 2.0, 0.01) var glow_strength: float = 1.0
## Soft glow from everything, not just lights. A little gives a hazy, filmic feel.
@export_range(0.0, 1.0, 0.005) var glow_bloom: float = 0.01
@export_range(0.0, 4.0, 0.01) var glow_hdr_threshold: float = 0.9
## Environment.GlowBlendMode: 0 additive, 1 screen, 2 softlight, 3 replace, 4 mix.
@export_range(0, 4) var glow_blend_mode: int = Environment.GLOW_BLEND_MODE_SCREEN
## Strength of glow levels 1 (tight) to 7 (wide).
@export var glow_levels := PackedFloat32Array([0.0, 0.6, 1.0, 1.0, 0.8, 0.5, 0.0])

@export_group("Ambient occlusion")
@export var ssao_radius: float = 1.4
@export var ssao_intensity: float = 2.2
@export var ssao_power: float = 1.6
@export_range(0.0, 5.0) var ssao_detail: float = 0.6
## How much AO also darkens direct sunlight (0 = only ambient).
@export_range(0.0, 1.0) var ssao_light_affect: float = 0.08
@export_range(0.0, 1.0) var ssao_channel_affect: float = 0.6
@export var ssil_radius: float = 6.0
@export var ssil_intensity: float = 1.2

@export_group("Reflections")
@export var ssr_fade_in: float = 0.15
@export var ssr_fade_out: float = 2.0
@export var ssr_depth_tolerance: float = 0.3

@export_group("Fog and haze")
## How much far fog takes the sky's colour instead of the fog colour.
@export_range(0.0, 1.0) var fog_aerial_perspective: float = 0.3
## Sun glow in the fog when looking toward the sun.
@export_range(0.0, 1.0) var fog_sun_scatter: float = 0.12
## Ground haze: thicker fog below this world height. Keep the density tiny
## (0.001-0.003): 0.01 already turns the street milky.
@export var fog_height: float = 14.0
@export var fog_height_density: float = 0.0

@export_group("Sun")
## Sun disc size in degrees. Bigger = softer shadow edges further from the
## caster. Only used at High and Ultra shadows (it costs more).
@export_range(0.0, 2.0, 0.01) var sun_angular_distance: float = 0.35
@export_range(0.0, 4.0, 0.05) var shadow_blur: float = 1.0

@export_group("Global illumination (SDFGI)")
@export var sdfgi_min_cell_size: float = 0.25
## Cascades per GI level (Off, Low, High). More reach further.
@export var sdfgi_cascades := PackedInt32Array([0, 4, 6])
@export_range(0.0, 4.0) var sdfgi_energy: float = 2.0
@export_range(0.0, 1.0) var sdfgi_bounce_feedback: float = 0.5
@export var sdfgi_use_occlusion := true

@export_group("Eye adaptation")
## Camera sensitivity limits for auto exposure (ISO). Base is 100.
## Lower min = can darken more in bright sun, higher max = can brighten more at night and indoors.
@export var auto_exposure_min_sensitivity: float = 60.0
@export var auto_exposure_max_sensitivity: float = 120.0
## Target scene brightness (middle grey).
@export_range(0.01, 1.0) var auto_exposure_scale: float = 0.3
@export_range(0.1, 4.0) var auto_exposure_speed: float = 0.6

@export_group("Camera effects")
## Darkening toward the screen corners.
@export_range(0.0, 1.0) var vignette: float = 0.28
## Animated film grain strength.
@export_range(0.0, 0.2) var grain: float = 0.02
## Colour fringing toward the screen edges, as a fraction of the screen.
@export_range(0.0, 0.01) var chromatic_aberration: float = 0.0012
