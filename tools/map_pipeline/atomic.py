"""Write files so a crash or Ctrl+C never leaves a half-written one behind:
write next to the target as <name>.tmp, then rename over it (atomic on one disk).
build_all.py skips fetches whose files exist, so a partial file would poison later runs."""
import json
import os


def replace(tmp, path):
    os.replace(tmp, path)


def write_json(obj, path):
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(obj, f)
        f.write("\n")
    replace(tmp, path)


def write_json_pretty(obj, path):
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(obj, f, indent=1)
        f.write("\n")
    replace(tmp, path)


def tmp_path(path):
    """A temp name in the same folder that keeps the extension (np.savez adds .npz otherwise)."""
    root, ext = os.path.splitext(path)
    return root + ".tmp" + ext
