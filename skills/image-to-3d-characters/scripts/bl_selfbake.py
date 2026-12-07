# Re-bake the albedo by projecting the concept views directly onto the FINAL low poly (no high->low ray transfer,
# so painted features land exactly where the drawing puts them in each orthographic view).
# blender -b finish/red_panda_finish.blend --factory-startup --python-exit-code 1 -P bl_selfbake.py -- proj_prefix out_png out_glb [res]
import bpy, bmesh, sys, os, json, numpy as np, mathutils
from mathutils.bvhtree import BVHTree
a = sys.argv[sys.argv.index('--')+1:]; pref, out_png, out_glb = a[0], a[1], a[2]; RES = int(a[3]) if len(a) > 3 else 2048
meta = json.load(open(pref + '.json'))
hi = bpy.data.objects['HIGH']; low = bpy.data.objects[os.environ.get('I3D_ID', 'red_panda')]
HV = np.array([v.co for v in hi.data.vertices]); mn, mx = HV.min(0), HV.max(0)   # same frame as the high projection
# working copy: SIMPLE subdivision x2 (shape and UV layout unchanged, 16x denser weights)
wk = low.copy(); wk.data = low.data.copy(); wk.name = 'BAKE_TMP'; bpy.context.scene.collection.objects.link(wk)
for m in list(wk.modifiers): wk.modifiers.remove(m)
sd = wk.modifiers.new('sd', 'SUBSURF'); sd.subdivision_type = 'SIMPLE'; sd.levels = sd.render_levels = 2
bpy.context.view_layer.objects.active = wk
for o in bpy.context.view_layer.objects: o.select_set(o is wk)
bpy.ops.object.modifier_apply(modifier='sd')
me = wk.data; me.update()
V = np.array([v.co for v in me.vertices]); N = np.array([v.normal for v in me.vertices])
bvh = BVHTree.FromObject(low, bpy.context.evaluated_depsgraph_get())
views = {'front': ((0, -1, 0), 'front'), 'back': ((0, 1, 0), 'back'), 'left': ((1, 0, 0), 'left'), 'right': ((-1, 0, 0), 'left')}
ARM_X = float(os.environ.get('I3D_ARM_X', '0'))
if ARM_X > 0 and os.path.exists(pref + '_leftbody.png'):
    views['left_b'] = ((1, 0, 0), 'leftbody'); views['right_b'] = ((-1, 0, 0), 'leftbody')
    meta['leftbody'] = meta['left']
K = 3.0; W = {}
for k, (d, img) in views.items():
    dv = mathutils.Vector(d); vis = np.zeros(len(V), bool)
    for i, (p, n) in enumerate(zip(V, N)):
        vis[i] = bvh.ray_cast(mathutils.Vector(p) + mathutils.Vector(n) * 0.003 + dv * 0.001, dv)[0] is None
    if k == 'front' and os.environ.get('I3D_FACE_NOOCC') and os.environ.get('I3D_CFG'):
        cf = json.load(open(os.environ['I3D_CFG'])); fz = cf.get('face_z', [0.6, 0.97]); fx = cf.get('face_x', 0.24)
        face = (V[:, 2] > fz[0]) & (V[:, 2] < fz[1]) & (np.abs(V[:, 0]) < fx) & (N[:, 1] < -0.3) & (V[:, 1] < 0)
        print('RESULT face_noocc_verts', int((face & ~vis).sum())); vis = vis | face
    W[k] = (np.clip(N @ np.array(d, float), 0, 1) ** K) * vis
if 'left_b' in views:
    t = np.clip((np.abs(V[:, 0]) - (ARM_X - 0.02)) / 0.04, 0, 1)   # 0 on the body, 1 on the arms
    for k in ('left', 'right'): W[k] = W[k] * t
    for k in ('left_b', 'right_b'): W[k] = W[k] * (1 - t)
miss = sum(W.values()) < 1e-4
for k, (d, img) in views.items():
    W[k][miss] = (np.clip(N[miss] @ np.array(d, float), 0, 1) + 0.05) ** K
print('RESULT unseen_vertex_pct', round(100 * miss.mean(), 2))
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
me.uv_layers.active = me.uv_layers['UVMap']
for i, l in enumerate(me.uv_layers): l.active_render = (l.name == 'UVMap')
for k in W:
    at = me.attributes.new('w_'+k, 'FLOAT', 'POINT'); at.data.foreach_set('value', W[k].astype(np.float32))
mat = hi.data.materials[0].copy(); me.materials.clear(); me.materials.append(mat)
img = bpy.data.images.new('albedo', RES, RES, alpha=False); img.colorspace_settings.name = 'sRGB'
tn = mat.node_tree.nodes.new('ShaderNodeTexImage'); tn.image = img
uvn = mat.node_tree.nodes.new('ShaderNodeUVMap'); uvn.uv_map = 'UVMap'; mat.node_tree.links.new(uvn.outputs[0], tn.inputs[0])
mat.node_tree.nodes.active = tn
sc = bpy.context.scene; sc.render.engine = 'CYCLES'; sc.cycles.samples = 4; sc.cycles.device = 'CPU'
for o in sc.objects: o.hide_render = o is not wk
sc.render.bake.use_selected_to_active = False; sc.render.bake.margin = RES // 128; sc.render.bake.margin_type = 'EXTEND'
r = bpy.ops.object.bake(type='EMIT'); print('RESULT bake', r)
img.filepath_raw = out_png; img.file_format = 'PNG'; img.save()
# hook up on the low and export
lm = low.data.materials[0]; nt = lm.node_tree
for n in nt.nodes:
    if n.type == 'TEX_IMAGE': n.image = bpy.data.images.load(out_png, check_existing=False)
bpy.data.objects.remove(wk)
for o in sc.objects: o.hide_render = False
for o in bpy.context.view_layer.objects: o.select_set(o is low)
bpy.context.view_layer.objects.active = low
bpy.ops.export_scene.gltf(filepath=out_glb, use_selection=True, export_format='GLB', export_yup=True, export_apply=True, export_tangents=True)
bpy.ops.wm.save_as_mainfile(filepath=bpy.data.filepath)
print('RESULT exported', out_glb)
