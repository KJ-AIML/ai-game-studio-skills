"""Build one Tennis Brothers character: rig + weights + canonical rest + face decal + shared actions
-> app/cartridges/tennis_brothers/art/characters/<id>.glb (and racket.glb when the animal JSON
brings a racket source).

    python3 make_face_sheet.py animals/<id>.json out/<id>_face.png
    blender -b --factory-startup --python-exit-code 1 -P build_character.py -- animals/<id>.json [--no-export]

Dependencies: Blender 5.3 (headless), the scenario skills' helper modules bx_rig / bx_review /
bx_audit (~/.claude/skills/scenario-blender-{rigging,expert}/scripts, imported by
skeleton_template.py) and the animal's source .blend named in its JSON ("source_blend"; the red
panda's comes from art-src/tennis_brothers/sculpt_route: rp_build.py + rp4_game.py). The face
sheet is made first by make_face_sheet.py (system python3 + Pillow).

A new animal (image-to-3D mesh): put its parts in a blend (A-pose or any pose, facing -Y, feet on
Z = 0, metres, 1.0-1.2 m tall), write animals/<id>.json with "body" (and optional garments,
headband, scarf, face), run with --guess to print seed landmarks from guess_landmarks(), correct
them on out/<id>_placement.png, then build. Review sheets go to out/.
"""
import json
import math
import os
import subprocess
import sys
import time

import bpy
import numpy as np
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import skeleton_template as ST  # noqa: E402
import actions as AC  # noqa: E402
import bx_rig as BR  # noqa: E402
import bx_review  # noqa: E402
import bx_audit  # noqa: E402

# Skill copy: paths come from the environment (PolyDock values as defaults when run in that repo).
#   CHAR_REPO      root that "source_glb" / "albedo" / "source_blend" in the animal JSON are relative to
#   CHAR_OUT_DIR   where <id>.glb (+ racket.glb) are written (the game's characters folder)
#   CHAR_WORK_DIR  review sheets, reports, <id>_rig.blend; must contain <id>_face.png from make_face_sheet.py
REPO = os.path.abspath(os.environ.get("CHAR_REPO", os.getcwd()))
CHAR_DIR = os.environ.get("CHAR_OUT_DIR", os.path.join(REPO, "app/cartridges/tennis_brothers/art/characters"))
OUT = os.environ.get("CHAR_WORK_DIR", os.path.join(os.getcwd(), "out"))
os.makedirs(OUT, exist_ok=True)
os.makedirs(CHAR_DIR, exist_ok=True)

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
SPEC_PATH = os.path.abspath(argv[0])
SPEC = json.load(open(SPEC_PATH))
AID = SPEC["id"]
EXPORT = "--no-export" not in argv
T0 = time.time()
REPORT = {"id": AID}


def log(*a):
    print(f"[build {time.time() - T0:6.1f}s]", *a, flush=True)


def obj(n):
    return bpy.data.objects[n]


def join(objs, name):
    objs = [o for o in objs if o is not None]
    with bpy.context.temp_override(active_object=objs[0], selected_editable_objects=objs,
                                   selected_objects=objs):
        bpy.ops.object.join()
    objs[0].name = name
    objs[0].data.name = name
    return objs[0]


def img_np(img):
    a = np.empty(img.size[0] * img.size[1] * 4, np.float32)
    img.pixels.foreach_get(a)
    return a.reshape(img.size[1], img.size[0], 4)


def np_img(name, arr):
    h, w = arr.shape[:2]
    old = bpy.data.images.get(name)
    if old is not None:                 # e.g. the source GLB's RGB image of the same name
        old.name = name + "_src"
    im = bpy.data.images.new(name, w, h, alpha=True)
    im.pixels.foreach_set(arr.astype(np.float32).ravel())
    im.update()
    return im


def tri_count(o):
    return sum(len(p.vertices) - 2 for p in o.data.polygons)


# ------------------------------------------------------------------ 0. scene
if SPEC.get("source_glb"):
    # image-to-3D deliveries: one GLB (A-pose, facing -Y, feet on Z = 0, metres)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=os.path.join(REPO, SPEC["source_glb"]))
    for o in list(bpy.context.scene.objects):
        if o.type == "MESH":
            o.data.transform(o.matrix_world)
            o.parent = None
            o.matrix_world = Matrix.Identity(4)
        else:
            bpy.data.objects.remove(o)
    if SPEC.get("albedo"):          # full-resolution albedo instead of the GLB's copy
        hi = bpy.data.images.load(os.path.join(REPO, SPEC["albedo"]))
        for m in bpy.data.materials:
            if m.node_tree:
                for nd in m.node_tree.nodes:
                    if nd.type == "TEX_IMAGE":
                        nd.image = hi
else:
    bpy.ops.wm.open_mainfile(filepath=os.path.join(REPO, SPEC["source_blend"]))
keep = set(SPEC["body"]) | set(SPEC.get("garments", [])) | {SPEC.get("headband"), SPEC.get("scarf")}
rk = SPEC.get("racket") or {}
keep |= set(rk.get("objects", []))
for o in list(bpy.data.objects):
    if o.name not in keep:
        bpy.data.objects.remove(o)
for o in bpy.data.objects:
    o.data = o.data.copy()  # single-user, never touch the source datablocks
bpy.context.scene.render.fps = AC.FPS
bpy.context.scene.render.fps_base = 1.0
log("parts", sorted(keep - {None}))

if "--guess" in argv:
    print("GUESS " + json.dumps(ST.guess_landmarks([obj(n) for n in SPEC["body"]])))
    sys.exit(0)

# ------------------------------------------------------------------ 1. racket prop (grip at origin)
if rk:
    h = Vector(rk["dir"]).normalized()
    n = Vector(rk["face"])
    side = h.cross(n).normalized()
    n = side.cross(h).normalized()
    src = Matrix((side, h, n)).transposed()
    dst = Matrix(((1, 0, 0), (0, 0, 1), (0, -1, 0))).transposed()   # side->X, shaft->Z, face->-Y
    R = (dst @ src.transposed()).to_4x4()
    M = R @ Matrix.Translation(-Vector(rk["grip"]))
    parts = [obj(x) for x in rk["objects"]]
    for o in parts:
        o.data.transform(M)
        o.matrix_world = Matrix.Identity(4)
    # one cutout material: strings grid on the left 3/4, wood + grip-tape patches on the right
    s_img = None
    for m in obj(rk["strings"]).data.materials:
        for nd in m.node_tree.nodes:
            if nd.type == "TEX_IMAGE" and nd.image:
                s_img = nd.image
    S = img_np(s_img)
    tex = np.zeros((256, 256, 4), np.float32)
    xs = (np.arange(192) * S.shape[1] / 192).astype(int)
    tex[:, :192] = S[:, xs]
    tex[:, :192, :3] = np.where(tex[:, :192, 3:4] > 0.01, np.array([0.93, 0.88, 0.80]) ** 2.2, tex[:, :192, :3])
    wood = np.array([0.80, 0.58, 0.36]) ** 2.2
    tape = np.array([0.95, 0.93, 0.88]) ** 2.2
    tex[128:, 192:, :3] = wood        # pixel rows from the bottom: v > 0.5 = wood
    tex[:128, 192:, :3] = tape
    for r in range(0, 128, 16):       # grip tape wrap lines
        tex[r:r + 2, 192:, :3] = tape * 0.72
    tex[:, 192:, 3] = 1.0
    rimg = np_img("racket_tex", tex)
    rimg.pack()
    for o in parts:
        uv = o.data.uv_layers.active.data
        is_str = o.name == rk["strings"]
        for poly in o.data.polygons:
            for li, vi in zip(poly.loop_indices, poly.vertices):
                if is_str:
                    u, v = uv[li].uv
                    uv[li].uv = (min(max(u, 0.0), 1.0) * 0.74, min(max(v, 0.0), 1.0))
                else:
                    z = o.data.vertices[vi].co.z
                    uv[li].uv = (0.875, 0.25 if z < rk.get("grip_length", 0.12) else 0.75)
    racket = join(parts, "Racket")
    rm = bpy.data.materials.new("racket")
    rm.use_nodes = True
    bs = rm.node_tree.nodes["Principled BSDF"]
    tn = rm.node_tree.nodes.new("ShaderNodeTexImage")
    tn.image = rimg
    rm.node_tree.links.new(tn.outputs["Color"], bs.inputs["Base Color"])
    rm.node_tree.links.new(tn.outputs["Alpha"], bs.inputs["Alpha"])
    bs.inputs["Roughness"].default_value = 0.8
    racket.data.materials.clear()
    racket.data.materials.append(rm)
    REPORT["racket_tris"] = tri_count(racket)
    log("racket", REPORT["racket_tris"], "tris", tuple(round(d, 3) for d in racket.dimensions))
else:
    racket = None

# ------------------------------------------------------------------ 2. rig + bind
lm = ST.landmarks(SPEC)
body = join([obj(n) for n in SPEC["body"]], "Body")
garments = [obj(n) for n in SPEC.get("garments", [])]
headband = obj(SPEC["headband"]) if SPEC.get("headband") else None
scarf = obj(SPEC["scarf"]) if SPEC.get("scarf") else None
rig = ST.build_armature(lm, "RIG")
REPORT["bones"] = len(rig.data.bones)
REPORT["deform_bones"] = sum(b.use_deform for b in rig.data.bones)
H = float(Vector(lm["crown"]).z)
REPORT["height_m"] = round(H, 3)
log("bones", REPORT["bones"], "deform", REPORT["deform_bones"], "H", H)

if racket is not None:
    racket.hide_set(True)
BR.placement_sheet([body, *garments] + [o for o in (headband, scarf) if o], OUT, arm_obj=rig,
                   views=("front", "right"), res=600, name=f"{AID}_placement")

if "--placement-only" in argv:
    sys.exit(0)
rep = ST.bind(rig, body, garments, head_z=SPEC.get("head_z"), headband=headband, scarf=scarf,
              sigma_h=SPEC.get("weight_sigma_h", 0.022))
if headband is None:
    REPORT["cloth_tail_verts"] = {}
    if "headband_tail" in SPEC["landmarks"]:
        REPORT["cloth_tail_verts"]["headband"] = ST.cloth_tail_weights(body, rig, "Head", ["Headband_Tail_1", "Headband_Tail_2"])
    if "scarf_tail" in SPEC["landmarks"]:
        REPORT["cloth_tail_verts"]["scarf"] = ST.cloth_tail_weights(body, rig, "Chest", ["Scarf_Tail_1", "Scarf_Tail_2"])
REPORT["bind_route"] = rep.get("route")
REPORT["weights"] = {k: {kk: v[kk] for kk in ("unweighted", "max_influences", "over4", "sum_dev")}
                     for k, v in rep["final"].items()}
log("weights", REPORT["weights"])

# ------------------------------------------------------------------ 3. canonical rest, one mesh
meshes = [body, *garments] + [o for o in (headband, scarf) if o]
# Slot tint mask (owner 2026-12-07: several players can be the same animal; headband + scarf take
# the player's slot colour). Vertex colour R = 1 where Godot recolours, 0 elsewhere.
TINTED = {o.name for o in (headband, scarf) if o} | set(SPEC.get("tint_objects", []))
REGIONS = SPEC.get("tint_regions", [])          # single-mesh animals: boxes around the cloth
for o in meshes:
    ca = o.data.color_attributes.new("tint", "BYTE_COLOR", "POINT")
    V_ = BR.world_coords(o, evaluated=False)
    vals = np.full(len(V_), 1.0 if o.name in TINTED else 0.0)
    for x0_, x1_, y0_, y1_, z0_, z1_ in REGIONS:
        inside = (V_[:, 0] >= x0_) & (V_[:, 0] <= x1_) & (V_[:, 1] >= y0_) & (V_[:, 1] <= y1_) & \
                 (V_[:, 2] >= z0_) & (V_[:, 2] <= z1_)
        vals[inside] = 1.0
    for x0_, x1_, y0_, y1_, z0_, z1_ in SPEC.get("tint_exclude", []):
        inside = (V_[:, 0] >= x0_) & (V_[:, 0] <= x1_) & (V_[:, 1] >= y0_) & (V_[:, 1] <= y1_) & \
                 (V_[:, 2] >= z0_) & (V_[:, 2] <= z1_)
        vals[inside] = 0.0
    cols = np.zeros((len(V_), 4))
    cols[:, 0] = vals
    cols[:, 3] = 1.0
    ca.data.foreach_set("color", cols.ravel().tolist())
    o.data.color_attributes.active_color = ca
    o.data.color_attributes.render_color_index = o.data.color_attributes.active_color_index
ST.normalize_rest(rig, meshes)
covers = {g.name: [o for o in garments if o is not g] for g in garments}
REPORT["culled_faces"] = {"Body": ST.cull_hidden(body, garments + ([scarf] if scarf else []))}
for g in garments:
    others = [o for o in garments if o is not g and o.dimensions.z > 0 and
              o.matrix_world.translation.z + max(v.co.z for v in o.data.vertices) > max(v.co.z for v in g.data.vertices)]
    if others:
        REPORT["culled_faces"][g.name] = ST.cull_hidden(g, others, reach=0.03)
log("culled", REPORT["culled_faces"])
REPORT["rest_deg_off"] = ST.rest_report(rig)
if "--stop-before-join" in argv:
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, f"{AID}_prejoin.blend"))
    sys.exit(0)
body = join(meshes, "Body")
BR.clean_weights(body, rig, limit=0.01, max_influences=4)
BR.armature_first(body)
log("rest", REPORT["rest_deg_off"])

# albedo: copy, erase painted eyes + mouth (the face decal draws them per expression)
mat = body.data.materials[0]
alb = next(nd.image for nd in mat.node_tree.nodes if nd.type == "TEX_IMAGE" and nd.image)
A = img_np(alb).copy()
A[..., 3] = 1.0
if SPEC.get("tint_hue_rg"):
    lo, hi = SPEC["tint_hue_rg"]
    # Blender image pixels are linear floats for sRGB PNGs? No: byte PNG pixels read as stored sRGB.
    rg = A[..., 0] / np.maximum(A[..., 1], 1e-3)
    cloth = np.clip((rg - lo) / (hi - lo), 0.0, 1.0) * (A[..., 0] > 0.25)
    A[..., 3] = 1.0 - cloth
    REPORT["tint_texels"] = int((cloth > 0.5).sum())
if SPEC.get("tint_hsv"):
    # cloth by hue + saturation (yellow / blue garments the red/green ratio cannot separate)
    h0, h1, s0 = SPEC["tint_hsv"]
    rgb = A[..., :3]
    mx, mn = rgb.max(-1), rgb.min(-1)
    sat = (mx - mn) / np.maximum(mx, 1e-4)
    r_, g_, b_ = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    d_ = np.maximum(mx - mn, 1e-4)
    hue = np.where(mx == r_, ((g_ - b_) / d_) % 6, np.where(mx == g_, (b_ - r_) / d_ + 2, (r_ - g_) / d_ + 4)) * 60.0
    soft = 4.0
    hm = np.clip((hue - h0) / soft + 0.5, 0, 1) * np.clip((h1 - hue) / soft + 0.5, 0, 1)
    sm = np.clip((sat - s0) / 0.08 + 0.5, 0, 1)
    cloth = hm * sm * (mx > 0.2)
    A[..., 3] = 1.0 - cloth
    REPORT["tint_texels"] = int((cloth > 0.5).sum())
for po in SPEC.get("paint_out", []):
    # repaint dark texels of the faces inside a box (e.g. a baked-in tail shadow between the legs)
    bx = po["box"]
    col = np.array([int(po["color"][i:i + 2], 16) / 255.0 for i in (1, 3, 5)])
    Hh_, Ww_ = A.shape[:2]
    uvl_ = body.data.uv_layers.active.data
    Vb_ = BR.world_coords(body, evaluated=False)
    n_ = 0
    for poly in body.data.polygons:
        vs = Vb_[list(poly.vertices)]
        if not ((vs[:, 0] >= bx[0]) & (vs[:, 0] <= bx[1]) & (vs[:, 1] >= bx[2]) & (vs[:, 1] <= bx[3]) &
                (vs[:, 2] >= bx[4]) & (vs[:, 2] <= bx[5])).all():
            continue
        uvs = np.array([uvl_[li].uv for li in poly.loop_indices]) * [Ww_, Hh_]
        x0_, y0_ = np.floor(uvs.min(0)).astype(int)
        x1_, y1_ = np.ceil(uvs.max(0)).astype(int) + 1
        tile = A[max(y0_, 0):y1_, max(x0_, 0):x1_]
        lum = tile[..., :3] @ np.array([0.2126, 0.7152, 0.0722])
        dark = lum < po["max_luma"]
        tile[dark, :3] = col
        n_ += int(dark.sum())
    REPORT.setdefault("painted_out_texels", 0)
    REPORT["painted_out_texels"] += n_
face = SPEC.get("face")
if face and face.get("erase"):
    Hh, Ww = A.shape[:2]
    yy, xx = np.mgrid[0:Hh, 0:Ww]
    ytop = Hh - 1 - yy
    mask = np.zeros((Hh, Ww), bool)
    for cx, cy, rx, ry in face["erase"]:
        mask |= ((xx - cx) / rx) ** 2 + ((ytop - cy) / ry) ** 2 <= 1.0
    # harmonic fill (Jacobi) from the surrounding paint
    C = A[..., :3].copy()
    C[mask] = C[~mask].mean(0)
    for _ in range(900):
        P = np.pad(C, ((1, 1), (1, 1), (0, 0)), mode="edge")
        avg = (P[:-2, 1:-1] + P[2:, 1:-1] + P[1:-1, :-2] + P[1:-1, 2:]) / 4
        C[mask] = avg[mask]
    A[..., :3] = C
new_alb = np_img(f"{AID}_albedo", A)
new_alb.pack()
for nd in mat.node_tree.nodes:
    if nd.type == "TEX_IMAGE":
        nd.image = new_alb
mat.name = f"{AID}_body"
bs = next(nd for nd in mat.node_tree.nodes if nd.type == "BSDF_PRINCIPLED")
bs.inputs["Roughness"].default_value = 0.82
if SPEC.get("tint_hue_rg") or SPEC.get("tint_hsv"):
    # the slot-tint mask lives in the albedo alpha: link it, or the glTF exporter writes RGB only
    tn_ = next(nd for nd in mat.node_tree.nodes if nd.type == "TEX_IMAGE")
    mat.node_tree.links.new(tn_.outputs["Alpha"], bs.inputs["Alpha"])
REPORT["body_tris"] = tri_count(body)

# face decal: the face-island faces, 1.5 mm proud of the head, UVs into sprite cell 0
face_obj = None
if face:
    x0, y0, x1, y1 = face["rect"]
    W_ = alb.size[0]
    _feats = []
    if "eye_L" in face:
        ex_, ey_ = face["eye_size"]
        for k_ in ("eye_L", "eye_R"):
            _feats.append((face[k_][0], face[k_][1], (ex_ + 30) * 1.6, (ey_ + 30) * 1.6))
        _feats.append((face["mouth"][0], face["mouth"][1] - 20, (face["mouth_w"] + 30) * 1.5, face.get("mouth_h", 30) * 3.0))

    def _near_feature(px, py):
        # decal only where expressions change something (eyes, brows, mouth): less overdraw
        return not _feats or any(((px - cx) / rx) ** 2 + ((py - cy) / ry) ** 2 <= 1.0 for cx, cy, rx, ry in _feats)
    import bmesh
    bm = bmesh.new()
    bm.from_mesh(body.data)
    uvl = bm.loops.layers.uv.active
    keep_f = []
    for f in bm.faces:
        c = sum((l[uvl].uv for l in f.loops), Vector((0, 0))) / len(f.loops)
        px, py = c.x * W_, (1 - c.y) * W_
        if x0 <= px <= x1 and y0 <= py <= y1 and f.normal.y < -0.2 and _near_feature(px, py):
            keep_f.append(f.index)
    bm.free()
    fo = body.copy()
    fo.data = body.data.copy()
    bpy.context.scene.collection.objects.link(fo)
    bm = bmesh.new()
    bm.from_mesh(fo.data)
    bm.faces.ensure_lookup_table()
    ks = set(keep_f)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in ks], context="FACES")
    bm.normal_update()
    for v in bm.verts:
        v.co += v.normal * 0.0015
    uvl = bm.loops.layers.uv.active
    for f in bm.faces:
        for l in f.loops:
            u, v = l[uvl].uv
            px, py = u * W_, (1 - v) * W_
            cu = min(max((px - x0) / (x1 - x0), 0.004), 0.996) * 0.25
            cv = min(max((py - y0) / (y1 - y0), 0.004), 0.996) * 0.25
            l[uvl].uv = (cu, 1 - cv)
    bm.to_mesh(fo.data)
    bm.free()
    fo.name = fo.data.name = "Face"
    for g in list(fo.vertex_groups):
        fo.vertex_groups.remove(g)
    # weights = the skin's under each decal vertex (nearest body vertex), so the decal cannot drift
    from mathutils.kdtree import KDTree
    Vb = BR.world_coords(body, evaluated=False)
    kd = KDTree(len(Vb))
    for i_, c_ in enumerate(Vb):
        kd.insert(c_, i_)
    kd.balance()
    Wb, nb = BR.weight_matrix(body)
    Vf = BR.world_coords(fo, evaluated=False)
    Wf = np.array([Wb[kd.find(c_)[1]] for c_ in Vf])
    for n_ in nb:
        fo.vertex_groups.new(name=n_)
    BR.write_weights(fo, Wf, nb)
    BR.clean_weights(fo, rig, limit=0.01, max_influences=4)
    if fo.data.color_attributes:
        for ca in list(fo.data.color_attributes):
            fo.data.color_attributes.remove(ca)
    sheet = bpy.data.images.load(os.path.join(OUT, f"{AID}_face.png"))
    sheet.pack()
    fm = bpy.data.materials.new(f"{AID}_face")
    fm.use_nodes = True
    fb = fm.node_tree.nodes["Principled BSDF"]
    ft = fm.node_tree.nodes.new("ShaderNodeTexImage")
    ft.image = sheet
    fm.node_tree.links.new(ft.outputs["Color"], fb.inputs["Base Color"])
    fm.node_tree.links.new(ft.outputs["Alpha"], fb.inputs["Alpha"])
    fb.inputs["Roughness"].default_value = 0.82
    fo.data.materials.clear()
    fo.data.materials.append(fm)
    face_obj = fo
    REPORT["face_tris"] = tri_count(fo)
log("body tris", REPORT["body_tris"], "face tris", REPORT.get("face_tris"))

# ------------------------------------------------------------------ 4. actions
acts = AC.bake_all(rig, H)
REPORT["actions"] = {n: {"frames": s["length"], "loop": s["loop"], "contact": s["contact"]}
                     for n, s in AC.CLIPS.items()}
log("actions", list(acts))

# run cycle no-slide speed: planted foot travel / time while it is the lowest point
ad = rig.animation_data
ad.action = acts["Run_Forward"]
sc = bpy.context.scene
ys, zs = [], []
for f in range(0, 19):
    sc.frame_set(f)
    m = rig.matrix_world @ rig.pose.bones["Foot_L"].head
    ys.append(m.y)
    zs.append(m.z)
ys, zs = np.array(ys), np.array(zs)
idx = np.arange(0, 5)  # left stance f0-f4 (actions.py)
REPORT["run_stance_ankle_z"] = [round(float(z), 4) for z in zs[:5]]
if len(idx) > 1:
    REPORT["run_no_slide_speed_mps"] = round(float((ys[idx[-1]] - ys[idx[0]]) / ((idx[-1] - idx[0]) / AC.FPS)), 3)
log("run speed", REPORT.get("run_no_slide_speed_mps"))
ad.action = None

# ------------------------------------------------------------------ 5. review sheets (LOOK at them)
C_RACKET = Matrix.Rotation(math.radians(-90), 4, "X")   # racket local (shaft Z, face -Y) -> socket


def place_racket():
    if racket is None:
        return
    bpy.context.view_layer.update()
    pb = rig.pose.bones["Racket_Socket_R"]
    racket.matrix_world = rig.matrix_world @ pb.matrix @ C_RACKET


def sheet(frames_by_clip, name, views=("front", "right", "threequarter"), res=300):
    rows, labels = [], []
    tmp = os.path.join(OUT, f"_{name}_tmp")
    objs = [body] + ([face_obj] if face_obj else []) + ([racket] if racket else [])
    if racket is not None:
        racket.hide_set(False)
    for clip, fr in frames_by_clip:
        if clip:
            ad.action = acts[clip]
            sc.frame_set(fr)
        else:
            ad.action = None
            BR.reset_pose(rig)
        place_racket()
        d = os.path.join(tmp, f"{clip}_{fr}")
        bx_review.review(objs, d, views=views, modes=("matcap",), res=res, culling=True)
        rows.append([os.path.join(d, f"matcap_{v}.png") for v in views])
        labels.append(f"{clip or 'rest'} f{fr}")
    out = BR.tile_images(rows, os.path.join(OUT, f"{AID}_{name}.png"))
    with open(os.path.join(OUT, f"{AID}_{name}_legend.txt"), "w") as fh:
        fh.write("rows: " + ", ".join(labels) + "\ncols: " + ", ".join(views) + "\n")
    ad.action = None
    return out


if "--no-sheets" not in argv:
    sheet([(None, 0), ("Idle_Court", 12), ("Ready_Stance", 0), ("Run_Forward", 0), ("Run_Forward", 4)], "poses_a")
    sheet([("Swing_Forehand", 3), ("Swing_Forehand", 6), ("Swing_Forehand", 11),
           ("Swing_Backhand", 3), ("Swing_Backhand", 6), ("Swing_Backhand", 11)], "poses_swing")
    sheet([("Serve_Jump", 6), ("Serve_Jump", 19), ("Serve_Jump", 20), ("Serve_Jump", 29),
           ("Victory_Cheer", 5), ("Miss_Sad", 30)], "poses_b")
    log("sheets done")
BR.reset_pose(rig)

# ------------------------------------------------------------------ 6. gate + export
parts = [body] + ([face_obj] if face_obj else [])
gate = bx_audit.deliverable([body.name], profile="game")
REPORT["gate_body"] = {"pass": gate["pass"], "errors": gate["errors"][:6], "warnings": gate["warnings"][:6]}
log("gate", REPORT["gate_body"])
for o in parts:
    tri = o.modifiers.new("Triangulate", "TRIANGULATE")
    tri.keep_custom_normals = True
    BR.armature_first(o)
    if o.parent != rig:
        mw = o.matrix_world.copy()
        o.parent = rig
        o.matrix_world = mw
    if not any(m.type == "ARMATURE" for m in o.modifiers):
        am = o.modifiers.new("Armature", "ARMATURE")
        am.object = rig
        BR.armature_first(o)

bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, f"{AID}_rig.blend"))
GLB_KW = dict(export_format="GLB", use_selection=True, export_yup=True, export_apply=True,
              export_tangents=True, export_animations=True, export_animation_mode="ACTIONS",
              export_skins=True, export_def_bones=False, export_optimize_animation_size=False,
              export_force_sampling=True, export_frame_step=1, export_anim_single_armature=True,
              export_reset_pose_bones=True, export_morph=False,
              export_vertex_color="ACTIVE", export_all_vertex_colors=False)


def export_glb(path, objs):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.hide_set(False)
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.export_scene.gltf(filepath=path, **GLB_KW)
    return os.path.getsize(path)


if EXPORT:
    p = os.path.join(CHAR_DIR, f"{AID}.glb")
    REPORT["glb_bytes"] = export_glb(p, [rig, *parts])
    if racket is not None and rk.get("export_shared", False):   # one shared racket.glb, one owner
        racket.parent = None
        racket.matrix_world = Matrix.Identity(4)
        kw = dict(GLB_KW, export_animations=False, export_skins=False, export_vertex_color="NONE")
        bpy.ops.object.select_all(action="DESELECT")
        racket.hide_set(False)
        racket.select_set(True)
        bpy.context.view_layer.objects.active = racket
        bpy.ops.export_scene.gltf(filepath=os.path.join(CHAR_DIR, "racket.glb"), **kw)
    log("exported", p, REPORT["glb_bytes"])

json.dump(REPORT, open(os.path.join(OUT, f"{AID}_report.json"), "w"), indent=1, default=str)
print("BUILD_RESULT", json.dumps(REPORT, default=str))
