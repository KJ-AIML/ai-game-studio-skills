#!/usr/bin/env bash
# Install the skills into any agent that reads Agent Skills folders (<dir>/<name>/SKILL.md),
# for agents that don't use the Claude Code plugin marketplace.
#
#   scripts/install.sh <skills-dir> [--link]
#
# Examples:
#   scripts/install.sh ~/.claude/skills            # Claude Code, user scope, without the plugin
#   scripts/install.sh ./.claude/skills            # Claude Code, one project only
#   scripts/install.sh ~/.codex/skills             # Codex CLI (check your version's skills folder)
#   scripts/install.sh ./.agents/skills --link     # symlink, so `git pull` here updates them
#
# Existing folders with the same skill name are left alone (never deleted); remove them yourself
# first if you want to replace them.
set -euo pipefail
[ $# -ge 1 ] || { sed -n 2,14p "$0"; exit 1; }
dest="$1"; mode="${2:-}"
case "$mode" in ""|--link) ;; *) echo "unknown option: $mode (only --link)" >&2; exit 1;; esac
src="$(cd "$(dirname "$0")/.." && pwd)/skills"
mkdir -p "$dest"
for d in "$src"/*/; do
  name="$(basename "$d")"
  if [ -e "$dest/$name" ]; then echo "skip   $name (already exists in $dest)"; continue; fi
  if [ "$mode" = "--link" ]; then ln -s "${d%/}" "$dest/$name"; echo "link   $name"
  else cp -R "${d%/}" "$dest/$name"; echo "copy   $name"; fi
done
echo "Done. Start a new agent session; the entry point is 'using-ai-game-studio'."
