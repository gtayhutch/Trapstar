"""Fetch Overture Maps features inside a bbox using HTTP range reads (no DuckDB extensions needed)."""
import sys, os, json, io
import xml.etree.ElementTree as ET
from urllib.parse import quote
import fsspec, pyarrow.parquet as pq, pyarrow as pa, requests
import atomic

BUCKET = "https://overturemaps-us-west-2.s3.us-west-2.amazonaws.com"

def list_keys(prefix):
    """Every .parquet key under prefix, from the S3 ListObjectsV2 XML."""
    keys, token = [], None
    while True:
        url = f"{BUCKET}/?list-type=2&prefix={quote(prefix, safe='/')}"
        if token:
            # Tokens can hold '/', '+' and '=': quote all of them.
            url += f"&continuation-token={quote(token, safe='')}"
        r = requests.get(url, timeout=60)
        r.raise_for_status()
        root = ET.fromstring(r.content)
        ns = root.tag[:root.tag.index("}") + 1] if root.tag.startswith("{") else ""
        keys += [k.text for k in root.iter(ns + "Key") if k.text and k.text.endswith(".parquet")]
        nxt = root.find(ns + "NextContinuationToken")
        if nxt is None or not nxt.text:
            return keys
        token = nxt.text

def rg_bbox(md, rg, names):
    r = md.row_group(rg); out = {}
    for i in range(r.num_columns):
        c = r.column(i)
        if c.path_in_schema in names and c.statistics is not None and c.statistics.has_min_max:
            out[c.path_in_schema] = (c.statistics.min, c.statistics.max)
    return out

def fetch(release, theme, typ, bbox, columns, out_path):
    xmin, ymin, xmax, ymax = bbox
    fs = fsspec.filesystem("http", client_kwargs={"trust_env": True})
    tables = []
    for key in list_keys(f"release/{release}/theme={theme}/type={typ}/"):
        f = fs.open(f"{BUCKET}/{key}", block_size=4 * 1024 * 1024)
        pf = pq.ParquetFile(f)
        md = pf.metadata
        hits = []
        for rg in range(md.num_row_groups):
            s = rg_bbox(md, rg, {"bbox.xmin", "bbox.xmax", "bbox.ymin", "bbox.ymax"})
            if len(s) < 4: continue
            if s["bbox.xmin"][0] > xmax or s["bbox.xmax"][1] < xmin or s["bbox.ymin"][0] > ymax or s["bbox.ymax"][1] < ymin:
                continue
            hits.append(rg)
        if hits:
            print(key.split("/")[-1], "row groups", hits, file=sys.stderr)
            t = pf.read_row_groups(hits, columns=columns)
            b = t.column("bbox").to_pylist()
            keep = [i for i, v in enumerate(b) if not (v["xmin"] > xmax or v["xmax"] < xmin or v["ymin"] > ymax or v["ymax"] < ymin)]
            tables.append(t.take(keep))
    if not tables:
        sys.exit(f"no {theme}/{typ} features in the bbox (release {release})")
    t = pa.concat_tables(tables)
    tmp = atomic.tmp_path(out_path)
    pq.write_table(t, tmp)
    atomic.replace(tmp, out_path)
    print(out_path, t.num_rows, file=sys.stderr)

if __name__ == "__main__":
    with open(sys.argv[1]) as f:
        cfg = json.load(f)
    out = sys.argv[2]
    rel, bbox = cfg["overture_release"], cfg["fetch_bbox"]
    fetch(rel, "transportation", "segment", bbox, ["id", "geometry", "bbox", "names", "class", "subtype", "road_flags", "subclass"], f"{out}/segments.parquet")
    fetch(rel, "buildings", "building", bbox, ["id", "geometry", "bbox", "height", "num_floors", "class", "subtype", "names", "sources"], f"{out}/buildings.parquet")
    fetch(rel, "base", "land_use", bbox, ["id", "geometry", "bbox", "class", "subtype", "names"], f"{out}/land_use.parquet")
    fetch(rel, "places", "place", bbox, ["id", "geometry", "bbox", "names", "categories", "confidence", "basic_category",
                                          "taxonomy", "operating_status"], f"{out}/places.parquet")
