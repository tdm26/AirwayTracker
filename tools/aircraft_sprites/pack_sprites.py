"""Packs the rendered pictures into one small file per aircraft for the app.

    python pack_sprites.py RENDERS ../../Airwaytracker/Resources/Models/AircraftSprites
    python pack_sprites.py --side HERO_RENDERS ../../Airwaytracker/Assets.xcassets
    python pack_sprites.py --widget RENDERS ../../FlightLiveActivityExtension/Assets.xcassets

Needs: pip install pillow numpy

File format (.planes): "AWS1", header length (4 bytes, little endian), a JSON
header, then every picture compressed one after another. The header has
    size, frame     picture size in pixels, and how wide that is in plane lengths
    rings           [elevation, steps] for each camera height (see layout.py)
    plain, gear     one [offset, bytes, x, y, width, height] per view, in ring
                    order. "gear" is only the patch that differs with wheels
                    down, or null where they can't be seen.
A picture is raw-deflated bytes: shade, tail, accent, alpha planes, each row
stored as differences from the pixel to its left.
"""
import json
import os
import struct
import sys
import zlib

import numpy as np
from PIL import Image, ImageFilter

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from layout import ELEVATIONS, FRAME, has_gear, ring, views  # noqa: E402


def load(stem, outline):
    """Merge the two renders and add a thin dark edge so the plane stands out
    on any map. Returns 4 planes: shade, tail, accent, alpha (0...1)."""
    s = np.asarray(Image.open(stem + "_s.png").convert("RGBA"), dtype=np.float32) / 255
    m = np.asarray(Image.open(stem + "_m.png").convert("RGBA"), dtype=np.float32) / 255
    alpha = s[..., 3]
    # Only solid parts get the edge, not see-through propeller discs.
    solid = Image.fromarray((np.clip((alpha - 0.45) / 0.55, 0, 1) * 255).astype(np.uint8))
    grown = solid.filter(ImageFilter.MaxFilter(3)).filter(ImageFilter.GaussianBlur(outline))
    edge = np.asarray(grown, dtype=np.float32) / 255 * 0.62
    total = alpha + edge * (1 - alpha)
    keep = np.where(total > 0, alpha / np.maximum(total, 1e-6), 0)
    shade = s[..., 0] * keep + 0.10 * (1 - keep)
    return np.stack([shade, m[..., 1] * keep, m[..., 2] * keep, total])


def quantize(planes):
    # Fewer steps make the files a fifth smaller and look the same.
    levels = (40, 7, 7, 15)
    out = np.stack([np.round(np.round(np.clip(p, 0, 1) * n) * 255 / n) for p, n in zip(planes, levels)]).astype(np.uint8)
    out[:, out[3] == 0] = 0
    return out


def deflate(planes):
    diff = np.diff(planes.astype(np.int16), axis=2, prepend=0).astype(np.uint8)
    c = zlib.compressobj(9, zlib.DEFLATED, -15)
    return c.compress(diff.tobytes()) + c.flush()


def box(mask):
    ys, xs = np.nonzero(mask)
    if len(ys) == 0:
        return None
    return xs.min(), ys.min(), xs.max() + 1, ys.max() + 1


def pack(folder, target):
    blobs, offset = [], 0
    header = {"size": 0, "frame": FRAME, "rings": [[e, ring(e)] for e in ELEVATIONS], "plain": [], "gear": []}

    def store(planes, bounds):
        nonlocal offset
        x0, y0, x1, y1 = (int(v) for v in bounds)
        data = deflate(planes[:, y0:y1, x0:x1])
        blobs.append(data)
        offset += len(data)
        return [offset - len(data), len(data), x0, y0, x1 - x0, y1 - y0]

    for az, el in views():
        plain = quantize(load(os.path.join(folder, f"{el}_{az:.2f}_0"), 0.5))
        header["size"] = plain.shape[1]
        header["plain"].append(store(plain, box(plain[3])))
        stem = os.path.join(folder, f"{el}_{az:.2f}_1")
        patch = None
        if has_gear(el) and os.path.exists(stem + "_s.png"):
            geared = quantize(load(stem, 0.5))
            # Ignore tiny lighting noise; keep the area the wheels touch.
            changed = np.abs(geared.astype(int) - plain.astype(int)).max(axis=0) > 24
            if changed.sum() > 6:
                patch = store(geared, box(changed))
        header["gear"].append(patch)
    text = json.dumps(header, separators=(",", ":")).encode()
    with open(target, "wb") as f:
        f.write(b"AWS1" + struct.pack("<I", len(text)) + text + b"".join(blobs))
    return os.path.getsize(target)


def paint(planes, body, tail, accent):
    """The same coloring as AircraftSpritePainter in the app."""
    shade, t, a, alpha = planes
    base = [body[i] * np.clip(1 - t - a, 0, 1) + tail[i] * t + accent[i] * a for i in range(3)]
    light, shine = np.minimum(1, shade * 1.08), 0.9 * np.maximum(0, shade - 0.86)
    return np.stack([np.clip(b * light + shine, 0, 1) for b in base] + [alpha], axis=-1)


SIDE_VIEWS = {
    # Asset name: (render folder, body, tail, accent) for the Home screen.
    "homeplane1": ("a321", (.96, .96, .98), (.10, .32, .74), (.20, .60, .92)),
    "homeplane2": ("e175", (.93, .94, .96), (.04, .22, .52), (.78, .10, .17)),
    "homeplane3": ("crj900", (.96, .96, .97), (.88, .30, .20), (.98, .62, .18)),
}


def side_views(folder, assets):
    for name, (kind, *colors) in SIDE_VIEWS.items():
        picture = paint(load(os.path.join(folder, kind, "3_90.00_1"), 1.0), *colors)
        image = Image.fromarray((picture * 255).round().astype(np.uint8), "RGBA")
        # The app expects 160 x 110 pictures with the plane centered.
        w = image.width
        h = round(w * 110 / 160)
        image = image.crop((0, (w - h) // 2, w, (w - h) // 2 + h)).resize((640, 440), Image.LANCZOS)
        path = os.path.join(assets, name + ".imageset")
        os.makedirs(path, exist_ok=True)
        image.quantize(256, method=Image.Quantize.FASTOCTREE, dither=Image.Dither.NONE).save(os.path.join(path, name + ".png"), optimize=True)
        with open(os.path.join(path, "Contents.json"), "w", newline="\n") as f:
            json.dump({"images": [{"filename": name + ".png", "idiom": "universal"}],
                       "info": {"author": "xcode", "version": 1}}, f, indent=2)
            f.write("\n")


def widget_views(folder, assets):
    """Small side pictures for the Lock Screen: the plane in white, plus the
    tail and accent areas as masks the widget fills with airline colors."""
    group = os.path.join(assets, "Planes")
    os.makedirs(group, exist_ok=True)
    author = {"author": "xcode", "version": 1}
    with open(os.path.join(group, "Contents.json"), "w", newline="\n") as f:
        json.dump({"info": author, "properties": {"provides-namespace": True}}, f, indent=2)
        f.write("\n")
    for kind in sorted(os.listdir(folder)):
        stem = os.path.join(folder, kind, "9_90.00_1")
        if not os.path.exists(stem + "_s.png"):  # the helicopter has no wheels
            stem = stem[:-1] + "0"
        shade, tail, accent, alpha = load(stem, 0.5)
        rows, cols = np.where(alpha > 0.05)
        # Every picture is 3 wide to 1 high, with the plane centered.
        width = max(cols.max() - cols.min() + 5, (rows.max() - rows.min() + 5) * 3)
        left, top = (cols.max() + cols.min() + 1 - width) // 2, (rows.max() + rows.min() + 1 - width // 3) // 2
        white = (.96, .96, .97)
        blank = np.zeros_like(shade)
        layers = {
            "": paint(np.stack([shade, blank, blank, alpha]), white, white, white),
            "_tail": np.stack([blank, blank, blank, tail * alpha * 0.92], axis=-1),
            "_accent": np.stack([blank, blank, blank, accent * alpha * 0.92], axis=-1),
        }
        for suffix, picture in layers.items():
            image = Image.fromarray((picture * 255).round().astype(np.uint8), "RGBA")
            image = image.crop((left, top, left + width, top + width // 3)).resize((270, 90), Image.LANCZOS)
            path = os.path.join(group, kind + suffix + ".imageset")
            os.makedirs(path, exist_ok=True)
            image.save(os.path.join(path, kind + suffix + ".png"), optimize=True)
            with open(os.path.join(path, "Contents.json"), "w", newline="\n") as f:
                json.dump({"images": [{"filename": kind + suffix + ".png", "idiom": "universal", "scale": "3x"}],
                           "info": author}, f, indent=2)
                f.write("\n")


if __name__ == "__main__":
    if sys.argv[1] == "--widget":
        widget_views(sys.argv[2], sys.argv[3])
    elif sys.argv[1] == "--side":
        side_views(sys.argv[2], sys.argv[3])
    else:
        source, target = sys.argv[1:3]
        os.makedirs(target, exist_ok=True)
        for kind in sys.argv[3:] or sorted(os.listdir(source)):
            print(kind, pack(os.path.join(source, kind), os.path.join(target, kind + ".planes")) // 1000, "KB", flush=True)
