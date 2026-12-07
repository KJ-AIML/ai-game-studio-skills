# erase_regions.py rgba.png in_out.png x0,y0,x1,y1 ... : zero alpha in rects, keep largest-ish comps, rewrite rgba + 1024 square input
import sys, numpy as np, scipy.ndimage as nd
from PIL import Image
a = np.array(Image.open(sys.argv[1]))
for b in sys.argv[3:]:
    x0, y0, x1, y1 = [int(v) for v in b.split(',')]; a[y0:y1, x0:x1, 3] = 0
al = a[..., 3] > 20; lab, n = nd.label(al); sz = nd.sum(np.ones_like(lab), lab, range(1, n+1))
keep = np.isin(lab, [i+1 for i, z in enumerate(sz) if z > 0.08*sz.max()])
a[..., 3] = np.where(nd.binary_dilation(keep, iterations=1), a[..., 3], 0)
r = Image.fromarray(a); r.save(sys.argv[1])
r = r.crop(r.getbbox()); S = int(max(r.size)*1.12); q = Image.new('RGBA', (S, S), (0, 0, 0, 0))
q.paste(r, ((S-r.width)//2, (S-r.height)//2), r); q.resize((1024, 1024), Image.LANCZOS).save(sys.argv[2])
