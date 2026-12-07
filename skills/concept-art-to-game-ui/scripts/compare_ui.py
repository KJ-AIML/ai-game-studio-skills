#!/usr/bin/env python3
"""Concept vs build side-by-side: CONCEPT | BUILD / 50-50 OVERLAY | ABS DIFF xK, plus drift numbers.

The build capture is a full-screen screenshot (any aspect, e.g. 3:2 1500x1000) in which the concept
frame was fitted whole and centred (the "stage" pattern). The script finds that fitted rect, crops
it, and compares it with the concept at the same size. Optional --region limits the numbers to a
part of the concept (concept px), e.g. just the menu column.

Deps: numpy, pillow.
    python3 compare_ui.py concept.png capture.png out.jpg [--diff-gain 2] [--region x0,y0,x1,y1]
        [--label-a "CONCEPT main-menu.png"] [--label-b "GODOT 1500x1000 (3:2)"] [--json]

Reading the result: a 1:1 sliced UI shows only thin edge noise in the diff (resampling). Solid
shapes in the diff are drift: moved, re-drawn or missing elements. Numbers printed:
  mad          mean absolute difference (0-255) over the region
  drift_pct    % of pixels whose max channel difference > 40
  fit_rect     where the concept sits in the capture (screen px)
Baseline: identical content that went through engine scaling + JPG measured mad ~6, drift ~4 %
over the full PolyDock main menu (1376x768 into 1500x1000). Compare rounds against that, and
always look at the diff panel: numbers cannot tell a moved button from resampling noise.
"""
from __future__ import annotations

import argparse
import json

import numpy as np
from PIL import Image, ImageDraw, ImageFont


def fit_rect(cw: int, ch: int, sw: int, sh: int) -> tuple[int, int, int, int]:
    s = min(sw / cw, sh / ch)
    w, h = round(cw * s), round(ch * s)
    return (sw - w) // 2, (sh - h) // 2, w, h


def label(img: Image.Image, text: str) -> Image.Image:
    bar = 28
    out = Image.new("RGB", (img.width, img.height + bar), (22, 24, 30))
    out.paste(img, (0, bar))
    d = ImageDraw.Draw(out)
    try:
        f = ImageFont.truetype("DejaVuSansMono-Bold.ttf", 15)
    except OSError:
        f = ImageFont.load_default()
    d.text((6, 6), text, fill=(235, 235, 235), font=f)
    return out


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("concept")
    ap.add_argument("capture")
    ap.add_argument("out")
    ap.add_argument("--diff-gain", type=float, default=2.0)
    ap.add_argument("--region", default="", help="x0,y0,x1,y1 in concept px for the numbers")
    ap.add_argument("--label-a", default="")
    ap.add_argument("--label-b", default="")
    ap.add_argument("--width", type=int, default=900, help="panel width in the sheet")
    ap.add_argument("--json", action="store_true")
    a = ap.parse_args()

    concept = Image.open(a.concept).convert("RGB")
    cap = Image.open(a.capture).convert("RGB")
    fx, fy, fw, fh = fit_rect(concept.width, concept.height, cap.width, cap.height)
    build = cap.crop((fx, fy, fx + fw, fy + fh)).resize(concept.size, Image.LANCZOS)

    ca = np.asarray(concept, np.float32)
    ba = np.asarray(build, np.float32)
    diff = np.abs(ca - ba)
    if a.region:
        x0, y0, x1, y1 = (int(v) for v in a.region.split(","))
    else:
        x0, y0, x1, y1 = 0, 0, concept.width, concept.height
    reg = diff[y0:y1, x0:x1]
    stats = {
        "mad": round(float(reg.mean()), 2),
        "drift_pct": round(float((reg.max(axis=2) > 40).mean() * 100), 2),
        "fit_rect": [fx, fy, fw, fh],
        "concept_size": list(concept.size),
        "capture_size": list(cap.size),
        "region": [x0, y0, x1, y1],
    }

    pw = a.width
    ph = round(pw * cap.height / cap.width)

    def panel(img: Image.Image, full_screen: bool) -> Image.Image:
        # concept-only images are letterboxed into the capture's aspect so panels line up
        if full_screen:
            return img.resize((pw, ph), Image.LANCZOS)
        canvas = Image.new("RGB", (pw, ph), (22, 24, 30))
        x, y, w, h = fit_rect(img.width, img.height, pw, ph)
        canvas.paste(img.resize((w, h), Image.LANCZOS), (x, y))
        return canvas

    overlay = Image.blend(concept, build, 0.5)
    dimg = Image.fromarray(np.clip(diff * a.diff_gain, 0, 255).astype(np.uint8))
    tiles = [
        label(panel(concept, False), a.label_a or f"CONCEPT {a.concept.split('/')[-1]}"),
        label(panel(cap, True), a.label_b or f"BUILD {cap.width}x{cap.height}"),
        label(panel(overlay, False), "50/50 OVERLAY (drift check)"),
        label(panel(dimg, False), f"ABS DIFF x{a.diff_gain:g}  mad {stats['mad']}  drift {stats['drift_pct']}%"),
    ]
    tw, th = tiles[0].size
    sheet = Image.new("RGB", (tw * 2 + 8, th * 2 + 8), (240, 240, 240))
    for i, t in enumerate(tiles):
        sheet.paste(t, ((i % 2) * (tw + 8), (i // 2) * (th + 8)))
    sheet.save(a.out, quality=90)
    print(json.dumps(stats) if a.json else
          f"mad {stats['mad']}  drift {stats['drift_pct']}%  fit {stats['fit_rect']}  -> {a.out}")


if __name__ == "__main__":
    main()
