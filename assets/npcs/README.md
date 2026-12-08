# NPC models

Garrison's own characters, made in Tripo and exported as FBX (Mixamo rig, T-pose, no clips).
The source files live outside the repo in `Trapstar/models/npcs/<name>/` (FBX plus a `.fbm`
folder of 4K textures).

Each `<name>/<name>.scn` holds the skinned mesh (with LODs), a material using the downsized
textures (albedo 2048, normal and roughness 1024), a `Rig` node scaled to a real height
(women 1.68 m, men 1.78 m) and an AnimationPlayer with `walk`, `idle` and `run`. Those clips are
the Kenney Animated Characters clips (CC0, `assets/kenney/characters/anims/`) retargeted onto the
Mixamo skeleton. Models face +Z. `CrowdCharacter` puts them in the sidewalk crowd
(`SCANNED`, `SCANNED_SHARE`).

## Adding or updating a model

1. Put the export in `Trapstar/models/npcs/<name>/` (FBX + `.fbm` textures). Put "female" in the
   name for women (sets the height).
2. `python3 tools/npcs/prep_textures.py <models/npcs dir> assets/npcs`
3. `godot --headless --import`, then set the texture imports to VRAM compressed with mipmaps
   (normal maps as normal maps), and import again.
4. `godot --headless -s res://tools/npcs/build_tripo.gd -- <models/npcs dir>`
5. Add the name to `SCANNED` in `scripts/world/crowd_character.gd`.

`tools/npcs/tripo_lineup.gd` renders a lineup (attach it to a Node3D scene).
