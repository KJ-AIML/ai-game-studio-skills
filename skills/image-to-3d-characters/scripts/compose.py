# compose.py out.png "Title" --top a.png b.png ... --bottom c.png d.png ...  (rows scaled to same height; transparent -> gray)
import sys
from PIL import Image, ImageDraw, ImageFont
args = sys.argv[1:]; out, title = args[0], args[1]
rows = []; cur = None
for x in args[2:]:
    if x.startswith('--'): cur = []; rows.append((x[2:], cur))
    else: cur.append(x)
H = 520
def load(p):
    im = Image.open(p).convert('RGBA'); bg = Image.new('RGBA', im.size, (150, 150, 155, 255)); bg.alpha_composite(im)
    bb = im.getchannel('A').getbbox() if im.getchannel('A').getextrema()[0] < 255 else None
    im = bg.convert('RGB')
    if bb:  # pad transparent crops a bit
        im = im.crop((max(bb[0]-20,0), max(bb[1]-20,0), min(bb[2]+20,im.width), min(bb[3]+20,im.height)))
    return im.resize((int(im.width*H/im.height), H), Image.LANCZOS)
R = [(lab, [load(p) for p in ps]) for lab, ps in rows]
W = max(sum(i.width for i in ims) + 10*len(ims) for _, ims in R) + 200
sheet = Image.new('RGB', (W, 60 + len(R)*(H+20)), (235, 232, 225)); d = ImageDraw.Draw(sheet)
try: f = ImageFont.truetype('/System/Library/Fonts/Supplemental/Arial.ttf', 30); fs = ImageFont.truetype('/System/Library/Fonts/Supplemental/Arial.ttf', 22)
except Exception: f = fs = None
d.text((15, 12), title, fill=(20, 20, 20), font=f)
y = 60
for lab, ims in R:
    d.text((10, y + H//2), lab, fill=(40, 40, 40), font=fs); x = 200
    for im in ims: sheet.paste(im, (x, y)); x += im.width + 10
    y += H + 20
sheet.save(out); print(out, sheet.size)
