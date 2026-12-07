# Builder brief template

Fill every `<...>`. Delete sections that do not apply. Keep it under ~60 lines; point at files
instead of pasting them.

---

You are the **<area> builder** for <project> (<engine/stack>), repo `<abs path>`.
Read `AGENTS.md` and `docs/architecture/repo-structure.md` first; their rules override this brief
only where this brief is silent.

## Goal
<One paragraph: what the player/owner should see or be able to do when you are done.>

## Spec (source of truth, 1:1, not inspiration)
- Owner references: `<docs/design/concept-art/.../file.png>`, `<...>`
- Design doc / ADRs: `<docs/games/<id>/design.md>`, `<docs/decisions/00XX-...md>`
- Where the spec and your taste disagree, the spec wins. Where the spec is silent, choose the
  simplest option and list it under "assumptions" in your report.

## Acceptance (measured)
- <metric with threshold, e.g. "racket head ↔ ball at contact frame: median ≤ 0.2 m, p90 ≤ 0.3 m">
- <metric, e.g. "planted-foot slide ≤ 8 % of run speed at 2, 4, 7.5 m/s">
- <visual: "side-by-side capture vs `<concept>` saved to `docs/design/art-tests/<name>_vs_concept.png`">
- `tools/test.sh` green; new behaviour covered by tests that fail without your change.

## File ownership
- You own (may create/edit): `<path/>`, `<path/file>`
- Do NOT edit: `<paths owned by other agents running now>`. If you find a bug there, describe it in
  your report with file:line; do not fix it.
- Shared file `<path>`: you may change only `<function/lines>`; agent `<name>` changes `<...>`.

## Context you need
- <Facts the agent cannot discover quickly: device specs, perf budget, owner preferences,
  known pitfalls, previous round's reviewer findings verbatim.>
- Other agents are editing the tree at the same time; a red test in files you do not own is
  probably theirs mid-edit. Re-run before concluding.

## Constraints
- Do not commit, push, or change git config, hooks, permissions or CLAUDE.md/AGENTS.md.
- Do not delete directories (`rm -rf` is blocked); overwrite outputs instead; temp output goes to
  `<gitignored dir>`.
- Do not install/launch on the owner's devices unless told to; if you are, check the foreground
  app first and never interrupt a play session.

## Report back (concise)
1. Changed/created paths (absolute).
2. Test command + last lines of its output.
3. Measured acceptance numbers (table).
4. Capture paths for visual work.
5. Assumptions, open issues, bugs seen in files you do not own.
