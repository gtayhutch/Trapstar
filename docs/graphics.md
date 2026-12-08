# Graphics: the realism pass

Goal: a grounded, late-2000s open-world look (wet streets, hazy distance, strong
bounce light, filmic colour) on Godot 4.7 Forward+. Work happens in stages:

1. Lighting and post-processing (this file).
2. Realistic buildings, props, cars and interiors in place of the Kenney and
   Quaternius pieces.
3. Performance: LODs, occlusion culling, streaming.

## Stage 1: the look layer

`SceneLook` (`scripts/world/scene_look.gd`) sits after `DayNightCycle` in each
gameplay scene and edits the same Environment. Every value lives in
`data/config/look.tres` (`LookConfig`), so the look is tuned in the inspector:

| Part | What it does |
| --- | --- |
| Tone mapping | AgX instead of Filmic. Holds colour in bright lights and stops the washed-out look. |
| Colour grade | A 3D LUT baked at startup: cool shadows, warm highlights, greens pulled toward grey, slight black lift. |
| Ambient | Sky-shaded ambient blended with the day/night ambient colour, so things are lit from above and darker underneath. |
| Global illumination | SDFGI, Off/Low/High from the graphics menu. Crowd characters are `GI_MODE_DYNAMIC` so they don't smear into it. |
| Ambient occlusion | Stronger, wider SSAO and SSIL. |
| Reflections | SSR tuned for wet streets. On at High and Ultra. |
| Bloom | Screen-blended glow with a soft overall bloom. |
| Haze | Height fog near the ground, aerial perspective and sun scatter on top of the day/night fog. |
| Sun | Wider sun disc for soft shadow edges (High and Ultra shadows only). |
| Eye adaptation | Auto exposure within a narrow range. Its own toggle. |
| Camera effects | Vignette, film grain, slight colour fringing (`assets/shaders/camera_fx.gdshader`). Its own toggle. |

Day/night colours stay in `data/config/day_night.tres` and weather in
`data/config/weather.tres`; the look layer works on top of both.

Presets: Low and Medium have GI off, High has SDFGI Low and reflections, Ultra
has SDFGI High. Eye adaptation and camera effects are the player's own choice
and not part of presets. Old settings files get their preset re-applied once so
they pick up GI.

Test: `godot --headless --path . -s res://tests/test_scene_look.gd`.
