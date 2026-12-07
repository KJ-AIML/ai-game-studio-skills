---
name: shared-character-rig-pipeline
description: "Use when several stylized characters (chibi animals, mascots, image-to-3D meshes) must share ONE skeleton and ONE clip set from headless Blender (bpy) into Godot 4: placing bones from a landmark JSON, automatic / bone-heat weights failing on AI or multi-shell meshes, ears dragging the face, clothes poking through, generating idle / run / swing / jump / victory clips in code, run cycles with foot sliding, painted-face expressions as a sprite sheet, recolouring one garment per player slot, GLB export/import settings (loops, immutable tracks, VRAM compression), loading characters by id in Godot with a fallback, toon materials on a painted albedo, swinging a racket/weapon so contact meets the ball, swings while running gliding, or acceptance tests for foot slip, contact distance and weights."
license: MIT
---

# Shared character rig pipeline (one skeleton, many animals: bpy → GLB → Godot 4)

Build every character of a game on **one owner-specified skeleton with identical rest directions**, so
clips are authored once (in code), exported per character, and gameplay can rely on the same bone
names, contact frames and API. Input: a game-ready mesh (from `image-to-3d-characters`, or any
A-posed chibi mesh). Output: `<id>.glb` (rig + body + face decal + 8 clips) and a shared
`racket.glb`, loaded by id in Godot.

Generic theory is in the sibling skills; this one is the recipe that worked end to end:
`scenario-blender-rigging` (weights, `bx_rig` helpers used here), `scenario-blender-animation`
(spacing, arcs, polish), `scenario-blender-export` (glTF options), `scenario-godot-animation`
(AnimationPlayer, retargeting, SkeletonModifier3D), `scenario-godot-shaders`.

Worked example: **PolyDock / Tennis Brothers** (the PolyDock repo):
red panda, capybara, otter, arctic fox; sources `art-src/tennis_brothers/rig/`, Godot side
`app/cartridges/tennis_brothers/scenes/avatar.gd`, tests `tests/test_avatar.gd`.

## 1. The skeleton (owner's hierarchy, 31 bones / 29 deform)

```
Root
  Pelvis ── Spine ── Chest ── Neck ── Head ── Ear_L / Ear_R
    │                  │                └── Headband_Tail_1 ── Headband_Tail_2
    │                  ├── Scarf_Tail_1 ── Scarf_Tail_2
    │                  └── Clavicle_L/R ── UpperArm ── Forearm ── Hand  (Hand_R ── Racket_Socket_R)
    ├── Tail_01 ── Tail_02 ── Tail_03 ── Tail_04
    └── Thigh_L/R ── Shin ── Foot
```
- `Root` and `Racket_Socket_R` do not deform. No face bones: expressions are a texture.
- Cloth and tail bones exist on **every** animal even without cloth: clips stay identical, bones
  just get no weights.
- The prop (racket) is a separate, unskinned GLB with the grip at the origin, shaft +Y, string face
  +Z = socket axes; in Godot it hangs off a `BoneAttachment3D` on `Racket_Socket_R`.
- After binding, `normalize_rest()` poses arms to a **45° A-pose**, legs straight down, feet
  forward, socket continuing the right arm facing forward, applies that as rest, then sets
  deterministic rolls (local Z toward the character's front). Result: every animal has the same rest
  directions and rolls; only lengths differ. The report's `rest_deg_off` is a **per-bone dict**
  (`UpperArm/Forearm/Hand/Thigh_L/R` → degrees off the canonical direction); every value must be
  0.0 (the gate fails above 0.5°).

Details: `references/skeleton-and-weights.md`.

## 2. Per-animal JSON + landmarks

Copy `templates/animal.template.json`. Workflow for a new mesh:
1. `scripts/build_one.sh animals/<id>.json --guess` prints seed landmarks from cross-sections
   (`guess_landmarks`: arm band = widest section, shoulders 0.85 × torso half-width, etc.).
2. Write them into the JSON, run `--placement-only`, **look at** `out/<id>_placement_sheet.png`
   (front + right with bones), correct points, repeat. Expect to fix ears, tail, grip and the body
   centre line (red panda y = −0.15, otter −0.10: a big tail shifts the bbox).
3. Full build. Report gate: `scripts/check_rig_report.py out/<id>_report.json`.

`*_L` points are mirrored to `*_R` unless given. Required: pelvis, chest_top, head_base, crown,
shoulder/elbow/wrist/hand_tip_L, hip/knee/ankle/toe_L, ear_base/ear_tip_L, tail (5 points), grip_R.

## 3. Weights (what auto-weights get wrong on chibi / AI meshes, and the fixes)

- Direct bone heat fails on multi-shell and generated meshes → **proxy bone heat** (`BR.proxy_weights`
  on a voxel proxy of body + garments), then **Gaussian-sampled by position** (k = 16 nearest proxy
  verts, σ = `weight_sigma_h` × height, 0.03 for image-to-3D) so layers a centimetre apart move
  together.
- **Head lock**: everything above `head_z` is Head (+ ears) only; the cranium never stretches with
  the neck.
- **Ears only above the cranium**: `restrict_ears` zeroes Ear weights behind the ear base or beyond
  0.075 H from the bone and fades them in over the first 25 %. Bone heat had spread them over the
  head and dragged the face.
- **Cloth tails** on single-mesh animals: `cloth_tail_weights` blends vertices near the chain from
  Head/Chest onto the tail bones.
- Garments copy the nearest body weights (`copy_under_garment`), hidden faces under clothes are culled.
- **Face decal weight transfer**: each decal vertex takes the weights of the nearest body vertex.
  Drift went **21 mm → 1.6 mm** in review.
- Finally `strip_opposite_side`, `clean_weights(limit 0.01, max_influences=4)`, normalise.
  Gate: **0 unweighted verts, ≤ 4 influences, sum deviation 0**.

## 4. Clips authored in code (`actions.py`, 30 fps)

Poses are XYZ Euler degrees **in armature axes, relative to the parent**, converted per rig with
`basis_from(rest)`; because rests are canonical they play the same on every animal. Pelvis `loc` is in
units of height H. Every BODY bone keyed on every key (pillars), Bezier auto-clamped, quaternion sign
continuity, `ground_key` re-plants the lowest foot unless `air`. Racket targets are given as
(shaft, face) directions and solved into `Hand_R` (`solve_hand_for_racket`); big arm raises share
abduction with the clavicle (`share_clavicle`, 35 % beyond 40°).

| Clip | Frames | Loop | Contact | Notes |
|---|---|---|---|---|
| Idle_Court | 48 | yes | | knee bob, tail sway, ear flick |
| Ready_Stance | 24 | yes | | crouched weight shift |
| Run_Forward | 18 | yes | | **generated per rig by 2-bone IK**, stance 5 f per foot |
| Swing_Forehand | 18 | no | **6** | load f3, hit f6, **hold f7**, follow f11 |
| Swing_Backhand | 18 | no | **6** | mirrored torso twist |
| Serve_Jump | 36 | no | **20** | box-cover jump smash, hold f21, soft landing |
| Victory_Cheer | 40 | yes | | hops, arms up, Happy face |
| Miss_Sad | 36 | no | | slump, holds last pose |

- **Run with constant stance speed**: stance ankle moves back at one speed on the ground
  (`run_stance_ankle_z` constant), swing foot follows a Hermite arc that leaves and lands at stance
  speed; stride 1.1 × leg length, lift 0.32 × leg, crouch limited to 96 % leg extension. The build
  measures `run_no_slide_speed_mps` (red panda 1.083, otter 1.029, capybara 1.033, fox 1.131).
- **One-frame contact hold**: the frame after contact stays near the hit pose (35 % toward follow
  through), so a ball launched a game frame late still leaves from the racket head.
- Contact frames are written as a `contact` pose marker and mirrored in Godot (`CONTACT_S`).

Details and conventions: `references/clip-authoring.md`.

## 5. Face expressions + slot colour

- **Face**: `make_face_sheet.py` builds a **4×4 sprite sheet** (cells: 0 Neutral, 1 Blink, 2 Happy,
  3 Determined, 4 Surprised) **from the painted face** in the albedo: Neutral = original pixels,
  others inpaint eyes/mouth and redraw them in the painting's ink colour. Options:
  `determined_style: squint`, `surprised_eyes: drawn` (slit-eyed capybara), `neutral_for`. The build
  cuts a decal mesh from the face-island faces near the features, 1.5 mm proud, UVs into cell 0.
  Godot shifts UVs by `(col,row) × 0.25`.
- **Slot tint mask**: vertex colour R = region boxes (`tint_regions` minus `tint_exclude`) ×
  albedo alpha 0 where the hue gate matches (`tint_hue_rg` R/G ratio for red/orange cloth, or
  `tint_hsv` [h0, h1, s_min] for yellow/blue). Shader keeps painted value:
  `tint × clamp(luma / 0.19, 0.35, 1.6)`. `paint_out` repaints baked dark smears in a box.
  The alpha must be linked to the BSDF or glTF exports RGB only.

Details: `references/face-and-tint.md`.

## 6. Export → import

GLB options that matter: `export_animation_mode="ACTIONS"`, `export_force_sampling=True`,
`export_optimize_animation_size=False`, `export_def_bones=False`, `export_reset_pose_bones=True`,
`export_anim_single_armature=True`, `export_vertex_color="ACTIVE"`, triangulate with
`keep_custom_normals`, `export_yup`. Godot import: `animation/fps=30`,
`animation/remove_immutable_tracks=true`, `animation/trimming=false`, textures VRAM compressed
(`compress/mode=2`, mipmaps on). **Loop modes are set in code** on load (no per-clip import slices).
Details: `references/export-and-godot.md`.

## 7. Godot integration (avatar.gd pattern)

Generic snippets to start from: [`references/godot-snippets.md`](references/godot-snippets.md).
`scripts/godot/avatar_reference.gd` is PolyDock's full avatar, a **read-only reference** (tennis
preloads, `res://cartridges/tennis_brothers/...` paths), not a drop-in file.

- Load `CHAR_DIR + id + ".glb"` if it exists and has Body + Skeleton3D + AnimationPlayer, else a
  capsule fallback (unknown id never crashes; empty id = default animal).
- Materials replaced by a **soft-toon light-ramp shader that respects the painted albedo** (ramp
  0.74 → 0.95 → 1.0: the sun adds only a soft second tone; a 3-band look-dev ramp double-shaded the
  painting), `exposure 1.2`, `fill 0.75`; face + racket use an alpha-scissor cutout variant.
  Shader ownership: `soft_toon` (with its character tint/exposure/fill block), `toon_light` and
  `outline` live in `cozy-lookdev-godot-mobile/scripts/shaders/`
  ([`../cozy-lookdev-godot-mobile/scripts/shaders/`](../cozy-lookdev-godot-mobile/scripts/shaders/));
  this skill ships only `scripts/godot/toon_cutout.gdshader` (face sheet + strings), which includes
  that `toon_light`. Known divergence: PolyDock's avatar copy
  `app/cartridges/tennis_brothers/shaders/toon_light.gdshaderinc` still **multiplies** baked and live
  shadows; the cozy copy uses `min()` (correct). Fix it in the game, don't copy it.
  Outline = inverted hull as `next_pass` on the body only (near avatars); far avatars get an
  in-shader ink rim instead (232k → 194k prims on the tablet).
- **Run rate = ground speed / (planted-foot speed × skeleton world scale)**, the planted-foot speed
  measured from the clip by FK at load and cached per animal.
- **Layered legs**: a `SkeletonModifier3D` plays Run_Forward legs (and pelvis bob for emotes) under
  swings/emotes while moving; legs yaw to the motion line, spine counter-rotates.
- **Contact API** for gameplay: `contact_offset(side, smash)` (racket head at the contact frame,
  sampled by FK), `contact_delay(power, smash)`, `racket_head_world_pos()`,
  `stand_point_for(contact, side)`, `expect_ball(...)` (windup), `is_stepping()`.
- **Smash rush**: a jump smash always reaches contact `SMASH_RUSH_S = 0.16 s` after the call (from
  the loaded pose if wound up, else from the crouch at f6, playback sped up until contact).

Code walk-through: `references/export-and-godot.md`; read-only reference copy in
`scripts/godot/avatar_reference.gd`.

## 8. Adapting to another game

| Keep as is | Change per game |
| --- | --- |
| Landmark JSON → `build_armature` → `normalize_rest` → canonical rolls (identical rest directions are what make one clip set play on every character) | The bone list in `skeleton_template.py` if the owner's hierarchy differs (add/remove tail, ears, cloth chains; keep the naming `_L/_R`) |
| Weighting recipe (proxy heat + Gaussian sampling, head lock, garment copy, clean/normalise) and the report gate | Region tweaks: `restrict_ears`-style rules for whatever appendage drags the face (horns, long hair, hats) |
| Clips authored in code, pillars on every key, `ground_key`, IK run with constant stance speed | The clip table in `actions.py`: a different sport/genre means different action clips (see below) |
| Contact frame as a pose marker + `CONTACT_S` mirrored in Godot + a test that they match | The prop: `Racket_Socket_R` becomes `<Prop>_Socket_<side>` (bat, club, sword, paddle, bowling ball in the hand); grip at origin, shaft +Y, face +Z; solve the hand from (shaft, face) targets like `solve_hand_for_racket` |
| Painted face as a sprite sheet + slot tint mask in the shader | Expression list (cells) and tint regions/hue gates per character |
| Godot: load by id + fallback, run rate from the skeleton's world scale, layered legs, contact API | `DISPLAY_HEIGHT`, camera-driven outline policy, the gameplay API names (`contact_offset` → `release_offset` for throws) |

Clip sets that worked or map directly: racket sports (Ready, Forehand, Backhand, Serve/Smash),
bat/club (Stance, Swing with contact frame, Follow-through hold), throws/bowling (Windup, Release
frame instead of contact, Recover), and party emotes (Victory, Miss) on every game. One-handed props
work as is; two-handed props (bat, club) also need a left-hand IK target on the prop.

## 9. Acceptance (measured, PolyDock before → after)

| Metric | Target | PolyDock |
|---|---|---|
| Unweighted verts / influences | 0 / ≤ 4 | 0 / 4 on all four |
| Body tris | ≤ 10k (+ face decal ≤ ~800) | 9,380–9,976 + 196–499 |
| Planted-foot slip | **≤ 10 %** of ground speed | **40–68 % → 4–6 %** (all animals, near/far, fwd/side/back, 2–7.5 m/s) |
| Gliding (moving > 1 m/s, legs not stepping) | 0 | 26 % of moving time → 0 / 26k frames |
| Racket head ↔ ball at contact | **≤ 0.15 m** median | 0.94–1.29 m → FH 0.15 / BH 0.07 near, 0.17 / 0.09 far; serve/special 0.54 → 0.12 m |
| Smash on low balls | 0 | 90/600 → 0/600 strokes |

How to measure and the test patterns: `references/acceptance-and-tests.md`.

## 10. Scripts

`scripts/README.md`: `skeleton_template.py`, `actions.py`, `build_character.py`,
`make_face_sheet.py` (copies of PolyDock's, paths via `CHAR_REPO` / `CHAR_OUT_DIR` /
`CHAR_WORK_DIR`), `build_one.sh`, `check_rig_report.py`, and `scripts/godot/` (`toon_cutout`
shader; read-only PolyDock references `avatar_reference.gd` and `test_avatar_reference.gd`). The
foot-slip probe is owned by `game-qa-agents`:
[`../game-qa-agents/scripts/godot/foot_slide.gd`](../game-qa-agents/scripts/godot/foot_slide.gd). Requires Blender 5.3 headless and the `scenario-blender-rigging`
/ `-expert` / `-animation` / `-export` skills' `bx_*` modules on disk (looked up in
`$STUDIO_COMPANION_SKILLS`, default `~/.claude/skills`).

## 11. Agent protocol

- Look at every review sheet (`out/<id>_poses_{a,b,swing}.png`, placement sheet) before export;
  numbers passing is not enough.
- Change clips in `actions.py` only (never per animal); rebuild all animals, re-run the Godot tests.
- Keep `CONTACT_S` / `LOADED_S` in Godot equal to the contact/load frames in `actions.py` (a test
  asserts it).
- Run the gate and the engine measurements before calling a character done (commit/test discipline
  with several agents: `ai-game-studio-workflow` §9).
