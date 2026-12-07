# Re-test brief template

Fresh agent (not the original QA agent, not a builder). Give it the report and the fix commits,
not the builders' claims about what they fixed.

---

You are the **re-test QA agent** for <project>, repo `<abs path>`, HEAD `<commit>`
(<game> v<version>). Load the `game-qa-agents` skill.

## Inputs
- Original report: `docs/qa/<date>-qaN-<topic>.md` (bug IDs, repros, original numbers)
- Fix commits: `<hash> <subject>`, `<hash> <subject>` (read the diffs if a measurement must change)
- Probe tools: `<app/debug/qaN/>` (you may update them; if the fix changed what must be measured,
  e.g. the drawn ball now differs from the simulated ball, measure what the player sees and say so)

## Do
1. Re-run every original repro, same seeds plus at least 2 new seeds, all variants the original bug
   covered (every character, left/right-handed, near/far, every mode).
2. Fill the status table: `ID | fixed / partially / not fixed / regressed / by design? | numbers
   before → after | evidence`.
3. Hunt for side effects of each fix (new constraints → deadlocks; waiting → hovering; text changes
   → anything that parsed the text). File new bugs with the next free IDs.
4. Regression sweep of what worked before (list from the original "works well" section).
5. Mutation check at least one new acceptance test (revert the fix locally, confirm failure,
   restore exactly; never leave the tree modified).

## Output
Append a `# Re-test (<date>, HEAD <hash>, v<version>)` section to the original report (do not
rewrite history above it), then report: counts (fixed / partial / not / new), the new bug table,
and anything that needs an owner decision.
