# NPC models

Garrison's own characters, made in Tripo and exported as FBX (Mixamo rig, T-pose). Most exports
carry Tripo's walk, wait, run and greet_02 animations.
The source files live outside the repo in `Trapstar/models/npcs/<name>/` (FBX plus a `.fbm`
folder of 4K textures).

Each `<name>/<name>.scn` holds the skinned mesh (with LODs), a material using the downsized
textures (albedo 2048, normal and roughness 1024), a `Rig` node scaled to a real height
(women 1.68 m, men 1.78 m) and an AnimationPlayer with `walk`, `idle`, `run` and usually `greet`.
When the export has its own clips they are used (wait becomes idle, greet_02 becomes greet), with
the forward root motion taken out of walk and run and Tripo's one-frame bone flips smoothed out;
the walking speed goes in the scene's `walk_speed` meta so feet don't slide. An export with no
clips (currently `lfemale_denim`) gets the Kenney Animated Characters clips (CC0,
`assets/kenney/characters/anims/`) retargeted onto its skeleton instead. Models face +Z. `CrowdCharacter` shows them: sidewalk pedestrians, corner customers and the
store clerks.

## Adding or updating a model

1. Put the export in `Trapstar/models/npcs/<name>/` (FBX + `.fbm` textures). Put "female" in the
   name for women (sets the height).
2. `python3 tools/npcs/prep_textures.py <models/npcs dir> assets/npcs`
3. `godot --headless --import`, then set the texture imports to VRAM compressed with mipmaps
   (normal maps as normal maps), and import again.
4. `godot --headless -s res://tools/npcs/build_tripo.gd -- <models/npcs dir>`
5. Add the name to `MODELS` in `scripts/world/crowd_character.gd`.

`tools/npcs/tripo_lineup.gd` renders a lineup (attach it to a Node3D scene).
