# Look-dev review: numeric matching and the art-director rubric

The owner's concept image is the spec, 1:1. "Looks close" is not a review. Every round produces
(a) a capture from the gameplay camera at the concept's framing, (b) a side-by-side strip with the
concept, (c) the numbers from `scripts/image_stats.py`, (d) a score from a fresh reviewer.

## Capture protocol

- Same camera as gameplay (PolyDock: long-lens broadcast camera, vfov 20.5–27.5°), same aspect
  as the concept (concepts were 1376×768 ≈ 16:9; captures 1280×720), same subject placement.
- Windowed Mobile renderer, never headless:
  `godot --path app --rendering-method mobile --resolution 1280x720 res://debug/lookdev/lookdev.tscn -- --capture=/abs/out.png --quit`
- A/B knobs as user args instead of code edits (PolyDock look-dev: `--surround=rose|olive
  --lut=0|1 --tonemap=agx|filmic --exposure --sat --contrast --amb --glow --bloom --shadowq
  --blur --msaa --outline --dof --camx/--camy/--camz/--aimz/--fov --view=main|player|bush`).
- Stitch `[previous | current | concept]` into one strip (e.g. `lookdev_godot_v6_v9_concept.png`,
  `game_court_v2_vs_concept.png`) and save it under `docs/design/art-tests/` with a version suffix.
- Also capture on the device (`device_tablet_lookdev_v11_high.png`): the tablet tier's lower
  render scale, no glow and VERY_LOW soft shadows change the image.

## Metrics (`scripts/image_stats.py`)

| Metric | What it catches | Target vs concept |
| --- | --- | --- |
| luma p05 | black point; crushed or lifted shadows | ±10 |
| luma median | overall key (exposure) | ±10 |
| luma p95 | highlight roll-off; pale paths, lines, clouds | ±10 |
| sat_mean (HSV) | overall chroma; candy look | ±0.03 |
| low_sat_pct (S < 0.15) | amount of cream/grey neutrals (paths, lines, haze) | ±4 pts |
| yellow_pct (hue 40–70°, S, V > 0.3) | golden/warm grass and sunlight | ±5 pts |
| dark15 hex/hue | colour of the shadows (painted = hued) | same hue family |

Crop away HUD bands the concept paints but the 3D capture lacks (`--crop 0,0.25,1,1`), or compare
the capture with HUD against the HUD concept. Numbers guide; the reviewer's eye decides.

## PolyDock round history (recomputed with this script)

Reference `docs/design/concept-art/2026-12-07-animals/court-park.png`:

| Round | luma p05/med/p95 | sat | low-sat % | yellow % | dark15 | Note |
| --- | --- | --- | --- | --- | --- | --- |
| concept | 79 / 148 / 230 | 0.349 | 15.2 | 3.1 | #5a4f56 (mauve) | |
| v1 park | 112 / 177 / 199 | 0.368 | 0.5 | 46.5 | #737957 | flat, yellow-green, no darks |
| v5 | 85 / 176 / 239 | 0.508 | 3.5 | 29.8 | #406236 | candy saturation |
| v7 | 142 / 176 / 205 | 0.268 | 18.8 | 7.0 | #8c8f84 | over-corrected: grey, no contrast |
| v9 | 92 / 160 / 211 | 0.453 | 3.7 | 19.9 | #55615a | commit 800406a logged 92/159/212 |
| v10 rose | 97 / 170 / 228 | 0.363 | 15.9 | 2.5 | #666c53 | AgX grade: sat and neutrals on target |
| v11 rose | 69 / 162 / 194 | 0.393 | 7.3 | 2.3 | #45503b | value pass deepened darks; highlights now compressed |

Reference `doubles-2v2-hud.png` (gameplay concept, olive surround): concept 79/147/222, sat
0.345, low-sat 14.5 %, yellow 19.7 %; v11 olive 69/166/193, sat 0.407, low-sat 7.3 %, yellow 21.6 %.

What the numbers said that eyes missed:
- v5 → v7 overshot (sat 0.51 → 0.27): change one knob family per round.
- Shadows stayed green-olive (hue 75–105°) while the concept's are mauve-grey (322°). The LUT
  shadow tint and the ramp `shadow_tint` are the knobs; this gap was never fully closed.
- v11's p95 fell 36 points below the concept: the LUT shoulder / AgX exposure 0.6 compress pale
  surfaces. Concept creams sit near 230.
- low-sat % halved in v11: the painted creams (paths, lines, clouds, stands) lost their neutrals.

## Art-director rubric (fresh reviewer, scored /10)

Give the reviewer the capture, the concept and the previous round's strip, not the builder's
conclusions. Score each line 0–2, sum ×0.5 → /10 (or score holistically and cite lines):

1. **Value structure**: big-shape light/shadow reads in a 64 px thumbnail like the concept's.
2. **Palette**: hue families and saturation of ground, foliage, sky, surround match; shadows hued.
3. **Shape language**: foliage reads as cut-paper clusters, not noise or blobs; silhouettes chunky.
4. **Painterliness**: soft band terminators, brush breakup, no CG specular, no plastic.
5. **Focus and readability**: players and ball pop at sofa distance; crowd and dressing recede.
6. **Set dressing fidelity**: every element in the concept present, placed as painted.
7. **Atmosphere**: depth haze, backdrop, light direction and warmth as in the concept.
8. **Artifacts**: shimmering alpha, z-fighting, shadow acne, outline breakup, popping.
9. **Device parity**: tablet capture holds the look at its tier.
10. **Gameplay legibility**: lines, net, ball and landing marks unambiguous.

Findings go back to the builder as a numbered list with the metric deltas; loop until the
reviewer reaches the agreed bar. PolyDock look-dev went 4 → 5 → 6/10 across its review rounds;
the plateau came from character art (primitive-built animals), which was solved separately with
image-to-3D from the owner's turnarounds (4/10 → 8/10), not from more shader work. Know which
layer is capping the score before spending another round on the environment.

## Round discipline

- One version number per capture set (`lookdev_godot_vN_*`), never overwrite earlier ones.
- One knob family per round (grade, or foliage, or ground), so the metric delta is attributable.
- Record the numbers in the commit message (PolyDock did: "luma 92/159/212 (concept 79/146/221),
  sat 0.45 (0.35)").
- Port from the look-dev scene to the game only after the reviewer passes it, then re-capture in
  the real game camera (`game_court_v1/v2/v3`): game framing exposed issues the look-dev camera
  hid (the look-dev v10 camera cropped the near players in real court coordinates).
