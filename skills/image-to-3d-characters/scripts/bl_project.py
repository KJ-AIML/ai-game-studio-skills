# Project concept turnaround views onto a generated mesh (orthographic, visibility + normal weighted).
# blender -b --factory-startup --python-exit-code 1 -P bl_project.py -- in.glb proj_prefix out.blend [decimate_faces]
import bpy, bmesh, sys, json, math, os, numpy as np, mathutils
from mathutils.bvhtree import BVHTree
a = sys.argv[sys.argv.index('--')+1:]
src, pref, outblend = a[0], a[1], a[2]; target_faces = int(a[3]) if len(a) > 3 else 250000
meta = json.load(open(pref + '.json'))
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
ob = [o for o in bpy.context.scene.objects if o.type == 'MESH'][0]
bpy.context.view_layer.objects.active = ob; ob.select_set(True)
for o in bpy.context.scene.objects:
    if o is not ob: o.select_set(False)
bpy.ops.object.parent_clear(type='CLEAR_KEEP_TRANSFORM'); bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
for o in [o for o in bpy.context.scene.objects if o is not ob]: bpy.data.objects.remove(o)
# normalize: height 1.1 m, feet at z=0, centered in x/y
me = ob.data
co = np.array([v.co for v in me.vertices]); mn, mx = co.min(0), co.max(0); HEIGHT = float(os.environ.get('I3D_HEIGHT', '1.1')); s = HEIGHT / (mx[2]-mn[2])
me.transform(mathutils.Matrix.Scale(s, 4) @ mathutils.Matrix.Translation((-(mn[0]+mx[0])/2, -(mn[1]+mx[1])/2, -mn[2])))
if os.environ.get('I3D_DELETE_BOX'):   # remove generation artifacts (thin fins) before anything else
    import bmesh as _bm
    b = [float(v) for v in os.environ['I3D_DELETE_BOX'].split(',')]
    bm_ = _bm.new(); bm_.from_mesh(me)
    dv = [v for v in bm_.verts if b[0] < v.co.x < b[1] and b[2] < v.co.y < b[3] and b[4] < v.co.z < b[5]]
    _bm.ops.delete(bm_, geom=dv, context='VERTS'); bm_.to_mesh(me); bm_.free(); me.update()
    print('RESULT deleted_verts', len(dv))
nf = len(me.polygons)
if nf > target_faces:
    m = ob.modifiers.new('dec', 'DECIMATE'); m.ratio = target_faces / nf
    bpy.ops.object.modifier_apply(modifier='dec')
ob.name = 'HIGH'; me = ob.data
for p in me.polygons: p.use_smooth = True
me.update()
V = np.array([v.co for v in me.vertices]); N = np.array([v.normal for v in me.vertices])
mn, mx = V.min(0), V.max(0)
bvh = BVHTree.FromObject(ob, bpy.context.evaluated_depsgraph_get())
views = {  # name: (dir to camera, image, u from coords)
    'front': ((0, -1, 0), 'front'), 'back': ((0, 1, 0), 'back'),
    'left': ((1, 0, 0), 'left'), 'right': ((-1, 0, 0), 'left')}
ARM_X = float(os.environ.get('I3D_ARM_X', '0'))
if ARM_X > 0 and os.path.exists(pref + '_leftbody.png'):
    views['left_b'] = ((1, 0, 0), 'leftbody'); views['right_b'] = ((-1, 0, 0), 'leftbody')
    meta['leftbody'] = meta['left']
def visible(d):
    d = mathutils.Vector(d); out = np.zeros(len(V), bool)
    for i, (p, n) in enumerate(zip(V, N)):
        h = bvh.ray_cast(mathutils.Vector(p) + mathutils.Vector(n) * 0.002 + d * 0.001, d)
        out[i] = h[0] is None
    return out
W = {}
K = 3.0
for k, (d, img) in views.items():
    dot = np.clip(N @ np.array(d, float), 0, 1)
    W[k] = (dot ** K) * visible(d)
# fallback for vertices seen by no view: best-facing view ignoring occlusion (small weight)
if 'left_b' in views:
    t = np.clip((np.abs(V[:, 0]) - (ARM_X - 0.02)) / 0.04, 0, 1)   # 0 on the body, 1 on the arms
    for k in ('left', 'right'): W[k] = W[k] * t
    for k in ('left_b', 'right_b'): W[k] = W[k] * (1 - t)
tot = sum(W.values()); miss = tot < 1e-4
for k, (d, img) in views.items():
    W[k][miss] = (np.clip(N[miss] @ np.array(d, float), 0, 1) + 0.05) ** K
print('RESULT unseen_vertex_pct', round(100 * miss.mean(), 2))
# per-view projected UVs (linear in position, so per-loop values interpolate exactly)
def uvs(img, P):
    m = meta[img]
    if img == 'front': t = (P[:, 0]-mn[0])/(mx[0]-mn[0])
    elif img == 'back': t = (mx[0]-P[:, 0])/(mx[0]-mn[0])
    else: t = (P[:, 1]-mn[1])/(mx[1]-mn[1])
    upx = m['x0'] + t*(m['x1']-m['x0']); vpx = m['y0'] + (mx[2]-P[:, 2])/(mx[2]-mn[2])*(m['y1']-m['y0'])
    return np.stack([upx/m['w'], 1-vpx/m['h']], 1)
li = np.zeros(len(me.loops), int); me.loops.foreach_get('vertex_index', li)
for img in [i for i in ('front', 'left', 'back', 'leftbody') if i in meta and (i != 'leftbody' or 'left_b' in views)]:
    uv = me.uv_layers.new(name='p_'+img); uv.data.foreach_set('uv', uvs(img, V[li]).ravel())
# weights as float attributes
for k in W:
    at = me.attributes.new('w_'+k, 'FLOAT', 'POINT'); at.data.foreach_set('value', W[k].astype(np.float32))
# material: sum_k w_k * tex(view_k) / sum w
mat = bpy.data.materials.new('projected'); mat.use_nodes = True; nt = mat.node_tree; nd = nt.nodes; L = nt.links
bsdf = nd['Principled BSDF']; bsdf.inputs['Roughness'].default_value = 0.85
ims = {img: bpy.data.images.load(f'{pref}_{img}.png') for img in set(v[1] for v in views.values())}
acc = None; wsum = None
for k, (d, img) in views.items():
    tx = nd.new('ShaderNodeTexImage'); tx.image = ims[img]; ims[img].alpha_mode = 'CHANNEL_PACKED'; tx.interpolation = 'Cubic'; tx.extension = 'EXTEND'
    uvn = nd.new('ShaderNodeUVMap'); uvn.uv_map = 'p_'+img; L.new(uvn.outputs[0], tx.inputs[0])
    at = nd.new('ShaderNodeAttribute'); at.attribute_name = 'w_'+k
    # effective weight = w * (alpha + 0.02): drawn silhouette gates the view, small floor avoids holes
    ae = nd.new('ShaderNodeMath'); ae.operation = 'ADD'; ae.inputs[1].default_value = 0.02; L.new(tx.outputs['Alpha'], ae.inputs[0])
    we = nd.new('ShaderNodeMath'); we.operation = 'MULTIPLY'; L.new(ae.outputs[0], we.inputs[0]); L.new(at.outputs['Fac'], we.inputs[1])
    mul = nd.new('ShaderNodeVectorMath'); mul.operation = 'SCALE'; L.new(tx.outputs['Color'], mul.inputs[0]); L.new(we.outputs[0], mul.inputs['Scale'])
    if acc is None: acc, wsum = mul.outputs[0], we.outputs[0]
    else:
        ad = nd.new('ShaderNodeVectorMath'); ad.operation = 'ADD'; L.new(acc, ad.inputs[0]); L.new(mul.outputs[0], ad.inputs[1]); acc = ad.outputs[0]
        sm = nd.new('ShaderNodeMath'); sm.operation = 'ADD'; L.new(wsum, sm.inputs[0]); L.new(we.outputs[0], sm.inputs[1]); wsum = sm.outputs[0]
mx_ = nd.new('ShaderNodeMath'); mx_.operation = 'MAXIMUM'; mx_.inputs[1].default_value = 1e-6; L.new(wsum, mx_.inputs[0])
dv = nd.new('ShaderNodeVectorMath'); dv.operation = 'SCALE'
inv = nd.new('ShaderNodeMath'); inv.operation = 'DIVIDE'; inv.inputs[0].default_value = 1.0; L.new(mx_.outputs[0], inv.inputs[1])
L.new(acc, dv.inputs[0]); L.new(inv.outputs[0], dv.inputs['Scale'])
L.new(dv.outputs[0], bsdf.inputs['Base Color'])
me.materials.clear(); me.materials.append(mat)
for im in ims.values(): im.pack()
bpy.ops.wm.save_as_mainfile(filepath=outblend)
print('RESULT faces', len(me.polygons), 'bbox', (mx-mn).round(3).tolist())
