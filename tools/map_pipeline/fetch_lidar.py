"""Fetch USGS 3DEP lidar points (Entwine Point Tile on AWS) inside the area bbox and save a compact .npz."""
import sys, json, io, concurrent.futures as cf
import numpy as np, requests, laspy, pyproj

def main(cfg_path, out_path):
    cfg = json.load(open(cfg_path))
    base = cfg["lidar_ept"]
    max_depth = cfg.get("lidar_max_depth", 11)
    xmin, ymin, xmax, ymax = cfg["fetch_bbox"]
    tr = pyproj.Transformer.from_crs(4326, 3857, always_xy=True)
    xs, ys = tr.transform([xmin, xmax, xmin, xmax], [ymin, ymin, ymax, ymax])
    bx0, bx1, by0, by1 = min(xs), max(xs), min(ys), max(ys)
    ept = requests.get(f"{base}/ept.json", timeout=60).json()
    b = ept["bounds"]
    s = requests.Session()

    def node_bounds(d, x, y, z):
        size = (b[3] - b[0]) / (2 ** d)
        return b[0] + x * size, b[1] + y * size, b[0] + (x + 1) * size, b[1] + (y + 1) * size

    nodes = []
    def walk(hier, key):
        d, x, y, z = map(int, key.split("-"))
        if d > max_depth or key not in hier: return
        n0, m0, n1, m1 = node_bounds(d, x, y, z)
        if n0 > bx1 or n1 < bx0 or m0 > by1 or m1 < by0: return
        if hier[key] == -1:
            hier.update(s.get(f"{base}/ept-hierarchy/{key}.json", timeout=60).json())
        if hier[key] > 0: nodes.append(key)
        for dx in (0, 1):
            for dy in (0, 1):
                for dz in (0, 1):
                    walk(hier, f"{d+1}-{2*x+dx}-{2*y+dy}-{2*z+dz}")
    walk(s.get(f"{base}/ept-hierarchy/0-0-0-0.json", timeout=60).json(), "0-0-0-0")
    print(len(nodes), "nodes", file=sys.stderr)

    def get(key):
        data = s.get(f"{base}/ept-data/{key}.laz", timeout=120).content
        las = laspy.read(io.BytesIO(data))
        x, y, z = np.asarray(las.x), np.asarray(las.y), np.asarray(las.z)
        m = (x >= bx0) & (x <= bx1) & (y >= by0) & (y <= by1)
        return x[m], y[m], z[m].astype(np.float32), np.asarray(las.classification)[m].astype(np.uint8), np.asarray(las.return_number)[m].astype(np.uint8)
    parts = []
    with cf.ThreadPoolExecutor(16) as ex:
        for i, p in enumerate(ex.map(get, nodes)):
            parts.append(p)
    x, y, z, c, r = (np.concatenate([p[i] for p in parts]) for i in range(5))
    lon, lat = pyproj.Transformer.from_crs(3857, 4326, always_xy=True).transform(x, y)
    np.savez_compressed(out_path, lon=lon, lat=lat, z=z, cls=c, ret=r)
    print(out_path, len(z), "points; classes", np.unique(c, return_counts=True), file=sys.stderr)

if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
