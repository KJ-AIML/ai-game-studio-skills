---
name: image-to-3d-characters
description: "Use when an owner, client or art director supplies concept art (a turnaround or character sheet) and you need a game-ready stylized 3D character from it: chibi or cozy animal mascots, toy-like players, NPCs. Local route on a Mac / Apple Silicon (Hunyuan3D-2mv on MPS), with hosted (Meshy, Rodin, Scenario) or cloud-GPU (TRELLIS) fallbacks when the hardware or the Tencent license territory rules it out; or a CC0 asset-pack route with license due diligence. Triggers: 'make this drawing 3D', 'the character looks blobby / not like the concept', scripted sculpting that plateaus, hy3dgen transformers/diffusers version errors, texturing a generated mesh with the original drawing instead of AI repaint, face lines lost, tail on the wrong side, arm baked into the body, QuadriFlow + UV + bake under 10k tris, judging likeness vs concept, checking the Hunyuan license (EU/UK/KR, 1M MAU) or an asset pack's license."
license: MIT
---

# Image-to-3D characters (concept art → game-ready mesh, locally)

Turn the owner's turnaround drawing into a stylized, game-ready character in about 15 minutes of
generation plus a few minutes of headless Blender: **multi-view shape from Hunyuan3D-2mv, colour
from the owner's own drawing projected onto the mesh** (no AI repaint), QuadriFlow low poly, a clean
upright face UV island, one 2048 albedo. Rigging and animation are the next skill
(`shared-character-rig-pipeline`); generic Blender finishing lives in `scenario-blender-expert`,
`scenario-blender-retopology`, `scenario-blender-uv-baking`, `scenario-blender-export` (this skill
calls their `bx_*` helpers rather than duplicating them).

Worked example throughout: **PolyDock / Tennis Brothers** (the PolyDock repo), four cozy animals (red panda, capybara, otter,
arctic fox) made on an M5 MacBook with 16 GB.

## 1. Why this route (decide before you build anything)

| Route tried on PolyDock | Result | Verdict |
|---|---|---|
| Primitive assembly (spheres, tubes, round boxes: `art-src/common/chibi.py`, `stylized.py`) | Owner: "blobby, no game does this" | Rejected. Uniform roundness, neck discs, ball hands, bump faces |
| Scripted SDF/voxel sculpt in bpy (`art-src/tennis_brothers/sculpt_route/`, 2.6k lines) | Red panda **4/10** from an independent reviewer; projected plateau **~6/10**; weeks for 8 animals | Rejected for organic characters |
| **Hunyuan3D-2mv from the owner's turnaround + projected drawing** | Red panda **~8/10**, arctic fox **~7/10**, each ~13–15 min generation | **Adopted** for all four animals |
| CC0 asset pack re-outfitted (KayKit Adventurers / Character Animations researched; Quaternius rejected on license) | Good rig + animation donor, fast; never matches an owner's specific drawn character | Use when there is **no** owner design to match (generic NPCs, crowd, prototypes) or as an animation donor; license checklist in `references/asset-sourcing-licenses.md` |
| Hosted (Meshy, Rodin, Scenario) or TRELLIS on a cloud NVIDIA GPU | Not run on PolyDock (local route was enough) | Fallback when there is no Apple Silicon/≥16 GB, or the Tencent license territory clause blocks Hunyuan (§7); projection, finishing and rig stages here are model-agnostic |

Rule: when the owner can supply concept art, ask for turnaround sheets and go image-to-3D +
Blender finishing. Do not hand-script organic characters. Keep scripted modeling for props, courts,
hard-surface kits (`cozy-lookdev-godot-mobile/references/scripted-blender-props.md`). Details and
anti-patterns: `references/rejected-routes.md`; asset-pack sourcing and license due diligence:
`references/asset-sourcing-licenses.md`.

## 2. What to ask the owner for (the input decides the ceiling)

One **turnaround sheet per character** (PolyDock reference:
`docs/design/concept-art/2026-12-07-animals/turnaround-*.png`):

- FRONT / SIDE / BACK, **A-pose** (arms ~45° down, away from the body), **standing on shared
  horizontal guide lines** (feet line, head-top line) so the views have equal pixel heights.
- **Empty hands** (no racket or props in the pose; props drawn separately), plain light background,
  no cast shadow touching the feet if possible.
- **COLOR PALETTE** swatches and **EXPRESSIONS** (e.g. Happy / Determined / Surprised): they feed
  the face sprite sheet later.
- **Consistent asymmetric parts**: the tail must be on the same side in every view. Generated
  sheets often draw it at the character's left in FRONT and centred in BACK (otter, fox): one view
  must win (we erase it from the front, the back wins).
- The arm should not overlap the torso in the SIDE view (if it does, we paint the arm out, §4).
- State the target height (PolyDock spec: 1.0–1.2 m) and the identifying garment that will take
  the player colour (headband, cap, neckerchief, hoodie).

Full brief template to send the owner: `references/owner-brief-turnaround.md`.

## 3. Install (Apple Silicon, once)

`scripts/install_hunyuan_mac.sh` reproduces the working setup; `scripts/check_env.sh` verifies it.

- `uv venv --python 3.11`, torch with MPS, Hunyuan3D-2 at commit `f8db630` (editable install).
- **Pins** (anything newer broke hy3dgen loading): `transformers==4.48.3`, `diffusers==0.32.2`,
  `huggingface_hub<1.0`.
- **fp16 weights only**: pre-download `hunyuan3d-dit-v2-mv/model.fp16.safetensors` (4.9 GB) into
  `~/.cache/hy3dgen/tencent/Hunyuan3D-2mv/`. If the folder is missing, hy3dgen's
  `snapshot_download` pulls the whole subfolder (fp32 too). PolyDock's cache ended at 18 GB because
  it also pulled the single-view dit and the paint/delight models, which this route does not need.
- **Disk**: the machine had ~13 GB free at one point; check `df -h ~` first. Budget ≥ 25 GB.
- Hunyuan's texture stage needs `custom_rasterizer`, which has no macOS build; CPU-only tweaks are in
  the install script. **Skip it**: we never use the AI texture.
- BiRefNet for background removal downloads to `~/.rembg/models/birefnet-general` on first use.

Depth: `references/install-apple-silicon.md`.

## 4. Pipeline (one character)

Working dir per character (PolyDock kept them in `~/ai3d/work/<id>/`; deliveries copied to
`art-src/tennis_brothers/image_to_3d/<id>/`).

1. **Crop the views at equal pixel heights** from the sheet:
   `python -I crop_views.py sheet.png <dir> <prefix> front=x0,y0,x1,y1 left=... back=...`
   (2× upscale, rembg `birefnet-general`, binary opening kills 1–2 px guide lines, small components
   dropped; writes `<prefix>_<view>_rgba.png` and 1024² `in_<view>.png` for Hunyuan). Use the same
   y0/y1 for all three boxes: the guide lines are your scale reference.
2. **Fix the drawing conflicts** before generation:
   - tail on the wrong side in FRONT: `erase_regions.py` / `erase_poly.py` (keep the original as
     `*_front_rgba_orig.png`);
   - arm over the torso in SIDE: `mask_view.py` (alpha out) for generation, and
     `inpaint_body.py proj_left.png proj_leftbody.png <ellipses>` for an arm-free body texture.
3. **Generate the shape** (PolyDock also ran single-view `gen_shape.py` via `queue1.sh` and
   shipped multi-view: the side and back views pin down depth, back and tail):
   `python gen_shape_mv.py <id>_mv_s12345.glb front=in_front.png left=in_left.png back=in_back.png`
   (50 steps, octree 384, seed 12345, fp16 on MPS). Measured: **7.5–10.5 s/step, 805–901 s, peak
   RSS 6.7–10.1 GB, MPS driver 8.5 GB, 0.5–0.8 M faces**. Run one generation at a time on 16 GB.
4. **Prepare projection plates**: `python -I prep_proj.py proj front=... left=... back=...`
   (alpha bbox per view into `proj.json`, colours bled outward so edges never sample background).
5. **Write `cfg.json`** (copy `scripts/cfg.example.json`): head centre/radius for density, face
   box (`face_z`, `face_x`, `face_ny`), tail/arm/leg/head split planes for UV seams. Measure on the
   normalised mesh (feet z=0, height `I3D_HEIGHT`, facing −Y).
6. **Run the Blender stages**: `scripts/run_animal.sh <dir> <id> <height_m>` does, headless:
   - `bl_project.py` (twice, with `fit_proj.py` between): normalise to height, decimate to 250k,
     project front/back/left/right drawings with weight `max(0, N·view)^3 × visibility` (BVH ray),
     drawing alpha gates each view, unseen vertices fall back to best-facing view; `fit_proj.py`
     refines each plate's bbox by silhouette IoU against the mesh.
   - `bl_finish.py`: emission = projected colour; **QuadriFlow 4,950 quads (≤10k tris), head 1.6×
     denser**; seams from part labels; `cut_to_disks` + unwrap; the **face island is
     front-projected at 2× texel density, upright, pinned at the bottom-left (0.40 UV wide)**, rest
     packed around it (margin 8 px at 2048); writes `face_island.json`; bakes; `bx_audit`
     deliverable gate; exports GLB.
   - `bl_selfbake.py`: re-bakes the albedo by projecting the drawings **directly onto the final low
     poly** (SIMPLE subdiv ×2 for dense weights), so painted features land where each orthographic
     view puts them. Face region ignores occlusion (`I3D_FACE_NOOCC=1`) so the snout does not hide
     the eyes from the front view.
   - `bl_ink.py`: **ink pass**: copies the front drawing's dark line work (luma < 0.33, silhouette
     eroded 14 px) into the face island with `min(albedo, drawing)` so eyes, nose and mouth keep
     crisp lines that the bake softened.
   - `bl_render.py` + `compose.py`: front / side / back / 3-4 renders, textured and clay, composed
     under the concept into `i3d_<id>_vs_concept.png`. **Look at it** before rigging.
7. **Deliver**: GLB, `albedo_2048.png` + a LANCZOS `albedo_1024.png`, `face_island.json`, inputs
   (crops, plates, `proj.json`, `cfg.json`), raw generation + log, the comparison sheet, and the
   Hunyuan `LICENSE` + `NOTICE` next to the assets. Raw 250k meshes stay git-ignored.

Stage-by-stage parameters, RESULT lines and what each number means: `references/pipeline-stages.md`.

## 5. Acceptance (measure, then show the owner)

- `RESULT deliverable True`, tris **≤ 10,000** (PolyDock 9,380 / 9,722 / 9,800 / 9,976), one
  material, one albedo, A-pose, feet at z=0, facing −Y in Blender (+Z in Godot), metres.
- `unseen_vertex_pct` low (single digits); `uv_qa` overlap ≈ 0; `face_island.json` present.
- Side-by-side sheet vs concept scored with `references/scoring-rubric.md` by a **fresh reviewer**
  that is given the images, not your conclusions. Ship at ≥ 7/10; below that fix the inputs
  (crops, erasures, cfg boxes) and re-run rather than painting over.
- Clay row checked: no fins, holes, fused fingers that will tear when rigged.

## 6. Known artifacts (PolyDock) → fix

| Character | Artifact | Fix |
|---|---|---|
| all | Tail drawn on a different side front vs back | Erase from the FRONT crop before generation; back wins |
| arctic fox, otter | Tail stroke / cast shadow projected as dark smear between or behind the legs | Rig stage `paint_out` box + `max_luma` + colour (fox `#DDE6EE`, otter `#5E3A2C`) |
| capybara | Raw mesh sculpts noisy fur clumps on the back | QuadriFlow at 5k quads smooths it; drawing carries the fur |
| capybara | Slit eyes: nothing to animate for Surprised | Face sheet `surprised_eyes: "drawn"`; Determined reuses Neutral |
| all | Side view arm baked into the torso colour | `inpaint_body.py` → `proj_leftbody.png`, `I3D_ARM_X` blends it in on the body only |
| all | Face lines soft after bake | `bl_ink.py` ink pass |
| any | Thin fins / generation debris | `I3D_DELETE_BOX=x0,x1,y0,y1,z0,z1` in `bl_project.py` |

Per-character numbers and more cases: `references/artifacts-and-fixes.md`.

## 7. License gate (do this before promising anything)

Hunyuan3D-2 / 2mv weights and **their outputs** are under the **Tencent Hunyuan 3D 2.0 Community
License**: **no use or distribution in the EU, UK or South Korea**; if your products had **> 1 M
monthly active users** on the release date you need a separate Tencent license; Acceptable Use Policy
applies; keep the NOTICE. PolyDock stores `LICENSE-Hunyuan3D-2.txt` and `NOTICE-Hunyuan3D-2.txt`
in `art-src/tennis_brothers/image_to_3d/`. If the game ships in those territories, use a hosted
service with commercial terms (Meshy, Rodin, Scenario) or MIT TRELLIS on a cloud GPU instead; the
projection, finishing and rig stages here are model-agnostic.

## 8. Scripts

`scripts/README.md` lists every script, its inputs/outputs and the env vars (`I3D_HEIGHT`,
`I3D_ID`, `I3D_CFG`, `I3D_FACE_NOOCC`, `I3D_ARM_X`, `I3D_DELETE_BOX`, `HY_STEPS`, `HY_OCT`,
`HY_SEED`). They are copies of `art-src/tennis_brothers/image_to_3d/scripts/` with the runner,
installer and checker generalised. `bl_finish.py` imports `bx_retopo`, `bx_uvbake`, `bx_audit`
from the installed `scenario-blender-*` skills.

## 9. Agent protocol

- One generation at a time (memory). Run it in the background and do crops/cfg for the next
  character meanwhile.
- After every stage, look at the render; never report a score you did not see.
- Review loop: builder → fresh reviewer scores vs concept → fixes → re-score. Track scores per
  round in the commit message (`~8/10 likeness`).
- The owner's drawing is the spec, 1:1. Do not "improve" proportions or palette.
