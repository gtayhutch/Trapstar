"""Second-source checks and extra detail for the map, used by build_map.py.

Sources compared (see docs/map_data.md):
  - Overture buildings (OpenStreetMap + Microsoft ML footprints), the base layer.
  - City of Chicago building footprints (1998 aerials, kept up by the city): stories, year built,
    units, condition. Outlines missing from Overture are added only when the 2017 lidar still
    shows a roof there; outlines with no lidar roof were demolished and become vacant lots.
  - USGS 2017 lidar: roofs with no footprint in either source (tanks, sheds, plant structures),
    and the tree canopy.
  - City of Chicago business licenses + Overture places: what each storefront sells.

Everything works in the map's local frame (meters, +x east, +z south).
"""
import math
import numpy as np
import shapely
from shapely.geometry import Polygon, MultiPolygon, Point
from shapely.strtree import STRtree
import scipy.ndimage as ndi
from rasterio import features
from rasterio.transform import from_origin

CELL = 1.0


class Grid:
    """1 m rasters of the lidar: roof cells, top height and tree canopy height above ground."""

    def __init__(self, px, pz, py, cls, ret, bounds, ground_at):
        x0, z0, x1, z1 = bounds
        self.x0, self.z0 = x0, z0
        self.W, self.H = int((x1 - x0) / CELL) + 1, int((z1 - z0) / CELL) + 1
        self.tf = from_origin(x0, z0, CELL, -CELL)
        ci = ((pz - z0) / CELL).astype(int)
        cj = ((px - x0) / CELL).astype(int)
        ok = (ci >= 0) & (ci < self.H) & (cj >= 0) & (cj < self.W) & (cls != 7) & (cls != 18)
        idx = ci[ok] * self.W + cj[ok]
        hag = (py[ok] - ground_at(px[ok], pz[ok])).astype(np.float32)
        c, r = cls[ok], ret[ok]
        n = self.W * self.H
        self.bld_n = np.bincount(idx[c == 6], None, n).reshape(self.H, self.W)
        top = np.full(n, -50.0, np.float32)
        np.maximum.at(top, idx[r == 1], hag[r == 1])
        self.top = top.reshape(self.H, self.W)
        veg = (c == 3) | (c == 4) | (c == 5)
        vt = np.full(n, 0.0, np.float32)
        np.maximum.at(vt, idx[veg], hag[veg])
        self.veg = vt.reshape(self.H, self.W)
        roof = (self.bld_n >= 2) & (self.top > 2.5)
        self.roof = ndi.binary_closing(roof, iterations=1)

    def rasterize(self, polys):
        if not polys:
            return np.zeros((self.H, self.W), bool)
        return features.rasterize(((p, 1) for p in polys), out_shape=(self.H, self.W), transform=self.tf,
                                  fill=0, dtype="uint8") > 0

    def cell_xz(self, i, j):
        return self.x0 + (j + 0.5) * CELL, self.z0 + (i + 0.5) * CELL

    def roof_fraction(self, poly):
        m = features.rasterize([(poly, 1)], out_shape=(self.H, self.W), transform=self.tf, fill=0,
                               dtype="uint8") > 0
        n = int(m.sum())
        return (float(self.roof[m].sum()) / n if n else 0.0), (self.top[m] if n else np.zeros(0))


# ------------------------------------------------------------------ Chicago footprints

def chicago_polys(rows, proj):
    out = []
    for r in rows:
        if not r.get("the_geom"):
            continue  # a footprint row with no outline
        g = proj(shapely.geometry.shape(r["the_geom"]))
        for p in (g.geoms if isinstance(g, MultiPolygon) else [g]):
            p = Polygon(p.exterior)
            if p.is_valid and p.area > 4:
                out.append((p, r))
    return out


def missing_from_chicago(base_polys, chi, grid, play):
    """Chicago outlines with no Overture footprint that the lidar still shows a roof on."""
    tree = STRtree(base_polys)
    added, demolished = [], []
    for p, r in chi:
        if not play.contains(p.centroid):
            continue
        cover = 0.0
        for k in tree.query(p):
            cover += p.intersection(base_polys[k]).area
        if cover > 0.3 * p.area:
            continue
        frac, tops = grid.roof_fraction(p)
        if frac >= 0.45 and len(tops) and np.percentile(tops, 90) > 2.5:
            added.append((p, r))
        elif frac < 0.1:
            demolished.append((p, r))
    return added, demolished


# ------------------------------------------------------------------ lidar-only structures

def lidar_structures(grid, known_polys, play):
    """Roofs in the lidar with no footprint in either source.

    Returns (kind, polygon, height). "tank" is a round top (storage tank, silo), "stack" a
    tall thin one (chimney, steeple), "structure" anything else (sheds, plant buildings).
    Anything under 5 m tall is dropped: in this area those are parked trucks, buses and
    trailers, which the lidar classifies as roof or vegetation."""
    known = grid.rasterize([p.buffer(1.5) for p in known_polys])
    m = grid.roof & ~known
    m = ndi.binary_opening(m, iterations=1)
    lab, n = ndi.label(m)
    out = []

    def poly_of(mask, sl):
        shapes = [shapely.geometry.shape(g) for g, v in features.shapes(mask.astype("uint8"), mask=mask,
                  transform=from_origin(grid.x0 + sl[1].start * CELL, grid.z0 + sl[0].start * CELL, CELL, -CELL))]
        return Polygon(max(shapes, key=lambda s: s.area).exterior) if shapes else None

    for sl_i, sl in enumerate(ndi.find_objects(lab)):
        if sl is None:
            continue
        comp = lab[sl] == sl_i + 1
        if comp.sum() < 30:
            continue
        top = np.where(comp, grid.top[sl], -50.0)
        # round tops: each local high point grown down 1.2 m; keep the disc-shaped ones
        rest = comp.copy()
        peaks = (top == ndi.maximum_filter(top, size=5)) & comp & (top > 5.0)
        for i, j in sorted(zip(*np.nonzero(peaks)), key=lambda ij: -top[ij]):
            if not rest[i, j]:
                continue
            reg, _ = ndi.label((top >= top[i, j] - 1.2) & rest)
            disc = reg == reg[i, j]
            area = int(disc.sum())
            if area < 12 or area > 900:
                continue
            p = poly_of(disc, sl)
            if p is None:
                continue
            circ = 4 * math.pi * p.area / max(p.length, 1e-6) ** 2
            if circ < 0.55:
                continue
            h = float(top[i, j])
            r = math.sqrt(area / math.pi)
            c = p.centroid
            if not play.contains(c):
                continue
            kind = "stack" if (h > 18.0 and r < 3.5) else "tank"
            if kind == "tank" and area < 40:
                continue
            out.append((kind, c.buffer(r, quad_segs=4 if r > 2 else 2), min(h, 70.0)))
            rest &= ~ndi.binary_dilation(disc, iterations=1)
        rest = ndi.binary_opening(rest, iterations=1)
        lab2, n2 = ndi.label(rest)
        for k2, sl2 in enumerate(ndi.find_objects(lab2)):
            sub = np.zeros_like(rest)
            sub[sl2] = lab2[sl2] == k2 + 1
            area = int(sub.sum())
            if area < 30:
                continue
            h = float(np.percentile(grid.top[sl][sub], 90))
            if h < 5.0:
                continue
            p = poly_of(sub, sl)
            if p is None or not play.contains(p.centroid):
                continue
            rect = p.minimum_rotated_rectangle
            simp = rect if rect.area < p.area * 1.3 else p.simplify(1.0, preserve_topology=True)
            if simp.is_valid and simp.area > 25:
                out.append(("structure", simp, h))
    return out


# ------------------------------------------------------------------ attributes

COND = {"SOUND": "S", "NEEDS MINOR REPAIR": "m", "NEEDS MAJOR REPAIR": "M", "UNINHABITABLE": "U"}


def chicago_attrs(polys, chi):
    """Year built, stories, units and condition from the Chicago outline that best overlaps."""
    cp = [p for p, _ in chi]
    tree = STRtree(cp)
    out = []
    for p in polys:
        best, ba, barea = None, 0.0, 1.0
        for k in tree.query(p):
            a = p.intersection(cp[k]).area
            if a > ba:
                best, ba, barea = chi[k][1], a, cp[k].area
        if best is None or ba < 0.4 * min(p.area, barea):
            out.append({})
            continue
        rec = {}
        if best.get("year_built"):
            rec["y"] = int(best["year_built"])
        if best.get("stories"):
            rec["st"] = int(best["stories"])
        if best.get("no_of_unit"):
            rec["u"] = int(best["no_of_unit"])
        c = COND.get(best.get("bldg_condi", ""), "")
        if c:
            rec["c"] = c
        if best.get("vacancy_st") in ("V", "B"):
            rec["v"] = 1
        out.append(rec)
    return out


# ------------------------------------------------------------------ businesses

# Game storefront categories. Order is priority when a building has several businesses.
BIZ_ORDER = ["church", "school", "bar", "liquor", "taqueria", "bakery", "grocery", "carniceria",
             "currency", "pawn", "phones", "barber", "salon", "laundromat", "clothing", "hardware",
             "pharmacy", "clinic", "dollar", "tires", "auto", "gas", "office", "community",
             "wholesale", "factory", "storage"]


def biz_from_license(desc, act):
    d, a = (desc or "").lower(), (act or "").lower()
    if "tavern" in d or "consumption on premises" in d:
        return "bar"
    if "package goods" in d:
        return "liquor"
    if "filling station" in d or "fuel filling" in a:
        return "gas"
    if "pawn" in d:
        return "pawn"
    if "secondhand" in d:
        return "pawn"
    if "motor vehicle" in d or "vehicle" in a or "tire" in a:
        return "tires" if "tire" in a else "auto"
    if "wholesale" in d or "manufactur" in d or "manufactur" in a:
        return "wholesale" if "wholesale" in d else "factory"
    if "children's services" in d:
        return "community"
    if "barber" in a:
        return "barber"
    if "beauty" in a or "nail" in a or "hair" in a:
        return "salon"
    if "laundr" in a:
        return "laundromat"
    if "tobacco" in d:
        return "grocery"
    if "retail food" in d:
        if "prepared food" in a or "restaurant" in a or "consumption" in a:
            return "taqueria"
        if "perishable" in a:
            return "grocery"
        return "grocery"
    if "peddler" in d or "mobile food" in d or "special event" in d or "raffle" in d or "shared kitchen" in d:
        return None
    if "general merchandise" in a:
        return "dollar"
    if "limited business" in d or "regulated business" in d:
        if "cell" in a or "phone" in a or "electronic" in a:
            return "phones"
        if "apparel" in a or "clothing" in a:
            return "clothing"
        if "office" in a or "professional" in a or "tax" in a:
            return "office"
        return "dollar"
    return None


PLACE_MAP = {
    "restaurant": "taqueria", "casual_eatery": "taqueria", "fast_food_restaurant": "taqueria",
    "coffee_shop": "bakery", "smoothie_juice_bar": "bakery", "bakery": "bakery",
    "bar": "bar", "brewery": "factory", "liquor_store": "liquor",
    "food_and_beverage_store": "grocery", "convenience_store": "grocery", "grocery_store": "grocery",
    "butcher_shop": "carniceria", "meat_shop": "carniceria",
    "discount_store": "dollar", "department_store": "dollar", "shopping": "dollar",
    "fashion_and_apparel_store": "clothing", "second_hand_store": "pawn", "pawn_shop": "pawn",
    "financial_service": "currency", "bank_or_credit_union": "currency", "check_cashing_service": "currency",
    "electronics_store": "phones", "mobile_phone_store": "phones",
    "personal_or_beauty_service": "salon", "barber_shop": "barber", "hair_salon": "salon", "nail_salon": "salon",
    "laundry_service": "laundromat",
    "hardware_home_and_garden_store": "hardware", "home_service": "hardware",
    "pharmacy_and_drug_store": "pharmacy", "health_care": "clinic", "dental_clinic": "clinic",
    "primary_care_or_general_clinic": "clinic", "pediatric_clinic": "clinic", "outpatient_care_facility": "clinic",
    "automotive_service": "auto", "vehicle_parts_store": "auto", "vehicle_dealer": "auto", "gas_station": "gas",
    "christian_place_of_worship": "church", "religious_organization": "church",
    "elementary_school": "school", "high_school": "school", "specialty_school": "school", "place_of_learning": "school",
    "social_or_community_service": "community", "civic_organization": "community", "library": "community",
    "cultural_center": "community", "family_service": "community",
    "professional_service": "office", "attorney_or_law_firm": "office", "real_estate_service": "office",
    "corporate_or_business_office": "office", "legal_service": "office",
    "wholesaler": "wholesale", "supplier_or_distributor": "wholesale", "manufacturer": "factory",
    "b2b_transportation_and_storage_service": "storage", "storage_facility": "storage",
    "shipping_or_delivery_service": "storage",
}


def place_biz(p):
    cats = [p.get("basic_category")] + ((p.get("taxonomy") or {}).get("hierarchy") or [])[::-1]
    for c in cats:
        if c in PLACE_MAP:
            return PLACE_MAP[c]
    return None


def assign_businesses(polys, points):
    """points: [(x, z, biz)]. Each goes to the building it falls in, else the nearest within 12 m.
    Returns {building index: [biz, ...]}."""
    tree = STRtree(polys)
    out = {}
    for x, z, biz in points:
        if not biz:
            continue
        pt = Point(x, z)
        hit = [k for k in tree.query(pt, predicate="intersects")]
        if not hit:
            k = tree.nearest(pt)
            if k is None or polys[k].distance(pt) > 12.0:
                continue
            hit = [k]
        k = max(hit, key=lambda i: polys[i].area)
        out.setdefault(int(k), []).append(biz)
    return out


def pick_biz(lst):
    return min(lst, key=lambda b: BIZ_ORDER.index(b) if b in BIZ_ORDER else 99)


# ------------------------------------------------------------------ trees

def trees(grid, building_polys, industrial_polys=(), min_h=4.0):
    """Tree tops from the canopy height model: local maxima at least ~5 m apart.

    The lidar also calls pipe racks, parked trailers and plant equipment "vegetation", so a
    crown has to be round (no narrow side) and, on industrial land, tall and wide."""
    blocked = grid.rasterize([p.buffer(1.0) for p in building_polys])
    ind = grid.rasterize(list(industrial_polys))
    chm = np.where(blocked, 0.0, grid.veg)
    chm = ndi.gaussian_filter(chm, 1.0)
    peaks = (chm == ndi.maximum_filter(chm, size=9)) & (chm >= min_h)
    ii, jj = np.nonzero(peaks)
    out = []
    for i, j in zip(ii, jj):
        h = float(chm[i, j])
        # crown radius: how far the canopy stays above half the tree height, in 4 directions
        rs = []
        for di, dj in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            r = 0
            while r < 8:
                a, b = i + di * (r + 1), j + dj * (r + 1)
                if not (0 <= a < grid.H and 0 <= b < grid.W) or grid.veg[a, b] < h * 0.5:
                    break
                r += 1
            rs.append(r)
        if ind[i, j]:
            if min(rs[0] + rs[1], rs[2] + rs[3]) < 2:
                continue  # a line (pipe, wire, trailer edge), not a crown
            if h < 8.0 or min(rs) < 3:
                continue
            # crowns are domed; pipe racks and tank roofs are flat right up to their edge
            rim = [grid.veg[i + di * max(1, rr - 1), j + dj * max(1, rr - 1)]
                   for (di, dj), rr in zip(((1, 0), (-1, 0), (0, 1), (0, -1)), rs)]
            if h - float(np.mean(rim)) < 2.0:
                continue
        rad = float(np.clip(np.mean(rs) + 1.0, 1.5, 7.5))
        x, z = grid.cell_xz(i, j)
        out.append((x, z, min(h + 0.6, 28.0), rad))
    return out
