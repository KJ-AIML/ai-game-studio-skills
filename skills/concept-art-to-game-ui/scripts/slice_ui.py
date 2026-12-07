#!/usr/bin/env python3
"""Slice painted UI concept images into engine-ready sprites, clean plates and a layout manifest.

Generic, spec-driven version of PolyDock's art-src/tennis_brothers/ui_slices/slice_concepts.py.
Everything is in CONCEPT PIXELS (the painting's own resolution). Re-run after any concept change;
never hand-edit the outputs.

Deps: numpy, opencv-python-headless (opencv-contrib-python-headless adds the FSR inpaint).
    uv venv /tmp/uivenv
    uv pip install --python /tmp/uivenv/bin/python numpy opencv-contrib-python-headless
    /tmp/uivenv/bin/python slice_ui.py spec.json [--only name,name] [--preview]

Spec (JSON, paths relative to the spec file):
{
  "out_dir": "build/ui_art",
  "seed": 7,
  "images": {"menu": "concept/main-menu.png", "menu_alt": "concept/main-menu-2.png"},
  "elements": [
    {"name": "btn_quick", "image": "menu", "kind": "button",
     "grabcut": [112, 276, 475, 372], "core": [150, 293, 452, 357, 14], "mode": "union",
     "glow": {"grow": 10, "blur": 6.0}},
    {"name": "btn_versus", "image": "menu", "kind": "button",
     "grabcut": [138, 372, 462, 452], "core": [146, 378, 453, 444, 10]},
    {"name": "hero", "image": "menu", "kind": "subject", "grabcut": [380, 160, 625, 372],
     "feet_y": 369, "fg": [["ell", [440, 220], [30, 36], 0]], "bg": [["poly", [[380, 300], [400, 372], [380, 372]]]]},
    {"name": "tile_face", "image": "menu", "kind": "crop", "rect": [576, 520, 666, 610], "radius": 13},
    {"name": "title_blank", "image": "menu", "kind": "button", "grabcut": [392, 6, 984, 152],
     "remove_text": {"band": [40, 28, 560, 110], "light": 128, "dark": 62}, "glow": false}
  ],
  "backgrounds": [
    {"name": "menu_bg", "image": "menu", "margin": [240, 200], "format": "jpg",
     "erase": ["hero", [455, 330, 585, 378]], "fill_from": "menu_alt", "inpaint": "fsr"}
  ],
  "manifest": {"json": "layout.json", "gdscript": "concept_layout.gd"}
}

Element kinds
  button   GrabCut from a rect. "core" = rounded rect (x0,y0,x1,y1,r) that is the hit area;
           mode "clamp" (default): core <= mask <= core dilated 7 px; "union": mask | core
           (keeps ornaments such as leaves); "rect": core only.
  subject  GrabCut seeded with sure-FG / sure-BG shapes; everything below feet_y is background.
           Records a feet anchor (sprite-local) so code can stand it anywhere.
  crop     Plain rect crop, optional rounded alpha.
Optional per element: "glow": {...} | false, "remove_text": {...}, "pad", "feather".

Backgrounds: "erase" = element names (convex hull + 11 px) and/or rects; "fill_from" = a sibling
painting of the same room whose pixels replace the erased area, except where "sibling_occupied"
(element names cut from the sibling) shows something else; the rest is inpainted ("fsr" needs
opencv-contrib, else Telea) and soft-blurred. "blur"/"dim" make an out-of-focus plate. "margin"
[mx, my] extends the painting with blurred edges for other aspect ratios.
Example spec with real PolyDock measurements: ../assets/example-slice-spec.json

Outputs: <out_dir>/<name>.png (+ <name>_glow.png), <bg>.jpg|png, manifest JSON (+ GDScript consts:
4-int lists -> Rect2, 2-number lists -> Vector2).
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

import cv2
import numpy as np

# ----------------------------------------------------------------------------- mask helpers


def clean_mask(m: np.ndarray, min_area: int = 300, hole: int = 400) -> np.ndarray:
    """Keep the largest component + any above min_area; fill holes smaller than `hole`."""
    n, lab, st, _ = cv2.connectedComponentsWithStats(m)
    keep = np.zeros_like(m)
    if n > 1:
        big = 1 + int(np.argmax(st[1:, cv2.CC_STAT_AREA]))
        for i in range(1, n):
            if i == big or st[i, cv2.CC_STAT_AREA] > min_area:
                keep[lab == i] = 255
    n2, l2, st2, _ = cv2.connectedComponentsWithStats(cv2.bitwise_not(keep))
    for i in range(1, n2):
        if st2[i, cv2.CC_STAT_AREA] < hole:
            keep[l2 == i] = 255
    return keep


def rounded_rect(shape, x0, y0, x1, y1, r) -> np.ndarray:
    m = np.zeros(shape[:2], np.uint8)
    r = int(max(0, min(r, (x1 - x0) // 2, (y1 - y0) // 2)))
    cv2.rectangle(m, (x0 + r, y0), (x1 - r, y1), 255, -1)
    cv2.rectangle(m, (x0, y0 + r), (x1, y1 - r), 255, -1)
    for cx, cy in ((x0 + r, y0 + r), (x1 - r, y0 + r), (x0 + r, y1 - r), (x1 - r, y1 - r)):
        cv2.circle(m, (cx, cy), r, 255, -1)
    return m


def grabcut_rect(img: np.ndarray, rect, iters: int = 8) -> np.ndarray:
    x0, y0, x1, y1 = rect
    mask = np.zeros(img.shape[:2], np.uint8)
    bgd, fgd = np.zeros((1, 65)), np.zeros((1, 65))
    cv2.grabCut(img, mask, (x0, y0, x1 - x0, y1 - y0), bgd, fgd, iters, cv2.GC_INIT_WITH_RECT)
    return np.where((mask == 1) | (mask == 3), 255, 0).astype(np.uint8)


def _draw(mask: np.ndarray, shapes, val: int) -> None:
    for sh in shapes or []:
        if sh[0] == "ell":
            cv2.ellipse(mask, tuple(sh[1]), tuple(sh[2]), sh[3], 0, 360, val, -1)
        elif sh[0] == "line":
            p = sh[1]
            cv2.line(mask, (p[0], p[1]), (p[2], p[3]), val, sh[2])
        elif sh[0] == "poly":
            cv2.fillPoly(mask, [np.array(sh[1], np.int32)], val)
        elif sh[0] == "rect":
            x0, y0, x1, y1 = sh[1]
            mask[y0:y1, x0:x1] = val


def grabcut_seeded(img: np.ndarray, rect, feet_y, fg, bg, iters: int = 10) -> np.ndarray:
    h, w = img.shape[:2]
    x0, y0, x1, y1 = rect
    mask = np.full((h, w), cv2.GC_BGD, np.uint8)
    mask[y0:y1, x0:x1] = cv2.GC_PR_FGD
    if feet_y is not None:
        mask[feet_y:, :] = cv2.GC_BGD
    _draw(mask, bg, cv2.GC_BGD)
    _draw(mask, fg, cv2.GC_FGD)
    bgd, fgd = np.zeros((1, 65)), np.zeros((1, 65))
    cv2.grabCut(img, mask, None, bgd, fgd, iters, cv2.GC_INIT_WITH_MASK)
    m = np.where((mask == 1) | (mask == 3), 255, 0).astype(np.uint8)
    if feet_y is not None:
        m[feet_y:, :] = 0
    return cv2.morphologyEx(clean_mask(m, 400, 200), cv2.MORPH_OPEN, np.ones((3, 3), np.uint8))


def sprite(img: np.ndarray, mask: np.ndarray, pad: int = 2, feather: float = 0.8):
    """Crop to a BGRA sprite. Returns (bgra, [x, y, w, h]) in concept px."""
    ys, xs = np.where(mask > 0)
    if len(xs) == 0:
        raise ValueError("empty mask")
    x0, y0 = max(int(xs.min()) - pad, 0), max(int(ys.min()) - pad, 0)
    x1, y1 = min(int(xs.max()) + pad + 1, img.shape[1]), min(int(ys.max()) + pad + 1, img.shape[0])
    sub = mask[y0:y1, x0:x1]
    a = sub.astype(np.float32)
    if feather > 0:
        a = cv2.GaussianBlur(a, (0, 0), feather)
        a = np.minimum(a, cv2.dilate(sub, np.ones((3, 3), np.uint8)).astype(np.float32))
    bgra = np.dstack([img[y0:y1, x0:x1], a.clip(0, 255).astype(np.uint8)])
    return bgra, [x0, y0, x1 - x0, y1 - y0]


def glow(bgra: np.ndarray, grow: int = 10, blur: float = 6.0):
    """White soft outline from the sprite alpha. Returns (bgra, margin)."""
    m = grow + int(blur * 3)
    a = cv2.copyMakeBorder(bgra[..., 3], m, m, m, m, cv2.BORDER_CONSTANT, value=0)
    a = cv2.dilate(a, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (grow * 2 + 1, grow * 2 + 1)))
    a = cv2.GaussianBlur(a.astype(np.float32), (0, 0), blur)
    a = (a / max(float(a.max()), 1.0) * 255).clip(0, 255).astype(np.uint8)
    return np.dstack([np.full(a.shape + (3,), 255, np.uint8), a]), m


def rect_of(mask: np.ndarray, open_k: int = 9):
    o = cv2.morphologyEx(mask, cv2.MORPH_OPEN, np.ones((open_k, open_k), np.uint8))
    ys, xs = np.where(o > 0)
    if len(xs) == 0:
        ys, xs = np.where(mask > 0)
    return [int(xs.min()), int(ys.min()), int(xs.max() - xs.min() + 1), int(ys.max() - ys.min() + 1)]


def feet_anchor(mask: np.ndarray, rows: int = 14):
    ys, xs = np.where(mask > 0)
    bottom = ys.max()
    sel = ys >= bottom - rows
    return [int(round(xs[sel].mean())), int(bottom)]


# ----------------------------------------------------------------------------- plates


def inpaint(img: np.ndarray, mask: np.ndarray, method: str = "fsr") -> np.ndarray:
    if not mask.any():
        return img
    if method == "fsr" and hasattr(cv2, "xphoto"):
        out = np.zeros_like(img)
        cv2.xphoto.inpaint(img, cv2.bitwise_not(mask), out, cv2.xphoto.INPAINT_FSR_FAST)
        return out
    return cv2.inpaint(img, mask, 5, cv2.INPAINT_TELEA)


def hide_repair(img: np.ndarray, mask: np.ndarray) -> np.ndarray:
    soft = cv2.GaussianBlur(img, (0, 0), 3.0)
    rm = cv2.GaussianBlur(mask.astype(np.float32) / 255.0, (0, 0), 4)[..., None]
    return (img * (1 - rm) + soft * rm).astype(np.uint8)


def text_mask(region: np.ndarray, light: int = 175, dark: int | None = None) -> np.ndarray:
    """Cream lettering (+ optional dark outline) inside a region."""
    lum = region.mean(axis=2)
    sat = region.max(axis=2).astype(int) - region.min(axis=2)
    m = ((lum > light) & (sat < 120)).astype(np.uint8) * 255
    if dark is not None:
        m |= ((lum < dark) * 255).astype(np.uint8)
    return cv2.dilate(m, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (7, 7)))


def is_green(bgr: np.ndarray) -> np.ndarray:
    b, g, r = (bgr[..., k].astype(int) for k in range(3))
    return (g > r + 8) & (g > b + 8)


def hfill(rgb: np.ndarray, mask: np.ndarray, widths=(121, 241, 481), sample: np.ndarray | None = None) -> np.ndarray:
    """Fill masked pixels with a widening horizontal average of unmasked ones (wood grain).
    `sample` (bool) limits which unmasked pixels may be averaged (e.g. wood only, no leaves)."""
    keep = (mask == 0) if sample is None else ((mask == 0) & sample)
    keep = keep.astype(np.float32)
    src = rgb.astype(np.float32)
    fill = np.zeros_like(src)
    done = np.zeros(mask.shape, bool)
    for w in widths:
        num = cv2.blur(src * keep[..., None], (w, 1))
        den = cv2.blur(keep, (w, 1))
        ok = (den > 0.08) & ~done
        fill[ok] = num[ok] / den[ok][..., None]
        done |= ok
    if (~done).any() and keep.any():
        fill[~done] = np.median(src[keep > 0], axis=0)
    fill = cv2.GaussianBlur(fill, (0, 0), 0.6)
    return np.where(mask[..., None] > 0, fill, src).clip(0, 255).astype(np.uint8)


def remove_text(bgra: np.ndarray, opt: dict) -> np.ndarray:
    """Erase painted lettering from a sign/plank sprite.
    opt: band [x0,y0,x1,y1] sprite-local box holding the letters; light (cream threshold);
    dark (outline threshold) + dark_rows [y0,y1] where outlines may be taken (not the plank's
    own border lines); grow (dilate px); exclude_green (default true: leaves are not sampled)."""
    x0, y0, x1, y1 = opt["band"]
    rgb = bgra[..., :3]
    band = np.zeros(rgb.shape[:2], np.uint8)
    band[y0:y1, x0:x1] = 255
    tm = text_mask(rgb, opt.get("light", 150))
    if opt.get("dark") is not None:
        dy0, dy1 = opt.get("dark_rows", [y0 + 14, y1 - 10])
        outline = ((rgb.mean(axis=2) < opt["dark"]) * 255).astype(np.uint8)
        outline[:dy0, :] = 0
        outline[dy1:, :] = 0
        tm |= outline
    tm &= band
    tm = cv2.dilate(tm, np.ones((opt.get("grow", 9),) * 2, np.uint8))
    sample = (bgra[..., 3] > 200)
    if opt.get("exclude_green", True):
        sample &= ~is_green(rgb)
    return np.dstack([hfill(rgb, tm, sample=sample), bgra[..., 3]])


def extend(img: np.ndarray, mx: int, my: int) -> np.ndarray:
    """Painting + margins: replicated edge melting into progressively stronger blur."""
    h, w = img.shape[:2]
    refl = cv2.copyMakeBorder(img, my, my, mx, mx, cv2.BORDER_REPLICATE).astype(np.float32)
    hh, ww = refl.shape[:2]
    yy, xx = np.mgrid[0:hh, 0:ww]
    dx = np.maximum(np.maximum(mx - xx, xx - (mx + w - 1)), 0)
    dy = np.maximum(np.maximum(my - yy, yy - (my + h - 1)), 0)
    d = np.maximum(dx, dy).astype(np.float32)
    out = refl.copy()
    for sigma, start in ((5, 0), (12, 10), (26, 32), (45, 75)):
        b = cv2.GaussianBlur(refl, (0, 0), sigma)
        t = np.clip((d - start) / (start * 0.8 + 6), 0, 1)[..., None]
        out = out * (1 - t) + b * t
    out *= 1 - (np.clip((d - 40) / 300.0, 0, 1) * 0.22)[..., None]
    out = out.clip(0, 255).astype(np.uint8)
    out[my:my + h, mx:mx + w] = img
    return out


# ----------------------------------------------------------------------------- driver


class Slicer:
    def __init__(self, spec_path: Path, only: set[str] | None, preview: bool):
        self.base = spec_path.parent
        self.spec = json.loads(spec_path.read_text(encoding="utf-8"))
        self.out = (self.base / self.spec.get("out_dir", "ui_art")).resolve()
        self.only = only
        self.preview = preview
        self.images: dict[str, np.ndarray] = {}
        self.masks: dict[str, tuple[str, np.ndarray]] = {}
        self.layout: dict[str, object] = {}
        cv2.setRNGSeed(int(self.spec.get("seed", 7)))
        for k, rel in self.spec["images"].items():
            im = cv2.imread(str(self.base / rel), cv2.IMREAD_COLOR)
            if im is None:
                raise SystemExit(f"cannot read image {k}: {rel}")
            self.images[k] = im
        first = next(iter(self.images.values()))
        self.layout["concept_size"] = [first.shape[1], first.shape[0]]

    def save(self, name: str, img: np.ndarray, ext: str = "png") -> str:
        p = self.out / f"{name}.{ext}"
        p.parent.mkdir(parents=True, exist_ok=True)
        params = [cv2.IMWRITE_JPEG_QUALITY, 93] if ext == "jpg" else []
        cv2.imwrite(str(p), img, params)
        return str(p.relative_to(self.out))

    def element(self, e: dict) -> None:
        img = self.images[e["image"]]
        kind = e.get("kind", "button")
        entry: dict[str, object] = {"image": e["image"], "kind": kind}
        if kind == "crop":
            x0, y0, x1, y1 = e["rect"]
            m = np.zeros(img.shape[:2], np.uint8)
            m |= rounded_rect(img.shape, x0, y0, x1 - 1, y1 - 1, e.get("radius", 0))
            spr, rect = sprite(img, m, pad=0, feather=e.get("feather", 0.8))
        elif kind == "subject":
            m = grabcut_seeded(img, e["grabcut"], e.get("feet_y"), e.get("fg"), e.get("bg"), e.get("iters", 10))
            spr, rect = sprite(img, m, pad=e.get("pad", 2), feather=e.get("feather", 0.7))
            fx, fy = feet_anchor(m)
            entry["feet"] = [fx - rect[0], fy - rect[1]]
            entry["feet_concept"] = [fx, fy]
        else:
            m = clean_mask(grabcut_rect(img, e["grabcut"], e.get("iters", 8)), 300, e.get("hole", 500))
            core = e.get("core")
            if core:
                x0, y0, x1, y1, r = core
                rr = rounded_rect(img.shape, x0, y0, x1, y1, r)
                mode = e.get("mode", "clamp")
                if mode == "union":
                    m = m | rr
                elif mode == "rect":
                    m = rr
                else:
                    m = (m & cv2.dilate(rr, np.ones((7, 7), np.uint8))) | rr
                m = clean_mask(m, 300, e.get("hole", 500))
                entry["hit"] = [x0, y0, x1 - x0, y1 - y0]
            else:
                entry["hit"] = rect_of(m)
            spr, rect = sprite(img, m, pad=e.get("pad", 2), feather=e.get("feather", 0.8))
        if e.get("remove_text"):
            spr = remove_text(spr, e["remove_text"])
        entry["rect"] = rect
        entry["file"] = self.save(e["name"], spr)
        g = e.get("glow", kind == "button")
        if g:
            g = g if isinstance(g, dict) else {}
            gimg, margin = glow(spr, g.get("grow", 10), g.get("blur", 6.0))
            entry["glow_file"] = self.save(e["name"] + "_glow", gimg)
            entry["glow_margin"] = margin
        self.masks[e["name"]] = (e["image"], m)
        self.layout[e["name"]] = entry

    def background(self, b: dict) -> None:
        img = self.images[b["image"]].copy()
        erase = np.zeros(img.shape[:2], np.uint8)
        for item in b.get("erase", []):
            if isinstance(item, str):
                _, m = self.masks[item]
                pts = cv2.findNonZero(m)
                hull = np.zeros_like(m)
                cv2.fillPoly(hull, [cv2.convexHull(pts)], 255)
                erase |= cv2.dilate(hull, cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (11, 11)))
            else:
                x0, y0, x1, y1 = item
                erase[y0:y1, x0:x1] = 255
        rest = erase
        if b.get("fill_from") and erase.any():
            sib = self.images[b["fill_from"]]
            occupied = np.zeros_like(erase)
            for name in b.get("sibling_occupied", []):
                occupied |= cv2.dilate(self.masks[name][1], np.ones((11, 11), np.uint8))
            take = (erase > 0) & (occupied == 0)
            img[take] = sib[take]
            rest = ((erase > 0) & ~take).astype(np.uint8) * 255
            edge = cv2.morphologyEx(take.astype(np.uint8) * 255, cv2.MORPH_GRADIENT, np.ones((5, 5), np.uint8))
            img = np.where(edge[..., None] > 0, cv2.GaussianBlur(img, (0, 0), 1.5), img)
        if rest.any():
            img = hide_repair(inpaint(img, rest, b.get("inpaint", "fsr")), rest)
        if b.get("blur"):
            img = (cv2.GaussianBlur(img, (0, 0), b["blur"]) * b.get("dim", 1.0)).astype(np.uint8)
        mx, my = b.get("margin", [0, 0])
        if mx or my:
            img = extend(img, mx, my)
        fmt = b.get("format", "jpg")
        self.layout[b["name"]] = {"file": self.save(b["name"], img, fmt), "margin": [mx, my]}
        self.layout.setdefault("bg_margin", [mx, my])

    def run(self) -> None:
        for e in self.spec.get("elements", []):
            if self.only and e["name"] not in self.only:
                continue
            self.element(e)
        for b in self.spec.get("backgrounds", []):
            if self.only and b["name"] not in self.only:
                continue
            self.background(b)
        man = self.spec.get("manifest", {"json": "layout.json"})
        if man.get("json"):
            p = self.out / man["json"]
            p.write_text(json.dumps(self.layout, indent=1) + "\n", encoding="utf-8")
        if man.get("gdscript"):
            (self.out / man["gdscript"]).write_text(to_gdscript(self.layout), encoding="utf-8")
        if self.preview:
            self.write_preview()
        print(json.dumps({"out_dir": str(self.out), "elements": len(self.masks),
                          "keys": sorted(self.layout)}))

    def write_preview(self) -> None:
        """Every element rect + hit drawn on its painting: check the measurements at a glance."""
        for key, img in self.images.items():
            vis = img.copy()
            for name, d in self.layout.items():
                if not isinstance(d, dict) or d.get("image") != key:
                    continue
                x, y, w, h = d["rect"]
                cv2.rectangle(vis, (x, y), (x + w, y + h), (0, 200, 255), 1)
                if "hit" in d:
                    hx, hy, hw, hh = d["hit"]
                    cv2.rectangle(vis, (hx, hy), (hx + hw, hy + hh), (60, 220, 60), 1)
                cv2.putText(vis, name, (x + 2, y + 12), cv2.FONT_HERSHEY_SIMPLEX, 0.4, (255, 255, 255), 1)
            self.save(f"_preview_{key}", vis)


def to_gd(v) -> str:
    if isinstance(v, str):
        return '"%s"' % v
    if isinstance(v, dict):
        return "{" + ", ".join(f'"{k}": {to_gd(x)}' for k, x in v.items()) + "}"
    if isinstance(v, (list, tuple)):
        if len(v) == 4 and all(isinstance(x, (int, np.integer)) for x in v):
            return "Rect2(%d, %d, %d, %d)" % tuple(int(x) for x in v)
        if len(v) == 2 and all(isinstance(x, (int, float, np.integer, np.floating)) for x in v):
            return "Vector2(%s, %s)" % tuple(repr(float(x)) if isinstance(x, float) else str(int(x)) for x in v)
        return "[" + ", ".join(to_gd(x) for x in v) + "]"
    if isinstance(v, (bool, np.bool_)):
        return "true" if v else "false"
    if isinstance(v, (float, np.floating)):
        return repr(float(v))
    return str(int(v))


def to_gdscript(layout: dict) -> str:
    lines = ["extends RefCounted", "## GENERATED by slice_ui.py — do not edit by hand.",
             "## Positions in concept pixels.", ""]
    for k, v in layout.items():
        lines.append(f"const {k.upper()} := {to_gd(v)}")
    return "\n".join(lines) + "\n"


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("spec", type=Path)
    ap.add_argument("--only", default="", help="comma-separated element/background names")
    ap.add_argument("--preview", action="store_true", help="write _preview_<image>.png with rects")
    a = ap.parse_args()
    only = {s for s in a.only.split(",") if s} or None
    Slicer(a.spec.resolve(), only, a.preview).run()


if __name__ == "__main__":
    main()
