# Quaternius assets

Files in this folder come from [Quaternius](https://quaternius.com) and are released under
[CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) (public domain). Credit is not
required but is given here anyway. Each pack's original license file is kept next to its files.

| Folder | Pack | Used for |
| --- | --- | --- |
| `downtown/` | [Downtown City MegaKit](https://quaternius.com/packs/downtowncitymegakit.html), Standard (free) version, May 2026 | Modular brick, greystone and storefront facades on the map test block (`scenes/world/facade_test.tscn`) |

Only the pieces the facade builder uses are committed (`scripts/world/facade_builder.gd`,
`KITS`). Textures are downscaled from 2048 to 1024 px to save memory. The full pack
(glTF, FBX, 2K textures) is about 223 MB; to add pieces, copy the extra `.gltf` and `.bin`
files from `Exports/glTF (Godot)/` (and any texture they reference) into `downtown/`.
