"""Downsize Garrison's Tripo NPC textures for the game.
Usage: python3 -I prep_textures.py <models/npcs dir> <repo>/assets/npcs
Albedo 2048 (UV islands are small), normal and roughness 1024. Metallic is dropped
(cloth is not metal; the maps were mostly near zero)."""
import sys, glob, os
from PIL import Image
src, dst = sys.argv[1], sys.argv[2]
for d in sorted(glob.glob(os.path.join(src, '*', ''))):
    name = os.path.basename(os.path.normpath(d))
    fbm = glob.glob(os.path.join(d, '*.fbm'))
    if not fbm:
        print('skip (no textures)', name); continue
    out = os.path.join(dst, name); os.makedirs(out, exist_ok=True)
    def find(kind):
        f = glob.glob(os.path.join(fbm[0], f'*_{kind}.png'))
        return f[0] if f else None
    for kind, size, outname, mode in [('basecolor', 2048, 'Albedo', 'RGB'), ('normal', 1024, 'Normal', 'RGB'), ('roughness', 1024, 'Roughness', 'L')]:
        f = find(kind)
        if not f: print('missing', name, kind); continue
        im = Image.open(f).convert(mode).resize((size, size), Image.LANCZOS)
        im.save(os.path.join(out, f'{name}_{outname}.png'), optimize=True)
    print('ok', name)
