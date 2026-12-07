# Owner brief: turnaround sheet for image-to-3D

Send this (adapted) to whoever draws or generates the concept. Every item maps to a failure we hit on
PolyDock; the "why" column is for you, not the owner.

## The sheet

| Requirement | Why (what breaks otherwise) |
|---|---|
| Three full-body views: FRONT, SIDE (one profile), BACK | Hunyuan3D-2mv takes front/left/back; the projection textures every side from them |
| Same scale in all views: feet on one horizontal guide line, head top on another | Crops must have equal pixel heights; `fit_proj.py` only corrects ±5 % / ±16 px |
| A-pose: arms ~45° down and away from the body, legs slightly apart, feet flat | Arms fused to the torso cannot be rigged; the rig pipeline normalises to a 45° A-pose |
| Empty hands; props (racket, ball) drawn separately | A held prop becomes part of the hand mesh. The PolyDock racket is a separate shared GLB |
| Plain, light, flat background; no ground shadow under the feet or a separate soft one | rembg/BiRefNet keeps shadows as body; shadows get projected as dark paint |
| Arms not overlapping the torso in SIDE | Otherwise paint the arm out (`mask_view.py`, `inpaint_body.py`) |
| Tail (and any asymmetric part: bag, bow, hair clip) on the **same side** in all views | Front vs back conflict: we erase it from the front; otter and fox had this |
| Clear dark line work around eyes, nose, mouth | `bl_ink.py` copies lines darker than luma 0.33 into the face |
| Neutral face in the turnaround | Neutral is the painted face; other expressions are generated from it |
| COLOR PALETTE swatches | Sanity check for projected colours; tint gates for the slot garment |
| EXPRESSIONS: 3 heads (Happy, Determined/Focused, Surprised) | Drives the 4×4 face sprite sheet (rig skill) |
| PROPS drawn separately (racket front + side) | Modelled once, shared by every character |
| Target height and which garment shows the player colour | Rig skill tints that region per player slot |

## Resolution

Each view ≥ ~700 px tall after cropping (PolyDock plates were 954 px tall from 1024² sheets,
upscaled 2× before background removal). Higher is better for the face; the face island gets 40 % of
a 2048 atlas.

## Owner-specific rules we learned

- The owner's images are the spec, 1:1. Drift in proportions or colour caused the strongest
  negative feedback in the project.
- Save every reference into `docs/design/concept-art/<date>-<topic>/` the moment it arrives and
  cite it in every brief.
- Expect pivots (PolyDock went human brothers → animals; 1 → 4 characters). One turnaround per
  character, same layout, keeps the pipeline unchanged.

## PolyDock example sheets

`docs/design/concept-art/2026-12-07-animals/turnaround-{red-panda,capybara,otter,arctic-fox}.png`:
FRONT / SIDE / BACK on guide lines, PROPS (tennis balls), COLOR PALETTE, EXPRESSIONS
(Happy / Determined|Curiosity|Focused / Surprised). Spec text:
`docs/games/tennis_brothers/character-spec.md` (1.0–1.2 m, 6–10k tris, 1 × 2048 atlas, 29 deform
bones, ≤4 influences).
