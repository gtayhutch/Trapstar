"""One-shot: download raw data (skips files that exist) and rebuild data/map/back_of_the_yards.json.

    python tools/map_pipeline/build_all.py            # from the repo root
    python tools/map_pipeline/build_all.py --refetch  # download everything again
"""
import os, sys, subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
RAW = os.path.join(HERE, "raw")
AREA = os.path.join(HERE, "area.json")
NAMES = os.path.join(HERE, "street_names.json")
OUT = os.path.join(ROOT, "data", "map", "back_of_the_yards.json")


def run(*args):
    print(">", " ".join(args), flush=True)
    subprocess.check_call([sys.executable, *args])


if __name__ == "__main__":
    os.makedirs(RAW, exist_ok=True)
    refetch = "--refetch" in sys.argv
    if refetch or not os.path.exists(os.path.join(RAW, "buildings.parquet")):
        run(os.path.join(HERE, "fetch_overture.py"), AREA, RAW)
    if refetch or not os.path.exists(os.path.join(RAW, "lidar.npz")):
        run(os.path.join(HERE, "fetch_lidar.py"), AREA, os.path.join(RAW, "lidar.npz"))
    if refetch or not os.path.exists(os.path.join(RAW, "chicago_buildings.json")):
        try:
            run(os.path.join(HERE, "fetch_chicago.py"), AREA, RAW)
        except subprocess.CalledProcessError:
            print("City of Chicago data not reachable; building without it", flush=True)
    run(os.path.join(HERE, "build_map.py"), AREA, NAMES, RAW, OUT)
