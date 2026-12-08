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

## Loading a game: warm-up and the startup hitch log

The first time anything is drawn, the GPU has to compile a pipeline (a shader
variant for that material, mesh format and lighting setup). Godot 4 hides most
of the wait with ubershaders, but frames still drop while dozens of them build,
and the first look at the city needs a few hundred. Before the warm-up these all
landed in the first seconds of play, together with the first facade fill (a
single 1 to 3 second frame), the crowd filling in, SDFGI building its cascades
and eye adaptation settling.

`SceneRouter._warm_up()` now does that work behind the loading screen. After a
gameplay scene loads it keeps the screen black, freezes the player, lets the
facade streamer and crowd do their first fill, turns the camera through eight
headings so everything around the spawn point gets drawn once, and then waits
until no new pipeline has been compiled for 30 frames. It gives up after
`SceneRouter.warmup_max_sec` (12 s) so a slow machine never gets stuck on the
loading screen. Debug builds print the result:

    SceneRouter: warm-up 4.2 s, 512 pipelines compiled

Godot keeps compiled shaders on disk (`.godot/shader_cache` when run from the
editor, the user folder for an exported game), so the second launch is much
faster than the first. A fresh export, a new GPU driver or a Godot update starts
that cache over.

### Startup hitch log

Debug builds also add a `StartupHitchLog` node for the first 20 seconds of play.
Every frame slower than 33 ms prints a line to the Output panel with the number
of pipelines compiled on that frame, facade cells still queued, crowd size and
draw calls, and a summary at the end:

    [startup] t=2.4s frame 61 ms | new pipelines 7 | facade cells queued 0, crowd 28, draw calls 2140
    [startup] first 20 s: 2310 frames, avg 115 fps, worst 61 ms, 4 slow frames (3 with shader compiles), 41 pipelines compiled during play

Slow frames with new pipelines are shader compiles of things the warm-up did not
see (something new walking into view). Slow frames without them point at
streaming, script or GPU load instead. Running from the editor is a debug build
with the editor open beside it, so expect a lower frame rate than an exported
release build.
