# mask_view.py img.png x0,y0,x1,y1 [...]  -> zero alpha inside ellipses (drawn arm over torso in the side view)
import sys
from PIL import Image, ImageDraw
im = Image.open(sys.argv[1]); a = im.getchannel('A'); d = ImageDraw.Draw(a)
for b in sys.argv[2:]: d.ellipse([int(v) for v in b.split(',')], fill=0)
im.putalpha(a); im.save(sys.argv[1])
