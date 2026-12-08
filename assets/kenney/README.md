# Kenney assets

All files in this folder come from [Kenney](https://kenney.nl/assets) and are released under
[CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) (public domain). Credit is not
required but is given here anyway. Each pack's original `License.txt` is kept next to its files.

Only the files the game uses are committed. To add more, grab the pack from kenney.nl and copy
the extra models (with any textures they reference) into the matching folder.

| Folder | Pack | Used for |
| --- | --- | --- |
| `city-kit-industrial/` | City Kit (Industrial) 2.0 | Warehouses, chimney and water tower north of the lot (stockyards edge) |
| `city-kit-commercial/` | City Kit (Commercial) 2.1 | Apartment blocks east and west of the lot |
| `city-kit-suburban/` | City Kit (Suburban) 2.0 | Houses across the street, trees |
| `city-kit-roads/` | City Kit (Roads) 2.2 | Street lights (light-square in the slice, light-curved as the map's cobra-head lamps at x12), power poles, street sign, cones |
| `retro-urban-kit/` | Retro Urban Kit | Dumpsters, pallets, barriers, bench, awning; its textures skin the blockout walls, floors and street (`assets/materials/`) |
| `car-kit/` | Car Kit | Parked cars |
| `furniture-kit/` | Furniture Kit | Store shelves and coolers, hideout sofa, table, TV, boxes |
| `survival-kit/` | Survival Kit | Crates and barrel in the hideout |
| `food-kit/` | Food Kit | Goods on the store shelves and counter |
| `characters/` | Animated Characters (Protagonists, Survivors) | The player avatar in character creation (`scripts/world/street_character.gd`). `anims/` walk, idle and run are also retargeted onto the NPC models in `assets/npcs/`. The `-dark` skins are recoloured copies. |
| `audio/` | Impact Sounds, Interface Sounds | Footsteps, buy/sell/error/done sounds (`scripts/audio/sfx.gd`) |
| `ui/` | Crosshair Pack, Input Prompts | HUD crosshair and the E key prompt |

Scale used in the slice: City Kits x8, Retro Urban x3, Car Kit x1.8, Furniture Kit x2.2,
Survival Kit x2.5, Food Kit x0.6, characters x0.48.
