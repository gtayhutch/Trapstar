"""Turn the raw downloads (Overture parquet + lidar .npz) into the compact map JSON the game loads.

Usage: python build_map.py area.json street_names.json <raw_dir> <out.json>

World frame: meters, origin at area.json "origin_lonlat", +x east, +z south (Godot's -Z is north), +y up.
Heights are relative to "base_elevation_m" (ground at the origin, NAVD88 meters).
"""
import sys, os, json, re, math, warnings
import numpy as np, pyarrow.parquet as pq, shapely, shapely.prepared, pyproj
from shapely.geometry import box, Polygon, MultiPolygon, LineString, MultiLineString
from rasterio import features
from rasterio.transform import from_origin
from shapely.strtree import STRtree
import enrich
import atomic

TERRAIN_CELL = 8.0   # meters between terrain samples
RASTER = 1.0         # meters, building id raster used to bin lidar points
ROAD_WIDTH = {"primary": 16, "secondary": 14, "tertiary": 12, "residential": 9, "unclassified": 8,
              "service": 5, "unknown": 7, "pedestrian": 4}
FLOOR_H = 3.2


def r1(v):
    return round(float(v), 1)


def main(area_path, names_path, raw, out_path):
    with open(area_path) as f:
        area = json.load(f)
    with open(names_path) as f:
        names = json.load(f)
    lon0, lat0 = area["origin_lonlat"]
    to_local = pyproj.Transformer.from_crs(
        4326, pyproj.CRS.from_proj4(f"+proj=tmerc +lat_0={lat0} +lon_0={lon0} +k=1 +x_0=0 +y_0=0 +ellps=WGS84 +units=m"),
        always_xy=True)

    def proj(g):  # lon/lat geometry -> local x east, z south
        return shapely.transform(g, lambda c: np.column_stack(_xz(*to_local.transform(c[:, 0], c[:, 1]))))

    def _xz(e, n):
        return np.asarray(e), -np.asarray(n)

    bx0, by0, bx1, by1 = area["play_bbox"]
    corners = [(bx0, by0), (bx1, by0), (bx1, by1), (bx0, by1)]
    play = proj(Polygon(corners))
    x0, z0, x1, z1 = play.bounds
    print("play area %.0f x %.0f m" % (x1 - x0, z1 - z0), file=sys.stderr)

    # ---------- lidar ----------
    L = np.load(f"{raw}/lidar.npz")
    e, n = to_local.transform(L["lon"], L["lat"])
    px, pz, py, cls, ret = e, -n, L["z"].astype(np.float64), L["cls"], L["ret"]
    m = (px >= x0 - 20) & (px <= x1 + 20) & (pz >= z0 - 20) & (pz <= z1 + 20)
    px, pz, py, cls, ret = px[m], pz[m], py[m], cls[m], ret[m]
    print(len(px), "lidar points in area", file=sys.stderr)

    # terrain: mean of ground (class 2) per cell, holes filled from neighbours
    W = int(math.ceil((x1 - x0) / TERRAIN_CELL)) + 1
    H = int(math.ceil((z1 - z0) / TERRAIN_CELL)) + 1
    g = cls == 2
    ix = np.clip(np.round((px[g] - x0) / TERRAIN_CELL).astype(int), 0, W - 1)
    iz = np.clip(np.round((pz[g] - z0) / TERRAIN_CELL).astype(int), 0, H - 1)
    s = np.bincount(iz * W + ix, py[g], W * H)
    c = np.bincount(iz * W + ix, None, W * H)
    grid = np.where(c > 0, s / np.maximum(c, 1), np.nan).reshape(H, W)
    if np.isnan(grid).all():
        sys.exit("lidar has no ground returns (class 2) in the area: can't build terrain")
    # Each pass fills cells next to known ones, so this ends in at most W + H passes.
    while np.isnan(grid).any():
        pad = np.pad(grid, 1, constant_values=np.nan)
        nb = np.stack([pad[:-2, 1:-1], pad[2:, 1:-1], pad[1:-1, :-2], pad[1:-1, 2:]])
        with np.errstate(invalid="ignore"), warnings.catch_warnings():
            warnings.simplefilter("ignore", RuntimeWarning)
            fill = np.nanmean(nb, axis=0)
        grid = np.where(np.isnan(grid), fill, grid)
    # light 3x3 smoothing to knock down lidar noise
    pad = np.pad(grid, 1, mode="edge")
    grid = sum(pad[i:i + H, j:j + W] for i in range(3) for j in range(3)) / 9.0
    oi, oj = int(round(-z0 / TERRAIN_CELL)), int(round(-x0 / TERRAIN_CELL))
    base = float(grid[oi, oj])
    grid -= base
    print("terrain %dx%d, range %.2f..%.2f m around base %.2f" % (W, H, grid.min(), grid.max(), base), file=sys.stderr)

    def ground_at(x, z):
        fx = np.clip((np.asarray(x) - x0) / TERRAIN_CELL, 0, W - 1.001)
        fz = np.clip((np.asarray(z) - z0) / TERRAIN_CELL, 0, H - 1.001)
        i, j = fz.astype(int), fx.astype(int)
        tx, tz = fx - j, fz - i
        return (grid[i, j] * (1 - tx) * (1 - tz) + grid[i, j + 1] * tx * (1 - tz)
                + grid[i + 1, j] * (1 - tx) * tz + grid[i + 1, j + 1] * tx * tz)

    # ---------- buildings ----------
    bt = pq.read_table(f"{raw}/buildings.parquet").to_pylist()
    polys, meta = [], []
    for b in bt:
        geom = proj(shapely.from_wkb(b["geometry"]))
        if not play.contains(geom.centroid):
            continue
        parts = list(geom.geoms) if isinstance(geom, MultiPolygon) else [geom]
        for p in parts:
            p = Polygon(p.exterior).simplify(0.4, preserve_topology=True)
            if not p.is_valid or p.area < 12:
                continue
            polys.append(p)
            meta.append(b)
    print(len(polys), "building footprints (Overture)", file=sys.stderr)
    report = {"overture": len(polys)}

    # ---------- second sources: Chicago footprints, lidar-only structures ----------
    # lidar heights are absolute; ground_at is relative to the base elevation
    lg = enrich.Grid(px, pz, py, cls, ret, (x0, z0, x1, z1), lambda x, z: ground_at(x, z) + base)
    chi, demolished = [], []
    if USE_CHICAGO and os.path.exists(f"{raw}/chicago_buildings.json"):
        with open(f"{raw}/chicago_buildings.json") as f:
            chi = enrich.chicago_polys(json.load(f), proj)
        added, demolished = enrich.missing_from_chicago(polys, chi, lg, play)
        for p, r in added:
            polys.append(p.simplify(0.4, preserve_topology=True))
            meta.append({"class": None, "height": None, "num_floors": r.get("stories") or None, "names": None,
                         "src": "chicago"})
        report.update(chicago=len(chi), chicago_added=len(added), chicago_demolished=len(demolished))
        print("chicago footprints %d: %d added (lidar confirms, not in Overture), %d gone by 2017"
              % (len(chi), len(added), len(demolished)), file=sys.stderr)
    known = polys + [p for p, _ in chi]
    structs = enrich.lidar_structures(lg, known, play)
    for kind, p, h in structs:
        polys.append(p)
        meta.append({"class": kind, "height": h, "num_floors": None, "names": None, "src": "lidar"})
    print("lidar-only candidates:", len(structs), file=sys.stderr)
    attrs = enrich.chicago_attrs(polys, chi) if chi else [{} for _ in polys]
    report["with_year_built"] = sum(1 for a in attrs if "y" in a)

    RW, RH = int((x1 - x0) / RASTER) + 1, int((z1 - z0) / RASTER) + 1
    # rasterio expects y up; we feed z directly and flip by using a top-left origin at z0 with positive step
    tf = from_origin(x0, z0, RASTER, -RASTER)
    ids = features.rasterize(((p, i + 1) for i, p in enumerate(polys)), out_shape=(RH, RW), transform=tf,
                             fill=0, dtype="int32", all_touched=False)
    bsel = (cls == 6) | ((cls == 1) & (ret == 1))
    ci = ((pz[bsel] - z0) / RASTER).astype(int)
    cj = ((px[bsel] - x0) / RASTER).astype(int)
    ok = (ci >= 0) & (ci < RH) & (cj >= 0) & (cj < RW)
    bid = ids[ci[ok], cj[ok]]
    bz = py[bsel][ok] - base
    keep = bid > 0
    bid, bz = bid[keep], bz[keep]
    order = np.argsort(bid, kind="stable")
    bid, bz = bid[order], bz[order]
    starts = np.searchsorted(bid, np.arange(1, len(polys) + 2))

    buildings = []
    stats = {"lidar": 0, "overture": 0, "floors": 0, "default": 0, "gable": 0}
    for i, p in enumerate(polys):
        b = meta[i]
        xs, zs = np.asarray(p.exterior.coords).T
        gbase = float(np.min(ground_at(xs, zs)))
        zz = bz[starts[i]:starts[i + 1]]
        roof, h, eave = "flat", None, None
        if len(zz) >= max(6, p.area * 0.15):
            top = float(np.percentile(zz, 95)) - gbase
            low = float(np.percentile(zz, 20)) - gbase
            if top > 2.5:
                h = top
                stats["lidar"] += 1
                # small houses with a big spread between eave and ridge read as pitched roofs
                if p.area < 260 and top - low > 1.6 and low > 2.2:
                    roof, eave = "gable", low
        if b["class"] in ("tank", "stack"):
            roof, eave = "flat", None
        if h is None and b["height"]:
            h, stats["overture"] = float(b["height"]), stats["overture"] + 1
        if h is None and b["num_floors"]:
            h, stats["floors"] = b["num_floors"] * FLOOR_H, stats["floors"] + 1
        if h is None:
            h, stats["default"] = 6.0, stats["default"] + 1
        if b.get("src") == "lidar":
            # lidar-only finds: parked trucks and buses come out under 5 m; 60 m+ is noise
            if h < 5.0 or h >= 59.0 or (b["class"] == "stack" and h < 15.0):
                continue
        h = min(max(h, 2.6), 60.0)
        kind = b["class"] or ("house" if p.area < 220 else "building" if p.area < 1200 else "industrial")
        rec = {"k": kind, "b": round(gbase, 2), "h": r1(h), "f": max(1, int(round((eave or h) / FLOOR_H)))}
        a = attrs[i]
        if a.get("st") and abs(a["st"] * FLOOR_H - (eave or h)) < FLOOR_H * 1.3:
            rec["f"] = a["st"]  # city record agrees with the lidar height, trust its floor count
        rec.update({k: v for k, v in a.items() if k != "st"})
        if b.get("src"):
            rec["src"] = b["src"]
        if roof == "gable":
            # gable roofs use the oriented bounding rectangle so the ridge is straight
            rect = p.minimum_rotated_rectangle
            rc = np.asarray(rect.exterior.coords)[:4]
            e1, e2 = np.linalg.norm(rc[1] - rc[0]), np.linalg.norm(rc[2] - rc[1])
            if e2 > e1:
                rc = np.roll(rc, -1, axis=0)  # rc[0]->rc[1] is now the long side (ridge direction)
            rec.update(roof="gable", eave=r1(eave), pts=[r1(v) for v in rc.ravel()])
            stats["gable"] += 1
        else:
            pp = shapely.geometry.polygon.orient(p, sign=1.0)
            rec["pts"] = [r1(v) for v in np.asarray(pp.exterior.coords)[:-1].ravel()]
        if b["names"] and b["names"].get("primary"):
            rec["name"] = b["names"]["primary"]
        rec["_poly"] = p
        buildings.append(rec)
    print("building heights:", stats, file=sys.stderr)
    for kk in ("tank", "stack", "structure"):
        report["lidar_" + kk] = sum(1 for r in buildings if r.get("src") == "lidar" and r["k"] == kk)

    # ---------- roads & rail ----------
    smap = names["streets"]

    def fake(name):
        if not name:
            return ""
        out = name
        for real, alt in smap.items():
            out = re.sub(rf"\b{re.escape(real)}\b", alt, out)
        out = re.sub(r"^(West|East|North|South) ", lambda mm: mm.group(1)[0] + " ", out)
        return out.replace(" Avenue", " Ave").replace(" Street", " St").replace(" Boulevard", " Blvd").replace(" Place", " Pl")

    roads, rails = [], []
    for sgm in pq.read_table(f"{raw}/segments.parquet").to_pylist():
        geom = proj(shapely.from_wkb(sgm["geometry"])).intersection(play)
        if geom.is_empty:
            continue
        lines = list(geom.geoms) if isinstance(geom, MultiLineString) else [geom] if isinstance(geom, LineString) else []
        nm = (sgm["names"] or {}).get("primary")
        for ln in lines:
            if ln.length < 1:
                continue
            pts = [r1(v) for v in np.asarray(ln.simplify(0.5).coords).ravel()]
            if sgm["subtype"] == "rail":
                if sgm["class"] != "subway":
                    rails.append({"pts": pts, "name": names["rail_default"]})
            elif sgm["class"] in ROAD_WIDTH:
                kind = "alley" if sgm["class"] == "service" and not nm else sgm["class"]
                if sgm["class"] == "service" and nm is None and ln.length < 25:
                    continue  # tiny driveways and parking aisles
                roads.append({"c": kind, "w": ROAD_WIDTH[sgm["class"]], "name": fake(nm), "pts": pts})
    print(len(roads), "roads", len(rails), "rails", file=sys.stderr)

    # ---------- land use ----------
    green = {"grass", "park", "pitch", "playground", "garden", "allotments", "track", "recreation_ground"}
    lot = {"brownfield", "railway", "industrial"}
    areas = []
    for lu in pq.read_table(f"{raw}/land_use.parquet").to_pylist():
        k = "green" if lu["class"] in green else "lot" if lu["class"] in lot else None
        if not k:
            continue
        geom = proj(shapely.from_wkb(lu["geometry"])).intersection(play)
        for p in (geom.geoms if hasattr(geom, "geoms") else [geom]):
            if isinstance(p, Polygon) and p.area > 50:
                p = shapely.geometry.polygon.orient(Polygon(p.exterior).simplify(0.8), 1.0)
                if p.is_valid and not p.is_empty:
                    areas.append({"k": k, "c": lu["class"], "pts": [r1(v) for v in np.asarray(p.exterior.coords)[:-1].ravel()]})
    for p, r in demolished:
        g = p.buffer(1.5, join_style=2).intersection(play)
        if isinstance(g, Polygon) and g.area > 30:
            g = shapely.geometry.polygon.orient(Polygon(g.exterior).simplify(0.5), 1.0)
            areas.append({"k": "lot", "c": "vacant", "pts": [r1(v) for v in np.asarray(g.exterior.coords)[:-1].ravel()]})
    print(len(areas), "areas", file=sys.stderr)

    # ---------- what each building is: businesses, schools, churches, garages ----------
    bpolys = [b["_poly"] for b in buildings]
    pts = []
    if USE_CHICAGO and os.path.exists(f"{raw}/chicago_licenses.json"):
        with open(f"{raw}/chicago_licenses.json") as f:
            licenses = json.load(f)
        for L_ in licenses:
            if L_.get("longitude") is None or L_.get("latitude") is None:
                continue
            x, z = _xz(*to_local.transform(L_["longitude"], L_["latitude"]))
            pts.append((float(x), float(z), enrich.biz_from_license(L_.get("license_description"), L_.get("business_activity"))))
    if os.path.exists(f"{raw}/places.parquet"):
        for pl in pq.read_table(f"{raw}/places.parquet").to_pylist():
            if (pl.get("confidence") or 0) < 0.5 or pl.get("operating_status") == "permanently_closed":
                continue
            g = shapely.from_wkb(pl["geometry"])
            x, z = _xz(*to_local.transform(g.x, g.y))
            pts.append((float(x), float(z), enrich.place_biz(pl)))
    for lu in pq.read_table(f"{raw}/land_use.parquet").to_pylist():
        if lu["subtype"] in ("education", "religious"):
            g = proj(shapely.from_wkb(lu["geometry"]))
            c = g.representative_point()
            pts.append((c.x, c.y, "school" if lu["subtype"] == "education" else "church"))
    biz = enrich.assign_businesses(bpolys, pts)
    for k, lst in biz.items():
        buildings[k]["biz"] = enrich.pick_biz(lst)
    for b in buildings:
        if b["k"] in ("school", "church") and "biz" not in b:
            b["biz"] = b["k"]
    report["businesses"] = sum(1 for b in buildings if "biz" in b)
    # detached garages: small, low, on an alley and set back from any street
    street_lines = [shapely.geometry.LineString(np.asarray(r["pts"]).reshape(-1, 2)) for r in roads if r["c"] != "alley"]
    alley_lines = [shapely.geometry.LineString(np.asarray(r["pts"]).reshape(-1, 2)) for r in roads if r["c"] == "alley"]
    st_tree, al_tree = STRtree(street_lines), STRtree(alley_lines)
    ng = 0
    for b in buildings:
        p = b["_poly"]
        if p.area > 90 or b["h"] > 6.0 or "biz" in b or b["k"] not in ("house", "building", "garage"):
            continue
        ka = al_tree.nearest(p.centroid)
        ks = st_tree.nearest(p.centroid)
        da = alley_lines[ka].distance(p) if ka is not None else 99
        ds = street_lines[ks].distance(p) - 7 if ks is not None else 99
        if da < 6.0 and ds > 12.0:
            b["k"] = "garage"
            ng += 1
    report["garages"] = ng
    for b in buildings:
        del b["_poly"]

    # ---------- trees from the lidar canopy ----------
    ind = []
    for lu in pq.read_table(f"{raw}/land_use.parquet").to_pylist():
        if lu["class"] in ("industrial", "railway", "brownfield"):
            g = proj(shapely.from_wkb(lu["geometry"]))
            ind += list(g.geoms) if hasattr(g, "geoms") else [g]
    # plant and yard areas: the lidar's "vegetation" there is mostly pipe racks and trailers
    for bb, p in zip(buildings, bpolys):
        if bb["k"] in ("industrial", "warehouse", "tank", "stack", "structure") or p.area > 2500:
            ind.append(p.buffer(20.0))
    ind = [g for g in ind if isinstance(g, Polygon)]
    tlist = enrich.trees(lg, bpolys, ind)
    # trunks can't stand in the roadway (crowns hanging over a street peak there)
    pave = shapely.unary_union([shapely.geometry.LineString(np.asarray(r["pts"]).reshape(-1, 2)).buffer(r["w"] * 0.5 + 0.6)
                                for r in roads if r["c"] != "pedestrian"])
    pave = shapely.prepared.prep(pave)
    tl = []
    for x, z, h, r in tlist:
        pt = shapely.geometry.Point(x, z)
        if play.contains(pt) and not pave.contains(pt):
            tl += [r1(x), r1(z), round(float(ground_at(x, z)), 2), r1(h), r1(r)]
    report["trees"] = len(tl) // 5
    print("report:", report, file=sys.stderr)

    out = {
        "meta": {
            "name": area["name"],
            "in_game_name": names["neighborhood"].get("Back of the Yards", ""),
            "origin_lonlat": area["origin_lonlat"],
            "origin_note": area.get("origin_note", ""),
            "base_elevation_m": round(base, 2),
            "frame": "meters; +x east, +z south, +y up",
            "bounds": [r1(x0), r1(z0), r1(x1), r1(z1)],
            "sources": "See docs/map_data.md. Contains data from OpenStreetMap contributors (ODbL) via Overture Maps; USGS 3DEP lidar (public domain).",
        },
        "terrain": {"x0": r1(x0), "z0": r1(z0), "cell": TERRAIN_CELL, "w": W, "h": H,
                    "y": [round(float(v), 2) for v in grid.ravel()]},
        "buildings": buildings,
        "roads": roads,
        "rails": rails,
        "areas": areas,
        "trees": {"stride": 5, "fields": "x,z,ground,height,crown_radius", "v": tl},
    }
    # The committed report only changes on a real build: pass --report.
    if WRITE_REPORT:
        atomic.write_json_pretty(report, os.path.join(os.path.dirname(os.path.abspath(__file__)), "last_report.json"))
    tmp = out_path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(out, f, separators=(",", ":"))
    atomic.replace(tmp, out_path)
    print("wrote", out_path, file=sys.stderr)


WRITE_REPORT = False
USE_CHICAGO = True

if __name__ == "__main__":
    import argparse
    ap = argparse.ArgumentParser(description="Build the game's map JSON from the fetched raw data.")
    ap.add_argument("area")
    ap.add_argument("names")
    ap.add_argument("raw")
    ap.add_argument("out")
    ap.add_argument("--report", action="store_true", help="also rewrite last_report.json")
    ap.add_argument("--without-chicago", action="store_true", help="ignore cached City of Chicago data")
    args = ap.parse_args()
    WRITE_REPORT = args.report
    USE_CHICAGO = not args.without_chicago
    main(args.area, args.names, args.raw, args.out)
