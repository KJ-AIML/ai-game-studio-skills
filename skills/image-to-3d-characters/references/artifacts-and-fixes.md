# Known artifacts and fixes (per character, PolyDock 2026-12-07)

Comparison sheets: `docs/design/art-tests/i3d_<id>_vs_concept.png` (rows: concept / raw 250k with
projection / final low poly / final clay). In-game: `docs/design/art-tests/<id>_ingame_vs_concept.png`
and `<id>_ingame_four_slots.png` (slot tint check).

## Red panda (first, ~8/10 likeness)

- 806k raw faces → QuadriFlow **9,380 tris, 24 UV islands, 2048 albedo, 1.10 m**, A-pose.
- No `cfg.json`: `bl_finish.py` defaults are the red panda's (head_c z 0.86, r 0.24, face_z
  0.60–0.97, face_x 0.24, tail_y 0.14 / tail_z 0.5, arm_x 0.2, leg_z 0.16).
- Body centre line sits at y ≈ −0.15 (big tail behind shifts the bbox centre): the rig landmarks use
  y = −0.15, not 0. Always measure, don't assume y = 0.
- Red headband + bandana knot tails are modelled into the single mesh → the rig weights them via
  cloth-tail chains, and they take the slot colour by a red-hue gate.

## Capybara

- 549k faces, 842 s, peak 10.1 GB. Final **9,976 tris**.
- Raw shape sculpts noisy fur tufts over the back and chest (the drawing's fur strokes read as
  geometry). QuadriFlow at 4,950 quads smooths them; the projected drawing carries the fur look.
- Barely visible stub tail: `tail_y: 0.9` in cfg disables the tail seam label.
- Slit eyes: there is no open eye to scale for Surprised → face sheet draws round eyes
  (`surprised_eyes: "drawn"`); Determined falls back to the painted Neutral (`neutral_for`).
- Cap brim and ears share a hue: tint region boxes for the cap + `tint_exclude` boxes for the ears.

## Otter

- 614k faces, 821 s, peak 6.7 GB. Final **~9.8k tris**, 1.0 m.
- Turnaround draws the tail at the character's left in FRONT and centred in BACK → front crop erased
  (`otter_front_rgba_orig.png` kept). Long tail reaches the ground: tail chain landmarks follow it.
- Dark baked tail/crotch shadow between the legs → `paint_out` box under the crotch, texels with
  luma < 0.17 repainted `#5E3A2C`.
- Head is smaller and lower than the box default: `head_split_y −0.09`, face_z 0.68–0.93.
- Yellow neckerchief vs warm brown fur: an R/G ratio cannot separate them → HSV gate (hue 26–58°,
  saturation ≥ 0.36; fur hue ~20°, cream belly is low saturation).
- "Curiosity" expression on the sheet → Determined slot drawn as a squint (`determined_style`).

## Arctic fox (~7/10)

- 526k faces, 901 s, peak 7.0 GB. Final **9,722 tris**.
- Front crop had the tail erased → a hard vertical cut is visible at the right leg of the front plate;
  harmless on the mesh but check the leg colour.
- Tail's dark under-stroke projected as streaks on the back of the legs and the tail base →
  `paint_out` box behind the legs (y 0.16..0.33, z < 0.36), luma < 0.42 → `#DDE6EE`.
- Big thin ears: fine in shape, but bone heat spreads ear weights into the cranium (rig skill
  `restrict_ears`).
- Back of the head reads flatter than the drawing (only one back view informs it). Accepted at 7/10.
- Blue hoodie slot tint by HSV (196–226°, sat ≥ 0.33); grey-blue mittens and navy shorts fall below
  the saturation gate; mitten boxes excluded explicitly.

## Generic

| Symptom | Fix |
|---|---|
| Eyes/mouth shifted by a few mm after bake | Use `bl_selfbake.py` (project on the final low), not the high→low transfer |
| Snout casts the eyes into "unseen" | `I3D_FACE_NOOCC=1` |
| Face lines blurry | `bl_ink.py` (lower `lum_thr` if fur strokes get stamped, raise `edge_px` if the outline does) |
| Background colour along silhouettes | `prep_proj.py` bleed; check crop alpha is not anti-aliased into grey |
| Side colour wrong on the torso (arm painted in) | `inpaint_body.py` + `I3D_ARM_X` |
| Plate misaligned (features slide around the head) | Re-run `dump_uv.py` + `fit_proj.py`; check crops share y0/y1 |
| Thin fins / floaters left after FloaterRemover | `I3D_DELETE_BOX` |
| UV fold warnings | `bl_finish.py` re-seams folding faces and unwraps again automatically |
| Normal map makes the surface lumpy in toon shading | Don't embed it (default) |
| Fingers fused into mittens | Expected for chibi; the rig uses one Hand bone per side |
