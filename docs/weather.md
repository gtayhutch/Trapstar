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
| `DayNightCycle` | `scripts/world/day_night_cycle.gd` | Dims sun and moon; turns the volumetric clouds into an overcast or storm deck (see docs/sky.md). |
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

## How water sits on the ground

The layer builds a rainy street up the way it looks in life, so a downpour doesn't turn the whole street into
one mirror:

1. **Wet.** Porous surfaces darken and lose roughness, but wet asphalt and concrete stay satin (about 0.3 to
   0.5 roughness), not glass. They soak and dry in patches. `weather_gloss` (0..1, per material) limits how
   glossy a surface can get: grass and weeds stay dull, packed lots get close to pavement.
2. **Cracks.** Dark crevices in the texture hold a film of water and go glossy first.
3. **Puddles.** Only in low spots: a slow noise field stands in for the ground's dips, and the water level rises
   with `Weather.puddles`. After a long storm about 6% of open street is puddle, about 2% of sidewalk (they
   drain to the curb) and almost none of the grass. Gutters along the curb and an alley's centre drain fill
   first, in broken runs. Puddles are dark and near-mirror, with rain rings, and have a saturated wet rim.

Gutters come from the ground mesh: `GroundMesher` writes each street and alley vertex's side-to-side position
and the half width into the vertex colour (r = half width / 20 m, a = position across, 0..1). `MI_Asphalt`
uses `weather_pool_mode` 1 (water runs to the curbs, and curb-corner fillets count as gutter), `MI_AlleyGround`
mode 2 (centre drain). Shaders that want this call `WEATHER_FRAGMENT_EX(porous, puddles_ok, snow_ok, pool,
gloss)` with `weather_pool(COLOR, mode)`.

## Rain

Two layers of streaks around the camera: a sparse 32 m box for depth and a dense 10 m box of fine streaks
close to the eye. Streaks vary in length and brightness, taper at the ends like motion blur and thin out with
distance into the rain fog `DayNightCycle` adds. Splashes land on whatever is highest under the cover map.

## Cover map

`WeatherFX` renders a 128 m top-down height map around the player (orthographic camera, depth turned into
height). Surfaces below something solid (roofs, awnings, the elevated track) stay dry and clear of snow, and
rain and snow particles disappear under cover. Things on visual layer 2 only (people, tree crowns) are left
out of it. Resolution and refresh rate follow the Weather effects setting.

## Sounds

`rain_loop.ogg` is a 150 s cut from a real rain field recording (high-passed at 60 Hz, mastered to about
-23 LUFS, last 4 s crossfaded into the start so it loops without a seam). It plays at its own pitch, at
`RAIN_MAX_DB` in heavy rain and scaled by `rain ^ RAIN_CURVE` below that. The wind loop and two thunder
claps are synthesized. They play on a `Weather` bus (sent to SFX) created at runtime, with a low-pass when the player is
indoors.

## Testing

- Debug builds: F9 cycles forced weather (auto, clear, cloudy, rain, storm, snow). F10 jumps wetness,
  puddles and snow cover to where the current weather is heading. F7/F8 still skip time and speed the clock.
- `godot --headless --path . -s res://tests/test_weather.gd`
