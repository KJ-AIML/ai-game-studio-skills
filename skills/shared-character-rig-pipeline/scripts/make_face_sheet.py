"""Expression sprite sheet (character-spec Method A): 4x4 cells, 256 px each (1024 sheet).

Cell i = column i % 4, row i // 4 from the TOP-LEFT: 0 Neutral, 1 Blink, 2 Happy, 3 Determined,
4 Surprised. Each cell maps 1:1 onto the animal's face rect in its body atlas (face.rect in the
animal JSON, atlas pixels), so features are drawn in atlas coordinates and land exactly where the
painted eyes/mouth were. The face decal mesh (build_character.py) uses cell 0's UVs; Godot shifts
them by (col, row) * 0.25.

python3 make_face_sheet.py animals/red_panda.json out/red_panda_face.png
"""
import json
import sys

from PIL import Image, ImageDraw

EXPRESSIONS = ["Neutral", "Blink", "Happy", "Determined", "Surprised"]
CELL = 256
SS = 6  # supersampling


def draw_cell(face, expr):
    x0, y0, x1, y1 = face["rect"]
    W, H = (x1 - x0) * SS, (y1 - y0) * SS
    im = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    ink = face["ink"]
    P = lambda x, y: ((x - x0) * SS, (y - y0) * SS)  # noqa: E731

    def ell(cx, cy, rx, ry, **kw):
        a, b = P(cx - rx, cy - ry), P(cx + rx, cy + ry)
        d.ellipse([a, b], **kw)

    def arc(cx, cy, rx, ry, start, end, w):
        a, b = P(cx - rx, cy - ry), P(cx + rx, cy + ry)
        d.arc([a, b], start, end, fill=ink, width=int(w * SS))

    def line(pts, w):
        d.line([P(*p) for p in pts], fill=ink, width=int(w * SS), joint="curve")
        for p in (pts[0], pts[-1]):
            ell(p[0], p[1], w / 2, w / 2, fill=ink)

    rx, ry = face["eye_size"]
    eyes = [face["eye_R"], face["eye_L"]]           # image left = character's right
    mx, my = face["mouth"]
    mw = face["mouth_w"]

    def open_eyes(sx=1.0, sy=1.0, hi=True):
        for ex, ey in eyes:
            ell(ex, ey, rx * sx, ry * sy, fill=ink)
            if hi:
                ell(ex - 0.3 * rx * sx, ey - 0.35 * ry * sy, 0.30 * rx, 0.26 * ry, fill="white")
                ell(ex + 0.3 * rx * sx, ey + 0.38 * ry * sy, 0.13 * rx, 0.11 * ry, fill="white")

    def smile():
        line([(mx, my - 16), (mx, my - 3)], 3.2)
        arc(mx - mw * 0.48, my - 7, mw * 0.48, 8, 15, 165, 3.2)
        arc(mx + mw * 0.48, my - 7, mw * 0.48, 8, 15, 165, 3.2)

    if expr == "Neutral":
        open_eyes()
        smile()
    elif expr == "Blink":
        for ex, ey in eyes:
            arc(ex, ey - 4, rx * 0.95, ry * 0.5, 20, 160, 5.5)
        smile()
    elif expr == "Happy":
        for ex, ey in eyes:
            arc(ex, ey + 8, rx * 0.95, ry * 0.75, 200, 340, 6.0)
        line([(mx, my - 16), (mx, my - 8)], 3.2)
        a, b = P(mx - mw * 0.85, my - 22), P(mx + mw * 0.85, my + 16)
        d.chord([a, b], 0, 180, fill=face["mouth_in"], outline=ink, width=int(3 * SS))
        ell(mx, my + 9, mw * 0.42, 5, fill=face["tongue"])
    elif expr == "Determined":
        open_eyes(1.0, 0.78)
        for i, (ex, ey) in enumerate(eyes):
            s = 1 if i == 0 else -1          # inner end (toward the nose) lower
            line([(ex - s * rx * 1.1, ey - ry * 1.25), (ex + s * rx * 0.9, ey - ry * 0.75)], 4.4)
        line([(mx, my - 16), (mx, my - 5)], 3.2)
        line([(mx - mw * 0.55, my - 1), (mx + mw * 0.55, my - 1)], 3.4)
    elif expr == "Surprised":
        open_eyes(1.12, 1.12)
        for i, (ex, ey) in enumerate(eyes):
            arc(ex, ey - ry * 1.55, rx * 0.9, ry * 0.35, 200, 340, 3.2)
        line([(mx, my - 16), (mx, my - 10)], 3.2)
        ell(mx, my + 1, mw * 0.32, 9, fill=face["mouth_in"], outline=ink, width=int(3 * SS))
    return im.resize((CELL, CELL), Image.LANCZOS)


def painted_sheet(spec, repo):
    """Cells built FROM the painted face (image-to-3D albedo): Neutral = the original pixels under
    a feathered feature mask (no visible change), the other expressions inpaint the eyes / mouth
    and repaint them in the painting's ink, so the owner's art style is kept."""
    from PIL import ImageChops, ImageFilter
    face = spec["face"]
    alb = Image.open(f"{repo}/{spec['albedo']}").convert("RGB")
    x0, y0, x1, y1 = face["rect"]
    C = alb.crop((x0, y0, x1, y1))
    W, H = C.size
    ink = tuple(int(face["ink"][i:i + 2], 16) for i in (1, 3, 5))
    feat = []                                    # (cx, cy, rx, ry) in crop pixels
    for k in ("eye_R", "eye_L"):
        ex, ey = face[k]
        feat.append((ex - x0, ey - y0, face["eye_size"][0] + 20, face["eye_size"][1] + 18))
    mx, my = face["mouth"]
    feat.append((mx - x0, my - y0, face["mouth_w"] + 18, face.get("mouth_h", 30)))

    def ell_mask(items, feather=8):
        m = Image.new("L", (W, H), 0)
        d = ImageDraw.Draw(m)
        for cx, cy, rx, ry in items:
            d.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=255)
        return m.filter(ImageFilter.GaussianBlur(feather)) if feather else m

    def inpaint(img, items):
        hard = ell_mask(items, 0)
        f = img.copy()
        for cx, cy, rx, ry in items:      # seed with the ring colour around each feature
            ring = ell_mask([(cx, cy, rx + 10, ry + 10)], 0)
            ring = ImageChops.subtract(ring, ell_mask([(cx, cy, rx, ry)], 0))
            stat = [0, 0, 0, 0]
            px, rp = img.load(), ring.load()
            for y in range(max(0, int(cy - ry - 11)), min(H, int(cy + ry + 11))):
                for x in range(max(0, int(cx - rx - 11)), min(W, int(cx + rx + 11))):
                    if rp[x, y]:
                        c = px[x, y]
                        stat = [stat[0] + c[0], stat[1] + c[1], stat[2] + c[2], stat[3] + 1]
            n = max(stat[3], 1)
            ImageDraw.Draw(f).ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=tuple(v // n for v in stat[:3]))
        for _ in range(60):               # diffuse the surroundings in
            f = Image.composite(f.filter(ImageFilter.GaussianBlur(5)), img, hard)
        return f

    clean = inpaint(C, feat)
    SSx = 3

    def strokes(base, draw_fn):
        big = base.resize((W * SSx, H * SSx), Image.LANCZOS)
        d = ImageDraw.Draw(big)
        P = lambda x, y: (x * SSx, y * SSx)  # noqa: E731
        draw_fn(d, P)
        return big.resize((W, H), Image.LANCZOS).filter(ImageFilter.GaussianBlur(1.0))

    eyes = [(f[0], f[1]) for f in feat[:2]]
    erx, ery = face["eye_size"]
    mcx, mcy = mx - x0, my - y0
    mw = face["mouth_w"]

    def arc(d, P, cx, cy, rx, ry, a0, a1, w, col=ink):
        d.arc([P(cx - rx, cy - ry), P(cx + rx, cy + ry)], a0, a1, fill=col, width=int(w * SSx))

    def keep(img, items):            # original pixels for these features
        return Image.composite(C, img, ell_mask(items, 4))

    cells = {}
    cells["Neutral"] = C
    cells["Blink"] = keep(strokes(clean, lambda d, P: [arc(d, P, ex, ey - 2, erx * 1.05, ery * 0.55, 15, 165, 7) for ex, ey in eyes]), feat[2:])

    def happy(d, P):
        for ex, ey in eyes:
            arc(d, P, ex, ey + 12, erx * 1.0, ery * 0.8, 200, 340, 8)
        top = mcy - 14
        d.chord([P(mcx - mw * 0.75, top - 34), P(mcx + mw * 0.75, top + 40)], 0, 180,
                fill=tuple(int(c, 16) for c in (face["mouth_in"][1:3], face["mouth_in"][3:5], face["mouth_in"][5:7])),
                outline=ink, width=int(6 * SSx))
        d.ellipse([P(mcx - mw * 0.32, top + 18), P(mcx + mw * 0.32, top + 38)],
                  fill=tuple(int(c, 16) for c in (face["tongue"][1:3], face["tongue"][3:5], face["tongue"][5:7])))
    cells["Happy"] = strokes(clean, happy)

    def determined(d, P):
        for i, (ex, ey) in enumerate(eyes):
            s_ = 1 if i == 0 else -1     # inner end (towards the nose) lower
            d.line([P(ex - s_ * erx * 1.3, ey - ery * 1.15), P(ex + s_ * erx * 1.0, ey - ery * 0.55)],
                   fill=ink, width=int(8 * SSx))
        d.line([P(mcx - mw * 0.45, mcy - 2), P(mcx + mw * 0.45, mcy - 2)], fill=ink, width=int(6 * SSx))
    def curious(d, P):
        # squeezed-shut eyes (> <) and a small pursed mouth (turnaround "CURIOSITY")
        for i, (ex, ey) in enumerate(eyes):
            s_ = 1 if i == 0 else -1
            d.line([P(ex - s_ * erx * 0.9, ey - ery * 0.55), P(ex + s_ * erx * 0.6, ey), P(ex - s_ * erx * 0.9, ey + ery * 0.45)],
                   fill=ink, width=int(7 * SSx), joint="curve")
        d.arc([P(mcx - mw * 0.22, mcy - 2), P(mcx + mw * 0.22, mcy + 18)], 200, 340, fill=ink, width=int(6 * SSx))
    if face.get("determined_style") == "squint":
        det = strokes(clean, curious)
    else:
        det = strokes(keep(clean, feat[:2]), determined)
    cells["Determined"] = det

    def surprised(d, P):
        d.ellipse([P(mcx - 16, mcy - 22), P(mcx + 16, mcy + 14)],
                  fill=tuple(int(c, 16) for c in (face["mouth_in"][1:3], face["mouth_in"][3:5], face["mouth_in"][5:7])),
                  outline=ink, width=int(5 * SSx))
        for ex, ey in eyes:
            arc(d, P, ex, ey - ery * 1.45, erx * 0.9, ery * 0.35, 200, 340, 5)
    sur = clean.copy()
    if face.get("surprised_eyes") == "drawn":
        # slit-eyed animals (capybara): round white eyes with a dark pupil, drawn in the ink
        def round_eyes(d, P):
            for ex, ey in eyes:
                r = max(erx, ery) * 0.8
                d.ellipse([P(ex - r, ey - r), P(ex + r, ey + r)], fill=(250, 244, 232), outline=ink, width=int(5 * SSx))
                d.ellipse([P(ex - r * 0.45, ey - r * 0.4), P(ex + r * 0.45, ey + r * 0.5)], fill=ink)
                d.ellipse([P(ex - r * 0.3, ey - r * 0.3), P(ex - r * 0.05, ey - r * 0.05)], fill=(255, 255, 255))
        sur = strokes(sur, round_eyes)
    for ex, ey in (eyes if face.get("surprised_eyes") != "drawn" else []):   # painted eye x 1.18
        bx = (int(ex - erx - 6), int(ey - ery - 6), int(ex + erx + 6), int(ey + ery + 6))
        e = C.crop(bx)
        e2 = e.resize((int(e.width * 1.18), int(e.height * 1.18)), Image.LANCZOS)
        m2 = ell_mask([(e2.width / 2, e2.height / 2, e2.width / 2 - 4, e2.height / 2 - 4)], 0).crop((0, 0, e2.width, e2.height))
        m2 = Image.new("L", e2.size, 0)
        ImageDraw.Draw(m2).ellipse([4, 4, e2.width - 4, e2.height - 4], fill=255)
        m2 = m2.filter(ImageFilter.GaussianBlur(3))
        sur.paste(e2, (int(ex - e2.width / 2), int(ey - e2.height / 2)), m2)
    cells["Surprised"] = strokes(sur, surprised)

    # expressions the animal's turnaround does not show fall back to its painted Neutral
    for e in face.get("neutral_for", []):
        cells[e] = C
    alpha = ell_mask(feat, 7)
    cell = face.get("cell", 512)
    sheet = Image.new("RGBA", (cell * 4, cell * 4), (*ink, 0))
    for i, e in enumerate(EXPRESSIONS):
        rgba = cells[e].convert("RGBA")
        rgba.putalpha(alpha)
        sheet.paste(rgba.resize((cell, cell), Image.LANCZOS), ((i % 4) * cell, (i // 4) * cell))
    return sheet


def main(spec_path, out_path):
    spec = json.load(open(spec_path))
    face = spec["face"]
    if face.get("mode") == "painted":
        import os
        repo = os.path.abspath(os.environ.get("CHAR_REPO", os.getcwd()))   # "albedo" is relative to it
        painted_sheet(spec, repo).save(out_path)
        print("face sheet (painted)", out_path, EXPRESSIONS)
        return
    sheet = Image.new("RGBA", (CELL * 4, CELL * 4), (0, 0, 0, 0))
    for i, e in enumerate(EXPRESSIONS):
        sheet.paste(draw_cell(face, e), ((i % 4) * CELL, (i // 4) * CELL))
    # premultiply-safe edges: give transparent texels the ink colour so mip/bilinear never darken
    px = sheet.load()
    ink = Image.new("RGB", (1, 1), face["ink"]).getpixel((0, 0))
    for y in range(sheet.height):
        for x in range(sheet.width):
            if px[x, y][3] == 0:
                px[x, y] = (*ink, 0)
    sheet.save(out_path)
    print("face sheet", out_path, EXPRESSIONS)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
