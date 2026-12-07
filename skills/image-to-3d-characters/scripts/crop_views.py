# crop_views.py sheet.png outdir name front=x0,y0,x1,y1 left=... back=...
# -> outdir/<name>_<view>_rgba.png (2x, bg removed, small components dropped) and outdir/in_<view>.png (1024 square for Hunyuan)
import sys, numpy as np, scipy.ndimage as nd
from PIL import Image
from rembg import remove, new_session
sheet, od, name = sys.argv[1:4]
im = Image.open(sheet).convert('RGB'); s = new_session('birefnet-general')
for arg in sys.argv[4:]:
    k, b = arg.split('='); b = tuple(int(v) for v in b.split(','))
    c = im.crop(b); c = c.resize((c.width*2, c.height*2), Image.LANCZOS)
    o = np.array(remove(c, session=s))
    al = o[..., 3] > 20
    al = nd.binary_opening(al, iterations=2)  # kills 1-2 px guide lines
    lab, n = nd.label(al); sz = nd.sum(np.ones_like(lab), lab, range(1, n+1))
    keep = np.isin(lab, [i+1 for i, z in enumerate(sz) if z > 0.08*sz.max()]) if k != 'left' else (lab == int(np.argmax(sz))+1)
    o[..., 3] = np.where(nd.binary_dilation(keep, iterations=2), o[..., 3], 0)
    r = Image.fromarray(o); r.save(f'{od}/{name}_{k}_rgba.png')
    r = r.crop(r.getbbox()); S = int(max(r.size)*1.12); q = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    q.paste(r, ((S-r.width)//2, (S-r.height)//2), r); q.resize((1024, 1024), Image.LANCZOS).save(f'{od}/in_{k}.png')
    print(k, n, r.size)
