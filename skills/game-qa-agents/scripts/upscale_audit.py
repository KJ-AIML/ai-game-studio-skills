#!/usr/bin/env python3
"""Upscale audit: how many screen pixels each source texel of a UI/raster asset covers.

The number behind "the UI looks blurry": a design-space stage scaled to the screen by
S = min(W / design_w, H / design_h) draws an asset of `drawn` design px from `source` px, so
on-screen upscale = S * drawn / source (per axis). > 1.0 = soft, > 1.5 = visibly broken.
For 9-slices give the stretched centre: `center_src` px stretched to `center_drawn` design px.

Spec (JSON; strip the # comments):
{
  "design": [1376, 768],                      # stage / concept size the layout is authored in
  "resolutions": [[1920,1080],[2560,1600],[3200,2136],[3840,2160]],
  "assets": [
    {"name": "title bg plate", "source": [1856,1168], "drawn": [1856,1168]},
    {"name": "locked head",    "source": [90,90],     "drawn": [168,168]},
    {"name": "mode card 9-slice centre", "source": [61,50], "drawn": [168,352], "kind": "9slice"},
    {"name": "painted bg (cover-fit)", "source": [3840,2160], "cover": true}
  ]
}
"cover": true = drawn full-screen with cover fit (scale = max(W/src_w, H/src_h)), independent of
the stage. Prints a markdown table (worst axis per resolution) with OK / SOFT / BROKEN marks.
usage: upscale_audit.py spec.json [--soft 1.0] [--broken 1.5]
"""
import argparse
import json


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("spec")
    ap.add_argument("--soft", type=float, default=1.0)
    ap.add_argument("--broken", type=float, default=1.5)
    a = ap.parse_args()
    spec = json.load(open(a.spec))
    dw, dh = spec["design"]
    res = spec["resolutions"]
    mark = lambda u: ("BROKEN " if u > a.broken else "SOFT " if u > a.soft else "ok ") + "%.2fx" % u
    print("| asset | source | drawn | " + " | ".join("%dx%d (S %.3f)" % (w, h, min(w / dw, h / dh)) for w, h in res) + " |")
    print("|" + "---|" * (3 + len(res)))
    worst = 0.0
    for it in spec["assets"]:
        sw, sh = it["source"]
        cells = []
        for w, h in res:
            if it.get("cover"):
                u = max(w / sw, h / sh)
                drawn = "cover"
            else:
                s = min(w / dw, h / dh)
                ddw, ddh = it["drawn"]
                u = max(s * ddw / sw, s * ddh / sh)
                drawn = "%dx%d" % (ddw, ddh)
            worst = max(worst, u)
            cells.append(mark(u))
        print("| %s | %dx%d | %s | %s |" % (it["name"], sw, sh, drawn, " | ".join(cells)))
    print("\nworst upscale: %.2fx" % worst)


if __name__ == "__main__":
    main()
