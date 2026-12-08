#!/usr/bin/env python3
"""Softness / "clay" metrics: why a render reads hard and CG next to a soft painted concept.

Companion to image_stats.py (tone + palette). This adds edge hardness, outline darkness and
micro-detail, the numbers that explained PolyDock's "refs look like clay, ours look hard":
crushed darks (p05 29 vs 73), ink-black outlines (line L 45–52 vs 68), candy chroma (sat 0.61 vs
0.40), a 2-tone terminator (edge_sharp_mid 0.424 vs 0.375) and flat ground (flat_detail 2.4 vs 6.6).

usage: softness_metrics.py label=path[@x0,y0,x1,y1][#long] ...
  crop in 0..1 fractions; every image is resized so the crop's long side = 1000 px (or #long),
  so edge metrics compare at equal scale. Crop the concept and the capture to the same content
  (same character height, HUD bands removed). Prints a markdown table.

Columns:
  luma               p05/median/p95 Rec.709 (0..255)
  sat                mean HSV saturation
  warm_RmB           mean(R-B) of mid-tones (0.25 < L < 0.75)
  dark15             mean colour + hue of the darkest 15 % (shadow hue: mauve/blue vs olive)
  edge_sharp_strong  sharpness of the strongest 5 % edges (1 = hard step); "softness" of a painted
                     ref usually does NOT come from blur, this stays similar
  edge_sharp_mid     sharpness of mid-strength edges (terminators, cast shadows): the toon ramp
  grad_p99           99th percentile gradient
  line_pct / line_col / line_w_px  thin dark lines (outline/ink): share, colour + luma, width
  flat_detail        std of high-pass in flat areas x1000 (micro-detail, brush/stamp texture)
  flat_chroma_var    colour variation in flat areas x1000

Dependencies: numpy, scipy, Pillow (`uv run --with numpy --with scipy --with pillow python ...`).
"""
import sys, colorsys
import numpy as np
from PIL import Image
from scipy import ndimage as nd

def load(spec):
    long = 1000
    if '#' in spec:
        spec, long = spec.split('#'); long = int(long)
    path, crop = (spec.split('@') + [None])[:2]
    im = Image.open(path).convert('RGB')
    if crop:
        x0, y0, x1, y1 = map(float, crop.split(','))
        W, H = im.size
        im = im.crop((int(x0*W), int(y0*H), int(x1*W), int(y1*H)))
    W, H = im.size
    s = float(long) / max(W, H)
    im = im.resize((int(W*s), int(H*s)), Image.LANCZOS)
    return np.asarray(im).astype(np.float32) / 255.0

def hsv(a):
    mx = a.max(-1); mn = a.min(-1)
    s = np.where(mx > 1e-4, (mx-mn)/np.maximum(mx, 1e-4), 0)
    return s, mx

def hue_of(rgb):
    h, s, v = colorsys.rgb_to_hsv(*rgb)
    return h*360

def metrics(a):
    L = a @ np.array([0.2126, 0.7152, 0.0722], np.float32)
    s, v = hsv(a)
    out = {}
    p05, p50, p95 = np.percentile(L*255, [5, 50, 95])
    out['luma'] = '%d/%d/%d' % (p05, p50, p95)
    out['sat'] = float(s.mean())
    # warmth: mean (R-B) of mid-tones
    mid = (L > 0.25) & (L < 0.75)
    out['warm_RmB'] = float((a[..., 0]-a[..., 2])[mid].mean())
    # shadow colour = darkest 15 %
    thr = np.percentile(L, 15)
    d = a[L <= thr].mean(0)
    out['dark15'] = '#%02x%02x%02x h%d' % (*(d*255).astype(int), hue_of(d))
    # edge hardness: gradient ratio sharp vs blurred (sigma 1.5); 1 = already soft
    g = np.hypot(nd.sobel(L, 0), nd.sobel(L, 1))
    Lb = nd.gaussian_filter(L, 1.5)
    gb = np.hypot(nd.sobel(Lb, 0), nd.sobel(Lb, 1))
    strong = g > np.percentile(g, 95)
    rng7 = nd.maximum_filter(L, 7) - nd.minimum_filter(L, 7)
    sharp = g / np.maximum(4.0*rng7, 1e-3)
    out['edge_sharp_strong'] = float(sharp[strong].mean())
    medm = (g > np.percentile(g, 70)) & (g <= np.percentile(g, 92)) & (rng7 > 0.08)
    out['edge_sharp_mid'] = float(sharp[medm].mean())
    out['grad_p99'] = float(np.percentile(g, 99))
    # outline: thin dark lines = pixels >= 0.18 darker than their 7x7 median, and dark
    med = nd.median_filter(L, size=7)
    line = (med - L > 0.18) & (L < 0.35)
    out['line_pct'] = float(line.mean()*100)
    if line.any():
        lc = a[line].mean(0)
        out['line_col'] = '#%02x%02x%02x L%d' % (*(lc*255).astype(int), int(L[line].mean()*255))
    else:
        out['line_col'] = '-'
    # line width: mean thickness of line blobs = area / skeleton-ish (area / (perimeter/2))
    if line.any():
        er = nd.binary_erosion(line)
        perim = (line & ~er).sum()
        out['line_w_px'] = float(2*line.sum()/max(perim, 1))
    else:
        out['line_w_px'] = 0.0
    # micro detail in flats: std of high-pass (L - blur4) where gradient of blur8 is low
    hp = L - nd.gaussian_filter(L, 3)
    flat = nd.gaussian_filter(g, 4) < np.percentile(nd.gaussian_filter(g, 4), 40)
    out['flat_detail'] = float(hp[flat].std()*1000)
    # colour variation inside flats: std of chroma (a - L) after blur 2, in flats
    ch = nd.gaussian_filter(a - L[..., None], (2, 2, 0))
    out['flat_chroma_var'] = float(ch[flat].std(0).mean()*1000)
    return out

if len(sys.argv) < 2 or sys.argv[1] in ("-h", "--help"):
    print(__doc__)
    sys.exit(0)
rows = []
for spec in sys.argv[1:]:
    label, path = spec.split('=', 1)
    rows.append((label, metrics(load(path))))
keys = list(rows[0][1].keys())
print('| shot | ' + ' | '.join(keys) + ' |')
print('|' + '---|'*(len(keys)+1))
for label, m in rows:
    cells = [('%.3f' % v) if isinstance(v, float) else str(v) for v in m.values()]
    print('| ' + label + ' | ' + ' | '.join(cells) + ' |')
