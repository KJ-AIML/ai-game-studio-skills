# Scoring a generated character against the concept

Give a **fresh reviewer** (a new agent, or a person) the concept turnaround and the comparison sheet
(`i3d_<id>_vs_concept.png`) plus an in-engine screenshot at the real game camera. Do not give them
your own assessment: an anchored reviewer confirms it.

## Rubric (0–10 each, weighted)

| Criterion | Weight | 10 = | 4 = |
|---|---|---|---|
| Silhouette (front, side, back, 3/4) | 20 % | Black silhouettes overlay the drawing; ears, tail, garment shapes match | Blobby, parts merged, wrong head/body ratio |
| Proportions | 15 % | Head/body ratio, limb lengths, eye line as drawn (chibi ~2.2 heads) | Generic "toy" proportions |
| Face likeness | 20 % | Eyes, nose, mouth, markings in the right place and line weight; reads at game camera | Bumps or smears; wrong spacing |
| Colour / palette fidelity | 15 % | Projected paint matches swatches; no background or shadow bleed | AI repaint, muddy or baked lighting |
| Garments / identifying parts | 10 % | Cap, scarf, hoodie read as separate crisp shapes | Melted into the body |
| Back and side coverage | 10 % | No seams, streaks or mirrored front details on the back | Smears where no view saw the surface |
| Game readiness | 10 % | ≤ 10k tris, clean clay, A-pose, separable limbs, face island present | Fins, holes, fused arms |

Overall = weighted sum, rounded to 0.5. Ship at **≥ 7**. Report the two biggest gaps with the fix.

## Anchors from PolyDock

| Attempt | Score | Comment |
|---|---|---|
| Primitive assembly (spheres/tubes) | not scored, owner rejected outright | "Blobby", bump faces, helmet hair |
| Scripted sculpt red panda (`trackS_*` art tests) | 4/10 | Reviewer: plateau ~6/10 with weeks more work |
| Hunyuan3D-2mv + projected drawing, red panda | ~8/10 | Likeness from the drawing itself |
| Same, arctic fox | ~7/10 | Flat back of head, tail streaks on legs |

Other PolyDock score trajectories for calibration (same independent-review loop): UI 4→6→6→7→8,
look-dev 4→5→6.

## Measurements to attach

- Tris, UV islands, `unseen_vertex_pct`, `uv_qa` overlap, deliverable pass.
- Optional silhouette IoU per view: `fit_proj.py` prints the best IoU per plate; compare it between
  runs and characters (a drop means the shape or the crop disagrees with the drawing).
- In engine: luma/saturation of the character vs the concept (PolyDock lifted characters with
  `CHAR_EXPOSURE 1.2`, `CHAR_FILL 0.75` so darkest tones sat ~80 luma like the concept).
