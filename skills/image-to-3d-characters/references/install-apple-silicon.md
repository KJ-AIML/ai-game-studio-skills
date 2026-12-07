# Installing Hunyuan3D-2mv on Apple Silicon (shape only)

Verified state on the PolyDock machine (2026-12-07, M5, 16 GB unified memory):

| Item | Value |
|---|---|
| Location | `~/ai3d/` = `Hunyuan3D-2/` (clone), `.venv/` (1.5 GB), `scripts/`, `work/<id>/` |
| Python | 3.11.15 via `uv venv --python 3.11` |
| torch | 2.15.0, MPS available |
| Repo | `https://github.com/Tencent-Hunyuan/Hunyuan3D-2.git` at `f8db63096c8282cb27354314d896feba5ba6ff8a` (2025-10-28 "Update LICENSE"), `pip install -e` (hy3dgen 2.0.2) |
| Pins | `transformers==4.48.3`, `diffusers==0.32.2`, `huggingface_hub` 0.36.2 (`<1.0`) |
| Extras | rembg 2.0.89 (BiRefNet), onnxruntime, opencv, scipy, trimesh 5.2.2, Pillow |
| Weights | `~/.cache/hy3dgen/tencent/Hunyuan3D-2mv/hunyuan3d-dit-v2-mv/model.fp16.safetensors` 4.93 GB (+ config.yaml) |
| Blender | 5.3 on PATH (`blender -b --factory-startup --python-exit-code 1`) |

## Steps

Run `scripts/install_hunyuan_mac.sh` or by hand:

1. `df -h ~`: you need ≥ 25 GB. The PolyDock disk once dropped to ~13 GB free with 18 GB of
   Hunyuan weights (mv + single-view dit + paint + delight). Only the mv fp16 file is needed here.
2. Clone, checkout the commit, `uv venv --python 3.11`, install torch, **then the pins**, then
   `requirements.txt`, then `pip install -e Hunyuan3D-2`. If requirements upgrade the pins,
   re-install the pins last.
3. Pre-download only `hunyuan3d-dit-v2-mv/{config.yaml,model.fp16.safetensors}` with
   `hf_hub_download(..., local_dir=~/.cache/hy3dgen/tencent/Hunyuan3D-2mv)`. hy3dgen's
   `smart_load_model` looks in `$HY3DGEN_MODELS` (default `~/.cache/hy3dgen`) first and only calls
   `snapshot_download(allow_patterns=[subfolder/*])` when the folder is missing, which would fetch
   the fp32 file too.
4. Load with `variant='fp16', device='mps', dtype=torch.float16` (see `gen_shape_mv.py`).
5. `scripts/check_env.sh` prints versions, MPS, weights present, free disk, Blender, and whether the
   `scenario-blender-*` helper modules are installed.

## Symptoms → cause

| Symptom | Cause / fix |
|---|---|
| ImportError / unexpected kwarg inside hy3dgen or diffusers loaders | transformers/diffusers/hub too new: re-pin 4.48.3 / 0.32.2 / <1.0 |
| A 10+ GB download starts on first run | Weights folder missing → snapshot of the whole subfolder; pre-download fp16 only |
| Swap storms, machine unusable | Two generations at once, or Blender baking alongside on 16 GB: run one at a time |
| `custom_rasterizer` build fails (CUDA headers) | Only needed by Hunyuan's texture stage, which we don't use. CPU-only tweak list in the install script |
| `differentiable_renderer` link error on macOS | Drop `-dynamiclib` from darwin `link_args` (texture stage only) |
| First `crop_views.py` hangs | BiRefNet (~1 GB) downloading to `~/.rembg/models/` |
| Blender script "succeeds" but nothing happened | Missing `--python-exit-code 1`; grep `RESULT` lines, they are the contract |

## Throughput measured (gen_mv.log)

| Character | Load | Generate | Faces | Peak RSS | MPS driver |
|---|---|---|---|---|---|
| red panda | 25 s | 805 s (13:53 wall) | 806,736 | 9.0 GB | 8.5 GB |
| capybara | 25 s | 842 s | 549,266 | 10.1 GB | 8.5 GB |
| otter | 32 s | 821 s | 613,926 | 6.7 GB | 8.5 GB |
| arctic fox | 32 s | 901 s | 525,692 | 7.0 GB | 8.5 GB |

Steps run at 7.5–10.5 s/it (50 steps, octree 384, `num_chunks=20000`). Lower `HY_OCT` to 256 for a
faster preview; keep 384 for delivery.
