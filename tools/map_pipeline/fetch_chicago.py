"""Fetch City of Chicago open data for the map area (Socrata API, no key needed).

    python fetch_chicago.py area.json raw/

Writes:
  raw/chicago_buildings.json  Building Footprints (syp8-uezg): outline, stories, year built,
                              units, condition, vacancy. Outlines are mostly from 1998 aerials,
                              so build_map.py only trusts one when the 2017 lidar agrees.
  raw/chicago_licenses.json   Business Licenses, Current Active (uupf-x98q): license type and
                              point location. Business names are not kept.
"""
import sys, json, requests
import atomic

PORTAL = "https://data.cityofchicago.org/resource"
KEEP_B = ["bldg_id", "stories", "no_stories", "year_built", "no_of_unit", "bldg_condi", "vacancy_st",
          "bldg_statu", "the_geom"]


def get(dataset, where):
    out, off = [], 0
    while True:
        r = requests.get(f"{PORTAL}/{dataset}.json", params={"$where": where, "$order": ":id", "$limit": 5000, "$offset": off},
                         timeout=120)
        r.raise_for_status()
        rows = r.json()
        out += rows
        if len(rows) < 5000:
            return out
        off += 5000


def num(v):
    try:
        return int(float(v))
    except (TypeError, ValueError):
        return 0


if __name__ == "__main__":
    with open(sys.argv[1]) as f:
        cfg = json.load(f)
    raw = sys.argv[2]
    x0, y0, x1, y1 = cfg["fetch_bbox"]
    rows = get("syp8-uezg", f"within_box(the_geom,{y1},{x0},{y0},{x1})")
    b = []
    for r in rows:
        rec = {k: r.get(k, "") for k in KEEP_B}
        for k in ("stories", "no_stories", "year_built", "no_of_unit"):
            rec[k] = num(rec[k])
        rec["address"] = " ".join(v for v in (r.get("f_add1"), r.get("pre_dir1"), r.get("st_name1"), r.get("st_type1")) if v)
        b.append(rec)
    atomic.write_json(b, f"{raw}/chicago_buildings.json")
    print("chicago buildings", len(b), file=sys.stderr)
    rows = get("uupf-x98q", f"latitude between {y0} and {y1} and longitude between {x0} and {x1}")
    # Rows with no location can't be placed; empty text fields come back as "" not None.
    lic = [{"license_description": r.get("license_description") or "", "business_activity": r.get("business_activity") or "",
            "address": r.get("address") or "", "latitude": float(r["latitude"]), "longitude": float(r["longitude"])}
           for r in rows if r.get("latitude") and r.get("longitude")]
    atomic.write_json(lic, f"{raw}/chicago_licenses.json")
    print("chicago licenses", len(lic), file=sys.stderr)
