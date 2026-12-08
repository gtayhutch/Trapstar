# Weather

Rain, thunderstorms and snow, tied to the game clock and the day/night sky.

## Pieces

| Piece | File | Job |
|---|---|---|
| `Weather` autoload | `systems/weather.gd` | Forecast per day (four 6-hour blocks) from the save's seed and the season. Smoothed live values: `overcast`, `rain`, `snowfall`, `storm`, `wetness`, `puddles`, `snow_cover`. Saved. |
| Config | `data/config/weather.tres` (`WeatherConfig`) | Season length and odds, temperatures, build-up and drying times. |
| Material layer | `assets/shaders/weather.gdshaderinc` | Wet darkening and gloss, puddles with rain ripples, snow on upward faces. Reads global shader uniforms (`project.godot` `[shader_globals]`). |
| `WeatherFX` node | `scripts/world/weather_fx.gd` | In each gameplay scene, next to `DayNight`. Rain, snow and splash particles around the camera, lightning, sound, the cover map, and converting props' materials. |
| `WeatherMaterials` | `scripts/world/weather_materials.gd` | Turns plain `StandardMaterial3D` props into a weather-aware shader as they enter the scene. |
| `DayNightCycle` | `scripts/world/day_night_cycle.gd` | Dims sun and moon, greys sky, clouds and fog by `Weather.overcast`. |
| Phone app | `ui/phone/apps/weather_app.gd` | Conditions now and a three-day forecast. |

## Which surfaces get weather

- Facades, streets, sidewalks, alleys, kit pieces: `M_BaseMaterial.gdshader` (per-material `weather_porous`,
  `weather_puddles_ok`, `weather_snow_ok`; puddles are on for `MI_Asphalt`, `MI_Sidewalk`, `MI_AlleyGround`,
  snow is off for the interior materials).
- Map ground (`map_ground.gdshader`), trees (`TreePlanter`).
- Everything else built from `StandardMaterial3D` (Kenney props, roofs, garages, metro, stop signs, slice
  materials) is converted at runtime. Unshaded, transparent and emissive materials are skipped, as is anything
  in group `weather_skip` or with meta `weather_skip`. Meta `weather_porous` / `weather_puddles` override the
  defaults per material.
- To add the layer to a new shader: `#include "res://assets/shaders/weather.gdshaderinc"` and end
  `fragment()` with `WEATHER_FRAGMENT(porous, puddles_ok, snow_ok)` (or `WEATHER_FRAGMENT_NO_NORMAL` when the
  shader doesn't write `NORMAL_MAP`).

## Cover map

`WeatherFX` renders a 128 m top-down height map around the player (orthographic camera, depth turned into
height). Surfaces below something solid (roofs, awnings, the elevated track) stay dry and clear of snow, and
rain and snow particles disappear under cover. Things on visual layer 2 only (people, tree crowns) are left
out of it. Resolution and refresh rate follow the Weather effects setting.

## Sounds

`assets/audio/weather/*.ogg` are synthesized (no outside recordings): rain and wind loops and two thunder
claps. They play on a `Weather` bus (sent to SFX) created at runtime, with a low-pass when the player is
indoors.

## Testing

- Debug builds: F9 cycles forced weather (auto, clear, cloudy, rain, storm, snow). F10 jumps wetness,
  puddles and snow cover to where the current weather is heading. F7/F8 still skip time and speed the clock.
- `godot --headless --path . -s res://tests/test_weather.gd`
