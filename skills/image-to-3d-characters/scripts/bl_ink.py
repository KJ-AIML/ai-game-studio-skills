# Ink pass: stamp the FRONT concept's dark line work (eyes, nose, mouth) into the face island of the albedo.
# blender -b finish/<id>_finish.blend --factory-startup --python-exit-code 1 -P bl_ink.py -- proj_prefix albedo.png out.glb [lum_thr] [edge_px]
import bpy, sys, os, json, numpy as np
a = sys.argv[sys.argv.index('--')+1:]; pref, alb, out_glb = a[0], a[1], a[2]
THR = float(a[3]) if len(a) > 3 else 0.33; EDGE = int(a[4]) if len(a) > 4 else 14
meta = json.load(open(pref + '.json'))['front']
low = bpy.data.objects[os.environ['I3D_ID']]; hi = bpy.data.objects['HIGH']
HV = np.array([v.co for v in hi.data.vertices]); mn, mx = HV.min(0), HV.max(0)
fr = json.load(open(os.path.join(os.path.dirname(alb), 'face_island.json')))['face_rect_uv_xmin_ymin_xmax_ymax']
me = low.data; uvl = me.uv_layers['UVMap']
U = np.zeros(len(me.loops)*2); uvl.data.foreach_get('uv', U); U = U.reshape(-1, 2)
li = np.zeros(len(me.loops), int); me.loops.foreach_get('vertex_index', li)
P = np.array([v.co for v in me.vertices])[li]
inr = (U[:, 0] >= fr[0]-1e-4) & (U[:, 0] <= fr[2]+1e-4) & (U[:, 1] >= fr[1]-1e-4) & (U[:, 1] <= fr[3]+1e-4)
pn = np.zeros(len(me.polygons)*3); me.polygons.foreach_get('normal', pn); pn = pn.reshape(-1, 3)
lp = np.zeros(len(me.loops), int)
for poly in me.polygons: lp[poly.loop_start:poly.loop_start+poly.loop_total] = poly.index
sel = inr & (pn[lp, 1] < -0.2)
for _ in range(6):   # robust affine fit uv -> (x, z), dropping loops of other islands inside the rect
    A = np.c_[U[sel], np.ones(sel.sum())]
    cx = np.linalg.lstsq(A, P[sel, 0], rcond=None)[0]; cz = np.linalg.lstsq(A, P[sel, 2], rcond=None)[0]
    Af = np.c_[U, np.ones(len(U))]; r = np.hypot(Af @ cx - P[:, 0], Af @ cz - P[:, 2])
    sel = sel & (r < max(0.004, np.percentile(r[sel], 80)))
A = np.c_[U[sel], np.ones(sel.sum())]
err = np.abs(A @ cx - P[sel, 0]).max(), np.abs(A @ cz - P[sel, 2]).max()
print('RESULT fit loops', int(sel.sum()), 'of', int(inr.sum()))
print('RESULT uv->xz fit max err (m)', [round(float(e), 5) for e in err])
img = bpy.data.images.load(alb); W, H = img.size
px = np.array(img.pixels[:], dtype=np.float32).reshape(H, W, 4)
fimg = bpy.data.images.load(pref + '_front.png'); fw, fh = fimg.size
fp = np.array(fimg.pixels[:], dtype=np.float32).reshape(fh, fw, 4)   # bottom-up rows
# interior mask of the drawing (no silhouette outline)
def erode(m, it):
    for _ in range(it):
        q = m.copy(); q[1:] &= m[:-1]; q[:-1] &= m[1:]; q[:, 1:] &= m[:, :-1]; q[:, :-1] &= m[:, 1:]; m = q
    return m
def blur(a):
    p = np.pad(a, 1, mode='edge'); return sum(p[1+dy:1+dy+a.shape[0], 1+dx:1+dx+a.shape[1]] for dy in (-1, 0, 1) for dx in (-1, 0, 1)) / 9
inner = erode(fp[..., 3] > 0.5, EDGE)
x0, x1 = int(fr[0]*W), int(np.ceil(fr[2]*W)); y0, y1 = int(fr[1]*H), int(np.ceil(fr[3]*H))
uu, vv = np.meshgrid((np.arange(x0, x1)+0.5)/W, (np.arange(y0, y1)+0.5)/H)
X = cx[0]*uu + cx[1]*vv + cx[2]; Z = cz[0]*uu + cz[1]*vv + cz[2]
t = (X-mn[0])/(mx[0]-mn[0]); upx = meta['x0'] + t*(meta['x1']-meta['x0'])
vpx = meta['y0'] + (mx[2]-Z)/(mx[2]-mn[2])*(meta['y1']-meta['y0'])
ix = np.clip(upx.astype(int), 0, fw-1); iy = np.clip((fh-1-vpx).astype(int), 0, fh-1)   # to bottom-up rows
src = fp[iy, ix]; lum = src[..., :3] @ np.array([0.2126, 0.7152, 0.0722])
covered = px[y0:y1, x0:x1, :3].sum(-1) > 0.02          # texel belongs to an island
ink = np.clip((THR - lum) / 0.12, 0, 1) * inner[iy, ix] * covered
ink = blur(ink)
reg = px[y0:y1, x0:x1, :3]
px[y0:y1, x0:x1, :3] = reg * (1-ink[..., None]) + np.minimum(reg, src[..., :3]) * ink[..., None]
print('RESULT ink_texels', int((ink > 0.5).sum()))
img.pixels[:] = px.ravel(); img.filepath_raw = alb; img.file_format = 'PNG'; img.save()
for n in low.data.materials[0].node_tree.nodes:
    if n.type == 'TEX_IMAGE': n.image = img
for o in bpy.context.view_layer.objects: o.select_set(o is low)
bpy.context.view_layer.objects.active = low
bpy.ops.export_scene.gltf(filepath=out_glb, use_selection=True, export_format='GLB', export_yup=True, export_apply=True, export_tangents=True)
print('RESULT exported', out_glb)
