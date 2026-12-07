# Red panda finishing: QuadriFlow low poly (<=10k tris, head denser), UVs, bake projected albedo + normal 1024, export glb.
# blender -b rp_proj.blend --factory-startup --python-exit-code 1 -P bl_finish.py -- out_dir out.glb [quads]
import bpy, sys, os, json, numpy as np
_COMPANION = os.path.expanduser(os.environ.get('STUDIO_COMPANION_SKILLS', '~/.claude/skills'))
sys.path.append(os.path.join(_COMPANION, 'scenario-blender-retopology/scripts'))
sys.path.append(os.path.join(_COMPANION, 'scenario-blender-uv-baking/scripts'))
sys.path.append(os.path.join(_COMPANION, 'scenario-blender-expert/scripts'))
import bx_retopo as R, bx_uvbake as U, bx_audit as A
a = sys.argv[sys.argv.index('--')+1:]; out_dir, out_glb = a[0], a[1]; quads = int(a[2]) if len(a) > 2 else 4950
RES = int(a[3]) if len(a) > 3 else 2048
os.makedirs(out_dir, exist_ok=True)
CFG = json.load(open(os.environ['I3D_CFG'])) if os.environ.get('I3D_CFG') else {}
AID = CFG.get('id', 'red_panda')
C = dict(head_c=[0, 0, 0.86], head_r=0.24, face_z=[0.60, 0.97], face_x=0.24, face_ny=-0.3,
         tail_y=0.14, tail_z=0.5, tail_split_x=-0.1, arm_x=0.2, arm_z=[0.3, 0.66], leg_z=0.16, head_z=0.6, head_split_y=0.02)
C.update(CFG)
hi = bpy.data.objects['HIGH']
# emission = projected colour, so the EMIT bake carries the concept paint unlit
mat = hi.data.materials[0]; b = mat.node_tree.nodes['Principled BSDF']
src = b.inputs['Base Color'].links[0].from_socket
mat.node_tree.links.new(src, b.inputs['Emission Color']); b.inputs['Emission Strength'].default_value = 1.0
# low poly: QuadriFlow, head ~1.6x denser
head_c = np.array(C['head_c'], float); 
low, info = R.quadriflow(hi, quads, voxel=0.004, name=AID, density=[(head_c, C['head_r'], 1.6)])
print('RESULT quadriflow', {k: v for k, v in info.items() if not hasattr(v, '__len__') or isinstance(v, str)})
for at in list(low.data.attributes):
    if at.name.startswith('w_'): low.data.attributes.remove(at)
while low.data.uv_layers: low.data.uv_layers.remove(low.data.uv_layers[0])
low.data.materials.clear()
# UVs: one front-projected FACE island (2x texel density, undistorted, for the face decal),
# smart project for the rest, then pixel-gap pack.
import bmesh
bpy.context.view_layer.objects.active = low
for o in bpy.context.view_layer.objects: o.select_set(o is low)
low.data.uv_layers.new(name='UVMap')
bpy.ops.object.mode_set(mode='EDIT')
bm = bmesh.from_edit_mesh(low.data); uvl = bm.loops.layers.uv.active
FACE_Z = tuple(C['face_z']); FACE_X = C['face_x']; FACE_K = 2.0
face_set = set()
for f in bm.faces:
    c = f.calc_center_median()
    if FACE_Z[0] < c.z < FACE_Z[1] and abs(c.x) < FACE_X and f.normal.y < C['face_ny'] and c.y < 0.0:
        face_set.add(f.index)
# keep the largest connected component only (no stray bits)
adj = {}
for e in bm.edges:
    fs = [f.index for f in e.link_faces if f.index in face_set]
    if len(fs) == 2: adj.setdefault(fs[0], []).append(fs[1]); adj.setdefault(fs[1], []).append(fs[0])
comps, seen = [], set()
for f0 in face_set:
    if f0 in seen: continue
    st, comp = [f0], []
    seen.add(f0)
    while st:
        x = st.pop(); comp.append(x)
        for y in adj.get(x, []):
            if y not in seen: seen.add(y); st.append(y)
    comps.append(comp)
face_set = set(max(comps, key=len)); bm.faces.ensure_lookup_table()
# part labels -> seams (face, head, ears/hair via cut_to_disks, arms, legs, torso front/back, tail)
labels = []
for f in bm.faces:
    c = f.calc_center_median()
    if f.index in face_set: lab = 0
    elif c.y > C['tail_y'] and c.z < C['tail_z']: lab = 1 if c.x > C['tail_split_x'] else 9  # tail, split in two halves
    elif abs(c.x) > C['arm_x'] and C['arm_z'][0] < c.z < C['arm_z'][1]: lab = (2 if c.x > 0 else 3) + (10 if f.normal.z > 0 else 0)  # arms top/bottom
    elif c.z < C['leg_z']: lab = (4 if c.x > 0 else 5) + (10 if c.y > 0 else 0)  # legs front/back
    elif c.z > C['head_z']: lab = 6 if c.y < C['head_split_y'] else 16                # head rest front / back
    else: lab = 7 if c.y < 0 else 8                              # torso + shorts front / back
    labels.append(lab)
bpy.ops.object.mode_set(mode='OBJECT')
print('RESULT seams', U.seams_from_groups(low, labels, clear_first=True))
cut = U.cut_to_disks(low, view_dirs=((0, -1, 0), (0.7, -0.7, 0), (-0.7, -0.7, 0)))
print('RESULT cut_to_disks', {k: (v if not isinstance(v, list) else len(v)) for k, v in cut.items()})
uw = U.unwrap(low, method='BEST')
print('RESULT unwrap', {k: (v if not isinstance(v, (list, dict)) else len(v)) for k, v in uw.items()})
fold = uw.get('folding_faces') or []
if fold:
    U.seams_from_groups(low, labels, faces=fold); U.cut_to_disks(low, strict=True); uw = U.unwrap(low, method='BEST')
    print('RESULT unwrap2', {k: (v if not isinstance(v, (list, dict)) else len(v)) for k, v in uw.items()})
bpy.ops.object.mode_set(mode='EDIT'); bm = bmesh.from_edit_mesh(low.data); uvl = bm.loops.layers.uv.active
for f in bm.faces:
    if f.index in face_set:
        for l in f.loops: l[uvl].uv = (l.vert.co.x * FACE_K, l.vert.co.z * FACE_K)
bmesh.update_edit_mesh(low.data); bpy.ops.object.mode_set(mode='OBJECT')
low['face_island_faces'] = len(face_set)
print('RESULT face_island_faces', len(face_set))
# face island: upright, fixed at the bottom-left, pinned; everything else packed around it
bpy.ops.object.mode_set(mode='EDIT'); bm = bmesh.from_edit_mesh(low.data); uvl = bm.loops.layers.uv.active
F = [f for f in bm.faces if f.index in face_set]
us = [l[uvl].uv.copy() for f in F for l in f.loops]
u0, u1 = min(u.x for u in us), max(u.x for u in us); v0, v1 = min(u.y for u in us), max(u.y for u in us)
FACE_W = 0.40; sc_ = FACE_W / max(u1 - u0, v1 - v0); g = 8 / RES
for f in bm.faces:
    for l in f.loops:
        if f.index in face_set:
            l[uvl].uv = ((l[uvl].uv.x - u0) * sc_ + g, (l[uvl].uv.y - v0) * sc_ + g); l[uvl].pin_uv = True
        else: l[uvl].pin_uv = False
for f in bm.faces: f.select = True
bmesh.update_edit_mesh(low.data)
bpy.ops.uv.select_all(action='SELECT')
r = bpy.ops.uv.pack_islands(udim_source='CLOSEST_UDIM', rotate=True, rotate_method='CARDINAL', scale=True, margin_method='FRACTION', margin=8/RES, pin=True, merge_overlap=False, pin_method='LOCKED', shape_method='CONCAVE')
bm = bmesh.from_edit_mesh(low.data); uvl = bm.loops.layers.uv.active
fu = [l[uvl].uv.copy() for f in bm.faces if f.index in face_set for l in f.loops]
FACE_RECT = [min(u.x for u in fu), min(u.y for u in fu), max(u.x for u in fu), max(u.y for u in fu)]
for f in bm.faces:
    for l in f.loops: l[uvl].pin_uv = False
bmesh.update_edit_mesh(low.data); bpy.ops.object.mode_set(mode='OBJECT')
print('RESULT pack', r, 'face_rect_uv', [round(x, 4) for x in FACE_RECT])
json.dump({'face_rect_uv_xmin_ymin_xmax_ymax': FACE_RECT, 'face_rect_px_2048_ydown': [FACE_RECT[0]*RES, (1-FACE_RECT[3])*RES, FACE_RECT[2]*RES, (1-FACE_RECT[1])*RES]}, open(os.path.join(out_dir, 'face_island.json'), 'w'), indent=1)
qa = U.uv_qa(low, tex_res=RES)
print('RESULT uv_qa', {k: qa[k] for k in ('islands', 'coverage', 'overlap_px_pct') if k in qa})
U.prepare_low(low, smooth=True, triangulate=True)
tris = len(low.data.polygons)
rep = U.bake_high_to_low(low, [hi], out_dir, res=RES, maps=('NORMAL', 'EMIT'), prefix=AID)
print('RESULT bake', json.dumps({'paths': rep['paths'], 'warnings': rep['warnings'], 'sanity': {k: v.get('problems') for k, v in rep['sanity'].items()}}, default=str))
# material on low: albedo only (concept paint) + normal
low.data.materials.clear()
for mm in [mm for mm in bpy.data.materials if mm.users == 0]: bpy.data.materials.remove(mm)
m = bpy.data.materials.new(AID); m.use_nodes = True; nt = m.node_tree; bs = nt.nodes['Principled BSDF']
bs.inputs['Roughness'].default_value = 0.85
t = nt.nodes.new('ShaderNodeTexImage'); t.image = bpy.data.images.load(rep['paths']['EMIT']); nt.links.new(t.outputs['Color'], bs.inputs['Base Color'])
# normal map baked alongside (finish/red_panda_normal.png) but NOT embedded: toon shading reads albedo + mesh normals
low.data.materials.append(m)
d = A.deliverable([low], profile='game')
print('RESULT deliverable', d['pass'], d['errors'][:5], d['warnings'][:5])
print('RESULT tris', tris, 'verts', len(low.data.vertices))
for o in bpy.context.view_layer.objects: o.select_set(o is low)
bpy.context.view_layer.objects.active = low
bpy.ops.export_scene.gltf(filepath=out_glb, use_selection=True, export_format='GLB', export_yup=True, export_apply=True, export_tangents=True)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(out_dir, AID + '_finish.blend'))
