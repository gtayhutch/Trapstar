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
- Map ground (`assets/materials/map_ground.gdshader`): yards and parks GrassDirt, lots VacantLot,
  rail beds Gravel. The mesh's vertex alpha picks which.
- Storefronts get one shop sign per street front; side walls sometimes get graffiti or a poster
  (`FacadeBuilder.STORE_SIGNS`, `WALL_DECALS`).
- Slice materials in `assets/materials/`.

Not used yet: siding, roll siding, concrete block, ghost sign brick, porch boards and timber, tar
roof, brick pavers, crosswalk asphalt, wood paneling, ceiling tile, plaster, checkered linoleum,
and the glass block, fence, window bar, manhole, storm drain, oil stain, puddle, alley number,
no parking and bus stop decals.
