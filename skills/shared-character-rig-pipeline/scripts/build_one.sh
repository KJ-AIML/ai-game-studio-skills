#!/bin/zsh
# build_one.sh <animal.json> [--guess|--placement-only|--no-export|--no-sheets]
# Face sheet (system python3 + Pillow) then the headless Blender build. Env:
#   CHAR_REPO      root the JSON's source_glb / albedo paths are relative to (default: cwd)
#   CHAR_OUT_DIR   game folder for <id>.glb (default: $CHAR_REPO/app/cartridges/tennis_brothers/art/characters)
#   CHAR_WORK_DIR  sheets, reports, <id>_rig.blend, <id>_face.png (default: ./out)
#   BLENDER        blender binary (5.3 tested)
set -e
S=${0:A:h}; SPEC=${1:a}; shift
export CHAR_REPO=${CHAR_REPO:-$PWD} CHAR_WORK_DIR=${CHAR_WORK_DIR:-$PWD/out}
mkdir -p $CHAR_WORK_DIR
ID=$(python3 -c "import json,sys;print(json.load(open(sys.argv[1]))['id'])" $SPEC)
if [[ " $* " != *" --guess "* && " $* " != *" --placement-only "* ]]; then
  python3 $S/make_face_sheet.py $SPEC $CHAR_WORK_DIR/${ID}_face.png
fi
${BLENDER:-blender} -b --factory-startup --python-exit-code 1 -P $S/build_character.py -- $SPEC "$@" 2>&1 \
  | grep -E "^\[build|GUESS|BUILD_RESULT|Error|Traceback" | cut -c1-600
[[ -f $CHAR_WORK_DIR/${ID}_report.json ]] && python3 $S/check_rig_report.py $CHAR_WORK_DIR/${ID}_report.json || true
