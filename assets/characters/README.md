# Playable characters

The characters picked on the Character Select screen (`ui/character_select/`). There are four
character slots with five outfits each; the slots and outfit names are listed in
`scripts/character/player_characters.gd`. A slot with no outfits shows as "Coming soon", and outfits a character doesn't have yet show
as locked buttons.

| Slot | Id | Outfits |
| --- | --- | --- |
| 1 | `bmale_dreads` | 5 |
| 2 | `bfemale_dreads` | 5 (outfit 5's export has no clips; it uses outfit 1's) |
| 3 | `hmale_mustache` | 1 so far |
| 4 | locked | |

Each outfit is its own Tripo export (Mixamo rig, T-pose, faces +Z) with Tripo's animations.
The source files live outside the repo in `Trapstar/models/main_character/<id>/variation_<n>/`
(FBX plus a `.fbm` folder of 4K textures). In the game each outfit is
`<id>_v<n>/<id>_v<n>.scn`: skinned mesh with LODs, downsized textures (albedo 2048, normal and
roughness 1024), a `Rig` node scaled to 1.78 m (1.68 m for women) and an AnimationPlayer with
every clip in the export: `idle`, `wait`, `look_around`, `greet`, `walk`, `run`, `run_upstairs`,
`sit`, `right_hook`, `left_haymaker`. Walk, run and stairs play in place; their speeds are in the
scene's `walk_speed` and `run_speed` meta.

`PlayerModel` (`scripts/character/player_model.gd`) shows one outfit and plays its clips. The
select screen uses it for the preview, and the player carries one as a shadow-only body.

## Adding a character or outfit

1. Lay the exports out as `<src>/<id>_v<n>/<file>.fbx` with the `.fbm` folder next to it
   (one folder per outfit, numbered 1 to 5). Put "female" in the id for women.
2. `python3 tools/npcs/prep_textures.py <src> assets/characters`
3. `godot --headless --import`, then set the texture imports to VRAM compressed with mipmaps
   (normal maps as normal maps), and import again.
4. `godot --headless -s res://tools/npcs/build_tripo.gd -- <src> --out res://assets/characters/ --all-clips`
   An outfit exported without clips borrows them from another outfit of the same character
   (same Tripo rig), and an export without a roughness map gets a flat matte roughness.
5. Fill in the slot in `scripts/character/player_characters.gd` (id, name, outfit names and scenes).
6. Portrait for the card: `godot --path . -s res://tools/characters/portraits.gd` renders
   `portraits/<id>.png` (or drop in your own 276x368 image with that name).
