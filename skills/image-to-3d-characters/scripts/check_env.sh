#!/bin/zsh
# Sanity check before a generation run: versions, MPS, weights, disk, memory.
source ${AI3D_VENV:-$HOME/ai3d/.venv}/bin/activate
python -I - <<'PY'
import sys, torch, transformers, diffusers, huggingface_hub, os, shutil
print('python', sys.version.split()[0], 'torch', torch.__version__, 'mps', torch.backends.mps.is_available())
ok = transformers.__version__ == '4.48.3' and diffusers.__version__ == '0.32.2' and int(huggingface_hub.__version__.split('.')[0]) < 1
print('transformers', transformers.__version__, 'diffusers', diffusers.__version__, 'hub', huggingface_hub.__version__, 'PINS_OK' if ok else 'PINS_WRONG')
w = os.path.expanduser('~/.cache/hy3dgen/tencent/Hunyuan3D-2mv/hunyuan3d-dit-v2-mv/model.fp16.safetensors')
print('weights', 'OK' if os.path.exists(w) else 'MISSING', w)
print('free GB', round(shutil.disk_usage(os.path.expanduser('~')).free / 1e9, 1), '(need >= 10 for a run + outputs)')
import hy3dgen.shapegen; print('hy3dgen import OK')
PY
command -v ${BLENDER:-blender} >/dev/null && ${BLENDER:-blender} --version | head -1 || echo "blender NOT on PATH"
for s in scenario-blender-retopology scenario-blender-uv-baking scenario-blender-expert; do
  [[ -d "${STUDIO_COMPANION_SKILLS:-$HOME/.claude/skills}/$s/scripts" ]] && echo "skill $s OK" || echo "skill $s MISSING (bl_finish.py imports bx_retopo / bx_uvbake / bx_audit from it)"
done
