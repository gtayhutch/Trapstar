# Quaternius assets

Files in this folder come from [Quaternius](https://quaternius.com) and are released under
[CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) (public domain). Credit is not
required but is given here anyway. Each pack's original license file is kept next to its files.

| Folder | Pack | Used for |
| --- | --- | --- |
| `downtown/` | [Downtown City MegaKit](https://quaternius.itch.io/downtown-city-megakit), Source version, May 2026 | Building facades streamed around the player (`scripts/world/facade_builder.gd`); street asphalt, sidewalks with curbs, road markings, drains and manholes (`scripts/world/street_dresser.gd`) |

- `downtown/meshes/`: the glTF pieces the facade builder and street dresser use, with their textures stripped.
  Materials are matched by name at load time.
- `downtown/materials/`: materials and shaders from the kit's Godot project (renamed paths,
  textures downscaled from 2048 to 1024 px). `M_FakeInterior.gdshader` is a text version of
  the kit's visual shader that picks a room per instance instead of per node.

To add pieces, take the `.gltf` and `.bin` from `Exports/glTF/` in the Source zip, remove the
`images`, `textures` and `samplers` entries and texture references from the `.gltf`, and add
any material the piece uses from `Engine Projects/Godot.zip`
(`addons/quaternius/materials/`).
