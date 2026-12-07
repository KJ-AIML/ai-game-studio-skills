# Pipeline stages in detail

Conventions everywhere: metres, Blender Z up, character faces **−Y**, +X = character's left, feet on
z = 0. glTF export (`export_yup=True`) turns that into Godot +Y up, facing +Z. Every Blender script
prints `RESULT ...` lines; grep them, they are the stage contract.

## 1. Crops (`crop_views.py`)

```
python -I crop_views.py turnaround.png work/otter otter front=40,250,330,720 left=330,250,520,720 back=540,250,800,720
```
- Same y0/y1 for all views (guide lines). Crops are upscaled 2× (LANCZOS) before BiRefNet.
- Alpha > 20, `binary_opening(2)` removes thin guide lines; components < 8 % of the largest are
  dropped (labels, palette swatches). For `left` only the largest component is kept.
- Outputs `<prefix>_<view>_rgba.png` (projection source) and `in_<view>.png` (1024², 12 % margin,
  centred: Hunyuan input).

## 2. Conflict fixes

- `erase_regions.py rgba.png in_out.png x0,y0,x1,y1 ...` – zero alpha in rectangles (tail in the
  front view), re-label, rewrite both files.
- `erase_poly.py src.png dst.png in_out.png "x,y x,y ..."` – same with polygons.
- `mask_view.py img.png x0,y0,x1,y1` – ellipse alpha-out (arm over torso in SIDE) before generation.
- `inpaint_body.py proj_left.png proj_leftbody.png x0,y0,x1,y1` – OpenCV Telea inpaint of the arm
  ellipse, alpha kept: a body-only side plate. `bl_project.py`/`bl_selfbake.py` use it when
  `I3D_ARM_X > 0`: weight t = clamp((|x| − (ARM_X − 0.02)) / 0.04) gives arms the normal side plate
  and the torso the arm-free one.

Keep originals (`*_orig.png`) so the erasure is reviewable.

## 3. Shape (`gen_shape_mv.py`)

`Hunyuan3DDiTFlowMatchingPipeline.from_pretrained('tencent/Hunyuan3D-2mv', subfolder='hunyuan3d-dit-v2-mv', variant='fp16', device='mps', dtype=torch.float16)`,
`image={'front':…, 'left':…, 'back':…}` (RGBA), `num_inference_steps=50`, `octree_resolution=384`,
`num_chunks=20000`, `generator=torch.manual_seed(12345)`, then `FloaterRemover`,
`DegenerateFaceRemover`. Env: `HY_STEPS`, `HY_OCT`, `HY_SEED`. Try a second seed only if the
silhouette is wrong; geometry noise is fixed downstream.

## 4. Plates (`prep_proj.py`)

`python -I prep_proj.py proj front=otter_front_rgba.png left=otter_left_rgba.png back=otter_back_rgba.png`
→ `proj_<view>.png` (alpha binarised, components < 5 % dropped, RGB bled outward from a 2 px-eroded
core so bilinear sampling at the silhouette never picks up background) and `proj.json`
(`w,h,x0,x1,y0,y1` alpha bbox per view). Copy `proj_left.png` → inpaint for `proj_leftbody.png`.

## 5. Projection (`bl_project.py`, `dump_uv.py`, `fit_proj.py`)

- Import GLB, apply transforms, scale to `I3D_HEIGHT` (default 1.1), centre x/y, feet on 0,
  optional `I3D_DELETE_BOX`, decimate to 250k faces → object `HIGH`.
- Views: front (0,−1,0), back (0,1,0), left (+X) and right (−X) both from the side plate (mirror).
  Mesh bbox maps linearly to each plate's alpha bbox (orthographic).
- Weight per vertex and view: `clamp(N·d, 0, 1)^3 × visible(d)` (BVH ray from p + n·2 mm toward the
  camera). Shader: Σ w·(alpha + 0.02)·colour / Σ w. Unseen vertices: best facing view at low weight.
  `RESULT unseen_vertex_pct`.
- `dump_uv.py` saves per-view projected UVs; `fit_proj.py` grid-searches scale (±5 %), aspect
  (±3 %), offset (±16 px) per plate maximising silhouette IoU vs the mesh projection, rewrites
  `proj.json`; project again.

## 6. Finish (`bl_finish.py`, needs `scenario-blender-*` scripts on sys.path)

- Emission ← projected colour, so an EMIT bake carries the paint unlit.
- `R.quadriflow(hi, 4950 quads, voxel=0.004, density=[(head_c, head_r, 1.6)])` → ≤ 10k tris after
  triangulation, head denser for the face.
- Face set: faces with centre z in `face_z`, |x| < `face_x`, normal.y < `face_ny`, y < 0; largest
  connected component only.
- Seams from labels: face / head front / head back / arms top+bottom / legs front+back / torso front
  / back / tail halves (planes from `cfg.json`), `cut_to_disks` with three view directions,
  `unwrap(method='BEST')`, retry on folding faces.
- Face island: UV = (x, z) × 2 (front projection, undistorted, upright), scaled to 0.40 of the atlas,
  placed at the bottom-left + 8 px, pinned; `pack_islands(rotate CARDINAL, margin 8/RES, pin LOCKED,
  shape CONCAVE)` packs the rest around it. `face_island.json` gives the rect in UV and in 2048 px
  (y down) – the rig skill's face sheet uses the pixel rect.
- `uv_qa` → islands, coverage, overlap. PolyDock red panda: 24 islands.
- Bake NORMAL + EMIT 2048 high→low. The normal map is kept on disk, **not embedded**: toon shading
  reads albedo + mesh normals, and a baked normal of a noisy AI surface reintroduces lumps.
- Material: Principled, roughness 0.85, albedo only. `bx_audit.deliverable([low], 'game')`. GLB
  export `export_yup, export_apply, export_tangents`. Saves `<id>_finish.blend`.

## 7. Self-bake (`bl_selfbake.py`)

The high→low ray transfer moved painted features by millimetres (eyes drift is very visible on a
chibi face). Re-project the plates straight onto the final low poly: copy the low, SIMPLE subdiv 2
(same shape and UV layout, 16× denser projection weights), same weights as §5 with the BVH of the
low itself, Cycles EMIT bake (4 samples, CPU, margin RES/128 EXTEND) into the existing UVs.
`I3D_FACE_NOOCC=1` + `I3D_CFG` treat the face box as visible from the front even where the
snout occludes it.

## 8. Ink pass (`bl_ink.py`)

Fit an affine map UV → (x, z) over the face-island loops (robust: 6 rounds dropping the worst 20 %),
then for each face-island texel sample the FRONT plate; ink = clamp((0.33 − luma)/0.12) × interior
(alpha eroded 14 px so the silhouette outline is not stamped) × island coverage, blurred 3×3; composite
`min(albedo, drawing)` by ink. Args: `proj_prefix albedo.png out.glb [lum_thr] [edge_px]`.
`RESULT uv->xz fit max err (m)` should be a few mm.

## 9. Review renders (`bl_render.py`, `compose.py`)

EEVEE, 700×800, key/fill/rim suns, 85 mm, views front / 35° / side / back, textured and `clay`.
`compose.py out.png "title" --concept ... --raw_250k ... --final ... --final_clay ...` builds the
comparison sheet (`docs/design/art-tests/i3d_<id>_vs_concept.png` in PolyDock).

## 10. Delivery layout (PolyDock)

```
art-src/tennis_brothers/image_to_3d/
  LICENSE-Hunyuan3D-2.txt  NOTICE-Hunyuan3D-2.txt  scripts/
  <id>/<id>_i3d.glb  <id>_albedo_2048.png  <id>_albedo_1024.png  face_island.json
  <id>/input/  in_*.png  *_rgba.png  proj_*.png  proj.json  cfg.json
  <id>/raw/    <id>_mv_s12345.glb  gen_mv.log  <id>_normal.png  <id>_finish.blend   (git-ignored)
```
The rig skill consumes `<id>_i3d.glb` + `<id>_albedo_2048.png` via `source_glb` / `albedo` in the
animal JSON.
