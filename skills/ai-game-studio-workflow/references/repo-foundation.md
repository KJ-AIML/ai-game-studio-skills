# Repo foundation (milestone M-1)

Do this before the first gameplay feature. It costs about an hour and is what lets five agents
edit one repo at once without breaking each other.

## 1. Docs tree

```text
docs/
├── README.md                 index
├── product/                  vision, audience, platform constraints (corrected after kickoff review)
├── architecture/             repo-structure.md, protocol/contract docs (e.g. cartridge-contract.md)
├── decisions/                ADRs, README.md index table (number, title, status)
├── guides/                   dev-setup.md, device-testing.md (adb, vendor quirks, install steps)
├── milestones/README.md      table: id, name, goal, status + DoD per milestone with evidence column
├── design/
│   ├── concept-art/<date>-<topic>/   OWNER REFERENCES (source of truth, commit immediately)
│   ├── art-tests/                    side-by-side captures vs concept, per round
│   └── <ui-concepts>/                HTML/PNG UI explorations with a README log of rounds
├── games/<id>/               per-game design doc (GDD), plans, specs
├── research/                 research-agent outputs (tools, techniques, licenses)
├── qa/                       QA reports + captures/
└── retrospective/            end-of-phase narrative + lessons
```

Docs language: the owner's language with English technical terms (PolyDock: Thai). Skills and
code comments may stay in English.

## 2. AGENTS.md (and CLAUDE.md importing it)

`CLAUDE.md` contains only `@AGENTS.md` so every agent tool reads the same rules. Contents, in this
order (template: `../templates/AGENTS.md.template`):

1. "Read `docs/architecture/repo-structure.md` before changing code."
2. Boundary table: folder → may reference → must not reference. Name the enforcing script.
3. Naming rules that prevent collisions (PolyDock: cartridges must not declare `class_name`; core
   classes `Core*`, SDK classes `PD*`).
4. Scope of a change: one area per change; version-bump rules (SDK semver + contract doc; game
   patch + CHANGELOG); ADR for architecture decisions.
5. Stack and versions.
6. Domain invariants agents must not "simplify" away (PolyDock motion rule: never
   double-integrate the accelerometer; classify swings from peak gyro, aim from hit timing).

## 3. Area boundaries and the checker

Pick areas so that the most frequent future change (add a game, fix a game, improve the
platform) touches exactly one folder. PolyDock:

| Area | Folder | May use |
| --- | --- | --- |
| SDK (contract) | `app/sdk/` | itself only |
| Core (platform) | `app/core/` | sdk, addons; never a specific game (except the loader, which reads manifests dynamically) |
| Game | `app/cartridges/<id>/` | sdk + its own folder |
| Native plugin | `android-plugin/` | built to an AAR under addons |
| Debug/tools | `app/debug/` | anything (probe and QA scenes live here) |

Single project with folder isolation beat one project per game (ADR 0004): runtime-loaded packs
ignore per-game project settings, and copying the SDK into every project drifts. Folders are
already namespaced, so splitting later is a filter, not a move.

The checker (`scripts/check_boundaries.py` in this skill, configurable) scans source files for
path references and forbidden identifiers per area, validates each module's manifest (id = folder,
semver, entry exists), and exits 1 with `file:line: reason`. Wire it:

```sh
mkdir -p .githooks
printf '#!/usr/bin/env bash\nexec python3 "$(git rev-parse --show-toplevel)/tools/check_boundaries.py"\n' > .githooks/pre-commit
chmod +x .githooks/pre-commit
git config core.hooksPath .githooks
```

## 4. One test command

`tools/test.sh [filter]` must: run the boundary checker; import/compile the project; run unit
tests headless; **fail if the log contains script/parse/compile errors** even when the runner exits
0. PolyDock's runner (`app/tests/run_tests.gd`) is ~125 lines, no addon: discovers `test_*.gd`
under `res://tests` and `res://cartridges/*/tests`, injects an asserter (`ok`, `eq`, `near`,
`vec_near`), supports `await`, prints `PASS: N tests`. Test counts grew 41 (M0) → 192 (QA1) → 229
(re-test) → 244 (v0.7.0).

Equivalents elsewhere: Unity `-batchmode -runTests`, Unreal `-ExecCmds="Automation RunTests"`,
web `vitest run`, native `gradle test`/`xcodebuild test`. Keep one wrapper script regardless.

## 5. Scaffold for the repeated unit

`tools/new_cartridge.sh <id> "<Name>"`: validates snake_case id, refuses to overwrite, copies
`templates/cartridge/` with placeholder substitution (`__ID__`, `__NAME__`, `__DATE__`), creates
`docs/games/<id>/design.md`. New modules start compliant with the checker.

## 6. Toolchain smoke on real devices

Checklist before features:

- [ ] Engine + export templates installed and checksum-verified.
- [ ] Native build chain versions pinned in `docs/guides/dev-setup.md` (PolyDock: OpenJDK 17;
      Godot 4.7 template = AGP 8.6.1, Kotlin 2.1.21, Gradle 8.11.1, compileSdk 36).
- [ ] Headless export works from the CLI (agents cannot click editor dialogs). Workaround any
      step that hangs headless and document it.
- [ ] Debug signing configured; secrets and build outputs gitignored (`*.apk`, `*.keystore`,
      `build/`).
- [ ] Smoke build installed and launched on **every** target device; vendor quirks written in
      `docs/guides/device-testing.md` (Xiaomi needs "Install via USB"; Honor installs directly).
- [ ] Device capability probe recorded (PolyDock: `dumpsys sensorservice` shows
      game_rotation_vector, gyroscope, linear_acceleration on each phone).
- [ ] A debug boot menu exists so debug scenes can be launched on devices with no CLI args
      (Android: `static var extra_args` on debug scenes + boot buttons).

## 7. First vertical slice (M0)

The smallest end-to-end loop that exercises every risky layer (input device → network → host →
feedback). PolyDock's gyro sandbox: phone streams 100 Hz sensors, tablet renders a 3D racket,
live graphs, swing log, test haptic. DoD is numeric (≥ 90 Hz, loss < 2 %, forehand/backhand
≥ 9/10). Get the owner's hands on it before starting the game.
