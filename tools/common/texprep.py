"""Shared helpers for the texture prep scripts (tools/npcs, tools/props).

- Globs come back sorted, so runs are repeatable.
- Files are opened with `with`, so nothing is left open.
- Missing maps return None instead of crashing; callers decide what to do.
- Normal maps are resized as vectors: decode to [-1, 1], resize, re-normalize,
  encode. Plain Lanczos on the RGB bytes shortens the vectors and flattens bumps.
"""
import glob
import os

import numpy as np
from PIL import Image


def sorted_glob(pattern):
    return sorted(glob.glob(pattern))


def first(pattern):
    """The first file matching pattern (sorted), or None."""
    found = sorted_glob(pattern)
    return found[0] if found else None


def fit(path, size, mode):
    """Image at path converted to mode and resized to size x size, or None if path is None."""
    if path is None or not os.path.isfile(path):
        return None
    with Image.open(path) as im:
        return im.convert(mode).resize((size, size), Image.LANCZOS)


def fit_normal(path, size):
    """A tangent-space normal map resized with its vectors kept unit length."""
    if path is None or not os.path.isfile(path):
        return None
    with Image.open(path) as im:
        rgb = im.convert("RGB")
    planes = []
    for c in range(3):
        band = np.asarray(rgb, dtype=np.float32)[..., c] / 127.5 - 1.0
        planes.append(np.asarray(Image.fromarray(band, mode="F").resize((size, size), Image.LANCZOS)))
    v = np.stack(planes, axis=-1)
    v /= np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-6)
    return Image.fromarray(np.clip((v + 1.0) * 127.5 + 0.5, 0, 255).astype(np.uint8), "RGB")


def save(im, path):
    parent = os.path.dirname(path)
    if parent:  # a bare file name goes in the current folder
        os.makedirs(parent, exist_ok=True)
    im.save(path, optimize=True)
