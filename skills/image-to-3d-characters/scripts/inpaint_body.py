# inpaint_body.py proj_left.png out.png x0,y0,x1,y1 ...  : arm-free side view (ellipse regions inpainted, alpha kept)
import sys, numpy as np, cv2
from PIL import Image, ImageDraw
im = Image.open(sys.argv[1]).convert('RGBA'); a = np.array(im)
m = Image.new('L', im.size, 0); d = ImageDraw.Draw(m)
for b in sys.argv[3:]: d.ellipse([int(v) for v in b.split(',')], fill=255)
mk = np.array(m)
rgb = cv2.inpaint(np.ascontiguousarray(a[..., :3]), mk, 6, cv2.INPAINT_TELEA)
a[..., :3] = rgb; a[..., 3] = np.maximum(a[..., 3], np.where(mk > 0, a[..., 3], 0))
Image.fromarray(a).save(sys.argv[2])
