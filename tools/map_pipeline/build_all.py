"""One-shot: download raw data (skips files that exist) and rebuild data/map/back_of_the_yards.json.

    python tools/map_pipeline/build_all.py            # from the repo root
    python tools/map_pipeline/build_all.py --refetch  # download everything again
    python tools/map_pipeline/build_all.py --without-chicago  # skip the City of Chicago data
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


# Every file a fetch writes. A fetch is skipped only when all of its files exist
# (they're written atomically, so an existing file is a whole one).
OVERTURE_FILES = ["segments.parquet", "buildings.parquet", "land_use.parquet", "places.parquet"]
CHICAGO_FILES = ["chicago_buildings.json", "chicago_licenses.json"]


def have(names):
    return all(os.path.exists(os.path.join(RAW, n)) for n in names)


if __name__ == "__main__":
    os.makedirs(RAW, exist_ok=True)
    refetch = "--refetch" in sys.argv
    without_chicago = "--without-chicago" in sys.argv
    if refetch or not have(OVERTURE_FILES):
        run(os.path.join(HERE, "fetch_overture.py"), AREA, RAW)
    if refetch or not have(["lidar.npz"]):
        run(os.path.join(HERE, "fetch_lidar.py"), AREA, os.path.join(RAW, "lidar.npz"))
    if not without_chicago and (refetch or not have(CHICAGO_FILES)):
        try:
            run(os.path.join(HERE, "fetch_chicago.py"), AREA, RAW)
        except subprocess.CalledProcessError:
            # Without it the map loses year built, storeys and business types: stop
            # rather than quietly ship a poorer map.
            sys.exit("City of Chicago fetch failed. Try again later, or pass --without-chicago to build without it.")
    run(os.path.join(HERE, "build_map.py"), AREA, NAMES, RAW, OUT, "--report",
        *(["--without-chicago"] if without_chicago else []))
