"""Tree art (art_source) -> game textures.
- Leaf atlas 4096 (4x4 cells of 1024, RGBA, colour bled under the cut-outs), cell order = CELLS.
- Bark strip for a Texture2DArray: 2048 x (2048*N) albedo, 1024 x (1024*N) normal from luminance.
- Tree pit dirt: 1024 albedo.
Writes lossy WebP (the files the game loads, see scripts/world/tree_gen.gd).
Usage: python3 -I process_tree_art.py ART_SOURCE_DIR REPO_DIR"""
import sys, os, numpy as np
from PIL import Image, ImageFilter

WEBP_QUALITY = 90
CELLS = ["leaf_honey_locust", "leaf_honey_locust_b", "leaf_silver_maple", "leaf_silver_maple_b",
         "leaf_norway_maple", "leaf_norway_maple_b", "leaf_elm", "leaf_elm_b",
         "leaf_linden", "leaf_callery_pear", "leaf_ash", "leaf_tree_of_heaven",
         "leaf_cottonwood", "decal_fallen_leaves", "leaf_weeds_lot", "leaf_shrub_privet"]
BARKS = ["bark_furrowed_grey", "bark_shaggy_maple", "bark_smooth_young", "bark_cottonwood_deep", "bark_city_grime"]


def bleed(im):
    """Fill transparent texels with nearby leaf colour so mipmaps don't fringe dark or light."""
    a = np.asarray(im).astype(np.float32)
    alpha = a[..., 3] / 255.0
    m = (alpha > 0.5).astype(np.float32)
    rgb = a[..., :3] * m[..., None]
    acc, have = rgb.copy(), m.copy()
    for r in (2, 4, 8, 16, 32, 64, 128):
        bl = np.asarray(Image.fromarray(np.uint8(rgb)).filter(ImageFilter.BoxBlur(r))).astype(np.float32)
        mb = np.asarray(Image.fromarray(np.uint8(m * 255)).filter(ImageFilter.BoxBlur(r))).astype(np.float32) / 255
        est = bl / np.maximum(mb[..., None], 1e-3)
        fill = (have < 0.5) & (mb > 0.01)
        acc[fill] = est[fill]
        have = np.maximum(have, fill.astype(np.float32))
    return Image.fromarray(np.dstack([np.clip(acc, 0, 255), a[..., 3]]).astype(np.uint8), "RGBA")


def blur(a, s):
    n, m = a.shape
    fy = np.fft.fftfreq(n)[:, None]
    fx = np.fft.fftfreq(m)[None, :]
    g = np.exp(-(fx ** 2 + fy ** 2) * (2 * np.pi * s) ** 2 / 2)
    return np.real(np.fft.ifft2(np.fft.fft2(a) * g))


def load(path, mode):
    with Image.open(path) as im:
        return im.convert(mode)


def save(im, out, name):
    im.save(os.path.join(out, name + ".webp"), "WEBP", quality=WEBP_QUALITY, method=6)


def to_normal_bytes(n):
    """[-1, 1] -> [0, 255], rounded to nearest so a flat normal lands on 128, not 127."""
    return np.clip((n * 0.5 + 0.5) * 255 + 0.5, 0, 255).astype(np.uint8)


def main(src, repo):
    out = os.path.join(repo, "assets", "textures", "trees")
    os.makedirs(out, exist_ok=True)
    t = os.path.join(src, "textures", "trees")
    g = os.path.join(src, "textures", "ground_and_streets")

    atlas = Image.new("RGBA", (4096, 4096), (0, 0, 0, 0))
    for i, name in enumerate(CELLS):
        path = os.path.join(t if name.startswith("leaf_") and os.path.exists(os.path.join(t, name + ".png")) else g, name + ".png")
        a = np.asarray(load(path, "RGBA")).copy()
        a[..., 3] = np.where(a[..., 3] < 8, 0, a[..., 3])  # drop near-invisible haze
        im = bleed(Image.fromarray(a, "RGBA")).resize((1024, 1024), Image.LANCZOS)
        atlas.paste(im, ((i % 4) * 1024, (i // 4) * 1024))
        print("cell", i, name)
    save(atlas, out, "leaf_atlas")

    alb_strip = Image.new("RGB", (2048, 2048 * len(BARKS)))
    nrm_strip = Image.new("RGB", (1024, 1024 * len(BARKS)))
    for i, name in enumerate(BARKS):
        im = load(os.path.join(t, name + ".png"), "RGB").resize((2048, 2048), Image.LANCZOS)
        alb_strip.paste(im, (0, i * 2048))
        c = np.asarray(im.resize((1024, 1024), Image.LANCZOS)).astype(np.float32) / 255
        lum = c @ np.array([0.299, 0.587, 0.114], np.float32)
        h = blur(lum, 1.2) - blur(lum, 30)  # dark furrows are deep, light ridges stand out
        h = h / (np.abs(h).std() * 4 + 1e-6)
        strength = 2.2
        dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5 * strength
        dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5 * strength
        n = np.stack([-dx, dy, np.ones_like(h)], -1)
        n /= np.linalg.norm(n, axis=-1, keepdims=True)
        nrm_strip.paste(Image.fromarray(to_normal_bytes(n)), (0, i * 1024))
        print("bark", i, name)
    save(alb_strip, out, "bark_albedo")
    save(nrm_strip, out, "bark_normal")
    save(load(os.path.join(g, "ground_tree_pit_dirt.png"), "RGB").resize((1024, 1024), Image.LANCZOS), out, "tree_pit_dirt")
    print("done")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
