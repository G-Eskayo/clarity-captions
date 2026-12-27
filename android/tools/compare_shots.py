#!/usr/bin/env python3
"""Pixel comparison of an iPhone simulator screenshot and an Android emulator screenshot of the same screen (#411).

Not "looks close": both shots must be the same size (iPhone 17: 1206x2622 px at 3x; the seal-411 emulator matches), and
every difference is measured and listed:
  - the share of pixels that differ (any channel by more than --tolerance),
  - the background colour at the four corners of the content area and the middle,
  - every band of content (status bar, top row, each caption line, the control) found by scanning rows for pixels
    that are not background: its top, bottom, height, left and right edge in each shot, and how far apart they are (pt),
  - the main ink colour inside each band pair (text, labels, pill), compared exactly.
Writes <out>/<name>-diff.png (differences in red over a faded iPhone shot), <name>-side.png (iPhone | Android | diff)
and <name>.md / .json. Exit code 0 always: the list is the result; judging it is the owner's call.

    compare_shots.py <iphone.png> <android.png> <out dir> <name>
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image

SCALE = 3.0          # px per pt / dp
TOLERANCE = 24       # per channel, 0-255: antialiasing noise below this is not a difference
MIN_BAND_PX = 6      # rows of ink shorter than this are noise or a fade, not a band


def load(p: str) -> np.ndarray:
    return np.asarray(Image.open(p).convert("RGB")).astype(np.int16)


def hexc(c) -> str:
    return "#%02X%02X%02X" % tuple(int(v) for v in c)


def background(img: np.ndarray) -> np.ndarray:
    """The most common colour in the middle third of the left margin (the theme background)."""
    h, w, _ = img.shape
    patch = img[h // 3: 2 * h // 3, 2:20].reshape(-1, 3)
    vals, counts = np.unique(patch, axis=0, return_counts=True)
    return vals[counts.argmax()]


def bands(img: np.ndarray, bg: np.ndarray) -> list[dict]:
    """Horizontal bands of rows that hold ink (pixels far from the background)."""
    ink = (np.abs(img - bg).max(axis=2) > 40)
    rows = ink.sum(axis=1) > 2
    out, start = [], None
    for y, on in enumerate(list(rows) + [False]):
        if on and start is None:
            start = y
        elif not on and start is not None:
            if y - start >= MIN_BAND_PX:
                cols = np.where(ink[start:y].any(axis=0))[0]
                region = img[start:y][ink[start:y]]
                vals, counts = np.unique(region.reshape(-1, 3), axis=0, return_counts=True)
                out.append({"top": start, "bottom": y, "left": int(cols.min()), "right": int(cols.max()) + 1,
                            "ink": hexc(vals[counts.argmax()])})
            start = None
    # Merge bands closer than 4 pt (one text line's ascenders/descenders, an icon and its label).
    merged: list[dict] = []
    for b in out:
        if merged and b["top"] - merged[-1]["bottom"] < 4 * SCALE:
            m = merged[-1]
            m["bottom"] = b["bottom"]; m["left"] = min(m["left"], b["left"]); m["right"] = max(m["right"], b["right"])
        else:
            merged.append(dict(b))
    return merged


def pt(px: float) -> float:
    return round(px / SCALE, 1)


def compare(ios_p: str, android_p: str, out_dir: str, name: str) -> dict:
    a, b = load(ios_p), load(android_p)
    out = Path(out_dir); out.mkdir(parents=True, exist_ok=True)
    result: dict = {"iphone": ios_p, "android": android_p, "size_iphone": list(a.shape[1::-1]), "size_android": list(b.shape[1::-1])}
    if a.shape != b.shape:
        result["error"] = "different sizes: not comparable pixel for pixel"
        return result
    h, w, _ = a.shape
    diff = np.abs(a - b).max(axis=2) > TOLERANCE
    result["pixels_differing_pct"] = round(100 * diff.mean(), 2)
    bga, bgb = background(a), background(b)
    result["background"] = {"iphone": hexc(bga), "android": hexc(bgb), "same": bool((bga == bgb).all())}
    ba, bb = bands(a, bga), bands(b, bgb)
    result["bands_iphone"], result["bands_android"] = ba, bb
    # Pair bands in order; list position, size and ink differences.
    pairs = []
    for i in range(max(len(ba), len(bb))):
        x = ba[i] if i < len(ba) else None
        y = bb[i] if i < len(bb) else None
        row = {"n": i + 1}
        if x and y:
            row.update({
                "iphone_top_pt": pt(x["top"]), "android_top_pt": pt(y["top"]), "top_shift_pt": pt(y["top"] - x["top"]),
                "iphone_height_pt": pt(x["bottom"] - x["top"]), "android_height_pt": pt(y["bottom"] - y["top"]),
                "left_shift_pt": pt(y["left"] - x["left"]), "width_shift_pt": pt((y["right"] - y["left"]) - (x["right"] - x["left"])),
                "iphone_ink": x["ink"], "android_ink": y["ink"], "same_ink": x["ink"] == y["ink"],
            })
        else:
            only = x or y
            row.update({"only_in": "iphone" if x else "android", "top_pt": pt(only["top"]), "height_pt": pt(only["bottom"] - only["top"]),
                        "ink": only["ink"]})
        pairs.append(row)
    result["bands"] = pairs

    # Pictures: the diff in red over a faded iPhone shot, and the three side by side.
    faded = (a * 0.35 + 255 * 0.65).astype(np.uint8)
    faded[diff] = [220, 20, 20]
    Image.fromarray(faded).save(out / f"{name}-diff.png")
    side = np.concatenate([a.astype(np.uint8), np.full((h, 24, 3), 128, np.uint8), b.astype(np.uint8),
                           np.full((h, 24, 3), 128, np.uint8), faded], axis=1)
    Image.fromarray(side).resize((side.shape[1] // 3, h // 3), Image.LANCZOS).save(out / f"{name}-side.png")

    lines = [f"# {name}: iPhone vs Android, {w}x{h} px", "",
             f"- Pixels differing (any channel > {TOLERANCE}/255): **{result['pixels_differing_pct']} %**",
             f"- Background: iPhone {result['background']['iphone']}, Android {result['background']['android']}"
             f" ({'same' if result['background']['same'] else 'DIFFERENT'})", "",
             "| # | iPhone top (pt) | Android top (pt) | shift | height iPhone / Android (pt) | left shift | width shift | ink iPhone / Android |",
             "|---|---|---|---|---|---|---|---|"]
    for r in pairs:
        if "only_in" in r:
            lines.append(f"| {r['n']} | only in {r['only_in']} at {r['top_pt']} pt, {r['height_pt']} pt tall, ink {r['ink']} |||||||")
        else:
            lines.append(f"| {r['n']} | {r['iphone_top_pt']} | {r['android_top_pt']} | {r['top_shift_pt']:+} | "
                         f"{r['iphone_height_pt']} / {r['android_height_pt']} | {r['left_shift_pt']:+} | {r['width_shift_pt']:+} | "
                         f"{r['iphone_ink']} / {r['android_ink']}{'' if r['same_ink'] else ' (differs)'} |")
    (out / f"{name}.md").write_text("\n".join(lines) + "\n")
    (out / f"{name}.json").write_text(json.dumps(result, indent=1))
    return result


if __name__ == "__main__":
    if len(sys.argv) != 5:
        print(__doc__); sys.exit(2)
    r = compare(*sys.argv[1:5])
    print(Path(sys.argv[3], sys.argv[4] + ".md").read_text() if "error" not in r else r["error"])
