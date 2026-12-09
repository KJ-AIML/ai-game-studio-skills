---
name: cozy-lookdev-godot-mobile
description: "Use when a Godot 4 game must reach a painterly, cozy or stylized 3D look from concept art and still hold 60 FPS on a mid-range Android tablet or phone (Mobile renderer, Vulkan): toon or ramp lighting, coloured painted shadows, leaf-card foliage, ground shaders, AgX plus a LUT grade, fog, glow, outlines or an ink rim, MultiMesh crowds, baked shadows. Also when the 3D looks CG, plastic, flat, over-saturated or harder than a soft clay painting; when fitting the camera to a painting; when a look-dev round needs numbers (luma, saturation, shadow hue); when draw calls, overdraw, outlines or MSAA blow the GPU budget; for pipeline-compile hitches, graphics tiers, adaptive render scale or the shader baker."
license: MIT
---

# Cozy look-dev on Godot Mobile (concept to 60 FPS)

A painterly look on a tablet GPU is a loop, not a shader: numbers from the concept, one layer at
a time, measured against the concept after each layer, reviewed by fresh eyes, then measured on
the real device. Worked example throughout: PolyDock / Tennis Brothers, a cozy animal tennis
court that went from a flat green look-dev (v1) to a shipped match at ≈58–60 FPS on a Xiaomi
Pad 7 (Adreno 732), 347 → 28 draw calls for the environment.

**Install:** copy `scripts/shaders/*` to `res://render/shaders/` (every `#include` and the
`preload()`s in `scripts/gd/toon_materials.gd` assume that path; change them together if you pick
another folder) and `scripts/gd/*` wherever your render kit lives. This skill is the **single
owner** of the shared toon shaders (`toon_light.gdshaderinc`, `soft_toon.gdshader` incl. the
optional character tint/exposure/fill block, `outline.gdshader`) and of the on-device perf
runbook ([`references/perf-mobile.md`](references/perf-mobile.md)); sibling skills link here.

Related skills (load them, don't duplicate them here): `scenario-godot-shaders` (shader
language, render modes, includes), `scenario-godot-rendering-lighting` (Environment, lights,
shadows, tonemapping in general), `scenario-godot-performance-export` (profilers, export presets,
Android export). This skill is the opinionated combination for a cozy, painted look on mobile.

## When this skill applies (full trigger list)

The front-matter description is kept under the 1024-character limit of the skill spec; this is the complete list it summarises.

Use when a Godot 4 game must reach a painterly, cozy or stylized 3D look from concept art and still hold 60 FPS on a mid-range Android tablet or phone (Mobile renderer, Vulkan): soft toon or ramp lighting, painted shadows with colour, leaf-card bushes and trees, grass or court ground shaders with painted detail, AgX plus a color LUT grade, depth fog, glow, leaf dapple, inverted-hull outlines or an ink rim, a MultiMesh crowd that bobs, baked static shadows, merged static meshes. Also when the 3D looks CG, plastic, flat, candy-saturated or grey next to the concept, or harder than a soft clay/plasticine painting (crushed darks, black outlines, banded terminator, flat surfaces); when fitting the gameplay camera lens and framing to a painting; when a look-dev round needs numbers (luma, saturation, shadow hue) instead of opinions; when draw calls, foliage overdraw, outline passes or MSAA blow the GPU budget; when the first rally hitches on pipeline compiles; when choosing graphics tiers, adaptive render scale or the export shader baker.

## 1. Brief in numbers before any shader

1. Collect the concept images; they are the spec, 1:1 (save them in the repo, e.g.
   `docs/design/concept-art/<date>-<set>/`). Pick the one that matches the gameplay camera
   (PolyDock: `doubles-2v2-hud.png`) and one for set dressing (`court-park.png`).
2. Run `python3 scripts/image_stats.py concept.png` and write the targets down: luma
   p05/median/p95, mean saturation, low-sat %, yellow %, darkest-15 % colour. PolyDock court-park:
   79/148/230, sat 0.349, low-sat 15.2 %, yellow 3.1 %, shadows #5a4f56 (mauve, hue 322°).
3. Fix the budget: target device, FPS, GPU ms (PolyDock: 60 FPS, GPU ≤ 13 ms now, ≤ 9 ms goal),
   draw calls (< 50), triangles, which objects may cast real-time shadows.
4. Lock the gameplay camera first (lens, height, framing as painted). Look-dev under a different
   camera wastes rounds: PolyDock's look-dev v10 camera cropped the near players once ported
   into real court coordinates.

## 2. The loop (every layer)

```
build one layer in a code-built look-dev scene
  -> capture (windowed Mobile renderer, gameplay camera, concept aspect)
  -> image_stats.py concept vs capture, side-by-side strip saved as vN
  -> fresh reviewer scores against the concept (rubric in references/lookdev-review.md)
  -> fix the top findings, one knob family per round
  -> every 2-3 rounds: perf probe on the real device
port to the game only when the reviewer passes it; re-capture in the real game
```

- Build the scene **in code** (`app/debug/lookdev/lookdev.gd` in PolyDock): every knob is a user
  arg (`--tonemap --exposure --sat --contrast --lut --glow --shadowq --msaa --outline --camx...`),
  so A/B comparisons need no edits, and the same builders later generate the game environment.
- Keep one render kit (PolyDock ADR 0010: `app/cartridges/tennis_brothers/env/` is the single
  source; the look-dev scene imports it). Two copies drifted within a day.
- Captures: `godot --path app --rendering-method mobile --resolution 1280x720 res://debug/lookdev/lookdev.tscn -- --capture=/abs/out.png --quit`.
  Never headless (no GPU, wrong image).
- Version every capture (`lookdev_godot_v1..v11`, `game_court_v1..v3`,
  `device_tablet_lookdev_v11_high`); never overwrite.

## 3. The stylization stack (build in this order)

Details, parameters and reasons: `references/stylization-stack.md`. Code: `scripts/shaders/`,
`scripts/gd/`.

| # | Layer | Core idea | Key values (PolyDock) |
| --- | --- | --- | --- |
| 1 | Soft-toon light (`toon_light.gdshaderinc`) | half-lambert → 1D ramp texture with 2–3 soft plateaus; noise-wobbled terminator; hued fill only where the sun doesn't reach; warm rim | ramp `.42→0, .47→.5, .58→.56, .63→1`; characters floor 0.38; leaves hard 2-band |
| 2 | Surface breakup (`soft_toon`) | world-space value patches; flat colours via vertex colour so props can merge; characters turn on the tint/exposure/fill block | `albedo_variation` 0.08; characters exposure 1.2, fill 0.75 |
| 3 | Ground (`grass_ground`, `court_paint`, `court_surface`) | grass colour patches + painted dirt mask + tiling stamp texture (clover, pebbles, flower specks); court lines drawn in shader at real size | patch scale 0.06; detail tile 3 m; ITF 5 cm lines, 1 cm wobble |
| 4 | Leaf cards (`leaf_cards`, `leaf_bush_builder`, `leaf_atlas`) | quads on lobe spheres with **sphere normals**; flat cut-paper atlas; edge-on fade; alpha-to-coverage; wind by height | 9–10 cards/m², 0.4–0.45 m cards, cut 0.45, fade 0.15..0.35 |
| 5 | Grade | AgX, exposure 0.6, saturation and contrast ×1.15, code-built 32³ LUT (tinted shadows, cream highlights, soft shoulder) | `color_lut.gd` |
| 6 | Atmosphere | depth fog behind the play area only; glow levels 2–4 SCREEN (desktop only); unshaded fog-exempt painted backdrop card | fog 40–55 → 70–110 m |
| 7 | Dapple | one tiling painted leaf-shadow texture in the light function, masked to an off-screen canopy zone | 0.2 tiles/m |
| 8 | Outlines | inverted hull (`outline.gdshader`, warm brown #5a3a2c, ~3 px) on near characters and merged hero props; **ink rim** in the same pass for far characters | 0.0023 m per m of depth, max 0.06 |
| 9 | Crowd (`crowd_multimesh.gdshader`) | ~180-tri merged spectator per species, MultiMesh, part mask in vertex colour, fur/shirt per instance, idle bob, rim ink, no shadows | bob 0.05 m at 2.6 Hz, shirt sat 0.55 |
| 10 | Shadows | only net, hero props, characters, ball cast live; everything static **baked** into a ground texture combined with `min()` | 384² over the play rect |

Rules that came out of the rounds:
- Shadows must carry hue. Neutral grey shadows are the first CG tell; the concept's darkest 15 %
  was mauve while PolyDock's stayed olive-green through v11 (the open gap).
- Cut-paper flat leaf shapes beat shaded, detailed leaves for a painted concept.
- Mute the crowd and set dressing (shirt saturation 0.55, depth fog, smaller values range):
  characters and the ball must own the saturation.
- Never let visuals feed gameplay: court lines are drawn from the gameplay tuning constants;
  physics never reads the environment.
- Themes are palette data (olive, rose, snow), not new shaders.

## 4. Measure against the concept every round

`scripts/image_stats.py` (Pillow only; numpy optional):

```
python3 scripts/image_stats.py concept.png capture_v10.png capture_v11.png
python3 scripts/image_stats.py hud_concept.png capture.png --crop 0,0.25,1,1   # drop the HUD band
python3 scripts/image_stats.py concept.png capture.png --json
```

Targets: luma percentiles ±10, saturation ±0.03, low-sat ±4 pts, yellow ±5 pts, shadow hue
family equal. PolyDock's trajectory (court-park reference): v5 sat 0.51 (candy) → v7 0.27 (grey,
over-corrected) → v9 0.45 → v10 0.36 with AgX + LUT (target 0.35). Put the numbers in the
commit message. Full history, rubric and what each metric catches:
`references/lookdev-review.md`.

## 5. Independent review

A fresh reviewer agent (or person) gets the capture, the concept and the previous strip, never
the builder's reasoning, and scores /10 with numbered findings: value structure, palette, shape
language, painterliness, focus, dressing fidelity, atmosphere, artifacts, device parity,
gameplay legibility. Loop until the agreed bar. PolyDock look-dev scored 4 → 5 → 6; the cap was
the characters, fixed by image-to-3D from the owner's turnarounds (4/10 → 8/10), not by more
environment shading. Identify the capping layer before another environment round.

## 5b. Clay / "soft like the painting" pass

When the owner says the render looks harder than the concept ("like clay", "softer"), measure
before tuning: `scripts/softness_metrics.py` adds edge hardness, outline darkness and flat-area
micro-detail to the tone/palette stats. PolyDock's diagnosis: crushed darks (character p05 29 vs
73), ink-black outlines (L 45–52 vs 68), candy chroma (0.61 vs 0.40), a 2-tone terminator, flat
ground (detail 2.4 vs 6.6), clipped highlights; the concept was **not** blurrier (strong-edge
sharpness equal). Fixes, all ≤ +0.1 ms GPU on a phone and 0 extra draw calls:

- one wide soft ramp (no 2-tone step); coloured hemisphere fill (cool sky up, warm bounce down);
  warm terminator scatter (0.1–0.22); broad low sheen (0.04–0.06);
- softer cast shadows (PCF blur 2.0–2.2 per tier), contact AO baked or in an existing quad;
- lighter, thinner warm-brown outlines (#6e4a38) with ±35 % width wobble and distance fade;
- clay micro-detail (`clay_surface.gdshaderinc`, 1 noise fetch; UV space on skinned meshes);
- mauve-shadow LUT, saturation 1.15 → 1.06, in-shader vignette 0.1 (no extra pass).

Also fit the gameplay camera to the concept's framing (`scripts/camera_fit.py`: a longer lens,
fov 27.5 → 20, flattened perspective like the painting). Full numbers, before/after table and
the camera study: [`references/clay-pass.md`](references/clay-pass.md).

Backgrounds: a scripted low-poly Blender set as a title backdrop was rejected by the owner
("looks like a PS2 game"); owner-generated painted plates upscaled 4x won. Use 3D sets where the
3D characters are the subject (character select), with this clay pass on top
(`concept-art-to-game-ui` `references/concept-art-as-reference.md`).

## 6. Mobile performance playbook

This is the one perf runbook for the skills in this repo (the motion-platform skill keeps only
controller-phone notes). Numbers, probe skeleton, sweep, thermal soak:
[`references/perf-mobile.md`](references/perf-mobile.md). Order of impact in PolyDock:

1. **Merge statics** into vertex-coloured meshes by bucket (static/no-shadow, hero/outlined,
   wire, emissive, foliage per material): `scripts/gd/mesh_merger.gd`.
2. **MultiMesh** everything repeated (crowd per species, tufts, rings).
3. **Bake static shadows** into the ground (`static_shadow_baker.gd`); short shadow distance,
   one ortho split, `directional_shadow_fade_start` 0.95.
   Steps 1–3: **347 → 28 draw calls** (look-dev v10).
4. **LOD what is far** (crowd ~180 tris; fewer, larger leaf cards; opaque core spheres inside
   canopies): environment 117k → 68k tris.
5. **Tiers** (`scripts/gd/quality_tiers.gd`): desktop / tablet_high (3D 0.67, MSAA 2×, glow off,
   soft shadows VERY_LOW, 1024 atlas) / tablet_low (0.5, FXAA, hard shadows). `auto` via
   `OS.has_feature("mobile")`. FSR1 is Forward+ only; Mobile scales bilinear. Save and restore
   engine state when the scene leaves.
6. **Outlines near only** on tablets, ink rim far: 232k → 194k primitives.
7. **Adaptive 3D scale** (`scripts/gd/adaptive_scale.gd`): 0.67 → 0.5 when GPU > 13 ms or frame
   > 18.5 ms for 3 s; back up after 20 s under 8 ms. Only the scale changes mid-play.
8. **No compile hitches**: export preset `shader_baker/enabled=true` (windowed export) plus a
   pipeline prewarm that draws every material variant in the MAIN viewport under the menu with
   the game's tier (`scripts/gd/pipeline_warmup.gd`). A hidden SubViewport does not warm the
   right pipelines. Accept only `pipelines in measured window = 0`.
9. **Measure on the device** with a probe + sweep (`scripts/gd/perf_probe.gd`): real game scene
   with bots, 3 s settle, frame/GPU avg and p95, draw calls, prims, VRAM, compiles; one line per
   feature toggled off = cost attribution. macOS: `--rendering-driver vulkan` (Metal reports 0).

Shipped result: ≈58–60 FPS, GPU ≈12.5 ms at 0.67 scale on Adreno 732; remaining top costs are
foliage alpha-scissor overdraw, outline passes and MSAA.

## 7. Porting look-dev into the game

- Builders generate the same environment for the look-dev scene and the game; the game passes
  its real gameplay dimensions.
- Cache generated meshes/textures in static vars keyed by theme; generate one step per frame
  while a menu shows (PolyDock `CourtEnv.warmup(get_tree())`: ~1 s tablet hitch removed).
- Tag every environment piece with a category (sky, static, hero, wire, trees, bushes, front,
  crowd, tufts, ground) for `--env-off=` profiling and per-category triangle stats.
- Re-capture in the game camera (`game_court_v1..v3`) and re-run the stats; HUD overlays and
  the real lens change the read.

## 8. Gotchas

- `cull_disabled` leaf cards: flip `NORMAL` on back faces or half the volume lights inverted.
- Alpha-to-coverage needs MSAA; without it (tablet_low) leaf edges alias, accept or add FXAA.
- Inverted hull needs smooth shared normals and breaks on negative scales; divide width by object
  scale.
- Baked + live shadow: combine with `min()`, never multiply (double-dark overlap). PolyDock's
  avatar copy (`app/cartridges/tennis_brothers/shaders/toon_light.gdshaderinc`) still multiplies:
  a known divergence from the env copy, to be fixed in the game, not copied.
- Changing MSAA, shadow quality or glow during play compiles new pipelines.
- `RenderingServer` has no getters for shadow filter/atlas: restore from ProjectSettings.
- Android has no command line: use `static var debug_args` set by a debug boot button.
- Cartridge-style projects without `class_name`: `preload()` every kit script.

## Files in this skill

- [`references/stylization-stack.md`](references/stylization-stack.md): every layer, why, parameters.
- [`references/perf-mobile.md`](references/perf-mobile.md): measured history, tiers, prewarm, probe procedure, budgets, thermal soak.
- [`references/lookdev-review.md`](references/lookdev-review.md): metrics, PolyDock round table, reviewer rubric, round discipline.
- [`references/clay-pass.md`](references/clay-pass.md): clay/soft look pass, measured diagnosis, parameters, before/after, camera framing study.
- [`references/scripted-blender-props.md`](references/scripted-blender-props.md): building environment props and key-art dioramas with a scripted bpy kit (works for props, not for organic characters).
- `scripts/image_stats.py`: concept vs capture metrics (table or JSON).
- `scripts/softness_metrics.py`: edge hardness, outline colour/width, flat-area micro-detail (numpy, scipy).
- `scripts/camera_fit.py`: fit camera height/distance/aim/fov to where world points sit in the concept.
- `scripts/shaders/` (install to `res://render/shaders/`): `toon_light.gdshaderinc` (ramp light,
  baked+live shadows via `min()`), `soft_toon.gdshader` (ink rim + optional character block),
  `outline.gdshader`, `grass_ground.gdshader` + `court_paint.gdshaderinc` + `court_surface.gdshader`
  (painted ground and court lines), `leaf_cards.gdshader`, `crowd_multimesh.gdshader`,
  `sky_backdrop.gdshader`, `clay_surface.gdshaderinc` (clay micro-detail/bump),
  `baked_clay.gdshader` (light-baked rooms drawn unshaded with clay breakup). The clay uniforms in
  `toon_light.gdshaderinc` (`hemi_fill`, `scatter_strength`, `sheen_strength`, `vignette`)
  default to 0 = previous look.
- `scripts/gd/`: `toon_materials.gd` (shared ramps/noise factory), `leaf_bush_builder.gd`,
  `leaf_atlas.gd`, `dapple_texture.gd`, `color_lut.gd`, `mesh_merger.gd`,
  `static_shadow_baker.gd`, `quality_tiers.gd`, `adaptive_scale.gd`, `pipeline_warmup.gd`,
  `perf_probe.gd`.

PolyDock sources: `app/cartridges/tennis_brothers/env/**`, `app/cartridges/tennis_brothers/scenes/court.gd`,
`app/debug/lookdev/{lookdev,game_perf}.gd`, `docs/decisions/0010-render-kit-in-tennis-cartridge.md`,
`docs/design/art-tests/lookdev_godot_v*.png`, `game_court_v*.png`, `device_tablet_*.png`.
