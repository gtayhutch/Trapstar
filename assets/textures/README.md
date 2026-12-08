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

## generated/

Procedural placeholders (dirt, wood planks, corrugated metal). Replace them with real textures
under the same names and the materials pick them up.
