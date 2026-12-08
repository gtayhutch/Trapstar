# UI art

Game UI pictures, looked up by short path with `UiIcons.tex("map/lm_home")`
(ui/common/ui_icons.gd). Anything missing falls back to the drawn placeholder.
Menu art (splash/menu logos, menu background) is loaded by `UiArt`.

Sources are full-size PNGs kept outside the repo in `art_source/ui/<group>/`.
They are resized and saved as WebP (flat art lossless, photos quality 90).
All of these import with mipmaps on; draw them with
`TEXTURE_FILTER_LINEAR_WITH_MIPMAPS` (the project default filter is nearest).

| Folder | Files | Stored size | Notes |
|---|---|---|---|
| hud | need_health, need_food, need_hydration, need_sleep, clock, crosshair, keycap | 128 | White silhouettes, tint in code. keycap is blank: print the key on it. |
| hud | cash | 128 | Full colour |
| hud | bar_frame | 512x64 | 9-slice, margin ~14 |
| hud | toast_panel | 384x64 | 9-slice, margin 16 |
| inventory | slot, slot_hover, slot_selected | 256 | Stretched over the slot |
| inventory | pockets_panel | 1536x768 | 9-slice, margin 90 |
| items | `<item id>` | 256 | Full colour. ItemIcon picks up `items/<id>` automatically. |
| map | player_arrow (points up), objective, waypoint, customer, north, lm_* | 128 | White silhouettes, tint in code. Kinds in UiIcons.LANDMARKS. |
| map | minimap_ring | 512 | Ring, transparent inside |
| map | map_paper | 1024 | Dark map background |
| menu | loading_1..3 | 2560x1440 | Random loading screen picture (SceneRouter) |
| menu | button, panel | 256x64, 256 | 9-slice frames, margin 16-20 (not used yet) |
| menu | cursor | 40 | Custom mouse cursor (project setting) |
| phone | app_<id> | 256 | Corners pre-rounded |
| phone | contact_<id> | 256 | Pre-cut to a circle; contact_unknown for no id |
| phone | wallpaper_1..4 | 720x1440 | Phone.wallpaper index + 1 |
| phone | phone_body | 645x1290 | Drawn over the screen; screen area is transparent |
