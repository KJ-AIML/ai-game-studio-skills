# erase_poly.py src_rgba.png dst_rgba.png in_out.png "x,y x,y ..." [...]
import sys, numpy as np, scipy.ndimage as nd
from PIL import Image, ImageDraw
im = Image.open(sys.argv[1]).convert('RGBA'); al = im.getchannel('A'); d = ImageDraw.Draw(al)
for poly in sys.argv[4:]:
    d.polygon([tuple(int(v) for v in p.split(',')) for p in poly.split()], fill=0)
a = np.array(im); a[..., 3] = np.array(al)
m = a[..., 3] > 20; lab, n = nd.label(m); sz = nd.sum(np.ones_like(lab), lab, range(1, n+1))
keep = np.isin(lab, [i+1 for i, z in enumerate(sz) if z > 0.08*sz.max()])
a[..., 3] = np.where(keep, a[..., 3], 0)
r = Image.fromarray(a); r.save(sys.argv[2])
r = r.crop(r.getbbox()); S = int(max(r.size)*1.12); q = Image.new('RGBA', (S, S), (0, 0, 0, 0))
q.paste(r, ((S-r.width)//2, (S-r.height)//2), r); q.resize((1024, 1024), Image.LANCZOS).save(sys.argv[3])
