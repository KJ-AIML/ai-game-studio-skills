#!/usr/bin/env bash
# Run every check: boundary checker + Godot unit tests (headless).
#   tools/test.sh            all tests
#   tools/test.sh swing      only files whose path contains "swing"
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="${GODOT:-godot}"
python3 "$ROOT/tools/check_boundaries.py" || exit 1
"$GODOT" --headless --path "$ROOT/app" --import >/dev/null 2>&1   # register new class_names
LOG="$(mktemp)"
"$GODOT" --headless --path "$ROOT/app" -s res://tests/run_tests.gd -- "${1:-}" >"$LOG" 2>&1
CODE=$?
grep -vE '^Godot Engine v' "$LOG"
if grep -qE 'SCRIPT ERROR|Parse Error|Compile Error' "$LOG"; then
  echo "FAIL: script errors found (see above)"; CODE=1
fi
rm -f "$LOG"
exit $CODE
