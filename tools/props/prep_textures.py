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
VEHICLES = {"chicago_pd_suv": "police_suv", "chicago_garbage_truck": "garbage_truck"}


def fit(path, size, mode):
    return Image.open(path).convert(mode).resize((size, size), Image.LANCZOS)


for folder, name in VEHICLES.items():
    fbm = glob.glob(os.path.join(src, "city_of_chicago", folder, "*.fbm"))
    if not fbm:
        print("skip (no textures)", folder)
        continue
    find = lambda kind: glob.glob(os.path.join(fbm[0], f"*_{kind}.png"))[0]
    out = os.path.join(dst, "vehicles", name)
    os.makedirs(out, exist_ok=True)
    fit(find("basecolor"), 2048, "RGB").save(os.path.join(out, f"{name}_Albedo.png"), optimize=True)
    fit(find("normal"), 2048, "RGB").save(os.path.join(out, f"{name}_Normal.png"), optimize=True)
    rough = fit(find("roughness"), 2048, "L")
    metal = fit(find("metallic"), 2048, "L")
    ao = Image.new("L", rough.size, 255)
    Image.merge("RGB", (ao, rough, metal)).save(os.path.join(out, f"{name}_ORM.png"), optimize=True)
    print("ok", name)

tex = os.path.join(src, "street_objects", "chicago_street_lantern", "Textures")
if os.path.isdir(tex):
    out = os.path.join(dst, "street", "chicago_lantern")
    os.makedirs(out, exist_ok=True)
    for kind, size, outname in [("Albedo", 2048, "Albedo"), ("Normal_OpenGL", 1024, "Normal"),
                                ("ORM", 1024, "ORM"), ("Emissive", 1024, "Emissive")]:
        fit(os.path.join(tex, f"Chicago_Street_Lantern_{kind}.png"), size, "RGB").save(
            os.path.join(out, f"chicago_lantern_{outname}.png"), optimize=True)
    print("ok chicago_lantern")
