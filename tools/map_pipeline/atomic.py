"""Write files so a crash or Ctrl+C never leaves a half-written one behind:
write next to the target as <name>.tmp, then rename over it (atomic on one disk).
build_all.py skips fetches whose files exist, so a partial file would poison later runs."""
import json
import os


def replace(tmp, path):
    os.replace(tmp, path)


def _write(path, dump):
    parent = os.path.dirname(path)
    if parent:
        os.makedirs(parent, exist_ok=True)
    tmp = path + ".tmp"
    try:
        with open(tmp, "w", encoding="utf-8") as f:
            dump(f)
            f.write("\n")
        replace(tmp, path)
    except BaseException:
        # A failed write leaves neither a half file nor a stray .tmp behind.
        if os.path.exists(tmp):
            os.remove(tmp)
        raise


def write_json(obj, path):
    _write(path, lambda f: json.dump(obj, f))


def write_json_pretty(obj, path):
    _write(path, lambda f: json.dump(obj, f, indent=1))


def tmp_path(path):
    """A temp name in the same folder that keeps the extension (np.savez adds .npz otherwise)."""
    root, ext = os.path.splitext(path)
    return root + ".tmp" + ext
