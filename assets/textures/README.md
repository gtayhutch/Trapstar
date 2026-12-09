# Textures

Surface textures for 3D materials. Every material uses the same three-map PBR set:

| File | Contents | Colour space |
|---|---|---|
| `<Name>_BaseColor.png` | Colour only, no baked shadows or highlights | sRGB |
| `<Name>_Normal.png` | Normal map, OpenGL style (green = up) | linear |
| `<Name>_ORM.png` | R = ambient occlusion, G = roughness, B = metallic | linear |

Rules:
- Square, power of two. 1024 x 1024 by default, 2048 x 2048 for large ground surfaces.
- Surfaces (walls, floors, ground) must tile seamlessly.
- Import as VRAM compressed with mipmaps on. Normal maps use the normal map compression mode
  (RGTC), everything else has it off. `M_BaseMaterial.gdshader` rebuilds normal Z itself.
- Materials in `assets/materials/` use world triplanar UVs, so `uv1_scale` is 1 / (metres per tile).

## chicago/

Chicago surfaces and decals made from the originals in the local `art_source/textures` folder
(not in the repo). Stored as lossy WebP, since Godot recompresses them on import anyway.

- `surfaces/`: `<Name>_BaseColor`, `_Normal` and `_ORM`. Normal and ORM maps are generated from
  the colour image. Ground sets (asphalt, sidewalk, alley, vacant lot, grass) are 2048, the rest 1024.
- `decals/`: signs, graffiti, posters, fences and grates, cropped to their alpha.

Where they are used:
- Quaternius facade bricks: MI_RedBrick = CommonBrick, MI_RedBrick_Pale = CommonBrickHistoric,
  MI_WornBrick = BurgundyBrick, MI_WhiteBrick = Greystone. Roads use Asphalt, sidewalks Sidewalk,
  alleys AlleyGround (`M_BaseMaterial` has a `uv_scale` for these).
- Map ground (`assets/materials/map_ground.gdshader`): yards and parks GrassDirt with Parkway
  dirt patches, open lots VacantLot, vacant and brownfield lots VacantWeeds, industrial yards
  TruckLot, rail beds Gravel. The mesh's vertex alpha picks which.
- Roofs (`FacadeStreamer.ROOF_TEX`): flat roofs TarRoof, gable roofs ShingleRoof, rooftop units
  HvacMetal, tall silos SiloConcrete. Storage tank models use TankSteel.
- Shop signs by business type (`FacadeBuilder.BIZ_SIGNS`); garages get GarageDoor or
  GarageDoorDouble; vacant buildings BoardedWindow and RollingShutter (shutters also on some
  open shops); some houses WindowBarsScroll on ground-floor windows; MuralFolk on the odd side
  wall. Fences: FenceChainLinkTile around vacant lots (MapBuilder), FenceIronSpearTile along
  front yards (FacadeStreamer).
- Storefronts get one shop sign per street front; side walls sometimes get graffiti or a poster
  (`FacadeBuilder.STORE_SIGNS`, `WALL_DECALS`).
- Slice materials in `assets/materials/`.

Not used yet: siding, roll siding, Insulbrick, pressed metal cornice, concrete block, ghost sign
brick, porch boards and timber, brick pavers, crosswalk asphalt, wood paneling, ceiling tile,
plaster, checkered linoleum, and the glass block, older fence and window bar, manhole, storm
drain, oil stain, puddle, alley number, no parking and bus stop decals.

## ../models/neighborhood/

Props made from the originals in `art_source/models`, baked to one vertex-coloured mesh each
(vertex alpha 1 marks leaves). TreeMaple and TreeElm are no longer planted (their solid
crowns read as blobs; see trees/ below). Stoop goes at house front doors, BackPorch on the rear wall of three-storey
flat-roof houses, WaterTank on some commercial roofs, StorageTank over low storage tanks
(`FacadeBuilder`, `FacadeStreamer`); ChainLinkGate in vacant-lot fences (`MapBuilder`).

## trees/

Garrison's tree art, packed by `tools/trees/process_tree_art.py` (kept outside the repo) from
`art_source/textures/trees` and `art_source/textures/ground_and_streets`:
- `leaf_atlas.webp`: 4x4 cells of 1024 px with alpha, in `TreeGen.Cell` order (honey locust,
  locust b, silver maple, silver b, Norway maple, Norway b, elm, elm b, linden, Callery pear,
  ash, tree of heaven, cottonwood, fallen leaves, lot weeds, privet). Each sprig's stem is at
  the bottom centre of its cell. Colour is bled under the cut-outs so mipmaps don't fringe.
- `bark_albedo.webp` / `bark_normal.webp`: Texture2DArray strips (5 vertical slices, in
  `TreeGen.Bark` order: furrowed grey, shaggy maple, smooth young, deep cottonwood, city
  grime). Normals are generated from luminance.
- `tree_pit_dirt.webp`: soil in the sidewalk tree pits.

Not used yet: privet (for yard hedges) and the root-crack sidewalk decal.

## ../models/trees/

Garrison's stump, dead ash, tree pit grate and hoop guard. Textures re-encoded to JPEG
(1024 px, 2048 for the dead ash) to keep the repo small; the import embeds them as Basis.
`TreePlanter` places them with the trees.
