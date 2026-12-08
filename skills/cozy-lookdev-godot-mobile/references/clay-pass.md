# Clay / plasticine look pass (measured, then tuned)

Owner feedback after the match shipped: "the references look alive, like clay (plasticine); our
colours, lines and shadows are harder, and there is less detail". PolyDock Tennis Brothers 0.9.6
fixed it in one pass by measuring first. Shaders: `scripts/shaders/toon_light.gdshaderinc`
(clay uniforms, all default 0 = off), `clay_surface.gdshaderinc`, `baked_clay.gdshader`. Metrics:
`scripts/softness_metrics.py` (this file's columns) + `scripts/image_stats.py`.

## 1. Measure the "hard" feeling

Capture the same content as the concept (match wide / near / character close-up / select), crop
both to equal content (same character height, HUD bands removed), resize to equal pixels, run
`softness_metrics.py`. PolyDock before → ref:

| Shot | luma p05/med/p95 | sat | dark15 | edge_mid | line % / L | flat detail |
| --- | --- | --- | --- | --- | --- | --- |
| ref 2v2 | 74/147/209 | 0.359 | #4d4c4c neutral | 0.388 | 1.54 / 68 | 7.6 |
| before wide | 60/154/200 | 0.425 | #49462d olive | 0.396 | 1.34 / **52** | 6.4 |
| ref park | 73/145/220 | 0.364 | #554755 mauve | 0.380 | 1.68 / 69 | 6.6 |
| before near | 64/165/203 | 0.427 | #5f4338 | 0.355 | 1.13 / **45** | **2.4** |
| ref character | 73/127/231 | 0.400 | #614845 | 0.375 | 1.54 / 64 | — |
| before close-up | **29**/131/204 | **0.608** | #41180b | **0.424** | 1.90 / 57 | — |
| ref select | 50/113/226 | 0.523 | #582e1a | 0.387 | 1.67 / 52 | 9.3 |
| before select | 45/106/**251** | 0.519 | #4a291a | 0.374 | 1.19 / 52 | 7.5 |

What "hard" turned out to be:
1. **Crushed darks**: p05 10–14 below the ref in the match, 44 below on characters (painted folds
   in the albedo nearly black).
2. **Outlines too dark**: same ~2 px width as the ref but 16–24 luma darker; read as black ink,
   not warm brown line.
3. **Chroma too high**: 0.43 vs 0.36 in the match, 0.61 vs 0.40 on characters (candy).
4. **Shadow hue olive**, ref neutral/mauve/blue.
5. **Hard terminator**: a 2-tone ramp banded the shading (edge_mid 0.424 vs 0.375).
6. **Flat ground**: micro-detail 2.4 vs 6.6.
7. **Highlights clipping** in the baked select room (p95 251 vs 226).
8. Overall strong-edge sharpness matched (~0.72–0.75): **the ref is not blurry**. Softness comes
   from value, colour and line, not from blurring the image.

## 2. What changed, per layer (numbers to start from)

Light (`toon_light.gdshaderinc`, one source; the character shader includes the same file so the
two copies can't drift):
- **Wide soft ramps** instead of narrow 2–3 bands. Env `0→0, .30→.03, .46→.38, .60→.80, .74→1`;
  UI-kit characters `0→.42 … .68→.96`; avatars `0→.70, .28→.72, .50→.84, .66→.97` (no 2-tone
  step); leaves stay cut-paper but softer `.44→.04, .58→.96`.
- **Coloured hemisphere fill** (`hemi_fill`, `bounce_tint`): shade facing up gets the cool sky
  tint, shade facing down gets a warm ground bounce (0.98, 0.80, 0.64). Environment ambient from
  blue-grey to warm peach (0.94, 0.84, 0.80) x 0.2.
- **Warm terminator scatter** (`scatter_strength`, colour (1.0, 0.52, 0.36)), weight
  `lit x (1 − lit) x 4`: subsurface-like glow on fur/skin. Characters 0.22, kit 0.1.
- **Broad low sheen** (`sheen_strength` 0.04–0.06, power 5–6): clay surface, not a CG hotspot.
- Character rim wider and softer: width 0.45, strength 0.45, warm cream.
- **Soft cast shadows**: `shadow_blur` per tier (desktop 2.2, tablet_high 2.0, tablet_low hard)
  = wider PCF kernel at the same sample count; ground shadow tint blue-violet (0.66, 0.66, 0.95).
- **Contact shadow / AO** at no runtime cost: a warm pool (#382624) under the feet inside the
  existing player-marker quad; contact AO around every static caster baked into the existing
  shadow texture (`static_shadow_baker.gd`).

Lines (`outline.gdshader`):
- Colour #6e4a38 (lighter warm brown, was #5a3a2c); characters 0.0017 → 0.0013 m/m, kit
  0.0023 → 0.0019.
- Width wobble ±35 % by position (brush line); thinner (45 %) and lighter (#876652) between
  depth 24–60 m.
- Far characters' ink rim 0.9 → 0.55; crowd ink 0.9 → 0.55, warmer.

Surface (`clay_surface.gdshaderinc`, 1 extra noise fetch):
- `clay_detail` thumb-pressed value variation, `clay_tint_var` warm/cool drift, `clay_bump`
  surface-gradient bump from screen derivatives.
- Props in world space (`clay_scale` 3/m, bump 4 mm); characters in **UV space**
  (`clay_use_uv`) so the texture does not swim during skinning.
- Characters: painted albedo chroma −6 %, texels darker than ~0.08 linear lifted toward warm
  brown (black folds → dark brown), exposure 1.2 → 1.18, fill 0.75 → 0.68.
- Ground: long roller strokes along the court, short grass strokes + clover/blade stamps +
  small flowers on the surround; wear 0.08 → 0.10. Sky: fewer, bigger clouds (`cloud_scale`
  9 → 2.2) with shaded bellies.

Grade (`color_lut.gd`, environment):
- LUT: shadows desaturated and tinted mauve (0.95, 0.84, 1.06) x 0.85, cream highlights, warm
  mid-tones; new `lift` and `midtone_tint` parameters.
- Saturation 1.15 → 1.06, contrast 1.15 → 1.16, exposure 0.6 → 0.64. Glow on desktop only
  (threshold 0.85, bloom 0.06, intensity 0.4).
- Vignette 0.1 computed **inside every kit shader** (`clay_vignette(SCREEN_UV)`), no extra
  full-screen pass.

Light-baked rooms (Blender Cycles light in vertex colours, e.g. a 3D character-select set):
`baked_clay.gdshader` (unshaded: vertex colour x grain + clay breakup + dark lift + vignette);
LUT soft shoulder top 0.9 so windows stop clipping.

## 3. Result

| Shot | luma | sat | dark15 | edge_mid | line % / L | flat detail |
| --- | --- | --- | --- | --- | --- | --- |
| after wide (ref 74/147/209, 0.359) | 85/164/204 | **0.366** | #64593f | 0.396 | 0.79 / 59 | **9.4** |
| after near (ref 0.364, detail 6.6) | 85/173/208 | **0.358** | #735645 | 0.363 | 0.77 / 56 | **6.8** |
| after select (ref p95 226) | 47/106/**223** | 0.494 | #492c1d | 0.364 | 0.96 / 55 | 6.7 |
| after close-up (ref p05 73, sat 0.40) | **41**/148/211 | **0.453** | #442927 | **0.409** | 0.99 / 58 | — |

- Match saturation on target (±0.01); characters 0.61 → 0.45; lines 7–11 luma lighter and half
  the line pixels; ground detail on target; select no longer clips.
- Overshoot to watch: match p05 60 → 85 went 11 past the ref (reads soft; reduce `lift` if the
  owner wants more contrast).
- Remaining gap was **composition, not grade**: the ref's darks are blue because the stands are
  navy; an olive surround and dark green bushes keep our darks olive. Fix by recolouring set
  pieces, not by pushing the LUT further.

Cost on the phone (tablet_high tier, 2v2 with prewarm, two runs each): GPU 3.84/4.07 →
3.97/4.07 ms, 53 draw calls before and after, 0 pipelines compiled in the window. Everything
added is ALU + one noise fetch, or baked at warmup. Bench from a separate worktree APK and
reinstall the normal build afterwards.

## 4. Camera framing study (do it with the look pass)

The look also depends on lens: a wide lens exaggerates perspective that a painting flattens.
Fit the gameplay camera to the concept's framing with `scripts/camera_fit.py` (measure where the
court baselines land and how wide they are in the concept):

| | far baseline y | near baseline y | near width | far width |
| --- | --- | --- | --- | --- |
| concept | 0.434 | 0.870 | 0.653 | 0.349 |
| before: pos (0, 8, 33), aim z −5, fov 27.5 | 0.436 | 0.819 | 0.565 | 0.277 |
| shipped 0.9.7: pos (0, 9, 37.5), aim z −5.5, fov 20 | 0.426 | 0.875 | 0.650 | 0.349 |

Longer lens + camera pulled back: court 16 % wider at the near baseline, 23 % at the far one,
far players ~20 % bigger, fewer stands, flatter painterly perspective. Constraints in the fit:
far heads stay under the HUD (y > 0.25), near feet above the bottom tags. The study's best fit
was pos (0, 8.5, 36), aim z −5.5, fov 21; the study also listed (0, 9, 37.5) / fov 20 as the
safer option, and that one shipped. Near players stand behind the baseline, so their feet land
low (≈ 0.93) and bottom tags can overlap them; moving their start position 0.5–1 m inside the
baseline would match the painting best. Capture 16:9 and 3:2 side by side after the change.

## 5. Hooks

- Characters on a painted background: the character shader brings the clay shading and warm
  rim; give them a blob/contact shadow when the court marker is hidden.
- New materials in the kit should get the clay defaults from one shared table (PolyDock
  `TM.CLAY_COMMON`), so the look stays consistent without per-material tuning.
