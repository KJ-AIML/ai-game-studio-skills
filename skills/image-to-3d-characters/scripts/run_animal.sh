#!/bin/zsh
# run_animal.sh <workdir> <id> <height_m>
# Shape GLB -> projected concept albedo -> QuadriFlow low poly + UVs -> self-bake -> ink pass -> review renders.
# Preconditions in <workdir>: <id>_mv_s12345.glb (gen_shape_mv.py), proj_front/left/back.png + proj.json
# (prep_proj.py proj front=... left=... back=...), cfg.json (copy cfg.example.json and edit), optional
# proj_leftbody.png (inpaint_body.py, side view with the arm painted out).
# Env: AI3D_VENV (default ~/ai3d/.venv), BLENDER (default blender), I3D_SCRIPTS (default this dir).
# Generalised from PolyDock art-src/tennis_brothers/image_to_3d/scripts/run_animal.sh.
set -e
D=${1:a}; ID=$2; H=${3:-1.1}
S=${I3D_SCRIPTS:-${0:A:h}}
source ${AI3D_VENV:-$HOME/ai3d/.venv}/bin/activate
cd $D
export I3D_HEIGHT=$H I3D_ID=$ID I3D_CFG=$D/cfg.json I3D_FACE_NOOCC=1
# arm-free side view only applies when proj_leftbody.png exists; arm_x comes from cfg.json
if [[ -f proj_leftbody.png && -z $I3D_ARM_X ]]; then
  export I3D_ARM_X=$(python -I -c "import json;print(json.load(open('cfg.json')).get('arm_x',0))")
fi
BL="${BLENDER:-blender} -b --factory-startup --python-exit-code 1"
GLB=${I3D_SHAPE:-${ID}_mv_s12345.glb}
echo "== project (pass 1)";  ${=BL} -P $S/bl_project.py -- $GLB proj ${ID}_proj.blend 2>&1 | grep RESULT
${=BL} ${ID}_proj.blend -P $S/dump_uv.py -- $D 2>&1 | grep -i error || true
echo "== fit drawing bboxes to the mesh silhouette (IoU search)"; python -I $S/fit_proj.py $D
echo "== project (pass 2)";  ${=BL} -P $S/bl_project.py -- $GLB proj ${ID}_proj.blend 2>&1 | grep RESULT
echo "== finish";  ${=BL} ${ID}_proj.blend -P $S/bl_finish.py -- finish ${ID}_i3d.glb 2>&1 | grep -E "RESULT|Error|Traceback" | cut -c1-400
echo "== self-bake"; ${=BL} finish/${ID}_finish.blend -P $S/bl_selfbake.py -- $D/proj $D/finish/${ID}_albedo.png $D/${ID}_i3d.glb 2>&1 | grep -E "RESULT|Error|Traceback"
echo "== ink";   ${=BL} finish/${ID}_finish.blend -P $S/bl_ink.py -- $D/proj $D/finish/${ID}_albedo.png $D/${ID}_i3d.glb 2>&1 | grep -E "RESULT|Error|Traceback"
echo "== renders"
for m in "" clay; do ${=BL} -P $S/bl_render.py -- ${ID}_i3d.glb r_low${m:+_$m} $m 2>&1 | grep -E "RESULT"; done
${=BL} -P $S/bl_render.py -- ${ID}_proj.blend r_proj 2>&1 | grep RESULT
python -I $S/compose.py i3d_${ID}_vs_concept.png "$ID: concept vs Hunyuan3D-2mv + projected concept" \
  --concept in_front.png in_left.png in_back.png --raw_250k r_proj_front.png r_proj_side.png r_proj_back.png r_proj_34.png \
  --final r_low_front.png r_low_side.png r_low_back.png r_low_34.png --final_clay r_low_clay_front.png r_low_clay_side.png r_low_clay_back.png r_low_clay_34.png
echo RUN_DONE
