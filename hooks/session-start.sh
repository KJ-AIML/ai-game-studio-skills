#!/usr/bin/env bash
# Injects the AI Game Studio bootstrap into the session (stdout of a SessionStart hook becomes context).
# Runs on startup, resume, /clear and after compaction so the routing rule survives long sessions.
set -euo pipefail
root="${CLAUDE_PLUGIN_ROOT:-$(cd "$(dirname "$0")/.." && pwd)}"
skill="$root/skills/using-ai-game-studio/SKILL.md"
[ -f "$skill" ] || exit 0
echo "<ai-game-studio-bootstrap>"
echo "The AI Game Studio skills are installed (plugin prefix: ai-game-studio:). Follow this bootstrap:"
echo
# Body only: drop the YAML front matter.
awk 'BEGIN{fm=0} /^---$/ && fm<2 {fm++; next} fm>=2' "$skill"
echo "</ai-game-studio-bootstrap>"
