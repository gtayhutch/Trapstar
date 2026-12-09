# Sky

The sky is one shader, `assets/sky/trapstar_sky.gdshader`, driven by `DayNightCycle`
(`scripts/world/day_night_cycle.gd`). Tunables live in `data/config/day_night.tres`
under **Sky** and **Clouds**.

## What it draws

| Part | How |
| --- | --- |
| Atmosphere | Single scattering through a 100 km atmosphere: Rayleigh (blue sky, red sunsets), Mie haze (glow around the sun, hazy horizon), ozone (deep blue twilight). A cheap multiple-scattering term keeps shaded sky and twilight from going black. Lit by the sun and, much more faintly, the moon. |
| Clouds | Raymarched volumetric layer using a tileable 128³ Perlin-Worley noise (`assets/sky/cloud_noise_3d.png`, an atlas of 128 slices). Light march toward the sun or moon, three-octave multiple scattering, powder effect and a two-lobe phase function for silver linings. Two-stream light transmission gives thick decks dark bases. |
| Cirrus | Thin streaky ice-cloud sheet at 9 km on fair days. |
| Sun | Limb-darkened disk, reddened by the air mass near the horizon, hidden by clouds. |
| Moon | Disk lit from the sun's side, so phases come for free. Procedural surface until `assets/sky/moon_albedo.png` exists. |
| Stars | Procedural field in three layers with brightness and colour spread, wheeling around Polaris. Uses `assets/sky/star_map.png` (equirectangular) if it exists. |
| City glow | Light pollution: a warm dome near the horizon, and city light on cloud bases at night. Strongest under overcast. |

The atmosphere and clouds run in Godot's half-resolution sky pass. The sun, moon and
stars run at full resolution; cloud transmittance travels in the half-res alpha so the
clouds hide them. The radiance (reflection) cubemap uses a cheaper version.

The shader never reads `TIME`. `DayNightCycle` pushes uniforms 5 times a second
(cloud drift included), so the reflection cubemap only re-renders then.

## Weather

`DayNightCycle._refresh` reads the Weather autoload:

- `overcast` raises coverage toward a full deck, lowers the base (1.5 km to 0.75 km),
  flattens the clouds into a stratus deck and dims the clear sky under it.
- `storm` stacks the deck up to ~5 km and makes it denser and darker. Lightning
  (`WeatherFX`) lights the clouds from inside through `set_lightning()`.
- `rain`/`snowfall` add haze.

## Quality

Cloud steps follow the **Weather quality** setting: 24 / 36 / 48 / 64 view steps and
3 / 4 / 5 / 6 light steps (Low to Ultra).

## Optional art

Drop these in `assets/sky/` and they are used automatically:

| File | What |
| --- | --- |
| `moon_albedo.png` | Square moon face, disk filling the image, black outside. 1024² is plenty. |
| `star_map.png` | Equirectangular star map (2:1), black background, linear brightness. 4096×2048 or 8192×4096. |

## Regenerating the cloud noise

`python3 tools/sky/gen_cloud_noise.py assets/sky/cloud_noise_3d.png` (numpy + Pillow,
about a minute). The PNG is imported as an **Image** (not a texture), so the script can
cut it into slices for an `ImageTexture3D`.
