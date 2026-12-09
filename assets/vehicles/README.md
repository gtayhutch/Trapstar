# Vehicles

Garrison's own models: `police_suv` (Chicago police SUV) and `garbage_truck` (Chicago
garbage truck), Tripo exports of about 50k triangles each. The street lantern in
`assets/street/chicago_lantern/` is built the same way.

The source files live outside the repo: `Trapstar/models/city_of_chicago/<name>/` (FBX plus a
`.fbm` folder of 4K textures) and `Trapstar/models/street_objects/chicago_street_lantern/`.

Each `<name>_mesh.res` is the mesh turned to face +Z, with the origin on the ground under the
middle, scaled to real size (SUV 2.0 x 1.85 x 5.05 m, truck 2.55 x 3.55 x 9.0 m; Tripo squashes
proportions so each axis is fitted on its own) and with LODs. `<name>_mat.tres` uses the
downsized textures: albedo, normal and an ORM map packed from roughness and metallic, all 2048.

## Adding or updating a model

1. `python3 -I tools/props/prep_textures.py <Trapstar/models dir> assets`
2. `godot --headless --import`, then set the new textures to VRAM compressed with mipmaps
   (normal maps as normal maps), switch them to the streamed importer and import again.
3. `godot --headless -s res://tools/props/build_props.gd -- <Trapstar/models dir>`

New vehicle kinds go in `Vehicle.KINDS` (`scripts/world/vehicle.gd`) and `VEHICLES` in
`build_props.gd`.
