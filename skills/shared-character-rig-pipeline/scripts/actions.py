"""Tennis Brothers shared action set, authored on skeleton_template's canonical rest.

Poses are rotations in ARMATURE axes applied relative to the parent (FK), so they mean the same
thing on every animal after normalize_rest (character faces -Y, +X = character's left, Z up):
  vertical bones (Pelvis..Head): +X pitch forward, +Y lean to the character's left, +Z turn left
  arms (rest 45 deg down-out):   R: +Y raises sideways, -X forward, +Z sweeps forward
                                 L: -Y raises sideways, -X forward, -Z sweeps forward
  legs (rest straight down):     -X swings forward, shin +X bends the knee, foot +X points toes
  tail (back and up):            -X droops, Z sways
"loc" = Pelvis offset in units of character height H (armature axes).
Racket_Socket_R is never keyed: the racket follows Hand_R.

30 fps. Owner's spec (character-spec.md): Idle_Court loop 30-60 f, Run_Forward loop 16-24 f,
Swing_Forehand / Swing_Backhand 15-20 f (anticipation 3-4, hit 2-3, follow-through), Serve_Jump
30-40 f, Victory_Cheer. Ready_Stance and Miss_Sad are extra (game states). CONTACT = the frame the
racket meets the ball; Godot aligns it with the hit (avatar.gd CONTACT_S mirrors these numbers).
"""
import math

import bpy
from mathutils import Euler, Quaternion, Vector

FPS = 30
BODY = ["Pelvis", "Spine", "Chest", "Neck", "Head", "Ear_L", "Ear_R", "Headband_Tail_1",
        "Headband_Tail_2", "Scarf_Tail_1", "Scarf_Tail_2", "Clavicle_L", "UpperArm_L", "Forearm_L",
        "Hand_L", "Clavicle_R", "UpperArm_R", "Forearm_R", "Hand_R", "Thigh_L", "Shin_L", "Foot_L",
        "Thigh_R", "Shin_R", "Foot_R", "Tail_01", "Tail_02", "Tail_03", "Tail_04"]


def merge(*poses):
    out = {}
    for p in poses:
        for k, v in p.items():
            if k in ("racket", "air"):
                out[k] = v
            elif k == "loc":
                out[k] = tuple(a + b for a, b in zip(out.get(k, (0, 0, 0)), v))
            elif k in out:
                out[k] = tuple(a + b for a, b in zip(out[k], v))
            else:
                out[k] = tuple(v)
    return out


def over(base, d):
    """Copy of `base` with the keys of `d` REPLACED (merge() adds)."""
    out = dict(base)
    out.update(d)
    return out


def mix(a, b, t=0.5):
    """Breakdown between two poses (rotations and loc lerped; racket/air from the nearer one)."""
    out = {}
    for k in set(a) | set(b):
        if k in ("racket", "air"):
            src = a if t < 0.5 else b
            if k in src:
                out[k] = src[k]
            continue
        va, vb = a.get(k, (0, 0, 0)), b.get(k, (0, 0, 0))
        out[k] = tuple(x + (y - x) * t for x, y in zip(va, vb))
    return out


def legs(thigh, shin, foot, spread=0.0):
    return {"Thigh_L": (thigh, -spread, 0), "Thigh_R": (thigh, spread, 0), "Shin_L": (shin, 0, 0),
            "Shin_R": (shin, 0, 0), "Foot_L": (foot, 0, 0), "Foot_R": (foot, 0, 0)}


def tail(x=0.0, z=0.0, lag=1.0):
    return {"Tail_01": (x, 0, z), "Tail_02": (x * lag, 0, z * lag), "Tail_03": (x * lag, 0, z * lag),
            "Tail_04": (x * lag * 0.6, 0, z * lag * 0.6)}


def cloth(x=0.0, z=0.0):
    return {"Headband_Tail_1": (x, 0, z), "Headband_Tail_2": (x * 0.8, 0, z * 0.8),
            "Scarf_Tail_1": (x * 0.5, 0, z), "Scarf_Tail_2": (x * 0.4, 0, z * 0.8)}


# Relaxed arms + racket held low in front (the idle base).
ARMS_RELAXED = {"UpperArm_L": (-8, 18, 0), "Forearm_L": (-18, 0, 0), "Hand_L": (-10, 0, 0),
                "UpperArm_R": (-22, -12, 10), "Forearm_R": (-35, 0, 0), "Hand_R": (-35, 0, 30)}
IDLE_BASE = merge(legs(-12, 22, -10), ARMS_RELAXED, {"loc": (0, 0, -0.012), "Spine": (3, 0, 0),
                                                       "Head": (-4, 0, 0)},
                  {"racket": ((-0.30, -0.45, -0.84), (-0.85, 0.3, 0.0))})
READY_BASE = merge(legs(-22, 42, -20, spread=9), {"loc": (0, 0, -0.032), "Spine": (7, 0, 0),
                   "Chest": (2, 0, 0), "Head": (-8, 0, 0),
                   "UpperArm_L": (-52, 8, 0), "Forearm_L": (-35, 0, 0),
                   "UpperArm_R": (-50, -4, 10), "Forearm_R": (-35, 0, 0), "Hand_R": (-55, 0, 45),
                   "racket": ((0.45, -0.78, 0.42), (0.0, -0.5, -1.0))},
                   tail(8, 0))

CLIPS = {}


def clip(name, length, loop, keys, contact=None, hold_end=False):
    CLIPS[name] = {"length": length, "loop": loop, "keys": keys, "contact": contact, "hold_end": hold_end}


# ---------------------------------------------------------------- Idle_Court (48 f loop)
clip("Idle_Court", 48, True, [
    (0, merge(IDLE_BASE, tail(0, 9), cloth(0, 6), {"Chest": (-2, 0, 0), "Head": (0, 0, 3)})),
    (6, merge(IDLE_BASE, tail(0, 4, 1.6), {"loc": (0, 0, -0.010)})),
    (12, merge(IDLE_BASE, tail(0, -2, 1.4), cloth(0, 0), {"loc": (0, 0, -0.026), "Chest": (1, 0, 0)})),
    (24, merge(IDLE_BASE, tail(0, -9), cloth(0, -6), {"Chest": (0, 0, 0), "Head": (0, 0, -3)})),
    (30, merge(IDLE_BASE, tail(0, -4, 1.6), {"Ear_L": (0, 18, 0)})),
    (32, merge(IDLE_BASE, tail(0, -2, 1.4), {"Ear_L": (0, -6, 0)})),
    (36, merge(IDLE_BASE, tail(0, 2, 1.4), cloth(0, 0), {"loc": (0, 0, -0.026), "Chest": (1, 0, 0)})),
    (48, merge(IDLE_BASE, tail(0, 9), cloth(0, 6), {"Chest": (-2, 0, 0), "Head": (0, 0, 3)})),
])

# ---------------------------------------------------------------- Ready_Stance (24 f loop)
clip("Ready_Stance", 24, True, [
    (0, merge(READY_BASE, {"loc": (0.012, 0, 0), "Pelvis": (0, -4, 0), "Head": (0, 4, 0)}, tail(0, 10))),
    (6, merge(READY_BASE, {"loc": (0, 0, -0.012)})),
    (12, merge(READY_BASE, {"loc": (-0.012, 0, 0), "Pelvis": (0, 4, 0), "Head": (0, -4, 0)}, tail(0, -10))),
    (18, merge(READY_BASE, {"loc": (0, 0, -0.012)})),
    (24, merge(READY_BASE, {"loc": (0.012, 0, 0), "Pelvis": (0, -4, 0), "Head": (0, 4, 0)}, tail(0, 10))),
])

# ---------------------------------------------------------------- Run_Forward (18 f loop)
# Left stance f0-f4 (contact, down, push-off), flight f5-f8, right stance f9-f13, flight f14-17.
# Pelvis heights come from the leg lengths so the stance ankle stays on the ground and travels
# back at a constant speed (build reports run_no_slide_speed_mps; Godot scales playback by it).
RUN_TOP = {"Spine": (14, 0, 0), "Head": (-12, 0, 0)}
RUN_K = [
    {"loc": (0, 0, -0.021), "Pelvis": (0, 0, 8), "Chest": (0, 0, -14),
     "Thigh_L": (-35, 0, 0), "Shin_L": (15, 0, 0), "Foot_L": (20, 0, 0),
     "Thigh_R": (30, 0, 0), "Shin_R": (70, 0, 0), "Foot_R": (20, 0, 0),
     "UpperArm_L": (45, 22, 0), "Forearm_L": (-60, 0, 0), "UpperArm_R": (-50, -18, 0), "Forearm_R": (-55, 0, 0)},
    {"loc": (0, 0, -0.018), "Pelvis": (0, 0, 4), "Chest": (0, 0, -7),
     "Thigh_L": (-20, 0, 0), "Shin_L": (55, 0, 0), "Foot_L": (-35, 0, 0),
     "Thigh_R": (-5, 0, 0), "Shin_R": (95, 0, 0), "Foot_R": (15, 0, 0),
     "UpperArm_L": (25, 20, 0), "Forearm_L": (-60, 0, 0), "UpperArm_R": (-30, -18, 0), "Forearm_R": (-55, 0, 0)},
    {"loc": (0, 0, 0.0), "Pelvis": (0, 0, -2), "Chest": (0, 0, 4),
     "Thigh_L": (25, 0, 0), "Shin_L": (20, 0, 0), "Foot_L": (25, 0, 0),
     "Thigh_R": (-40, 0, 0), "Shin_R": (60, 0, 0), "Foot_R": (0, 0, 0),
     "UpperArm_L": (-10, 20, 0), "Forearm_L": (-60, 0, 0), "UpperArm_R": (10, -18, 0), "Forearm_R": (-55, 0, 0)},
    {"loc": (0, 0, 0.022), "Pelvis": (0, 0, -6), "Chest": (0, 0, 10),
     "Thigh_L": (35, 0, 0), "Shin_L": (55, 0, 0), "Foot_L": (20, 0, 0),
     "Thigh_R": (-45, 0, 0), "Shin_R": (35, 0, 0), "Foot_R": (-5, 0, 0),
     "UpperArm_L": (-40, 20, 0), "Forearm_L": (-60, 0, 0), "UpperArm_R": (40, -18, 0), "Forearm_R": (-55, 0, 0)},
]
RUN_GRIP = {"racket": ((-0.45, -0.60, -0.65), (-1.0, 0.0, 0.0))}


def mirror_pose(p):
    """Swap L/R and mirror the rotations (X kept, Y and Z negated) and loc x."""
    out = {}
    for k, v in p.items():
        if k == "loc":
            out[k] = (-v[0], v[1], v[2])
            continue
        m = k[:-2] + ("_R" if k.endswith("_L") else "_L") if k[-2:] in ("_L", "_R") else k
        out[m] = (v[0], -v[1], -v[2])
    # mirroring swaps the arms but the racket stays in the right hand: re-mirror the arm sides
    return out


def run_key(i, mirrored):
    p = RUN_K[i]
    if mirrored:
        p = mirror_pose(p)
        # arms keep their own side's abduction sign
        for s, sg in (("L", 1), ("R", -1)):
            x, y, z = p[f"UpperArm_{s}"]
            p[f"UpperArm_{s}"] = (x, sg * abs(y), z)
    return merge(RUN_TOP, p, RUN_GRIP)


# Run_Forward is generated per rig (run_keys below): 2-bone IK puts each stance ankle on the ground
# moving back at ONE constant speed, so a single playback rate removes foot sliding. 18 frames,
# stance 5 frames per foot (bounding run, flight in between), stride 1.1 x leg length.
RUN_FRAMES = 18
RUN_STANCE = 5
RUN_STRIDE = 1.1          # x leg length (hip to ankle)
RUN_LIFT = 0.32           # swing ankle lift, x leg length
clip("Run_Forward", RUN_FRAMES, True, [], contact=None)
CLIPS["Run_Forward"]["keys_fn"] = "run_keys"


# ---------------------------------------------------------------- Swing_Forehand (18 f, contact 6)
# Racket targets (shaft, string-face) are armature directions: -Y = towards the net, -X = the
# character's right. Contact: racket out at the right side, face to the net.
FH_LOAD = over(READY_BASE, {"Pelvis": (0, 0, -22), "Spine": (7, 0, -18), "Chest": (2, 0, -16),
               "loc": (0.015, 0, -0.032),
               "UpperArm_R": (0, 35, -65), "Forearm_R": (0, 0, -20),
               "UpperArm_L": (-60, -15, 25), "Forearm_L": (-10, 0, 0),
               "racket": ((-0.35, 0.75, 0.55), (-1.0, 0.0, 0.2))})
FH_LOAD.update(tail(0, 25))
FH_HIT = over(READY_BASE, {"Pelvis": (0, 0, 6), "Spine": (7, 0, 10), "Chest": (2, 0, 10),
              "loc": (-0.01, 0, -0.028),
              "UpperArm_R": (0, 42, 12), "Forearm_R": (0, 0, 8),
              "UpperArm_L": (-20, -40, -10), "Forearm_L": (-20, 0, 0),
              "racket": ((-0.96, -0.22, 0.12), (0.0, -1.0, 0.05))})
FH_HIT.update(tail(0, -10))
FH_FOLLOW = over(READY_BASE, {"Pelvis": (0, 0, 22), "Spine": (12, 0, 22), "Chest": (4, 0, 20),
                 "loc": (-0.02, 0, -0.035),
                 "UpperArm_R": (0, 75, 110), "Forearm_R": (-35, 0, 30),
                 "UpperArm_L": (25, -20, 0), "Forearm_L": (-40, 0, 0),
                 "racket": ((0.45, 0.35, 0.82), (0.0, -1.0, 0.0))})
FH_FOLLOW.update(tail(0, -30))
FH_FOLLOW.update(cloth(0, -25))
FH_LOAD.update(cloth(0, 15))
clip("Swing_Forehand", 18, False, [
    (0, READY_BASE),
    (3, FH_LOAD),
    (5, over(FH_LOAD, {"UpperArm_R": (0, 40, -30), "Spine": (14, 0, -6), "Pelvis": (0, 0, -6),
                       "racket": ((-0.85, 0.5, 0.2), (-0.5, -0.8, 0.1))})),
    (6, FH_HIT),
    # contact window: the frame after contact stays close to the hit pose, so a ball launched
    # a game frame after the contact time still leaves from the racket head
    (7, mix(FH_HIT, over(FH_HIT, {"UpperArm_R": (0, 48, 40), "Spine": (14, 0, 14),
                                  "racket": ((-0.75, -0.6, 0.25), (0.6, -0.8, 0.0))}), 0.35)),
    (11, FH_FOLLOW),
    (18, READY_BASE),
], contact=6)

# ---------------------------------------------------------------- Swing_Backhand (18 f, contact 6)
BH_LOAD = over(READY_BASE, {"Pelvis": (0, 0, 28), "Spine": (7, 0, 24), "Chest": (2, 0, 18),
               "loc": (-0.015, 0, -0.032),
               "UpperArm_R": (0, 15, 125), "Forearm_R": (0, 0, 25),
               "UpperArm_L": (20, 0, 25), "Forearm_L": (-40, 0, 0),
               "racket": ((0.40, 0.80, 0.45), (1.0, 0.0, 0.2))})
BH_LOAD.update(tail(0, -25))
BH_LOAD.update(cloth(0, -15))
BH_HIT = over(READY_BASE, {"Pelvis": (0, 0, 8), "Spine": (7, 0, 2), "Chest": (2, 0, -4),
              "loc": (0.01, 0, -0.028),
              "UpperArm_R": (0, 42, 125), "Forearm_R": (0, 0, 10),
              "UpperArm_L": (10, -35, 30), "Forearm_L": (-20, 0, 0),
              "racket": ((0.96, -0.22, 0.12), (0.0, 1.0, 0.05))})
BH_HIT.update(tail(0, 12))
BH_FOLLOW = over(READY_BASE, {"Pelvis": (0, 0, -12), "Spine": (12, 0, -16), "Chest": (4, 0, -14),
                 "loc": (0.02, 0, -0.035),
                 "UpperArm_R": (0, 85, 35), "Forearm_R": (-20, 0, -10),
                 "UpperArm_L": (10, -45, 40), "Forearm_L": (-20, 0, 0),
                 "racket": ((-0.5, -0.2, 0.84), (0.0, -1.0, 0.0))})
BH_FOLLOW.update(tail(0, 30))
BH_FOLLOW.update(cloth(0, 25))
clip("Swing_Backhand", 18, False, [
    (0, READY_BASE),
    (3, BH_LOAD),
    (5, over(BH_LOAD, {"UpperArm_R": (0, 35, 128), "Spine": (14, 0, 12), "Pelvis": (0, 0, 16),
                       "racket": ((0.85, 0.5, 0.2), (0.5, -0.8, 0.1))})),
    (6, BH_HIT),
    (7, mix(BH_HIT, over(BH_HIT, {"UpperArm_R": (0, 50, 105), "Spine": (14, 0, -6),
                                  "racket": ((0.75, -0.6, 0.25), (-0.6, -0.8, 0.0))}), 0.35)),
    (11, BH_FOLLOW),
    (18, READY_BASE),
], contact=6)

# ---------------------------------------------------------------- Serve_Jump (36 f, contact 20): box-cover smash
SJ_CROUCH = merge(legs(-38, 70, -32, spread=6), {"loc": (0, 0, -0.07), "Spine": (18, 0, 0), "Pelvis": (0, 0, -15),
                  "Head": (-8, 0, 0),
                  "UpperArm_L": (-20, -110, 0), "Forearm_L": (-10, 0, 0),
                  "UpperArm_R": (0, 85, -35), "Forearm_R": (-70, 0, 0),
                  "racket": ((-0.2, 0.55, -0.8), (-1.0, 0.0, 0.0))}, tail(-10, 0))
SJ_LOADED = {"Spine": (-6, 0, 0), "Chest": (-2, 0, 0), "Head": (-6, 0, 0), "Pelvis": (0, 0, -10),
             "UpperArm_L": (-10, -135, 0), "Forearm_L": (-10, 0, 0),
             "UpperArm_R": (0, 118, -25), "Forearm_R": (-110, 0, 0),
             "racket": ((-0.1, 0.45, -0.88), (-1.0, 0.0, 0.0))}
# Box-cover smash: body leans away from the racket side so the arm and racket clear the big head,
# arm stretched up and out, racket head high above the shoulder.
SJ_HIT = {"Spine": (8, 14, 0), "Chest": (2, 8, 0), "Head": (-8, -10, 0), "Pelvis": (0, 4, 8),
          "UpperArm_L": (-40, -35, 0), "Forearm_L": (-40, 0, 0),
          "UpperArm_R": (-25, 150, 0), "Forearm_R": (0, 0, 0),
          "racket": ((-0.55, -0.25, 0.80), (0.0, -1.0, 0.30))}
SJ_FOLLOW = {"Spine": (26, 0, 0), "Chest": (6, 0, 0), "Head": (-12, 0, 0), "Pelvis": (0, 0, 12),
             "UpperArm_L": (10, -20, 0), "Forearm_L": (-40, 0, 0),
             "UpperArm_R": (-60, 30, 60), "Forearm_R": (-25, 0, 0),
             "racket": ((0.45, -0.6, -0.65), (0.0, -1.0, 0.0))}
TUCK = legs(-42, 78, 25)
clip("Serve_Jump", 36, False, [
    (0, IDLE_BASE),
    (6, SJ_CROUCH),
    (9, mix(SJ_CROUCH, merge(legs(-5, 10, 35), SJ_LOADED, {"loc": (0, 0, 0.03)}, tail(25, 0)), 0.5)),
    (12, merge(legs(-5, 10, 35), SJ_LOADED, {"loc": (0, 0, 0.03)}, tail(25, 0), cloth(25, 0))),
    (15, merge(TUCK, SJ_LOADED, {"air": True, "loc": (0, 0, 0.19)}, tail(15, 0))),
    (19, merge(TUCK, SJ_LOADED, {"air": True, "loc": (0, 0, 0.25), "UpperArm_R": (0, 6, 0)}, tail(0, 0))),
    (20, merge(TUCK, SJ_HIT, {"air": True, "loc": (0, 0, 0.245)}, tail(-10, 0), cloth(-15, 0))),
    # contact hold: one frame barely past the hit (the smash is rushed ~1.7x into contact)
    (21, merge(TUCK, mix(SJ_HIT, SJ_FOLLOW, 0.12), {"air": True, "loc": (0, 0, 0.235)}, tail(-12, 0), cloth(-15, 0))),
    (23, merge(legs(-25, 45, 20), SJ_FOLLOW, {"air": True, "loc": (0, 0, 0.19)}, tail(-20, 0))),
    (26, merge(legs(-15, 25, 5), SJ_FOLLOW, {"air": True, "loc": (0, 0, 0.03)}, tail(-5, 0))),
    (29, merge(legs(-40, 74, -34, spread=6), SJ_FOLLOW, {"loc": (0, 0, -0.075), "Spine": (6, 0, 0)}, tail(20, 0), cloth(20, 0))),
    (36, IDLE_BASE),
], contact=20)

# ---------------------------------------------------------------- Victory_Cheer (40 f loop) + Happy face
V_UP = {"UpperArm_L": (-15, -130, 0), "Forearm_L": (-15, 0, 0), "UpperArm_R": (-15, 128, 0),
        "Forearm_R": (-20, 0, 0), "Head": (-5, 0, 0), "Ear_L": (0, -10, 0),
        "Ear_R": (0, 10, 0), "racket": ((-0.25, -0.1, 0.96), (0.0, -1.0, 0.0))}
clip("Victory_Cheer", 40, True, [
    (0, merge(legs(-30, 55, -25, spread=6), V_UP, {"loc": (0, 0, -0.05), "Spine": (8, 0, 0)}, tail(10, 0))),
    (5, merge(legs(-2, 6, 30), V_UP, {"air": True, "loc": (0, 0, 0.10), "Spine": (-8, 0, 0), "Forearm_L": (0, 0, -30)}, tail(25, 10), cloth(20, 0))),
    (10, merge(legs(-10, 22, 15), V_UP, {"loc": (0, 0, 0.03), "Forearm_L": (0, 0, 30)}, tail(5, -10))),
    (14, merge(legs(-30, 55, -25, spread=6), V_UP, {"loc": (0, 0, -0.05), "Spine": (8, 0, 0), "Forearm_L": (0, 0, -30)}, tail(10, 0))),
    (20, merge(legs(-14, 26, -10), V_UP, {"loc": (0, 0, -0.012), "Forearm_L": (0, 0, 30), "Head": (0, 10, 0)}, tail(0, 15))),
    (26, merge(legs(-14, 26, -10), V_UP, {"loc": (0, 0, -0.012), "Forearm_L": (0, 0, -30), "Head": (0, -10, 0)}, tail(0, -15))),
    (32, merge(legs(-14, 26, -10), V_UP, {"loc": (0, 0, -0.012), "Forearm_L": (0, 0, 30), "Head": (0, 6, 0)}, tail(0, 10))),
    (40, merge(legs(-30, 55, -25, spread=6), V_UP, {"loc": (0, 0, -0.05), "Spine": (8, 0, 0)}, tail(10, 0))),
])

# ---------------------------------------------------------------- Miss_Sad (36 f, holds the last pose)
SAD = merge(legs(-6, 12, -6), {"loc": (0, 0, -0.012), "Spine": (18, 0, 0), "Chest": (8, 0, 0), "Head": (12, 0, 0),
            "UpperArm_L": (5, 30, 0), "Forearm_L": (-5, 0, 0), "UpperArm_R": (5, -28, 0),
            "Forearm_R": (-5, 0, 0), "Ear_L": (25, 40, 0), "Ear_R": (25, -40, 0),
            "racket": ((-0.15, -0.35, -0.92), (-1.0, 0.0, 0.0))},
            tail(-35, 0, 0.8), cloth(-20, 0))
clip("Miss_Sad", 36, False, [
    (0, IDLE_BASE),
    (5, merge(IDLE_BASE, {"Head": (-4, 0, 0), "Spine": (-4, 0, 0), "Ear_L": (0, -12, 0), "Ear_R": (0, 12, 0),
                          "loc": (0, 0, 0.01)}, tail(20, 0))),
    (11, merge(IDLE_BASE, {"Head": (-3, 0, 0), "Spine": (-3, 0, 0)}, tail(15, 0))),
    (22, SAD),
    (28, merge(SAD, {"Head": (0, 0, 8)})),
    (36, merge(SAD, {"Head": (0, 0, -4)})),
], hold_end=True)


# ---------------------------------------------------------------- keying
def _rest_rot(rig, name):
    return rig.data.bones[name].matrix_local.to_quaternion()


def basis_from(rig, name, deg):
    """Parent-relative rotation given as XYZ euler degrees in armature axes -> pose-bone basis."""
    q = Euler([math.radians(a) for a in deg], "XYZ").to_quaternion()
    r = _rest_rot(rig, name)
    return r.inverted() @ q @ r


def loc_from(rig, name, vec, H):
    r = _rest_rot(rig, name)
    return r.inverted() @ (Vector(vec) * H)


FOOT_POINTS = ("Foot_L", "Foot_R")


def run_keys(rig, H):
    """Per-frame Run_Forward keys for this rig (armature-axis convention of this module).
    Leg plane: forward = -Y, up = +Z. Thigh/Shin/Foot pitch about X (+ = backward)."""
    import math as m
    bones = rig.data.bones
    hip = bones["Thigh_L"].head_local
    ank = bones["Shin_L"].tail_local
    l1 = (bones["Thigh_L"].tail_local - bones["Thigh_L"].head_local).length
    l2 = (bones["Shin_L"].tail_local - bones["Shin_L"].head_local).length
    L = l1 + l2
    s_ = RUN_STRIDE * L
    half = s_ / 2.0
    # deepest crouch that keeps the stance-end leg at 96 % extension
    reach = 0.96 * L
    edge = (hip.z - ank.z) - m.sqrt(max(reach ** 2 - half ** 2, 1e-6))
    keys = []
    T = RUN_FRAMES
    for f in range(T + 1):
        pose = dict(RUN_TOP)
        legs_ = {}
        dz_cand = []
        for side, off in (("L", 0), ("R", T // 2)):
            ph = ((f - off) % T) / T            # 0..1 over the cycle
            st = RUN_STANCE / T
            if ph < st:                          # stance: ankle on the ground, moving back
                u = ph / st
                y = hip.y - half + s_ * u
                z = ank.z
                dz_cand.append(-edge - 0.04 * L * m.sin(m.pi * u))
                foot_pitch = 0.0
            else:                                # swing: forward along an arc
                u = (ph - st) / (1 - st)
                # Hermite: leaves and lands moving back at the stance speed (world-still feet)
                tw = (T - RUN_STANCE) * (s_ / RUN_STANCE)
                h00, h10 = 2 * u ** 3 - 3 * u ** 2 + 1, u ** 3 - 2 * u ** 2 + u
                h01, h11 = -2 * u ** 3 + 3 * u ** 2, u ** 3 - u ** 2
                y = h00 * (hip.y + half) + h10 * tw + h01 * (hip.y - half) + h11 * tw
                z = ank.z + RUN_LIFT * L * m.sin(m.pi * u) ** 0.7
                foot_pitch = 25.0 * m.sin(m.pi * u)
            legs_[side] = (y, z, foot_pitch)
        dz = min(dz_cand) if dz_cand else -edge + 0.05 * L      # flight: body up a little
        hz = hip.z + dz
        for side, (y, z, fp) in legs_.items():
            dy, dzz = y - hip.y, z - hz
            d = min(m.hypot(dy, dzz), 0.999 * L)
            cb = max(-1.0, min(1.0, (d * d - l1 * l1 - l2 * l2) / (2 * l1 * l2)))
            b = m.acos(cb)
            theta = m.atan2(dy, -dzz)
            a1 = theta - m.atan2(l2 * m.sin(b), l1 + l2 * m.cos(b))
            A1, B = m.degrees(a1), m.degrees(b)
            pose[f"Thigh_{side}"] = (A1, 0, 0)
            pose[f"Shin_{side}"] = (B, 0, 0)
            pose[f"Foot_{side}"] = (-(A1 + B) + fp, 0, 0)
        ph = 2 * m.pi * f / T
        sw = m.sin(ph)
        pose["Spine"] = (14, 0, 4 * sw)
        pose["Chest"] = (0, 0, -10 * sw)
        pose["UpperArm_L"] = (45 * sw, 22, 0)
        pose["Forearm_L"] = (-60, 0, 0)
        pose["UpperArm_R"] = (-40 * sw, -18, 0)
        pose["Forearm_R"] = (-55, 0, 0)
        pose.update(RUN_GRIP)
        pose.update(tail(-8 + 6 * m.cos(ph * 2), 6 * sw))
        pose.update(cloth(-8, 5 * sw))
        pose["loc"] = (0, 0, dz / H)
        pose["air"] = True                 # IK already grounds the stance foot
        keys.append((f, pose))
    return keys


def share_clavicle(pose, start=40.0, share=0.35):
    """Big arm raises: the clavicle takes part of the abduction (beyond `start` deg) so the
    shoulder does not pinch; the upper arm keeps the rest. R raises with +Y, L with -Y."""
    out = dict(pose)
    for s_, sign in (("R", 1.0), ("L", -1.0)):
        k = f"UpperArm_{s_}"
        if k not in out:
            continue
        x, y, z = out[k]
        raise_ = sign * y - start
        if raise_ <= 0:
            continue
        c = raise_ * share
        out[k] = (x, y - sign * c, z)
        cx, cy, cz = out.get(f"Clavicle_{s_}", (0, 0, 0))
        out[f"Clavicle_{s_}"] = (cx, cy + sign * c * 0.6, cz)
    return out


def _foot_min(rig, posed=True):
    zs = []
    for n in FOOT_POINTS:
        if posed:
            pb = rig.pose.bones[n]
            zs += [pb.head.z, pb.tail.z]
        else:
            b = rig.data.bones[n]
            zs += [b.head_local.z, b.tail_local.z]
    return min(zs)


def ground_key(rig, frame):
    """Grounded key: raise/lower the Pelvis so the lowest foot point is at its rest height (feet
    neither sink into the court nor hover), then re-key the Pelvis location."""
    bpy.context.view_layer.update()
    dz = _foot_min(rig, False) - _foot_min(rig, True)
    if abs(dz) < 1e-5:
        return
    pb = rig.pose.bones["Pelvis"]
    r = _rest_rot(rig, "Pelvis")
    pb.location = pb.location + r.inverted() @ Vector((0.0, 0.0, dz))
    pb.keyframe_insert("location", frame=frame, group="Pelvis")


def solve_hand_for_racket(rig, shaft, face):
    """Hand_R basis that puts Racket_Socket_R's Y (shaft) along `shaft` and Z (string face) toward
    `face`, both in armature axes, given the already-posed arm (parents set, view layer updated)."""
    hand = rig.pose.bones["Hand_R"]
    hb, sb = rig.data.bones["Hand_R"], rig.data.bones["Racket_Socket_R"]
    rel = (hb.matrix_local.inverted() @ sb.matrix_local).to_3x3()
    y = Vector(shaft).normalized()
    x = y.cross(Vector(face)).normalized()
    z = x.cross(y)
    from mathutils import Matrix
    Rs = Matrix((x, y, z)).transposed()
    Rh = Rs @ rel.inverted()
    hand.rotation_quaternion = (1, 0, 0, 0)
    bpy.context.view_layer.update()
    M = Rh.to_4x4()
    M.translation = hand.matrix.translation
    hand.matrix = M
    bpy.context.view_layer.update()
    return hand.rotation_quaternion.copy()


def _channelbag(action, slot):
    from bpy_extras import anim_utils
    return anim_utils.action_get_channelbag_for_slot(action, slot)


def bake_clip(rig, name, spec, H):
    """One Blender action per clip, every BODY bone keyed on every key frame (pillars), Bezier
    auto-clamped, quaternion signs continuous. Returns the action."""
    ad = rig.animation_data or rig.animation_data_create()
    act = bpy.data.actions.get(name) or bpy.data.actions.new(name)
    act.use_fake_user = True
    ad.action = act
    for pb in rig.pose.bones:
        pb.rotation_mode = "QUATERNION"
    prev = {}
    keys = globals()[spec["keys_fn"]](rig, H) if spec.get("keys_fn") else spec["keys"]
    for frame, pose in keys:
        pose = share_clavicle(pose)
        for b in BODY:
            pb = rig.pose.bones[b]
            q = basis_from(rig, b, pose.get(b, (0, 0, 0)))
            if b == "Hand_R" and "racket" in pose:
                q = solve_hand_for_racket(rig, *pose["racket"])
            if b in prev and prev[b].dot(q) < 0:
                q = Quaternion((-q.w, -q.x, -q.y, -q.z))
            prev[b] = q
            pb.rotation_quaternion = q
            if b == "Pelvis":
                pb.location = loc_from(rig, b, pose.get("loc", (0, 0, 0)), H)
                pb.keyframe_insert("location", frame=frame, group=b)
            pb.keyframe_insert("rotation_quaternion", frame=frame, group=b)
            if b == "Forearm_R":
                bpy.context.view_layer.update()
        if not pose.get("air", False):
            ground_key(rig, frame)
    cb = _channelbag(act, ad.action_slot)
    for fc in cb.fcurves:
        for k in fc.keyframe_points:
            k.interpolation = "BEZIER"
            k.handle_left_type = k.handle_right_type = "AUTO_CLAMPED"
        fc.update()
    act.frame_range = (0, spec["length"])
    act.use_frame_range = True
    if spec["contact"] is not None:
        m = act.pose_markers.new("contact")
        m.frame = spec["contact"]
    return act


def bake_all(rig, H):
    out = {}
    for name, spec in CLIPS.items():
        out[name] = bake_clip(rig, name, spec, H)
    rig.animation_data.action = None
    for pb in rig.pose.bones:
        pb.rotation_quaternion = (1, 0, 0, 0)
        pb.location = (0, 0, 0)
    return out
