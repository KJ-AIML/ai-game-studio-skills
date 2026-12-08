#!/usr/bin/env python3
"""Crop a region of a capture and enlarge it with nearest-neighbour, so evidence shows the real
pixels (no extra blur from the zoom). Use 200 % for routine audit crops, up to 400 % for edges.
usage: crop_zoom.py src.png out.png x y w h [zoom=2]   (x, y, w, h in source pixels)
       crop_zoom.py src.png out.png 0.40,0.55,0.20,0.25 [zoom]   (fractions of the image)
Save crops as PNG (lossless); full-screen evidence may be JPG q84.
"""
import sys

from PIL import Image

if len(sys.argv) < 4 or sys.argv[1] in ("-h", "--help"):
    sys.exit(__doc__)
src, out = sys.argv[1], sys.argv[2]
im = Image.open(src).convert("RGB")
rest = sys.argv[3:]
if "," in rest[0]:
    fx, fy, fw, fh = map(float, rest[0].split(","))
    x, y, w, h = fx * im.width, fy * im.height, fw * im.width, fh * im.height
    z = float(rest[1]) if len(rest) > 1 else 2.0
else:
    x, y, w, h = map(float, rest[:4])
    z = float(rest[4]) if len(rest) > 4 else 2.0
crop = im.crop((int(x), int(y), int(x + w), int(y + h)))
crop = crop.resize((max(1, int(crop.width * z)), max(1, int(crop.height * z))), Image.NEAREST)
crop.save(out)
print(out, crop.size)
