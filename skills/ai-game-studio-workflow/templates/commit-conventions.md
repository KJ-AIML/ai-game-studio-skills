# Commit conventions for a multi-agent tree

The coordinator commits; agents never do. One area per commit.

## Subject format

`<type>(<scope>): <summary>` (imperative, ≤ ~90 chars). Scope = area, not file.

| Type | Use | PolyDock example |
| --- | --- | --- |
| `feat` | new capability | `feat(core): add LAN discovery, ENet session and binary protocol v1` |
| `fix` | bug fix; cite QA/review IDs | `fix(tennis_brothers): QA1-05/06/07 — IK run cycles, scale-aware run rate, layered legs` |
| `perf` | measured speedup; include numbers | `fix(tennis_brothers): QA2-05 …; QA2-06 preload match + models during mode select (kick-off 316 -> 45 ms)` |
| `art` | assets, source art, owner references | `art(tennis_brothers): owner concept art incl. main menu and box cover (source of truth)` |
| `docs` | docs, ADRs (`docs(adr)`), design rounds (`docs(design)`) | `docs(adr): 0009 far-side players use mirror controls (owner choice)` |
| `qa` | QA reports + probe scenes | `qa: QA1 re-test (12 fixed, 5 partial, 4 new: QA1-20..23)` |
| `chore` | tooling, generated files, editor reformat | `chore: project.godot reformatted by the Godot editor (no setting changes)` |
| `release` | version bump + changelog, after final tests | `release(tennis_brothers): v0.7.0` |

Scopes (adapt per repo): `sdk`, `core`, `android`/`ios`/`native`, `<game_id>`, `debug`, `docs`,
`design`, `adr`, `research`.

Body: bullet list of behaviour changes with before → after numbers; the tests added. End with the
attribution lines your environment requires.

## Staging procedure (every commit)

```sh
git status --short                                  # what is dirty, by whom
git add -- path/one.gd path/two.tscn 'docs/qa/captures/qa1_*.jpg'   # explicit paths; quote globs
git diff --cached --stat                            # exactly the files you meant?
tools/test.sh                                       # you run it, now, on this tree
git commit -m "fix(core): ..." -m "- detail" -m "Co-Authored-By: ..."
git show --stat HEAD                                # verify what actually went out
```

- **zsh pitfall:** an unmatched glob aborts the whole `git add` (`zsh: no matches found`) and
  nothing new is staged; the next `git commit` then ships only what was staged earlier. Quote globs
  so git expands them (`'docs/*.png'`), or `setopt null_glob` in scripts, or list files. If a bad
  commit went out and is not pushed: `git reset --soft HEAD~1`, restage, recommit.
- Never `git add -A`, `git add .`, or `git commit -a` at the root while agents have WIP.
- Godot-style editors write sidecar files (`*.uid`, `*.import`); commit them with the file they
  belong to, or in a `chore(<area>): add uid files` commit.
- One QA finding set spanning areas becomes several commits pushed in sequence:
  `fix(android)` → `fix(core)` → `fix(debug)` → `docs:` (PolyDock QA2: `7e163ee`, `0824a7c`,
  `76ba01c`, `912d11d`).

## Version bumps

- Fixing a game: bump its manifest patch (`0.6.1 → 0.6.2`) and add a CHANGELOG line in the same
  commit.
- Public SDK/contract change: bump `SDK_VERSION` (minor = additive, major = breaking), update the
  contract doc, check every module's declared SDK range. Separate commit from the core change.
- Release: `release(<game>): vX.Y.Z` after the final green test run, then build the artifact
  (`~/Downloads/<Product>-<Game>-vX.Y.Z.<ext>`).

## Red tests while committing

If `tools/test.sh` is red: list failing files → map to owners. If the failure is in files another
agent is editing right now, wait for it or commit only paths that do not depend on them, and note
it. Never commit a red suite that includes the files you are committing.
