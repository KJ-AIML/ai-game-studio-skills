# Authoring clips in code (`actions.py`)

## Pose language

- A pose is a dict `bone → (x, y, z)` Euler degrees **in armature axes**, applied relative to the
  parent: `basis = rest⁻¹ · Euler(xyz) · rest`.
  - vertical bones (Pelvis..Head): +X pitch forward, +Y lean to the character's left, +Z turn left
  - arms (rest 45° down-out): R: +Y raises sideways, −X forward, +Z sweeps forward;
    L: −Y raises, −X forward, −Z sweeps forward
  - legs: −X swings forward, shin +X bends the knee, foot +X points the toes
  - tail: −X droops, Z sways
- `"loc"`: Pelvis offset in units of H (so short and tall animals crouch proportionally).
- `"racket": (shaft_dir, face_dir)` in armature axes (−Y = towards the net, −X = character's right):
  `solve_hand_for_racket` rotates Hand_R so the socket's Y = shaft, Z = string face. The socket
  itself is never keyed.
- `"air": True` skips `ground_key` (jumps, IK run). Otherwise the Pelvis is raised/lowered so the
  lowest foot point sits at its rest height: no sinking, no hovering.
- Helpers: `merge` (adds rotations), `over` (replaces keys), `mix(a, b, t)` (breakdown),
  `legs(thigh, shin, foot, spread)`, `tail(x, z, lag)`, `cloth(x, z)` (headband/scarf follow
  through), `mirror_pose`.

## Keying (`bake_clip`)

One action per clip, every BODY bone keyed on every key frame (pillar keys: no bone drifts between
keys because another bone was keyed), quaternion sign flipped for continuity, `share_clavicle`
applied (35 % of arm abduction beyond 40° goes to the clavicle so shoulders don't pinch),
Bezier `AUTO_CLAMPED`, `frame_range` set, `contact` pose marker. Actions get fake users and are
exported with `export_animation_mode="ACTIONS"`.

## Swing structure (18 f, contact 6)

`0 READY → 3 LOAD (anticipation: hips −22°, racket back) → 5 accel breakdown → 6 HIT (racket out at
the side, face to the net) → 7 HOLD (35 % toward follow-through) → 11 FOLLOW → 18 READY`.
Owner spec: anticipation 3–4 f, hit 2–3 f, follow-through; tail and cloth counter-swing for overlap.
Backhand mirrors the torso twist; the racket stays in the right hand (mirroring swaps arms, so arm
abduction signs are re-fixed after `mirror_pose`).

## Serve_Jump / box-cover smash (36 f, contact 20)

Crouch f6 (`SMASH_CROUCH_S` in Godot) → loaded f12 (`LOADED_S`) → airborne f15–19 with tucked legs →
HIT f20: body leans away from the racket side so the arm clears the big chibi head, racket high above
the shoulder → hold f21 (12 % toward follow) → landing f26–29 with a soft crouch → idle f36.

## Run_Forward generated per rig (`run_keys`)

Constants: `RUN_FRAMES 18`, `RUN_STANCE 5` (per foot; bounding run with flight between),
`RUN_STRIDE 1.1` × leg length (hip→ankle), `RUN_LIFT 0.32` × leg.

For each frame and side (right foot offset by half a cycle):
- stance (phase < 5/18): ankle y moves linearly from hip.y − stride/2 to hip.y + stride/2, z = rest
  ankle z → **constant backward speed on the ground**;
- swing: Hermite curve between the stance end and start, with end tangents equal to the stance
  velocity (the foot leaves and lands "world-still"), lift `0.32 L · sin(πu)^0.7`, toe pitch 25°;
- pelvis drop = deepest crouch that keeps the stance leg ≤ 96 % extended, plus a small dip mid
  stance; flight raises it;
- analytic 2-bone IK (law of cosines) → Thigh / Shin pitch, Foot counter-pitch to stay flat;
- arms swing ±45° / ±40° opposite the legs, spine/chest counter-twist, tail and cloth bob.

The build samples the left ankle over the stance frames and reports `run_stance_ankle_z` (must be
constant) and `run_no_slide_speed_mps` = ankle travel / stance time. Godot measures the same thing
from the exported clip (planted-foot speed) to set the playback rate.

Before this, hand-keyed run keys (`RUN_K`, kept in the file) slid 40–68 % of run speed in game and
crabbed sideways 20°.

## Adding a clip

1. Add `clip("Name", length, loop, keys, contact=..., hold_end=...)` built from the base poses.
2. If it is a stroke: add its contact and load times to Godot `CONTACT_S` / `LOADED_S`, a contact
   hold frame after the hit, and a test that the contact is inside the clip.
3. If it loops: add it to Godot `LOOPS` (loop mode is set in code).
4. Rebuild every animal; look at a review sheet row for the new clip (`sheet()` in
   `build_character.py`).
