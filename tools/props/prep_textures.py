"""Downsize Garrison's prop and vehicle textures for the game.
Usage: python3 -I tools/props/prep_textures.py <Trapstar/models dir> <repo>/assets

Vehicles (Tripo exports in models/city_of_chicago/<name>/*.fbm): Albedo 2048, Normal 2048,
ORM 2048 packed from roughness + metallic (no AO map, so R is white).
Street lantern (models/street_objects/chicago_street_lantern/Textures): Albedo 2048,
Normal (OpenGL) 1024, ORM 1024, Emissive 1024.
"""
import sys, glob, os
from PIL import Image

src, dst = sys.argv[1], sys.argv[2]
VEHICLES = {"chicago_pd_suv": "police_suv", "chicago_garbage_truck": "garbage_truck",
            "chicago_ambulance": "ambulance", "chicago_bus": "bus", "chicago_fire_truck": "fire_truck"}
## Tripo street props (models/street_objects/<folder>/*.fbm) -> assets/street/<name>/, 1024.
PROPS = {"chicago_dumpster": "dumpster", "postoffice_box": "mailbox"}


def fit(path, size, mode):
    return Image.open(path).convert(mode).resize((size, size), Image.LANCZOS)


def tripo(fbm_glob, out, name, size):
    """Albedo, Normal and ORM (AO white, roughness, metallic) from a Tripo .fbm folder.
    A missing normal map is skipped; missing roughness/metallic become flat 0.8 / 0."""
    fbm = glob.glob(fbm_glob)
    if not fbm:
        print("skip (no textures)", name)
        return

    def find(kind):
        f = glob.glob(os.path.join(fbm[0], f"*_{kind}.png"))
        return f[0] if f else None
    os.makedirs(out, exist_ok=True)
    fit(find("basecolor"), size, "RGB").save(os.path.join(out, f"{name}_Albedo.png"), optimize=True)
    if find("normal"):
        fit(find("normal"), size, "RGB").save(os.path.join(out, f"{name}_Normal.png"), optimize=True)
    rough = fit(find("roughness"), size, "L") if find("roughness") else Image.new("L", (size, size), 204)
    metal = fit(find("metallic"), size, "L") if find("metallic") else Image.new("L", (size, size), 0)
    ao = Image.new("L", rough.size, 255)
    Image.merge("RGB", (ao, rough, metal)).save(os.path.join(out, f"{name}_ORM.png"), optimize=True)
    print("ok", name, "" if find("normal") else "(no normal map)", "" if find("roughness") else "(flat roughness)")


for folder, name in VEHICLES.items():
    tripo(os.path.join(src, "city_of_chicago", folder, "*.fbm"), os.path.join(dst, "vehicles", name), name, 2048)
for folder, name in PROPS.items():
    tripo(os.path.join(src, "street_objects", folder, "*.fbm"), os.path.join(dst, "street", name), name, 1024)

tex = os.path.join(src, "street_objects", "chicago_street_lantern", "Textures")
if os.path.isdir(tex):
    out = os.path.join(dst, "street", "chicago_lantern")
    os.makedirs(out, exist_ok=True)
    for kind, size, outname in [("Albedo", 2048, "Albedo"), ("Normal_OpenGL", 1024, "Normal"),
                                ("ORM", 1024, "ORM"), ("Emissive", 1024, "Emissive")]:
        fit(os.path.join(tex, f"Chicago_Street_Lantern_{kind}.png"), size, "RGB").save(
            os.path.join(out, f"chicago_lantern_{outname}.png"), optimize=True)
    print("ok chicago_lantern")
