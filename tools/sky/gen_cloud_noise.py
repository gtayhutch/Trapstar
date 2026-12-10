"""Builds the tileable 3D cloud noise for the sky shader.

Output: a 2048x1024 RGBA PNG atlas of 128 slices (16 x 8), each 128x128.
  R: Perlin-Worley (cloud base shape)
  G, B, A: inverted Worley fBm at 4, 8 and 16 cells (erosion detail)
Usage: python3 gen_cloud_noise.py out.png
Grids are float32 (half the memory of float64; 128^3 cells add up).
"""
import sys

import numpy as np
from PIL import Image

N = 128
rng = np.random.default_rng(1906)


def worley(cells):
    pts = rng.random((cells, cells, cells, 3), dtype=np.float32)
    c = (np.arange(N) * cells / N).astype(np.float32)
    gx, gy, gz = np.meshgrid(c, c, c, indexing="ij")
    # Integer cells for indexing, float32 copies for the maths (int + float32 would be float64).
    fx0, fy0, fz0 = np.floor(gx), np.floor(gy), np.floor(gz)
    ix, iy, iz = fx0.astype(np.int32), fy0.astype(np.int32), fz0.astype(np.int32)
    best = np.full(gx.shape, 9.0, np.float32)
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1):
            for dz in (-1, 0, 1):
                p = pts[(ix + dx) % cells, (iy + dy) % cells, (iz + dz) % cells]
                d = (fx0 + np.float32(dx) + p[..., 0] - gx) ** 2 + (fy0 + np.float32(dy) + p[..., 1] - gy) ** 2 \
                    + (fz0 + np.float32(dz) + p[..., 2] - gz) ** 2
                best = np.minimum(best, d)
    return np.clip(1.0 - np.sqrt(best), 0.0, 1.0)  # inverted: 1 at feature points


def perlin(cells):
    ang = rng.standard_normal(size=(cells, cells, cells, 3), dtype=np.float32)
    g = ang / np.linalg.norm(ang, axis=-1, keepdims=True)
    c = (np.arange(N) * cells / N).astype(np.float32)
    gx, gy, gz = np.meshgrid(c, c, c, indexing="ij")
    fx0, fy0, fz0 = np.floor(gx), np.floor(gy), np.floor(gz)
    ix, iy, iz = fx0.astype(np.int32), fy0.astype(np.int32), fz0.astype(np.int32)
    fx, fy, fz = gx - fx0, gy - fy0, gz - fz0  # stays float32

    def fade(t):
        return t * t * t * (t * (t * 6 - 15) + 10)

    u, v, w = fade(fx), fade(fy), fade(fz)
    out = 0.0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                gg = g[(ix + dx) % cells, (iy + dy) % cells, (iz + dz) % cells]
                dot = gg[..., 0] * (fx - dx) + gg[..., 1] * (fy - dy) + gg[..., 2] * (fz - dz)
                wx = u if dx else 1 - u
                wy = v if dy else 1 - v
                wz = w if dz else 1 - w
                out = out + dot * wx * wy * wz
    return out  # about -0.87..0.87


def remap(x, a, b, c, d):
    return c + (x - a) / (b - a) * (d - c)


def worley_fbm(cells):
    return worley(cells) * 0.625 + worley(cells * 2) * 0.25 + worley(cells * 4) * 0.125


def main(out_path):
    p = perlin(4) * 1.0 + perlin(8) * 0.5 + perlin(16) * 0.25
    p = np.clip(p / 1.4 * 0.5 + 0.5, 0, 1)
    w4 = worley_fbm(4)
    pw = np.clip(remap(p, w4 - 1.0, 1.0, 0.0, 1.0), 0, 1)
    g = worley_fbm(4)
    b = worley_fbm(8)
    a = worley_fbm(16)
    vol = np.stack([pw, g, b, a], axis=-1).astype(np.float32)
    # Each channel stretched to the full 0..1 range (once, here).
    for ch in range(4):
        x = vol[..., ch]
        vol[..., ch] = (x - x.min()) / (x.max() - x.min())
    vol8 = (vol * 255.0 + 0.5).astype(np.uint8)  # [x, y, z, c]

    atlas = np.zeros((8 * N, 16 * N, 4), np.uint8)
    for z in range(N):
        r, cidx = divmod(z, 16)
        # image rows = y, columns = x
        atlas[r * N:(r + 1) * N, cidx * N:(cidx + 1) * N] = vol8[:, :, z].transpose(1, 0, 2)
    Image.fromarray(atlas, "RGBA").save(out_path, optimize=True)
    print("saved", out_path)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
