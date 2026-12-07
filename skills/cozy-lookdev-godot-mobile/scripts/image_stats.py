#!/usr/bin/env python3
"""Numeric look-dev match: compare a game capture against a concept image.

Prints the same handful of statistics for each image so a look-dev round can say
"luma median 159 vs concept 146, saturation 0.45 vs 0.35" instead of "looks close".

Metrics (sRGB 8-bit, after optional crop and downscale):
  luma p05 / median / p95   Rec.709 luma 0..255 of the gamma-encoded pixels (value range,
                            black point, highlight roll-off)
  sat_mean                  mean HSV saturation 0..1 (overall chroma)
  low_sat_pct               % pixels with HSV S < 0.15 (greys/creams: paths, lines, sky haze)
  yellow_pct                % pixels with hue 40..70 deg, S > 0.30, V > 0.30 (warm grass,
                            sunlit highlights; a painterly "golden" key shows up here)
  dark15_rgb                mean colour of the darkest 15 % of pixels by luma (shadow hue:
                            painted shadows are coloured, CG shadows go neutral/black)
  dark15_hue                hue (deg) of that mean colour

Usage:
  python3 image_stats.py concept.png capture.png [more.png ...]
  python3 image_stats.py concept.png capture.png --crop 0,0.18,1,1   # fractions x0,y0,x1,y1
  python3 image_stats.py a.png b.png --json                         # machine-readable
The FIRST image is the reference; the table adds a delta column per other image.
Use --crop to drop HUD bands the concept paints but the 3D capture lacks (or vice versa).

Dependencies: Pillow only (numpy used if present, for speed). Read-only: writes nothing.
"""
import argparse
import colorsys
import json
import sys

from PIL import Image

try:
    import numpy as np  # optional
except ImportError:  # pragma: no cover
    np = None

MAX_W = 640


def load(path, crop):
    im = Image.open(path).convert("RGB")
    if crop:
        w, h = im.size
        x0, y0, x1, y1 = crop
        im = im.crop((int(x0 * w), int(y0 * h), int(x1 * w), int(y1 * h)))
    if im.width > MAX_W:
        im = im.resize((MAX_W, max(1, round(im.height * MAX_W / im.width))), Image.BILINEAR)
    return im


def pct(sorted_vals, q):
    if not sorted_vals:
        return 0.0
    i = min(len(sorted_vals) - 1, max(0, round(q * (len(sorted_vals) - 1))))
    return sorted_vals[i]


def stats(im):
    if np is not None:
        a = np.asarray(im, dtype=np.float32)
        px = a.reshape(-1, 3)
        r, g, b = px[:, 0], px[:, 1], px[:, 2]
        luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
        mx = px.max(axis=1)
        mn = px.min(axis=1)
        s = np.where(mx > 0, (mx - mn) / np.maximum(mx, 1e-6), 0.0)
        v = mx / 255.0
        d = np.maximum(mx - mn, 1e-6)
        h = np.where(mx == r, ((g - b) / d) % 6, np.where(mx == g, (b - r) / d + 2, (r - g) / d + 4)) * 60.0
        h = np.where(mx == mn, 0.0, h)
        order = np.argsort(luma)
        n_dark = max(1, int(len(luma) * 0.15))
        dark = px[order[:n_dark]].mean(axis=0)
        ls = np.sort(luma)
        res = {
            "luma_p05": float(pct(ls, 0.05)), "luma_median": float(pct(ls, 0.5)),
            "luma_p95": float(pct(ls, 0.95)),
            "sat_mean": float(s.mean()),
            "low_sat_pct": float((s < 0.15).mean() * 100),
            "yellow_pct": float(((h >= 40) & (h <= 70) & (s > 0.30) & (v > 0.30)).mean() * 100),
            "dark15_rgb": [round(float(c)) for c in dark],
        }
    else:
        getter = getattr(im, "get_flattened_data", None) or im.getdata
        px = list(getter())
        lum = []
        sat_sum = 0.0
        low = yel = 0
        for (r, g, b) in px:
            lum.append(0.2126 * r + 0.7152 * g + 0.0722 * b)
            h, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
            sat_sum += s
            low += s < 0.15
            yel += (40 <= h * 360 <= 70) and s > 0.30 and v > 0.30
        n = len(px)
        order = sorted(range(n), key=lum.__getitem__)
        n_dark = max(1, int(n * 0.15))
        dr = dg = db = 0
        for i in order[:n_dark]:
            r, g, b = px[i]
            dr += r
            dg += g
            db += b
        ls = sorted(lum)
        res = {
            "luma_p05": pct(ls, 0.05), "luma_median": pct(ls, 0.5), "luma_p95": pct(ls, 0.95),
            "sat_mean": sat_sum / n, "low_sat_pct": low / n * 100, "yellow_pct": yel / n * 100,
            "dark15_rgb": [round(dr / n_dark), round(dg / n_dark), round(db / n_dark)],
        }
    r, g, b = res["dark15_rgb"]
    h, s, _ = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
    res["dark15_hex"] = "#%02x%02x%02x" % (r, g, b)
    res["dark15_hue"] = round(h * 360) if s > 0.05 else None
    return res


ROWS = [("luma_p05", "%.0f"), ("luma_median", "%.0f"), ("luma_p95", "%.0f"), ("sat_mean", "%.3f"),
        ("low_sat_pct", "%.1f"), ("yellow_pct", "%.1f"), ("dark15_hex", "%s"), ("dark15_hue", "%s")]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("images", nargs="+", help="reference first, then captures")
    ap.add_argument("--crop", help="fractions x0,y0,x1,y1 applied to every image")
    ap.add_argument("--json", action="store_true")
    a = ap.parse_args()
    crop = [float(v) for v in a.crop.split(",")] if a.crop else None
    if crop and len(crop) != 4:
        sys.exit("--crop needs 4 fractions: x0,y0,x1,y1")
    results = [(p, stats(load(p, crop))) for p in a.images]
    if a.json:
        print(json.dumps({p: {k: (round(v, 3) if isinstance(v, float) else v) for k, v in r.items()} for p, r in results}, indent=2))
        return
    ref = results[0][1]
    names = [p.rsplit("/", 1)[-1][:22] for p, _ in results]
    print("%-12s" % "metric" + "".join("%24s" % n for n in names))
    for key, fmt in ROWS:
        cells = []
        for i, (_, r) in enumerate(results):
            v = r[key]
            cell = (fmt % v) if v is not None else "-"
            if i > 0 and key != "dark15_hue" and isinstance(v, (int, float)) and isinstance(ref[key], (int, float)):
                d = v - ref[key]
                cell += (" (%+.3f)" if key == "sat_mean" else " (%+.0f)" if key.startswith("luma") else " (%+.1f)") % d
            cells.append(cell)
        print("%-12s" % key + "".join("%24s" % c for c in cells))


if __name__ == "__main__":
    main()
