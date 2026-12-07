# Skeleton placement and weights

Source: `scripts/skeleton_template.py` (= PolyDock `art-src/tennis_brothers/rig/skeleton_template.py`).
Conventions: metres, Z up, character faces −Y, +X = character's LEFT, feet on z = 0.

## Bone placement from landmarks (`build_armature`)

| Bone | Head → tail |
|---|---|
| Root | origin → 0.12 H up (non-deform) |
| Pelvis / Spine / Chest | pelvis → 30 % → 64 % → chest_top (connected) |
| Neck / Head | chest_top → head_base → (head_base.xy, crown.z) |
| Clavicle_s | (0.3 × shoulder.x, chest.y, chest_top.z − 0.01 H) → shoulder |
| UpperArm / Forearm / Hand | shoulder → elbow → wrist → hand_tip (connected) |
| Thigh / Shin / Foot | hip → knee → ankle → toe |
| Ear_s | ear_base → ear_tip |
| Tail_01..04 | 5 tail points (Tail_01 parented to Pelvis) |
| Headband_Tail_1/2, Scarf_Tail_1/2 | 3 points each; defaults are stubs behind the head / under the chin |
| Racket_Socket_R | grip_R → grip_R + 0.08 H along `racket_dir` (default the right arm's A-pose direction), roll so local Z = `racket_face` (default forward) |

`guess_landmarks` heuristics (seed only): arm band = widest horizontal section between 25–48 % H;
shoulders at 0.85 × torso half-width at 44 % H; elbow/wrist at 45 % / 72 % along shoulder→hand;
hips 0.45 × torso width at 19 % H; ankles at 5 % H; tail curls back and up from 22 % H. Always fix
on the placement sheet (`BR.placement_sheet`, front + right, 600 px).

## Bind (`bind`)

1. Clear old groups / armature modifiers on body + garments + headband + scarf.
2. `BR.proxy_weights(rig, parts, keep_proxy=True)`: voxel proxy of everything together, bone heat
   on the proxy (direct heat fails on multi-shell sculpts and on AI meshes with internal shells).
3. `smooth_from_proxy`: each vertex = Gaussian average of the k = 16 nearest proxy vertices'
   weights, σ = `weight_sigma_h` × proxy height. Fur, shirt, shorts and scarf centimetres apart get
   the same weights and stop interpenetrating in twists.
4. `strip_opposite_side`, `remove_non_deform_groups`, armature modifier first, parent to rig.
5. Garments: `copy_under_garment` (fur under a garment takes the nearest garment vertex's weights).
6. `head_z`: vertices above keep only Head / Ear_L / Ear_R (renormalised, empty rows → Head).
7. `restrict_ears(radius_h=0.075)`: Ear weight only where t ≥ 0 along the ear bone and within
   0.075 H, faded in over the first 25 %; the removed weight goes to Head.
8. Headband object: Head 100 % except the knot tail (Head + tail chain by segment distance).
   Scarf object: Neck ring, flap on Chest/Neck/Scarf_Tail_1/2 (never Head: it sits on the chin).
   Single-mesh animals: `cloth_tail_weights(body, rig, base, chain, radius_h=0.04)` after bind.
9. `clean_weights(limit=0.01, max_influences=4)` on every part; `weight_report` per part.

`cull_hidden(obj, covers, reach=0.045)` deletes body faces whose centre and corners all hit a garment
within reach along the normal (owner spec: delete faces the clothes hide).

## Canonical rest (`normalize_rest`, `set_canonical_rolls`)

Arms aimed at 45° A-pose with minimal swing (no twist about the bone axis, so the skin is not
wrung), thighs/shins straight down, feet forward, socket along the right arm facing forward. Meshes
are baked into the pose (`BR.apply_pose_as_rest`), then rolls: Z toward −Y (front), or +Z for bones
that already point forward (feet). Spine, head, ears and tail keep the modelled shape: they are
per-animal.

Why: `actions.py` rotations are relative to the parent in armature axes; with identical rest
directions and rolls, one clip set means the same motion on every body, and Godot could share
clips between animals.

## Face decal weights

`build_character.py` copies the face-island faces near eyes/mouth into a `Face` object, pushes
vertices 1.5 mm along the normal, and gives each decal vertex the weights of the nearest body vertex
(KD-tree), then `clean_weights`. Independent review measured decal drift 21 mm (bone-heat weights on
the decal) → 1.6 mm.

## Report fields (`out/<id>_report.json`)

`bones` 31, `deform_bones` 29, `height_m`, `weights.Body.{unweighted,max_influences,over4,sum_dev}`,
`rest_deg_off` (all 0.0), `cloth_tail_verts` (red panda headband 24 / scarf 10), `tint_texels`,
`painted_out_texels`, `body_tris`, `face_tris`, `actions` (frames/loop/contact), `run_stance_ankle_z`,
`run_no_slide_speed_mps`, `gate_body` (bx_audit game profile), `glb_bytes` (4.3–5.5 MB with 2048
albedo + 1024 face sheet embedded).
