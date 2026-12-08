class_name DayNightConfig
extends Resource
## Tunables for DayNightCycle. Edit res://data/config/day_night.tres.
##
## Colors are Gradients keyed by how high the sun is, not by the clock, so dawn
## and dusk share a palette and moving sunrise/sunset doesn't need new colors.
## Gradient offset 0.0 = sun 20 degrees below the horizon (full night),
## offset 1.0 = sun 40 degrees up (full day). See DayNightCycle.SUN_T_MIN/MAX.

@export_group("Sun path")
## Clock hour the sun comes up (6.0 = 6:00 AM). Fractions are fine.
@export_range(0.0, 12.0, 0.25) var sunrise_hour: float = 6.0
## Clock hour the sun goes down.
@export_range(12.0, 24.0, 0.25) var sunset_hour: float = 19.5
## Highest the sun gets at noon, in degrees. Chicago is about 25 (December) to 72 (June).
@export_range(10.0, 89.0) var noon_elevation_deg: float = 55.0
## Days in one moon cycle (new, full, new again).
@export var moon_cycle_days: float = 29.5
## Moon phase on day 1. 0 new, 0.25 first quarter, 0.5 full.
@export_range(0.0, 1.0) var moon_phase_day_1: float = 0.38

@export_group("Colors by sun height")
@export var sky_top: Gradient
@export var sky_horizon: Gradient
@export var sun_light: Gradient
@export var ambient: Gradient
@export var fog: Gradient
@export var cloud_lit: Gradient
@export var cloud_shade: Gradient

@export_group("Light levels")
@export var sun_energy_max: float = 1.15
@export var moon_energy_max: float = 0.22
@export var moon_light_color: Color = Color(0.62, 0.7, 0.92)
@export var ambient_energy_day: float = 1.0
@export var ambient_energy_night: float = 1.0
@export var star_intensity_max: float = 1.1
@export var fog_density_day: float = 0.0012
@export var fog_density_night: float = 0.0022

@export_group("Night lights")
## Sun height (sine of elevation) where street lights and windows switch on in the evening.
@export var lights_on_height: float = 0.04
## Brightness of lit apartment windows at full night.
@export var window_glow_night: float = 1.6
## Share of apartment windows lit at night (daytime value comes from the material).
@export_range(0.0, 1.0) var windows_lit_night: float = 0.55

@export_group("Clouds")
@export_range(0.0, 1.0) var cloud_coverage: float = 0.42
## Cloud drift in texture units per real second.
@export var cloud_speed: Vector2 = Vector2(0.0025, 0.0012)
