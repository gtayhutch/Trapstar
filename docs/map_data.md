# Map data: Back of the Yards

The game world is a low poly rebuild of Back of the Yards, Chicago. The street grid, block
shapes, building footprints, building heights and ground elevation come from public data.
Street and place names in game are fictional stand-ins (see `tools/map_pipeline/street_names.json`).

## Area

First slice: roughly 43rd St to 51st St, Damen Ave to Racine Ave, plus the old stockyards
industrial edge north of 47th and east of Ashland. About 1.9 km x 1.9 km, 5,600 buildings.
Set in `tools/map_pipeline/area.json` (`play_bbox`, lon/lat).

World origin (0, 0, 0) is the center of 47th St and Ashland Ave. Units are meters,
+X east, -Z north, +Y up. Heights are relative to the ground at the origin
(181.2 m above sea level, NAVD88).

## Sources and licenses

| Data | Source | License | Used for |
| --- | --- | --- | --- |
| Lidar point cloud | USGS 3DEP, project `USGS_LPC_IL_4County_Cook_2017_LAS_2019`, Entwine Point Tiles on AWS Open Data (`s3://usgs-lidar-public`) | Public domain (US Government work) | Ground elevation (class 2), building heights and roof shape (class 6) |
| Streets, rail lines | Overture Maps Foundation release `2026-11-18.0`, transportation theme (derived from OpenStreetMap) | ODbL 1.0 | Street, alley and rail centerlines, street names |
| Building footprints | Overture Maps `2026-11-18.0`, buildings theme (OpenStreetMap, Microsoft ML Buildings, USGS lidar) | ODbL 1.0 | Footprint outlines, fallback heights |
| Land use | Overture Maps `2026-11-18.0`, base theme (OpenStreetMap) | ODbL 1.0 | Parks, fields, vacant and industrial lots |
| Places | Overture Maps `2026-11-18.0`, places theme | CDLA Permissive 2.0 | Business type per storefront (names not used) |
| City building footprints | City of Chicago Data Portal, Building Footprints (`syp8-uezg`) | City of Chicago open data terms (free use) | Missing buildings, year built, stories, units, condition, demolished lots |
| Business licenses | City of Chicago Data Portal, Business Licenses, Current Active (`uupf-x98q`) | City of Chicago open data terms (free use) | Business type per storefront (names not kept) |

### Attribution required

The game's credits screen and any store page must include:

> Map data © OpenStreetMap contributors, available under the Open Database License (ODbL), via Overture Maps Foundation.
> Elevation and building heights derived from USGS 3D Elevation Program lidar.
> Building and business data from the City of Chicago Data Portal. Places data from Overture Maps Foundation.

### ODbL notes

- The game itself is a "Produced Work": it only needs the attribution above.
- `data/map/back_of_the_yards.json` is a "Derived Database" of OSM data. If that file is
  ever shared publicly on its own (for example a public repo or a mod kit), it must be
  offered under the ODbL. Shipping it inside the game build is fine.

### Not used

- Google Photorealistic 3D Tiles: their terms do not allow use in games.
- Raw lidar meshes: everything is rebuilt as simple low poly shapes.
- Newer lidar: as of December 2026 the USGS 2017 Cook County survey is still the newest
  public lidar over this area (the 2024 and 2025 Illinois projects are downstate).

## Rebuilding

Raw downloads are about 560 MB and are not committed. To rebuild the map JSON:

```
pip install -r tools/map_pipeline/requirements.txt
python tools/map_pipeline/build_all.py
```

This downloads into `tools/map_pipeline/raw/` (git ignored) and writes
`data/map/back_of_the_yards.json` (about 1 MB, committed). Use `--refetch` to download again.
Downloads are written atomically, so an interrupted run never leaves a half file that a
later run would skip. If the City of Chicago portal is down the build stops; pass
`--without-chicago` to build without that data. `build_all.py` also refreshes
`tools/map_pipeline/last_report.json`; running `build_map.py` by hand only does with `--report`.

The texture and sky tools need `pip install -r tools/requirements.txt` (numpy, Pillow).

## How it is built

1. `fetch_overture.py` reads only the Overture Parquet row groups that overlap the area
   (HTTP range reads, no account needed).
2. `fetch_lidar.py` walks the lidar EPT octree to depth 10 (about 10 points per m²) inside
   the area.
3. `build_map.py`
   - Terrain: mean ground return per 8 m cell, holes filled, lightly smoothed.
   - Buildings: footprints simplified to 0.4 m. Height is the 95th percentile of lidar
     returns inside the footprint above the lowest ground at its corners. Small buildings
     with a large spread between low and high returns get a gable roof on their oriented
     bounding rectangle. Fallbacks: Overture height, then floors x 3.2 m, then 6 m.
   - Streets: widths by class (arterial 14 m, local 9 m, alleys 5 m), 3 m sidewalks.
4. `scripts/world/map_builder.gd` turns the JSON into merged meshes per 200 m chunk with
   static collision, at load time (about 0.6 s) and in the editor.

## Second-source check (December 2026)

The Overture footprints were checked against the City of Chicago footprints and the 2017
lidar (`tools/map_pipeline/enrich.py`, numbers in `tools/map_pipeline/last_report.json`):

- Overture and the lidar agree on about 90% of built area. Most of the rest is a 1 m
  registration offset at building edges.
- 61 city outlines were missing from Overture and still have a lidar roof: they are added.
- 379 city outlines (mostly 1998 aerials) have no lidar roof in 2017. Those houses were
  demolished; they become vacant lots (`areas` with `c: "vacant"`). This matches satellite
  imagery: the gaps south of 47th are real vacant lots, side yards and gardens, and the
  strip along 49th St is the overgrown old rail embankment.
- Roofs in the lidar with no outline in either source are mostly parked trucks, buses and
  trailers (dropped: under 5 m) plus real tanks, silos and plant structures in the old
  stockyards (added as `k: "tank"` and `k: "structure"`).
- Trees: tops of the lidar canopy, at least ~5 m apart (`trees` in the JSON: x, z, ground,
  height, crown radius). On industrial land the lidar also calls pipe racks and trailers
  vegetation, so crowns there must be tall, wide and domed.

Extra per-building fields: `y` year built, `u` units, `c` condition (S sound, m minor
repair, M major repair, U uninhabitable), `v` vacant, `biz` business type, `src` (chicago
or lidar when not from Overture). Small low buildings on an alley and set back from the
street are `k: "garage"`.

`fetch_chicago.py` downloads the city data. The portal, OSM and the satellite tile servers
are blocked from the cloud build machines, so on 2026-12-08 the city data was fetched
through a desktop browser into `raw/`.

## Guesses to revisit

- Area bounds and the fictional names ("Back of the Pens", Ashford Ave, and so on).
- Building use (`k`): only about 2% of buildings have a real class; the rest are
  guessed from footprint size (house, building, industrial).
- Gable roof detection thresholds and street widths.

## Facades

Near the player, buildings are dressed with modular wall pieces from the Quaternius Downtown
City MegaKit (Source version). `scripts/world/facade_streamer.gd` splits the map into 96 m
cells and builds facades for every cell within 170 m of the camera (two cells per frame,
about 6 ms each), freeing cells past 200 m. `scripts/world/facade_builder.gd` does the
dressing:

- Every footprint edge is split into 2 m or 4 m wall modules per 3 m floor, stretched so a
  whole number fits. Windows line up in columns.
- The edge facing the nearest street gets the door. Buildings fronting 47th, Ashland or
  another arterial get storefronts and awnings.
- Styles: red brick, worn brick, cream brick, greystone (flat roofs only), store,
  industrial and alley garage. The city's year built picks the era look (worn cottages from
  the stockyards boom, brick two-flats and greystones, cream brick after 1955); vacant or
  failing buildings get the worn look; businesses get a storefront and a sign for their
  type even on side streets (`FacadeBuilder.BIZ_SIGNS`, signs not drawn yet are skipped).
  Garages put garage doors on the side facing the alley. Flat roofs get rooftop units and
  the odd water tank, cottages get chimneys. Red brick and greystone fronts can get a
  bay window; some flat-roofed buildings of 3+ floors get a fire escape on a side wall.
- Pieces are drawn as one MultiMesh per piece per cell. Only fire escapes, bays and awnings
  cast shadows; the plain massing behind the walls casts the building shadow.

The plain massings stay everywhere, pulled 0.3 m in behind the facade walls, so the far view
and collision don't change when cells stream. Turn `facades` off on the Map node to see the
plain blockout. Facades are not built in the editor.

Materials come from the kit's Godot project (grime shader, fake window interiors). The fake
interior shader was converted from a visual shader to text so every window instance picks
its own room (`M_FakeInterior.gdshader`).

## Streets

With `street_kit` on (the default), `scripts/world/street_dresser.gd` dresses the roads with
the same Quaternius kit. The kit's straight street tiles don't fit real, angled streets, so
the road and sidewalk surfaces are ribbons along the road polylines using the kit's
materials, and only small pieces are placed as meshes:

- Asphalt roads (`MI_Asphalt`), concrete sidewalks under the curb pieces, and darker
  concrete for alleys and pedestrian paths. Texture tiles are about 6 m.
- Raised sidewalk slabs with curbs (`Sidewalk_Straight_3m`, with some cracked variants) on
  both sides of every street, skipped where they would cross another road.
- Double yellow center lines on arterials, broken lane lines on wide roads, crosswalks before
  intersections, a storm drain at the curb every so often and a manhole cover down the middle.
- Rounded curb corners (`Sidewalk_Corner_Round_3m`) where two streets meet at a near right
  angle; the straight slabs are trimmed to end where the corner starts.
- Stop signs on residential and other side streets wherever they meet another street, on the
  right-hand corner facing incoming traffic (all-way stops between side streets). Arterials
  get none. The kit has no traffic signs, so the sign is built in code from a post, an
  octagon plate and `assets/street/stop_sign.png`.
- Pieces are drawn as one MultiMesh per piece per 200 m chunk and fade out with distance
  (sidewalks about 220 m, decals 200 m, drains and manholes 90 m). None cast shadows.

Building it all takes about half a second at load. Turn `street_kit` off on the Map node to go
back to the plain colored road ribbons. Only the surfaces are built in the editor.
