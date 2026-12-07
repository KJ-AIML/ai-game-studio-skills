#!/bin/zsh
# Local Hunyuan3D-2mv (shape only) on Apple Silicon. Tested 2026-12-07 on an M5 / 16 GB, macOS, Python 3.11.15,
# torch 2.15.0 (MPS), Hunyuan3D-2 commit f8db63096c8282cb27354314d896feba5ba6ff8a.
# Needs ~25 GB free: venv ~1.5 GB, 2mv fp16 weights 4.9 GB, BiRefNet ~1 GB, scratch; +13 GB if you also
# pull the single-view dit + texture/delight models (not needed: we project the owner's drawings instead).
# Read LICENSE first: Tencent Hunyuan 3D 2.0 Community License (not EU/UK/KR; >1M MAU needs a Tencent license).
set -e
ROOT=${AI3D_ROOT:-$HOME/ai3d}; mkdir -p $ROOT/scripts $ROOT/work; cd $ROOT
df -h $HOME | tail -1
command -v uv >/dev/null || { echo "install uv first (brew install uv)"; exit 1; }
[[ -d Hunyuan3D-2 ]] || git clone https://github.com/Tencent-Hunyuan/Hunyuan3D-2.git
git -C Hunyuan3D-2 checkout f8db63096c8282cb27354314d896feba5ba6ff8a
uv venv --python 3.11 .venv && source .venv/bin/activate
uv pip install torch torchvision                       # MPS build on macOS arm64
# Pins: newer transformers/diffusers/hub break hy3dgen's loaders (import errors / removed kwargs).
uv pip install "transformers==4.48.3" "diffusers==0.32.2" "huggingface_hub<1.0"
uv pip install -r Hunyuan3D-2/requirements.txt
uv pip install -e Hunyuan3D-2
uv pip install "rembg[cpu]" opencv-python scipy pillow trimesh
# fp16 shape weights ONLY (hy3dgen otherwise fetches the fp32 ckpt too). Lands in ~/.cache/hy3dgen.
python - <<'PY'
import os
from huggingface_hub import hf_hub_download
dst = os.path.expanduser('~/.cache/hy3dgen')
for f in ('hunyuan3d-dit-v2-mv/config.yaml', 'hunyuan3d-dit-v2-mv/model.fp16.safetensors'):
    p = hf_hub_download('tencent/Hunyuan3D-2mv', f, local_dir=os.path.join(dst, 'tencent/Hunyuan3D-2mv'))
    print('done', p)
PY
cat <<'TXT'
Optional (only for Hunyuan's own texture stage, which this pipeline does NOT use):
  custom_rasterizer has no macOS/CPU build. Tweaks that made it compile:
  - rasterizer.h: wrap '#include <ATen/cuda/CUDAContext.h>' in '#ifndef CPU_ONLY', else '#define __host__' / '#define __device__'
  - add rasterizer_cpu_stub.cpp defining rasterize_image_gpu() that TORCH_CHECK(false)s
  - setup_cpu.py: CppExtension(rasterizer.cpp, grid_neighbor.cpp, stub) with -DCPU_ONLY -std=c++20 -Wno-c++11-narrowing
  - differentiable_renderer/setup.py (darwin): drop '-dynamiclib' from link_args
TXT
echo INSTALL_DONE
