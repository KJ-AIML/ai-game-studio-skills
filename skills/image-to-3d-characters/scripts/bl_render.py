# blender -b --factory-startup --python-exit-code 1 -P bl_render.py -- in.glb out_prefix [clay] [frontaz]
import bpy, sys, math, mathutils
a = sys.argv[sys.argv.index('--')+1:]
src, outp = a[0], a[1]; clay = 'clay' in a[2:]
if src.endswith('.blend'):
    bpy.ops.wm.open_mainfile(filepath=src)
    only = [x for x in a[2:] if x.startswith('obj=')]
    for o in list(bpy.context.scene.objects):
        if o.type != 'MESH' or (only and o.name != only[0][4:]): bpy.data.objects.remove(o)
    for o in list(bpy.context.scene.objects): pass
else:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=src)
objs = [o for o in bpy.context.scene.objects if o.type == 'MESH']
# bounds
pts = [o.matrix_world @ mathutils.Vector(c) for o in objs for c in o.bound_box]
mn = mathutils.Vector([min(p[i] for p in pts) for i in range(3)]); mx = mathutils.Vector([max(p[i] for p in pts) for i in range(3)])
h = mx.z - mn.z; s = 1.1 / h
root = bpy.data.objects.new('root', None); bpy.context.scene.collection.objects.link(root)
for o in objs:
    if o.parent is None: o.parent = root
root.location = (-(mn.x+mx.x)/2*s, -(mn.y+mx.y)/2*s, -mn.z*s); root.scale = (s,s,s)
for o in objs:
    for p in o.data.polygons: p.use_smooth = True
if clay or not any(o.data.materials for o in objs):
    m = bpy.data.materials.new('clay'); m.use_nodes = True
    b = m.node_tree.nodes['Principled BSDF']; b.inputs['Base Color'].default_value = (0.45,0.43,0.41,1); b.inputs['Roughness'].default_value = 0.6
    for o in objs: o.data.materials.clear(); o.data.materials.append(m)
else:
    for m in bpy.data.materials:
        if m.use_nodes:
            for n in m.node_tree.nodes:
                if n.type == 'BSDF_PRINCIPLED':
                    n.inputs['Roughness'].default_value = 0.8
                    if 'Metallic' in n.inputs:
                        for l in list(n.inputs['Metallic'].links): m.node_tree.links.remove(l)
                        n.inputs['Metallic'].default_value = 0.0
sc = bpy.context.scene
for o in list(sc.objects):
    if o.type in ('LIGHT','CAMERA'): bpy.data.objects.remove(o)
sc.render.engine = 'BLENDER_EEVEE'
sc.render.resolution_x = 700; sc.render.resolution_y = 800; sc.render.film_transparent = False
sc.view_settings.view_transform = 'Standard'
w = bpy.data.worlds.new('w'); sc.world = w; w.use_nodes = True
w.node_tree.nodes['Background'].inputs[0].default_value = (0.82,0.82,0.84,1); w.node_tree.nodes['Background'].inputs[1].default_value = 0.35
def light(name, rot, e):
    L = bpy.data.lights.new(name, 'SUN'); L.energy = e; ob = bpy.data.objects.new(name, L); sc.collection.objects.link(ob); ob.rotation_euler = [math.radians(r) for r in rot]
light('key', (55, 0, -35), 3.0); light('fill', (70, 0, 120), 1.0); light('rim', (60, 0, 180), 1.2)
cam = bpy.data.cameras.new('c'); cam.lens = 85; co = bpy.data.objects.new('c', cam); sc.collection.objects.link(co); sc.camera = co
tgt = mathutils.Vector((0,0,0.55))
# glTF import: model front faces -Y in Blender
for name, az in (('front', 0), ('34', 35), ('side', 90), ('back', 180)):
    r = 3.0; ang = math.radians(az)
    co.location = tgt + mathutils.Vector((math.sin(ang)*r, -math.cos(ang)*r, 0.35))
    co.rotation_euler = (tgt - co.location).to_track_quat('-Z', 'Y').to_euler()
    sc.render.filepath = f'{outp}_{name}.png'; bpy.ops.render.render(write_still=True)
tris = sum(sum(len(p.vertices)-2 for p in o.data.polygons) for o in objs)
print('RESULT tris', tris)
