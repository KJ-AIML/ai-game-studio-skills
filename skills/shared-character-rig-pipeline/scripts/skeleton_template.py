"""Tennis Brothers shared character skeleton: one game rig for every animal.

Bone names and hierarchy follow docs/games/tennis_brothers/character-spec.md (owner, 2026-12-07):

    Root
      Pelvis ── Spine ── Chest ── Neck ── Head ── Ear_L / Ear_R
        │                  │                └── Headband_Tail_1 ── Headband_Tail_2
        │                  ├── Scarf_Tail_1 ── Scarf_Tail_2
        │                  └── Clavicle_L/R ── UpperArm ── Forearm ── Hand  (Hand_R ── Racket_Socket_R)
        ├── Tail_01 ── Tail_02 ── Tail_03 ── Tail_04
        └── Thigh_L/R ── Shin ── Foot
31 bones, 29 deform (Root and Racket_Socket_R do not deform); the spec text says 35-55 deform but its
own hierarchy gives 29, which is what the owner asked for. Max 4 influences, normalized.
The racket is a separate, unskinned object with its grip at the origin: in Godot it is attached
to Racket_Socket_R (BoneAttachment3D), so every animal shares one racket.glb.

Model convention (Blender): metres, Z up, feet on Z = 0, character faces -Y, +X = character's
LEFT. glTF export turns that into Godot +Y up, facing +Z.

Pipeline for any animal mesh (red panda first; image-to-3D meshes later):

    lm   = landmarks(spec)                  # animal JSON (seed a new one with guess_landmarks)
    rig  = build_armature(lm)               # bones placed on the mesh's own (any) pose
    bind(rig, body, garments, ...)          # proxy bone heat (works on multi-shell / AI meshes),
                                            # garments copy the body, head/ears/headband rules
    normalize_rest(rig, meshes)             # arms to a 45 deg A-pose, legs straight, socket
                                            # along the arm facing forward -> canonical rest
After normalize_rest every animal has the SAME rest directions and rolls; only bone lengths and
positions differ, so actions.py (rotations relative to the parent) plays the same on every body
and Godot can share clips between animals.
"""
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Matrix, Vector

# Folder holding the scenario-blender-* companion skills (bx_* modules). Override when they are
# installed elsewhere, e.g. inside a plugin cache.
SKILLS = os.path.expanduser(os.environ.get("STUDIO_COMPANION_SKILLS", "~/.claude/skills"))
for _p in ("scenario-blender-expert/scripts", "scenario-blender-rigging/scripts",
           "scenario-blender-animation/scripts", "scenario-blender-export/scripts"):
    if os.path.join(SKILLS, _p) not in sys.path:
        sys.path.append(os.path.join(SKILLS, _p))
import bx_rig as BR  # noqa: E402

# name, parent, deform
BONES = [
    ("Root", None, False),
    ("Pelvis", "Root", True),
    ("Spine", "Pelvis", True),
    ("Chest", "Spine", True),
    ("Neck", "Chest", True),
    ("Head", "Neck", True),
    ("Ear_L", "Head", True),
    ("Ear_R", "Head", True),
    ("Headband_Tail_1", "Head", True),
    ("Headband_Tail_2", "Headband_Tail_1", True),
    ("Scarf_Tail_1", "Chest", True),
    ("Scarf_Tail_2", "Scarf_Tail_1", True),
    ("Clavicle_L", "Chest", True),
    ("UpperArm_L", "Clavicle_L", True),
    ("Forearm_L", "UpperArm_L", True),
    ("Hand_L", "Forearm_L", True),
    ("Clavicle_R", "Chest", True),
    ("UpperArm_R", "Clavicle_R", True),
    ("Forearm_R", "UpperArm_R", True),
    ("Hand_R", "Forearm_R", True),
    ("Racket_Socket_R", "Hand_R", False),
    ("Thigh_L", "Pelvis", True),
    ("Shin_L", "Thigh_L", True),
    ("Foot_L", "Shin_L", True),
    ("Thigh_R", "Pelvis", True),
    ("Shin_R", "Thigh_R", True),
    ("Foot_R", "Shin_R", True),
    ("Tail_01", "Pelvis", True),
    ("Tail_02", "Tail_01", True),
    ("Tail_03", "Tail_02", True),
    ("Tail_04", "Tail_03", True),
]
BONE_NAMES = [b[0] for b in BONES]
PARENT = {b[0]: b[1] for b in BONES}
DEFORM = [b[0] for b in BONES if b[2]]

# Canonical rest directions (armature space). A-pose 45 deg, legs straight down, feet forward.
A_POSE_DEG = 45.0
_a = math.radians(A_POSE_DEG)
ARM_DIR = {"L": Vector((math.cos(_a), 0.0, -math.sin(_a))),
           "R": Vector((-math.cos(_a), 0.0, -math.sin(_a)))}
LEG_DIR = Vector((0.0, 0.0, -1.0))
FOOT_DIR = Vector((0.0, -1.0, 0.0))
FWD = Vector((0.0, -1.0, 0.0))
UP = Vector((0.0, 0.0, 1.0))
# Racket socket at rest: Y (shaft) continues the right arm, Z (string-face normal) looks forward.
SOCKET_FACE = FWD

REQUIRED = ("pelvis", "chest_top", "head_base", "crown", "shoulder_L", "elbow_L", "wrist_L",
            "hand_tip_L", "hip_L", "knee_L", "ankle_L", "toe_L", "ear_base_L", "ear_tip_L",
            "tail", "grip_R")


def mirror(p):
    return (-p[0], p[1], p[2])


def landmarks(spec):
    """Landmarks from an animal spec dict (JSON). *_L points are mirrored to *_R unless the spec
    gives the R point (asymmetric poses: the red panda's right arm holds the racket up)."""
    lm = {}
    for k, val in spec["landmarks"].items():
        if k.startswith("_"):
            continue
        lm[k] = [tuple(p) for p in val] if isinstance(val[0], (list, tuple)) else tuple(val)
    for k in list(lm):
        if k.endswith("_L") and k[:-2] + "_R" not in lm:
            lm[k[:-2] + "_R"] = mirror(lm[k])
    missing = [k for k in REQUIRED if k not in lm]
    if missing:
        raise ValueError(f"landmarks missing: {missing}")
    return lm


def guess_landmarks(objs):
    """Seed landmarks for a NEW chibi mesh (A- or T-posed, facing -Y, feet on 0) from cross-
    sections: always check the placement sheet and write corrected points into the animal JSON."""
    V = np.vstack([BR.world_coords(o, evaluated=False) for o in objs])
    zmin, zmax = float(V[:, 2].min()), float(V[:, 2].max())
    H = zmax - zmin
    z = lambda f: zmin + f * H  # noqa: E731

    def half_width(f, band=0.015):
        m = np.abs(V[:, 2] - z(f)) < band * H
        return float(np.percentile(np.abs(V[m, 0]), 97)) if m.any() else 0.2 * H
    # widest section in the arm band = hand tips; torso width just under the head
    arm_f = max(np.linspace(0.25, 0.48, 12), key=half_width)
    tip_x = half_width(arm_f)
    torso_x = half_width(0.30)
    sh_x = 0.85 * torso_x
    hand = (tip_x, 0.0, z(arm_f))
    sh = (sh_x, 0.0, z(0.44))
    lerp = lambda a, b, t: tuple(a[i] + (b[i] - a[i]) * t for i in range(3))  # noqa: E731
    back_y = float(np.percentile(V[:, 1], 99))
    lm = {
        "pelvis": (0, 0, z(0.20)), "chest_top": (0, 0, z(0.44)), "head_base": (0, 0, z(0.50)),
        "crown": (0, 0, zmax), "shoulder_L": sh, "elbow_L": lerp(sh, hand, 0.45),
        "wrist_L": lerp(sh, hand, 0.72), "hand_tip_L": hand,
        "hip_L": (0.45 * torso_x, 0, z(0.19)), "knee_L": (0.47 * torso_x, -0.01 * H, z(0.105)),
        "ankle_L": (0.48 * torso_x, 0, z(0.05)), "toe_L": (0.50 * torso_x, -0.10 * H, z(0.05)),
        "ear_base_L": (0.30 * H * 0.55, 0.03 * H, z(0.87)), "ear_tip_L": (0.30 * H * 0.85, 0.05 * H, zmax),
        "tail": [(0, 0.10 * H, z(0.22)), (0, 0.6 * back_y, z(0.18)), (0, 0.85 * back_y, z(0.22)),
                 (0, 0.95 * back_y, z(0.32)), (0, 0.9 * back_y, z(0.42))],
        "grip_R": lerp((-sh[0], 0, sh[2]), (-hand[0], 0, hand[2]), 0.85),
    }
    return lm


def build_armature(lm, name="RIG"):
    """Deform skeleton placed on the mesh as modeled (any pose). Returns the rig object."""
    rig = BR.new_armature(name)
    P = lambda k: Vector(lm[k])  # noqa: E731
    pel, ct, hb, cr = P("pelvis"), P("chest_top"), P("head_base"), P("crown")
    H = cr.z
    s0 = pel.lerp(ct, 0.30)
    s1 = pel.lerp(ct, 0.64)
    BR.activate(rig, "EDIT")
    eb = rig.data.edit_bones
    BR.new_bone(eb, "Root", (0, 0, 0), (0, 0, 0.12 * H))
    BR.new_bone(eb, "Pelvis", pel, s0, parent="Root", deform=True)
    BR.new_bone(eb, "Spine", s0, s1, parent="Pelvis", connect=True, deform=True)
    BR.new_bone(eb, "Chest", s1, ct, parent="Spine", connect=True, deform=True)
    BR.new_bone(eb, "Neck", ct, hb, parent="Chest", connect=True, deform=True)
    BR.new_bone(eb, "Head", hb, Vector((hb.x, hb.y, cr.z)), parent="Neck", connect=True, deform=True)
    for s in "LR":
        BR.new_bone(eb, f"Ear_{s}", P(f"ear_base_{s}"), P(f"ear_tip_{s}"), parent="Head", deform=True)
        sh = P(f"shoulder_{s}")
        BR.new_bone(eb, f"Clavicle_{s}", Vector((sh.x * 0.3, ct.y, ct.z - 0.01 * H)), sh,
                    parent="Chest", deform=True)
        chain = [("UpperArm", "shoulder", "elbow"), ("Forearm", "elbow", "wrist"),
                 ("Hand", "wrist", "hand_tip")]
        par = f"Clavicle_{s}"
        for bn, a, b in chain:
            BR.new_bone(eb, f"{bn}_{s}", P(f"{a}_{s}"), P(f"{b}_{s}"), parent=par, connect=True,
                        deform=True)
            par = f"{bn}_{s}"
        BR.new_bone(eb, f"Thigh_{s}", P(f"hip_{s}"), P(f"knee_{s}"), parent="Pelvis", deform=True)
        BR.new_bone(eb, f"Shin_{s}", P(f"knee_{s}"), P(f"ankle_{s}"), parent=f"Thigh_{s}",
                    connect=True, deform=True)
        BR.new_bone(eb, f"Foot_{s}", P(f"ankle_{s}"), P(f"toe_{s}"), parent=f"Shin_{s}",
                    connect=True, deform=True)
    tp = [Vector(p) for p in lm["tail"]]
    for i in range(4):
        BR.new_bone(eb, f"Tail_0{i + 1}", tp[i], tp[i + 1], parent="Pelvis" if i == 0 else f"Tail_0{i}",
                    connect=i > 0, deform=True)
    # Dangling cloth: default stubs when the animal JSON has none (bones exist on every animal so
    # clips stay identical; they simply get no weights on a mesh without cloth tails).
    hbt = [Vector(p) for p in lm.get("headband_tail", [(0, 0.20 * H, 0.88 * H), (0, 0.25 * H, 0.85 * H),
                                                         (0, 0.27 * H, 0.80 * H)])]
    sct = [Vector(p) for p in lm.get("scarf_tail", [(0, -0.10 * H, 0.50 * H), (0, -0.13 * H, 0.45 * H),
                                                      (0, -0.14 * H, 0.40 * H)])]
    BR.new_bone(eb, "Headband_Tail_1", hbt[0], hbt[1], parent="Head", deform=True)
    BR.new_bone(eb, "Headband_Tail_2", hbt[1], hbt[2], parent="Headband_Tail_1", connect=True, deform=True)
    BR.new_bone(eb, "Scarf_Tail_1", sct[0], sct[1], parent="Chest", deform=True)
    BR.new_bone(eb, "Scarf_Tail_2", sct[1], sct[2], parent="Scarf_Tail_1", connect=True, deform=True)
    g = P("grip_R")
    rd = Vector(lm.get("racket_dir", ARM_DIR["R"])).normalized()
    BR.new_bone(eb, "Racket_Socket_R", g, g + rd * 0.08 * H, parent="Hand_R")
    eb["Racket_Socket_R"].align_roll(Vector(lm.get("racket_face", SOCKET_FACE)))
    BR.activate(rig, "OBJECT")
    return rig


def _nearest_segment_weights(P, segs, power=4.0, eps=1e-4):
    """Inverse-distance weights of points P to bone segments (head, tail)."""
    D = []
    for a, b in segs:
        a, b = np.array(a), np.array(b)
        ab = b - a
        t = np.clip(((P - a) @ ab) / max(ab @ ab, 1e-12), 0, 1)
        D.append(np.linalg.norm(P - (a + t[:, None] * ab), axis=1))
    D = np.stack(D, 1)
    W = 1.0 / np.maximum(D, eps) ** power
    return W / W.sum(1, keepdims=True), D


def _bone_seg(rig, n):
    b = rig.data.bones[n]
    return tuple(rig.matrix_world @ b.head_local), tuple(rig.matrix_world @ b.tail_local)


def set_weights_by_segments(obj, rig, bones, mask=None, power=4.0, limit=4):
    """Overwrite weights of (masked) vertices with smooth nearest-bone-segment weights."""
    V = BR.world_coords(obj, evaluated=False)
    mask = np.ones(len(V), bool) if mask is None else mask
    W, names = BR.weight_matrix(obj)
    for n in bones:
        if n not in names:
            obj.vertex_groups.new(name=n)
    W, names = BR.weight_matrix(obj)
    Wn, _ = _nearest_segment_weights(V[mask], [_bone_seg(rig, n) for n in bones], power)
    rows = W[mask]
    rows[:] = 0
    for j, n in enumerate(bones):
        rows[:, names.index(n)] = Wn[:, j]
    W[mask] = rows
    BR.write_weights(obj, W, names)
    BR.clean_weights(obj, rig, limit=0.01, max_influences=limit)


def cloth_tail_weights(obj, rig, base, chain, radius_h=0.04):
    """Single-mesh animals (cloth modeled into the body): vertices around a dangling cloth chain
    (beyond its root, within radius) blend from `base` onto the chain bones."""
    V = BR.world_coords(obj, evaluated=False)
    a, b = (np.array(p) for p in _bone_seg(rig, chain[0]))
    ab = b - a
    t = ((V - a) @ ab) / max(ab @ ab, 1e-12)
    _, D = _nearest_segment_weights(V, [_bone_seg(rig, n) for n in chain])
    m = (t > -0.15) & (D.min(1) < radius_h * float(rig.dimensions.z))
    if m.any():
        set_weights_by_segments(obj, rig, [base, *chain], m, power=3.0)
    return int(m.sum())


def restrict_ears(obj, rig, radius_h=0.075):
    """Ear bones may only move the ear itself: vertices beyond the ear base (along the bone) and
    near it. Bone heat spreads Ear weights over the cranium, which drags the face decal."""
    V = BR.world_coords(obj, evaluated=False)
    W, names = BR.weight_matrix(obj)
    if "Head" not in names:
        return 0
    hc = names.index("Head")
    H = float(rig.dimensions.z)
    changed = 0
    for ear in ("Ear_L", "Ear_R"):
        if ear not in names:
            continue
        a, b = (np.array(p) for p in _bone_seg(rig, ear))
        ab = b - a
        t = ((V - a) @ ab) / max(ab @ ab, 1e-12)
        d = np.linalg.norm(V - (a + np.clip(t, 0, 1)[:, None] * ab), axis=1)
        bad = ((t < 0.0) | (d > radius_h * H)) & (W[:, names.index(ear)] > 0)
        # fade in over the first 25 % of the ear so the base does not crease
        fade = np.clip(t / 0.25, 0.0, 1.0)
        ec = names.index(ear)
        W[:, hc] += W[:, ec] * np.where(bad, 1.0, 1.0 - fade)
        W[:, ec] *= np.where(bad, 0.0, fade)
        changed += int(bad.sum())
    BR.write_weights(obj, W, names)
    return changed


def limit_groups(obj, rig, mask, keep, fallback="Head"):
    """For masked vertices keep only the `keep` bones (renormalized; empty rows -> fallback)."""
    W, names = BR.weight_matrix(obj)
    if not len(W) or not mask.any():
        return
    keep_cols = np.array([n in keep for n in names])
    Wm = W[mask]
    Wm[:, ~keep_cols] = 0
    if fallback in names:
        empty = Wm.sum(1) < 1e-6
        Wm[empty, names.index(fallback)] = 1.0
    Wm /= np.maximum(Wm.sum(1, keepdims=True), 1e-9)
    W[mask] = Wm
    BR.write_weights(obj, W, names)


def bind(rig, body, garments=(), head_z=None, headband=None, scarf=None, max_influences=4, sigma_h=0.022):
    """Spec weights:
    - body (fur shells joined): proxy bone heat (chibi / AI meshes fail direct heat);
    - everything above the chin: Head 100 %, ears free to their Ear bones (the cranium never
      stretches with the neck);
    - garments (shirt, shorts): the body's weights, so clothes follow the fur exactly;
    - headband: Head 100 % except the knot tail (Headband_Tail_1/2);
    - scarf: the body's weights, its dangling tail on Scarf_Tail_1/2.
    Then Limit Total 4 + Normalize on every part."""
    garments = list(garments)
    extra = [o for o in (headband, scarf) if o is not None]
    # One voxel proxy of fur + clothes together: the fur under the clothes was culled, so a garment
    # copying the body's weights would pick up whatever skin is nearest (arms, thighs) and crumple.
    parts = [body, *garments, *extra]
    for o in parts:
        for g in list(o.vertex_groups):
            o.vertex_groups.remove(g)
        for md in [m for m in o.modifiers if m.type == "ARMATURE"]:
            o.modifiers.remove(md)
    px = BR.proxy_weights(rig, parts, keep_proxy=True)
    smooth_from_proxy(px, parts, rig, sigma_h=sigma_h)
    me = px.data
    bpy.data.objects.remove(px)
    bpy.data.meshes.remove(me)
    rep = {"route": "proxy(body+garments), gaussian-sampled"}
    for o in parts:
        BR.strip_opposite_side(o, rig)
        BR.remove_non_deform_groups(o, rig)
        if not any(m.type == "ARMATURE" for m in o.modifiers):
            am = o.modifiers.new("Armature", "ARMATURE")
            am.object = rig
        mw = o.matrix_world.copy()
        o.parent = rig
        o.matrix_world = mw
        BR.armature_first(o)
    for g in garments:
        copy_under_garment(body, g, rig)
    if head_z is not None:
        V = BR.world_coords(body, evaluated=False)
        limit_groups(body, rig, V[:, 2] >= head_z, ("Head", "Ear_L", "Ear_R"))
        restrict_ears(body, rig)
    if headband is not None:
        V = BR.world_coords(headband, evaluated=False)
        _, D = _nearest_segment_weights(V, [_bone_seg(rig, "Headband_Tail_1"), _bone_seg(rig, "Headband_Tail_2")])
        tail = D.min(1) < 0.035 * rig.dimensions.z
        for g in list(headband.vertex_groups):
            headband.vertex_groups.remove(g)
        headband.vertex_groups.new(name="Head").add(range(len(V)), 1.0, "REPLACE")
        if tail.any():
            set_weights_by_segments(headband, rig, ["Head", "Headband_Tail_1", "Headband_Tail_2"], tail)
    if scarf is not None:
        # ring rides the neck/chest, the flap its own chain (never the head: it sits on the chin)
        for g in list(scarf.vertex_groups):
            scarf.vertex_groups.remove(g)
        scarf.vertex_groups.new(name="Neck").add(range(len(scarf.data.vertices)), 1.0, "REPLACE")
        set_weights_by_segments(scarf, rig, ["Chest", "Neck", "Scarf_Tail_1", "Scarf_Tail_2"], power=3.0)
    for o in [body, *garments, *extra]:
        BR.clean_weights(o, rig, limit=0.01, max_influences=max_influences)
    rep["final"] = {o.name: BR.weight_report(o, rig, expect_inside=(o == body)) for o in [body, *garments, *extra]}
    return rep


def smooth_from_proxy(px, parts, rig, k=16, sigma_h=0.022):
    """Weights as a smooth function of POSITION: each vertex averages the proxy's bone-heat
    weights over its k nearest proxy vertices with a Gaussian (sigma = sigma_h * height). Layers a
    centimetre apart (fur, shirt, shorts, scarf) then get practically the same weights and move
    together instead of poking through each other in twists."""
    from mathutils.kdtree import KDTree
    Vp = BR.world_coords(px, evaluated=False)
    Wp, names = BR.weight_matrix(px)
    kd = KDTree(len(Vp))
    for i, c in enumerate(Vp):
        kd.insert(c, i)
    kd.balance()
    sig = sigma_h * float(np.ptp(Vp[:, 2]))
    for o in parts:
        V = BR.world_coords(o, evaluated=False)
        W = np.zeros((len(V), len(names)))
        for i, c in enumerate(V):
            hits = kd.find_n(c, k)
            idx = np.array([h[1] for h in hits])
            d = np.array([h[2] for h in hits])
            w = np.exp(-0.5 * (d / sig) ** 2) + 1e-9
            W[i] = (w[:, None] * Wp[idx]).sum(0) / w.sum()
        for g in list(o.vertex_groups):
            o.vertex_groups.remove(g)
        for n in names:
            o.vertex_groups.new(name=n)
        BR.write_weights(o, W, names)


def cull_hidden(obj, covers, reach=0.045):
    """Delete faces of `obj` hidden under the `covers` (garments): a ray from the face centre
    along its normal hits a cover within reach * height, and so do rays from its corners.
    Owner's spec: remove faces the clothes hide (they only poke through in motion)."""
    import bmesh
    from mathutils.bvhtree import BVHTree
    dg = bpy.context.evaluated_depsgraph_get()
    trees = [BVHTree.FromObject(c, dg) for c in covers]
    H = max(o.dimensions.z for o in [obj, *covers])
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bm.normal_update()
    mw = obj.matrix_world
    dead = []
    for f in bm.faces:
        n = (mw.to_3x3() @ f.normal).normalized()
        pts = [mw @ f.calc_center_median()] + [mw @ v.co for v in f.verts]
        ok = True
        for p in pts:
            hit = any(t.ray_cast(p + n * 1e-4, n, reach * H)[0] is not None for t in trees)
            if not hit:
                ok = False
                break
        if ok:
            dead.append(f)
    bmesh.ops.delete(bm, geom=dead, context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.update()
    return len(dead)


def copy_under_garment(body, garment, rig, reach=0.025):
    """Fur vertices under (or just outside) a garment take the nearest garment vertex's weights,
    so both surfaces deform identically and the fur cannot poke through in bends."""
    from mathutils.kdtree import KDTree
    Vb = BR.world_coords(body, evaluated=False)
    Vg = BR.world_coords(garment, evaluated=False)
    kd = KDTree(len(Vg))
    for i, c in enumerate(Vg):
        kd.insert(c, i)
    kd.balance()
    Wb, nb = BR.weight_matrix(body)
    Wg, ng = BR.weight_matrix(garment)
    for n in ng:
        if n not in nb:
            body.vertex_groups.new(name=n)
    Wb, nb = BR.weight_matrix(body)
    col = [nb.index(n) for n in ng]
    H = float(np.ptp(Vb[:, 2]))
    hit = 0
    for i, c in enumerate(Vb):
        _, j, d = kd.find(c)
        if d < reach * H:
            row = np.zeros(len(nb))
            row[col] = Wg[j]
            Wb[i] = row
            hit += 1
    BR.write_weights(body, Wb, nb)
    return hit


def _pose_matrix_for(pb, direction, up=None):
    """Armature-space matrix putting pb's Y axis along `direction` (head kept), Z toward `up`."""
    y = Vector(direction).normalized()
    cur = pb.matrix.to_3x3()
    z = Vector(up) if up is not None else cur.col[2]
    x = y.cross(z)
    if x.length < 1e-6:
        x = cur.col[0]
    x.normalize()
    z = x.cross(y).normalized()
    M = Matrix((x, y, z)).transposed().to_4x4()
    M.translation = pb.matrix.translation
    return M


def aim_pose(rig, bone, direction, up=None):
    """Point pb along `direction`. up=None: minimal swing (no twist about the bone axis, so the
    skin is not wrung); up given: full orientation (only for non-deforming bones)."""
    pb = rig.pose.bones[bone]
    if up is None:
        M = pb.matrix.copy()
        cur = M.to_3x3().col[1].normalized()
        q = cur.rotation_difference(Vector(direction).normalized())
        R = q.to_matrix() @ M.to_3x3()
        N = R.to_4x4()
        N.translation = M.translation
        pb.matrix = N
    else:
        pb.matrix = _pose_matrix_for(pb, direction, up)
    bpy.context.view_layer.update()


def normalize_rest(rig, meshes, attached=()):
    """Pose the limbs to the canonical rest (A-pose arms, straight legs, flat feet forward, socket
    continuing the right arm with its face forward), bake the meshes into it and make it the
    rest pose. Spine, head, ears and tail keep the modeled shape (they are per-animal).
    `attached`: unskinned objects parented to the socket (the modeled racket) follow it."""
    BR.activate(rig, "POSE")
    for s in "LR":
        for b in (f"UpperArm_{s}", f"Forearm_{s}", f"Hand_{s}"):
            aim_pose(rig, b, ARM_DIR[s])
        aim_pose(rig, f"Thigh_{s}", LEG_DIR)
        aim_pose(rig, f"Shin_{s}", LEG_DIR)
        aim_pose(rig, f"Foot_{s}", FOOT_DIR)
    aim_pose(rig, "Racket_Socket_R", ARM_DIR["R"], SOCKET_FACE)
    BR.activate(rig, "OBJECT")
    # unskinned followers: bake their world matrices before the rest changes
    keep = {o.name: o.matrix_world.copy() for o in attached}
    for o in attached:
        o.parent = None
        o.matrix_world = keep[o.name]
    BR.apply_pose_as_rest(rig, meshes)
    set_canonical_rolls(rig)


def set_canonical_rolls(rig):
    """Deterministic local axes on every animal: bones' local Z toward the character's front
    (-Y), or up for bones that already point forward (feet); the socket Z = string-face normal."""
    BR.activate(rig, "EDIT")
    for b in rig.data.edit_bones:
        if b.name == "Racket_Socket_R":
            b.align_roll(SOCKET_FACE)
            continue
        d = (b.tail - b.head).normalized()
        b.align_roll(FWD if abs(d.dot(FWD)) < 0.9 else UP)
    BR.activate(rig, "OBJECT")


def rest_report(rig):
    """Rest directions of the limb bones vs the canonical ones (degrees off)."""
    out = {}
    for s in "LR":
        for b in (f"UpperArm_{s}", f"Forearm_{s}", f"Hand_{s}"):
            out[b] = round(math.degrees(_dir(rig, b).angle(ARM_DIR[s])), 2)
        out[f"Thigh_{s}"] = round(math.degrees(_dir(rig, f"Thigh_{s}").angle(LEG_DIR)), 2)
    return out


def _dir(rig, n):
    b = rig.data.bones[n]
    return (b.tail_local - b.head_local).normalized()
