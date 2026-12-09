# Vehicles

Garrison's own models, Tripo exports of about 50k triangles each: `police_suv` (Chicago
police SUV), `garbage_truck` (Chicago garbage truck), `ambulance`, `bus` (city bus) and
`fire_truck` (ladder truck). The street lantern in
`assets/street/chicago_lantern/` is built the same way.

The source files live outside the repo: `Trapstar/models/city_of_chicago/<name>/` (FBX plus a
`.fbm` folder of 4K textures) and `Trapstar/models/street_objects/chicago_street_lantern/`.

Each `<name>_mesh.res` is the mesh turned to face +Z, with the origin on the ground under the
middle, scaled to real size (SUV 2.0 x 1.85 x 5.05 m, garbage truck 2.55 x 3.55 x 9.0 m, ambulance 2.4 x 2.95 x 7.0 m,
bus 2.6 x 3.2 x 11.0 m, fire truck 2.55 x 3.45 x 9.8 m; Tripo squashes
proportions so each axis is fitted on its own; the bus and fire truck came out short, so
their lengths are a compromise between real size and stretching the model) and with LODs. `<name>_mat.tres` uses the
downsized textures: albedo, normal and an ORM map packed from roughness and metallic, all 2048.

## Adding or updating a model

1. `python3 -I tools/props/prep_textures.py <Trapstar/models dir> assets`
2. `godot --headless --import`, then set the new textures to VRAM compressed with mipmaps
   (normal maps as normal maps), switch them to the streamed importer and import again.
3. `godot --headless -s res://tools/props/build_props.gd -- <Trapstar/models dir>`

New vehicle kinds go in `Vehicle.KINDS` (`scripts/world/vehicle.gd`) and `VEHICLES` in
`build_props.gd`.
