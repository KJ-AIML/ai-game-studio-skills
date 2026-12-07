# fit_proj.py <dir>: refine per-view bbox (scale/offset) by silhouette IoU against the mesh projection dumped to <dir>/p_<view>.npy
import numpy as np, json, sys, scipy.ndimage as nd
from PIL import Image
d = sys.argv[1]; meta = json.load(open(f'{d}/proj.json')); new = {}
for n in ('front', 'left', 'back'):
    m = meta[n]; im = Image.open(f'{d}/proj_{n}.png'); w, h = im.size
    a = np.array(Image.open(f'{d}/proj_{n}.png'))[..., 3] > 0
    uv = np.load(f'{d}/p_{n}.npy'); px = uv[:, 0]*w; py = (1-uv[:, 1])*h
    cx = (m['x0']+m['x1'])/2; cy = (m['y0']+m['y1'])/2; best = (0,)
    for s in np.linspace(0.95, 1.05, 11):
        for sy in np.linspace(0.97, 1.03, 7):
            for dx in range(-16, 17, 4):
                for dy in range(-16, 17, 4):
                    x = ((px-cx)*s+cx+dx).astype(int).clip(0, w-1); y = ((py-cy)*s*sy+cy+dy).astype(int).clip(0, h-1)
                    mk = np.zeros((h, w), bool); mk[y, x] = True; mk = nd.binary_closing(mk, iterations=3)
                    iou = (mk & a).sum()/(mk | a).sum()
                    if iou > best[0]: best = (iou, s, sy, dx, dy)
    iou, s, sy, dx, dy = best; print(n, [round(float(v), 3) for v in best])
    hw = (m['x1']-m['x0'])/2*s; hh = (m['y1']-m['y0'])/2*s*sy
    new[n] = dict(m, x0=cx+dx-hw, x1=cx+dx+hw, y0=cy+dy-hh, y1=cy+dy+hh)
json.dump(new, open(f'{d}/proj.json', 'w'), indent=1)
