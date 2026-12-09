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
@export var sun_light: Gradient
@export var ambient: Gradient
@export var fog: Gradient

@export_group("Light levels")
@export var sun_energy_max: float = 1.15
@export var moon_energy_max: float = 0.22
@export var moon_light_color: Color = Color(0.62, 0.7, 0.92)
@export var ambient_energy_day: float = 1.0
@export var ambient_energy_night: float = 1.0
@export var star_intensity_max: float = 1.0
@export var fog_density_day: float = 0.0012
@export var fog_density_night: float = 0.0022

@export_group("Night lights")
## Sun height (sine of elevation) where street lights and windows switch on in the evening.
@export var lights_on_height: float = 0.04
## Brightness of lit apartment windows at full night.
@export var window_glow_night: float = 1.6
## Share of apartment windows lit at night (daytime value comes from the material).
@export_range(0.0, 1.0) var windows_lit_night: float = 0.55

@export_group("Sky")
## Brightness of the whole sky (atmosphere, clouds, sun disk) in the scene's light range.
@export var sky_exposure: float = 0.055
## Sunlight strength fed to the scattering model. Raise with sky_exposure lowered for
## a more contrasty sun glow.
@export var sky_sun_intensity: float = 22.0
## Aerosol haze (Mie). ~1 clean air, 2-3 hazy city summer. Weather adds more.
@export_range(0.2, 6.0) var sky_haze: float = 0.7
## Light pollution at full night (warm dome over the city, lit cloud bases).
@export_range(0.0, 2.0) var city_glow: float = 0.35

@export_group("Clouds")
## Fair-weather cumulus coverage. Overcast weather pushes it to 1.
@export_range(0.0, 1.0) var cloud_coverage: float = 0.42
## Fair-weather cloud base and depth, in km.
@export var cloud_base_km: float = 1.5
@export var cloud_thickness_km: float = 1.9
## High ice-cloud streaks on fair days.
@export_range(0.0, 1.0) var cirrus_coverage: float = 0.35
## Cloud drift in km per real second (sped up from real winds so the sky feels alive).
@export var cloud_drift: Vector2 = Vector2(0.03, 0.012)
