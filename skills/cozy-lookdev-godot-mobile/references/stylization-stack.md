# Stylization stack: each layer, why, parameters that worked

All values are the shipped PolyDock values (Godot 4.7, Mobile renderer, Vulkan, AgX). Source of
truth: PolyDock `app/cartridges/tennis_brothers/env/` (ADR 0010: one render kit, no copies).
Generic copies are in this skill's `scripts/shaders/` and `scripts/gd/`.

Order of work: ramp light model, then ground, then foliage, then grade, then atmosphere, then
outlines, then crowd and dressing. Each layer is judged on a capture against the concept before
the next one starts (see `lookdev-review.md`).

## 1. Soft-toon ramp light model (`toon_light.gdshaderinc`)

One `light()` function included by every lit shader (`soft_toon`, `leaf_cards`, `grass_ground`,
`court_surface`, `crowd`). Include it after declaring `varying vec3 v_world;` and writing it in
`vertex()`. `render_mode diffuse_lambert, specular_disabled`. One DirectionalLight3D expected.

| Piece | How | Values |
| --- | --- | --- |
| Ramp | half-lambert (`ndl*0.5+0.5`) looked up in a `GradientTexture1D`, red channel = lit amount | env: `0→0, .42→0, .47→.5, .58→.56, .63→1, 1→1` (3 soft bands); characters: shadow floor 0.38 (`0→.38, .40→.38, .48→.72, .58→.78, .64→1`); leaves: hard 2-band `0→0, .48→0, .52→1` |
| Painted terminator | world-space noise shifts half-lambert | `paint_noise_strength` 0.12 env, 0.05 characters, 0.03 leaves; `paint_noise_scale` 0.35 |
| Coloured shadow fill | `DIFFUSE_LIGHT += shadow_tint * lum * strength * (1 - lit)` | default tint (0.62, 0.62, 0.72) at 0.6; ground (0.62, 0.72, 1.0) at 0.5; characters warm (0.95, 0.62, 0.60) at 0.35; leaves 0.35 |
| Cast shadow shaping | `smoothstep(edge.x, edge.y, ATTENUATION)` then `mix(1, sh, strength)` | edge (0.05, 0.95); strength 0.9 default, 0.7 on ground (airy shade) |
| Rim | view rim × light-facing mask × cast shadow, warmer when backlit | colour (1.0, 0.92, 0.78), strength 0.35 env, 0.9 characters, width 0.3–0.35 |
| Translucency | `#define TOON_TRANSLUCENCY` (leaves): `pow(dot(VIEW, -LIGHT), 4)` | colour (0.9, 1.0, 0.45), 0.35; foreground bushes 0.5 |
| Dapple | one tiling painted leaf-shadow texture, masked to a world-space zone | `dapple_scale` 0.2 tiles/m; zone = off-screen canopy corner (x, z, radius 8, soft 3) |
| Baked static shadow | world-rect texture, combined with `min()` not multiply | strength 0.7; `min` so baked + live overlap never double-darkens |

Why a ramp and not cel steps: two or three plateaus joined by short linear ramps read as brush
bands; a hard step reads as CG toon. Why half-lambert: no pitch-black backsides; painted
concepts never have them. Why coloured fill: painted shadows are hued (the PolyDock concept's
darkest 15 % average is mauve, hue ≈ 322°); neutral grey shadows are the first "CG" tell.

The light model itself has no per-pixel loops or extra lights: it costs about the same as
Lambert. Keep one ramp texture and one noise texture shared by every material
(`toon_materials.gd` caches them in static vars).

## 2. Surface breakup (`soft_toon.gdshader`)

- `albedo_variation` 0.08 (env), 0.05 merged statics, 0 characters: big soft value patches from
  the same noise, like a broad brush pass. Above ~0.12 it reads as dirt.
- Flat colour regions come from **vertex colour** (`use_vertex_color`), so dozens of props merge
  into one mesh with one material (see perf). Vertex alpha masks a UV detail texture (faces,
  decals) to one part of a merged mesh.
- `vertex_color_emission`: LED/sign strips merged too, emissive by vertex colour.
- Ink rim (`ink_rim`, range 0.62..0.86, ink #5a3a2c): silhouette darkening in the same pass.

## 3. Ground and court (`grass_ground.gdshader`, `court_paint.gdshaderinc`)

One plane, one draw call, everything in world space:
- Grass: dark/light/warm colours mixed by two noise octaves (`patch_scale` 0.06, ×3.1); warm
  patches 0.4. Colours: (0.42, 0.48, 0.26), (0.62, 0.64, 0.34), (0.80, 0.74, 0.46).
- Dirt/path: a 256² mask texture (R amount, G path vs clay) over a world rect, edges broken by
  noise (`edge_noise` 0.5) then `smoothstep(0.42, 0.52)` for a painted edge.
- Painted detail tile (`ground_detail.gd`, 256²): R clover/blade stamps signed around 0.5,
  G pebbles inside dirt, B flower specks on grass; tiled every 3 m. This is what removed the
  "flat green carpet" look at gameplay distance.
- Court lines are drawn in the shader (`court_paint`) with real dimensions passed as uniforms:
  ITF line width 5 cm, lines inside the area they bound, `line_wobble` 1 cm (keep tiny: players
  judge line calls by eye), `wear` 0.08 value breakup, `fwidth` antialiasing, brush coverage
  0.78..1. Court and surround share the ground plane (`court_enabled`), so no z-fighting decal.
- Gameplay never reads the visuals: every measurement comes from the gameplay tuning file.

## 4. Leaf-card foliage (`leaf_cards.gdshader`, `leaf_bush_builder.gd`, `leaf_atlas.gd`)

The single biggest "cozy" signal and the single biggest GPU cost.
- **Sphere normals:** cards are scattered on lobe spheres (`round_bush_lobes`: 3 lobes) and each
  vertex normal points away from its lobe centre, so 400 quads light like one soft volume.
  The true card normal goes in CUSTOM0 for the edge-on fade. With `cull_disabled`, flip
  `NORMAL` back on back faces (`if (!FRONT_FACING) NORMAL = -NORMAL;`) or half the bush inverts.
- **Cut-paper atlas** (3×2 cells, 128 px each, generated in code): flat value leaf shapes with at
  most a hard midrib; cells 4/5 are flowers carrying their own colour. Shaded, detailed leaves
  fought the concept; flat shapes matched it (introduced in the v7–v9 round, commit 800406a).
- **Colour:** inner/outer by depth in volume (vertex COLOR.r), per-card jitter toward tip
  yellow-green or deeper green (`hue_jitter` 0.05), `inner_darkening` 0.25–0.5.
- **Edge fade:** `ALPHA *= smoothstep(0.15, 0.35, |dot(card_normal, VIEW)|)` cuts sliver noise.
- **Alpha-to-coverage:** `ALPHA_SCISSOR_THRESHOLD = ALPHA_ANTIALIASING_EDGE = 0.45` plus
  `ALPHA_TEXTURE_COORDINATE`. Needs MSAA (2× on tablet_high). Soft, non-shimmering edges
  without alpha blending (no sorting, depth prepass stays valid).
- **Wind:** vertex sway weighted by COLOR.b (0 at base, 1 at top): `wind_strength` 0.05–0.06,
  `wind_speed` 1.3, `flutter_strength` 0.025.
- **Density:** `cards_per_m2` 9–10, `card_size` 0.4–0.45 m, underside flattened 35 %
  (nobody sees it). In perf passes, fewer but larger cards: overdraw, not vertex count, is the cost.
- **Reeds/wheat:** `reed_clump` blade cards normalised from a low point, meant to be backlit.
- Each bush/canopy group = one merged mesh per material (+1 shadow pass if it casts).

## 5. Grade: AgX + saturation/contrast + code-built LUT (`color_lut.gd`)

`Environment`: `TONE_MAPPER_AGX`, exposure 0.6, `adjustment_saturation` 1.15,
`adjustment_contrast` 1.15, `adjustment_color_correction` = 32³ LUT built in code:
shadows half-desaturated and tinted (game used cool (0.88, 0.92, 1.0) at 0.35), highlights
toward cream (1.0, 0.97, 0.88) at 0.25, optional soft shoulder (`top`) so pale paths/lines stop
clipping. Why AgX: v10 moved the grade to AgX + LUT and saturation landed at 0.36 vs the
concept's 0.35 (v9 was 0.45, v5 0.51). AgX desaturates bright saturated colours toward white
the way paint does, so the +15 % saturation adjustment adds chroma back only in the mid-tones. Sun: colour (1.0, 0.95, 0.88),
energy 2.4. Ambient: colour source (0.78, 0.82, 0.88) at 0.15 (the ramp fill does the real work).

## 6. Atmosphere: fog, glow, backdrop, DOF

- **Depth fog**, background only: begin 40–55 m, end 70–110 m, density 0.3, light colour
  (0.78, 0.86, 0.92), sun scatter 0.2. Fog starts behind the play area: haze on players reads as
  washed out.
- **Glow**: SCREEN blend, levels 2–4 only, intensity 0.5, bloom 0.03, HDR threshold 1.0. Desktop
  only; turned off on every tablet tier (cost with little visible gain at sofa distance).
- **Painted backdrop** (`sky_backdrop.gdshader`): unshaded, `fog_disabled`, flat card behind the
  far fence or open cylinder: sky gradient, thresholded-noise clouds, two sine hill layers. Keeps
  the concept hues exactly because nothing lights or fogs it. Cheaper and more on-model than a
  sky shader + distant geometry.
- **DOF** far blur (distance 36, transition 12, amount 0.08) was tried as an A/B knob and left
  off: tilt-shift blur hurts readability of the far players.

## 7. Outlines: inverted hull vs ink rim

| | Inverted hull (`outline.gdshader`) | Ink rim (in `soft_toon`) |
| --- | --- | --- |
| Look | true silhouette line, constant px width | darkened silhouette band inside the mesh |
| Cost | one extra pass per mesh (+vertices, +draw call) | free (same pass) |
| Needs | smooth shared normals; `cull_front`, `unshaded` | nothing |
| Use | near characters, hero props (net posts, umpire chair, bins) merged into one "hero" mesh | far characters, crowd |

Hull width: push along normals by `-view_z * 0.0023` (≈3 px at 1280×720, 34° vfov), max 0.06 m,
divided by object scale. Ink colour warm brown #5a3a2c (never black). PolyDock tablet tiers:
`AVATAR_OUTLINE = {"desktop": "all", "tablet_high": "near", "tablet_low": "near"}`,
232k → 194k primitives per frame.

## 8. Crowd (`crowd.gdshader` = `scripts/shaders/crowd_multimesh.gdshader`)

- One merged spectator mesh per head variant (bear, rabbit, fox, raccoon), ~180 tris each
  (it was the single biggest environment cost before this LOD), drawn by a MultiMesh: 4 draw
  calls for the whole crowd.
- Vertex COLOR is a part mask (r fur, g shirt, b dark features); `INSTANCE_CUSTOM.rgb` = fur
  colour (linear), `.a` = shirt index / 8 into an 8-colour palette, muted with
  `shirt_saturation` 0.55 (a full-saturation crowd reads as candy noise and steals focus).
- Idle bob: `abs(sin(TIME * 2.6 + INSTANCE_ID * 1.618)) * 0.05`, only on about half the
  instances (`step(0.5, fract(ph * 0.37) + 0.3)`).
- No outlines, no shadows; rim ink (0.55..0.8) instead. Skip the crowd near the camera end where
  the long lens crops it.

## 9. Static shadows baked into the ground (`static_shadow_baker.gd`)

Static casters (spheres for canopies, boxes for stands/boards) projected along the sun into a
384² L8 texture over a world rect (PolyDock: x −34..34, z −40..28), softened by two half-res
round trips. Ground and props read it via `static_shadow` in toon_light. Only the net, hero
props, players and ball cast real-time shadows; the shadow max distance can then stay short
(28–36 m look-dev, 55 m game). Place trees so their baked shadows fall off the court and the
far home spots (sun throws ~1.1 m per metre of height toward +x/+z). Set
`directional_shadow_fade_start` 0.95 so far players' shadows do not fade.

## 10. Mesh merging (`mesh_merger.gd`)

`Merger.add(mesh, xform, color)` bakes the transform into positions/normals, writes a flat
vertex colour (or keeps source colours), keeps rotated CUSTOM0 for leaf cards, can scale UVs.
Buckets used: static (no live shadow, baked instead), hero (outlined, casts), wire (net +
chain-link with an alpha-to-coverage grid texture), emissive, foliage per material (tree, bush,
front). Avoid negative scales (winding flips). Mesh generation is cached in static vars and
spread one step per frame while a menu shows (~0.2 s Mac, ~1 s tablet otherwise at match start).

## 11. Snow/beach themes

Palette swap, not new shaders: v9 produced a snow court by swapping ground, leaf and surround
colours. Keep themes as data (`SURROUNDS = {"olive": [...], "rose": [...]}`), cache per theme.
