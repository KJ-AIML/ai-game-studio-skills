# Clean RGBA view crops: keep big components, record alpha bbox, bleed colors outward. Writes proj_<name>.png + json.
import sys, json, numpy as np, scipy.ndimage as nd
from PIL import Image
out = {}
for arg in sys.argv[2:]:
    name, path = arg.split('=')
    a = np.array(Image.open(path).convert('RGBA')).astype(np.float32)
    al = a[..., 3] > 127
    lab, n = nd.label(al); sizes = nd.sum(np.ones_like(lab), lab, range(1, n+1))
    keep = np.isin(lab, [i+1 for i, s in enumerate(sizes) if s > 0.05*sizes.max()])
    ys, xs = np.nonzero(keep)
    out[name] = dict(w=a.shape[1], h=a.shape[0], x0=int(xs.min()), x1=int(xs.max()+1), y0=int(ys.min()), y1=int(ys.max()+1))
    core = nd.binary_erosion(keep, iterations=2)  # drop anti-aliased fringe
    idx = nd.distance_transform_edt(~core, return_distances=False, return_indices=True)
    rgb = a[..., :3][idx[0], idx[1]]
    Image.fromarray(np.dstack([rgb, keep*255]).astype(np.uint8)).save(f'{sys.argv[1]}_{name}.png')
json.dump(out, open(f'{sys.argv[1]}.json', 'w'), indent=1); print(out)
