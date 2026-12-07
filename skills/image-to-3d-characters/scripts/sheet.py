import sys
from PIL import Image
out = sys.argv[1]; ims = [Image.open(f).convert('RGBA') for f in sys.argv[2:]]
H = max(i.height for i in ims); W = sum(i.width for i in ims)
s = Image.new('RGB', (W, H), (255, 0, 255)); x = 0
for i in ims: s.paste(i, (x, 0), i); x += i.width
s.save(out)
