# AI Game Studio skills: instructions for agents

If you are an agent working in a project that vendored these skills, or reading this repo:

1. Read `skills/using-ai-game-studio/SKILL.md` first. It tells you which skill to load for the task.
2. Load each matching `skills/<name>/SKILL.md` before acting, and open its `references/`,
   `scripts/` or `templates/` files only when the SKILL.md points you there.
3. Name the skill(s) in every sub-agent brief; sub-agents don't inherit what you loaded.

Editing this repo: one skill per change, keep `name` in front matter equal to the folder name,
keep SKILL.md bodies under ~500 lines (move detail into `references/`), and add a line to
`CHANGELOG.md`. Bump `version` in `.claude-plugin/plugin.json` on every release, or installed
users won't receive the update.
