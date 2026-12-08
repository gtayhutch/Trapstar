class_name WeatherConfig
extends Resource
## Tunables for the Weather autoload. Edit res://data/config/weather.tres.
## Rates are per game minute (1 real second at normal clock speed).

@export_group("Seasons")
## Game days per season. The year runs winter, spring, summer, fall.
@export_range(1, 60) var season_days: int = 7
## Season of day 1: 0 winter, 1 spring, 2 summer, 3 fall.
@export_range(0, 3) var start_season: int = 3
## Chance that a forecast block keeps the previous block's weather.
@export_range(0.0, 1.0) var persistence: float = 0.55
## Odds of clear, cloudy, rain, storm, snow per season (any scale, normalized).
@export var winter_odds := PackedFloat32Array([0.3, 0.3, 0.07, 0.0, 0.33])
@export var spring_odds := PackedFloat32Array([0.35, 0.25, 0.28, 0.12, 0.0])
@export var summer_odds := PackedFloat32Array([0.55, 0.2, 0.12, 0.13, 0.0])
@export var fall_odds := PackedFloat32Array([0.38, 0.3, 0.25, 0.04, 0.03])
## Daily low/high in Fahrenheit per season (Chicago-ish), for the forecast app.
@export var temps_f := PackedVector2Array([Vector2(18, 33), Vector2(42, 62), Vector2(68, 85), Vector2(44, 63)])

@export_group("Transitions")
## Game minutes for sky, rain and snowfall to move from one block to the next.
@export var blend_minutes: float = 25.0
## Game minutes of full rain to soak everything.
@export var wet_minutes: float = 12.0
## Game minutes for wet ground to dry with no rain.
@export var dry_minutes: float = 150.0
## Game minutes of full rain to fill puddles, and for them to dry out.
@export var puddle_fill_minutes: float = 40.0
@export var puddle_dry_minutes: float = 300.0
## Game minutes of full snowfall for full cover.
@export var snow_build_minutes: float = 150.0
## Game minutes for full cover to melt outside winter, and in winter.
@export var snow_melt_minutes: float = 360.0
@export var snow_melt_minutes_winter: float = 2400.0

@export_group("Look")
## Overcast amount per weather kind (clear, cloudy, rain, storm, snow).
@export var overcast_by_kind := PackedFloat32Array([0.05, 0.62, 0.85, 1.0, 0.8])
## Lightning flashes per game minute in a storm.
@export var lightning_per_minute: float = 0.35
