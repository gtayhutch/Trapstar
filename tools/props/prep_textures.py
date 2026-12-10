"""Downsize the prop and vehicle textures for the game.
Usage: python3 -I tools/props/prep_textures.py <Trapstar/models dir> <repo>/assets

Vehicles (Tripo exports in models/city_of_chicago/<name>/*.fbm): Albedo 2048, Normal 2048,
ORM 2048 packed from roughness + metallic (no AO map, so R is white).
Street lantern (models/street_objects/chicago_street_lantern/Textures): Albedo 2048,
Normal (OpenGL) 1024, ORM 1024, Emissive 1024.
"""
import os
import sys

from PIL import Image

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "common"))
import texprep  # noqa: E402

VEHICLES = {"chicago_pd_suv": "police_suv", "chicago_garbage_truck": "garbage_truck",
            "chicago_ambulance": "ambulance", "chicago_bus": "bus", "chicago_fire_truck": "fire_truck"}
# Tripo street props (models/street_objects/<folder>/*.fbm) -> assets/street/<name>/, 1024.
PROPS = {"chicago_dumpster": "dumpster", "postoffice_box": "mailbox"}


def tripo(fbm_glob, out, name, size):
    """Albedo, Normal and ORM (AO white, roughness, metallic) from a Tripo .fbm folder.
    A missing normal map is skipped; missing roughness/metallic become flat 0.8 / 0."""
    fbm = texprep.first(fbm_glob)
    if fbm is None:
        print("skip (no textures)", name)
        return

    def find(kind):
        return texprep.first(os.path.join(fbm, f"*_{kind}.png"))
    albedo = texprep.fit(find("basecolor"), size, "RGB")
    if albedo is None:
        print("skip (no basecolor)", name)
        return
    texprep.save(albedo, os.path.join(out, f"{name}_Albedo.png"))
    normal = texprep.fit_normal(find("normal"), size)
    if normal is not None:
        texprep.save(normal, os.path.join(out, f"{name}_Normal.png"))
    rough = texprep.fit(find("roughness"), size, "L") or Image.new("L", (size, size), 204)
    metal = texprep.fit(find("metallic"), size, "L") or Image.new("L", (size, size), 0)
    ao = Image.new("L", rough.size, 255)
    texprep.save(Image.merge("RGB", (ao, rough, metal)), os.path.join(out, f"{name}_ORM.png"))
    print("ok", name, "" if normal else "(no normal map)", "" if find("roughness") else "(flat roughness)")


def lantern(src, dst):
    tex = os.path.join(src, "street_objects", "chicago_street_lantern", "Textures")
    if not os.path.isdir(tex):
        print("skip (no lantern textures)")
        return
    out = os.path.join(dst, "street", "chicago_lantern")
    for kind, size, outname in [("Albedo", 2048, "Albedo"), ("Normal_OpenGL", 1024, "Normal"),
                                ("ORM", 1024, "ORM"), ("Emissive", 1024, "Emissive")]:
        path = os.path.join(tex, f"Chicago_Street_Lantern_{kind}.png")
        im = texprep.fit_normal(path, size) if outname == "Normal" else texprep.fit(path, size, "RGB")
        if im is None:
            print("missing lantern", kind)
            continue
        texprep.save(im, os.path.join(out, f"chicago_lantern_{outname}.png"))
    print("ok chicago_lantern")


def main(src, dst):
    for folder, name in VEHICLES.items():
        tripo(os.path.join(src, "city_of_chicago", folder, "*.fbm"), os.path.join(dst, "vehicles", name), name, 2048)
    for folder, name in PROPS.items():
        tripo(os.path.join(src, "street_objects", folder, "*.fbm"), os.path.join(dst, "street", name), name, 1024)
    lantern(src, dst)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
