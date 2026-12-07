# Rejected routes (and what they taught)

PolyDock spent most of its art time here before switching to image-to-3D. Read this before anyone
proposes "let's just script the character in Blender".

## 1. Primitive assembly (`art-src/common/chibi.py`, `stylized.py`)

Characters built from spheres, capsules, round boxes and tubes with bevels, parented to an empty.
Art tests: `docs/design/art-tests/tennis_island_v2.png`, `tennis_island_v2_closeup.png`.
Owner: "blobby, no game does this". Diagnosis (`docs/research/2026-12-07-character-craft.md` §2):

1. Every form has the same roundness (no hard/soft contrast).
2. Parts stuck together, not one form (neck cylinder with a visible disc, tube arms in a box torso).
3. Brick torso, no waist/chest/collar volume.
4. Zero-thickness cards as clothing details.
5. Face made of bumps (eye spheres, ball nose) instead of painted on a clean surface.
6. Helmet hair (one ellipsoid).
7. Limbs that don't taper.
8. Flat colours, no baked light.
9. 30+ tiny parts drowning the primary forms.

The environment kit from the same code was fine: scripted modeling works for props and sets.

## 2. Scripted sculpt ("track S", `art-src/tennis_brothers/sculpt_route/`)

SDF clay blockout → voxel remesh stages (H/40 → H/250) → shell clothes (Solidify + Bevel) →
QuadriFlow game mesh → 1024 baked albedo + painted face (`s1_blockout.py` … `s4_game.py`,
`rp_build.py`, `rp4_game.py`, `rp5_lookdev.py`; ~2.6k lines). Art tests `trackS_redpanda_*.png`.
Result: **4/10**; reviewer estimated a ceiling of ~6/10 and weeks for 8 animals. Lessons:

- Headless bpy has no real sculpt brushes; numpy "brushes" and SDF blends over-blend into blobs.
- Likeness to a specific drawing is the hard part, and scripted sculpting has no way to see it.
- Its useful leftovers: the painted-face idea (face as texture, expressions as a sprite sheet), the
  6–10k tri budget, the 1024/2048 albedo with baked light, the separate racket.

## 3. Asset packs (researched, not used for the heroes)

KayKit (CC0) and Quaternius (license changed to QAL v1.0 on 2026-08-28: no redistribution as
assets, even modified) are good rig/animation donors and environment sources, but re-outfitting a
pack character never matches an owner's specific design. See `docs/research/2026-12-07-assets-tools.md`.

## 4. Other image-to-3D models on a Mac

| Model | Why not (2026-12) |
|---|---|
| Hunyuan3D-2.1 | 29 GB, PBR texture stage heavy on MPS and leans realistic |
| Hunyuan's own paint stage | Weak for painted faces; needs the custom rasterizer; we project the drawing instead |
| TRELLIS / TRELLIS.2 (MIT) | CUDA only, ≥ 24 GB NVIDIA: cloud GPU route if the Tencent license territory is a problem |
| Stable Fast 3D | Experimental MPS, wants ≥ 32 GB, lumpy |
| TripoSR | Blobby: the rejected look |
| Meshy / Rodin / Scenario (hosted) | Best stylized results, commercial terms; needs login and credits |
