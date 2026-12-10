"""Downsize the Tripo NPC textures for the game.
Usage: python3 -I prep_textures.py <models/npcs dir> <repo>/assets/npcs
Albedo 2048 (UV islands are small), normal and roughness 1024. Metallic is dropped
(cloth is not metal; the maps were mostly near zero)."""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "common"))
import texprep  # noqa: E402


def main(src, dst):
    for d in texprep.sorted_glob(os.path.join(src, "*", "")):
        name = os.path.basename(os.path.normpath(d))
        fbm = texprep.first(os.path.join(d, "*.fbm"))
        if fbm is None:
            print("skip (no textures)", name)
            continue
        out = os.path.join(dst, name)
        for kind, size, outname in [("basecolor", 2048, "Albedo"), ("normal", 1024, "Normal"), ("roughness", 1024, "Roughness")]:
            f = texprep.first(os.path.join(fbm, f"*_{kind}.png"))
            if kind == "normal":
                im = texprep.fit_normal(f, size)
            else:
                im = texprep.fit(f, size, "L" if kind == "roughness" else "RGB")
            if im is None:
                print("missing", name, kind)
                continue
            texprep.save(im, os.path.join(out, f"{name}_{outname}.png"))
        print("ok", name)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
