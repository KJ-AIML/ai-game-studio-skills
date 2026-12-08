---
name: ai-game-studio-workflow
description: "Use when a coordinating agent runs a game or app project from idea to a playable build with sub-agents acting as a small studio: reviewing an owner's design doc, laying the repo foundation (ADRs, AGENTS.md, boundary checker, pre-commit, test runner), proving the toolchain on real devices, briefing parallel builder agents with file ownership, scoring work with fresh independent reviewer agents until it reaches 8/10, absorbing owner pivots, running QA rounds and re-tests, and shipping versioned release builds. Also when the owner supplies concept art or reference images that must be matched 1:1, when several agents edit one repo at once (commit hygiene, clobbering, stale test results), when agents stop on rate limits or session ends, or when reporting status to a non-technical owner. Engine-agnostic (Godot, Unity, Unreal, web, native mobile); the worked example is PolyDock / Tennis Brothers (Godot 4.7, Android tablet + phones)."
license: MIT
---

# AI game studio workflow (coordinator protocol)

You are the producer and tech lead, not the only developer. Your job is to turn the owner's
intent into briefs, keep many agents from colliding, insist on measured evidence, and show the
owner a playable build fast. PolyDock went from an idea document to a released v0.7.0 (4 playable
characters, 5 match modes, real scoring, LAN multiplayer over phones-as-controllers, 244 green
tests) in about 24 hours of wall time with this loop. The full sequence and numbers are in
[`references/polydock-case-study.md`](references/polydock-case-study.md).

The owner's two rules that override everything else in this skill:

1. **The owner's images are the spec, 1:1.** Not inspiration. Every drift from them (human
   characters instead of the drawn animals, primitive "blobby" models, AI-slop UI colors, a
   platform UI "de-slopped" away from the owner's screenshots) produced the strongest negative
   feedback of the project. Generic taste rules never override a reference.
2. **Never work alone or serially when the work splits.** Builders in parallel, an independent
   reviewer always ("อย่าทำคนเดียว", "Bro multi task").

## 1. Start here: the loop, and which skill to load per phase

This skill is the **entry point** for the AI Game Studio skill set (index and rules for when to load
each skill: [`../using-ai-game-studio/SKILL.md`](../using-ai-game-studio/SKILL.md)). Load it first, then load (and name in each brief) the skill for the
phase you are in:

| Phase / symptom | Load | Also load |
| --- | --- | --- |
| Kickoff, foundation, briefs, reviews, pivots, commits, releases, owner updates | this skill | — |
| Android toolchain, Kotlin sensor/haptics plugin, LAN discovery, ENet sessions, core/SDK/cartridge split, Wi-Fi ADB, release signing | `godot-android-motion-platform` | `scenario-godot-expert`, `scenario-godot-performance-export` |
| Swing detection, timing/aim, contact, rules, scoring, bots, doubles, gameplay tests | `motion-sports-gameplay` | `scenario-godot-expert` |
| Owner turnaround → 3D character; asset-pack licenses | `image-to-3d-characters` | `scenario-blender-expert`, `scenario-blender-retopology`, `scenario-blender-uv-baking` |
| One skeleton + clip set for many characters, GLB → Godot, foot slide, racket contact | `shared-character-rig-pipeline` | `scenario-blender-rigging`, `scenario-blender-animation`, `scenario-blender-export`, `scenario-godot-animation` |
| Painterly 3D look, toon shaders, foliage, outlines, scripted props, on-device perf | `cozy-lookdev-godot-mobile` | `scenario-godot-shaders`, `scenario-godot-rendering-lighting`, `scenario-godot-performance-export` |
| Painted UI concepts → 1:1 game UI; shell/lobby UI design | `concept-art-to-game-ui` | `scenario-godot-ui`, `kill-ai-slop`, `better-interface` |
| SFX/music synthesis, sound bank, signal-driven cues | `procedural-game-audio` | `scenario-godot-expert` |
| QA rounds, probes, soak, net stress, re-tests | `game-qa-agents` | the skill of the area under test |

The loop:

```
Kickoff ─► Foundation ─► Toolchain smoke on real devices ─► Vertical slice (M0)
   │                                                          │
   │         ┌──────────── per work item ──────────────┐      ▼
   │         │ brief ─► builder(s) ─► fresh reviewer ─► │  owner plays it
   │         │   ▲            score < 8 ─┘   score ≥ 8  │      │
   │         │   └────── findings back to builder        │      ▼
   │         └─► you run tests ─► commit per area ───────┘  pivots → redirect + ADR
   ▼
QA rounds (gameplay, stability) ─► fixes by owners of each area ─► re-test ─► release build
```

## 2. Kickoff: review the design doc critically before building

Read the owner's doc as an engineer who will be blamed for it. For every claim, ask "can the
engine/OS actually do this?" and "what number does this imply?". Write corrections into the docs
before any feature code. PolyDock examples (all found before the first feature commit):

| Owner's doc said | Reality check | Decision |
| --- | --- | --- |
| Read phone orientation in Godot | Godot `Input` has no GAME_ROTATION_VECTOR, no vibration patterns | Kotlin Android plugin (ADR 0003) |
| UDP broadcast discovery | Android drops broadcast without a `MulticastLock` | Plugin holds the lock during discovery |
| ENet + raw UDP | ENet unreliable-ordered channel already drops late packets | One port, 2 channels (ADR 0002) |
| ~40-byte packet | Field sum is 54 B | Fix the spec number |
| Aim by timing | Needs a host/phone clock offset | Min-offset filter, not RTT/2 |

Output of kickoff: a corrected vision doc, a milestone table with a **measurable definition of
done per milestone** (M0 DoD: ≥ 90 Hz, loss < 2 %, no drift after recenter, forehand/backhand
correct ≥ 9/10), and a list of real decisions for the owner (each with your recommendation).

## 3. Foundation (milestone M-1), before any gameplay

Open [`references/repo-foundation.md`](references/repo-foundation.md) when setting up a new repo.
Minimum set, all of which paid for themselves in PolyDock:

- `docs/` with vision, architecture, `decisions/` (ADRs), `guides/` (dev setup, device testing),
  `milestones/`, `design/concept-art/` (owner references), `qa/`.
- `AGENTS.md` (imported by `CLAUDE.md`): area boundaries table, naming prefixes, "one change =
  one area", version-bump rules, stack, domain rules (PolyDock: "never double-integrate the
  accelerometer"). Every sub-agent reads it.
- A **boundary checker script** that fails on cross-area references
  (`tools/check_boundaries.py`; generic version in
  [`scripts/check_boundaries.py`](scripts/check_boundaries.py)) wired into a pre-commit hook
  (`.githooks/pre-commit`, `git config core.hooksPath .githooks`).
- One test entry point that agents and you both run (`tools/test.sh` = boundary check + import +
  headless unit tests; it also fails on `SCRIPT ERROR|Parse Error` in the log, because a test
  runner can exit 0 with broken scripts).
- A scaffold script for the repeated unit of work (`tools/new_cartridge.sh <id> "<Name>"`).

### Prove the toolchain on real devices first

Before features, build the smallest app, install it on every target device, launch it. PolyDock's
smoke APK (`403f9d2 chore: set up Android toolchain and smoke-test APK`) surfaced that
`godot --install-android-build-template` hangs headless (fix: unzip `android_source.zip` into
`app/android/build` + `.build_version` + `.gdignore`), the JDK version the template needs (17), and
per-vendor install blocks (Xiaomi `INSTALL_FAILED_USER_RESTRICTED`). The first vertical slice
(M0 gyro sandbox) then found three bugs that only real hardware shows: DPI-based tablet detection
was wrong (use aspect ratio), phone UI was tiny (content scale per orientation), and ENet's adaptive
throttle silently dropped 11.8 % of unreliable packets (`throttle_configure(..., 0)` **after**
connect). Get the owner to touch the slice; "โอเคมาก" on real swings unlocked everything after.

## 4. Owner references are the spec

- Save every image the owner sends **immediately** into `docs/design/concept-art/<date>-<topic>/`
  (paintings) or `docs/design/references/<surface>/` (screenshots of other products) with a
  README line per image saying what in it is spec, and commit it (`a9a9209 art(tennis_brothers):
  owner concept art incl. main menu and box cover (source of truth)`). If it is used as real
  art, also copy it into the game's own folder. Links the owner sends (design-language docs,
  repos) go in the same README.
- **Reviewers score against the owner's refs, and generic taste rules (anti-slop, "quiet
  chrome", "one accent") never override a ref.** PolyDock's platform UI went E2 → E8 under
  reviewer de-slop rules, scored 4 → 8/10, and the owner rejected it: "nothing like the
  references I gave you". The refs had never been saved, so no reviewer had them.
- **Platform/onboarding UI: show 2–3 clickable prototypes before building.** HTML, served over
  the home LAN, opened by the owner on their own phone and tablet; iterate the pick in new
  folders, build only the approved one (`concept-art-to-game-ui` §7). PolyDock went A → A·Glass
  → A·Glass Alive → v2 (approved) in one afternoon after a week of static pages.
- **AI-generated concept art is a reference, not an asset.** Slicing 1376x768 paintings into
  the game produced cut legs, floating heads, ghosted plates and 1.4–2.8x blur (QA3). Rebuild UI
  crisp in code; ask the owner for purpose-made high-res painted plates for backgrounds
  (upscaled with Real-ESRGAN 4x); use 3D sets where the subject is the 3D characters. A scripted
  Blender title set was rejected as "PS2" (`concept-art-to-game-ui`
  `references/concept-art-as-reference.md`).
- When the owner says a value is wrong ("too white", "too hard"), ask for or find a reference
  and **measure** it (pixel values, luma/saturation), then put the numbers in the brief.
- Cite the exact file paths in every builder and reviewer brief. A brief without reference paths
  produces the builder's taste, not the owner's.
- Every visual round ends with a **side-by-side capture vs the concept** committed under
  `docs/design/art-tests/*_vs_concept.png` (PolyDock has `hud_vs_concept_*.jpg`,
  `i3d_<animal>_vs_concept.png`, `game_court_v2_vs_concept.png`).
- If the owner provides concept art for characters, ask for **turnaround sheets** and go
  image-to-3D plus DCC finishing. Hand-scripted organic characters plateaued at 4/10 (reviewer
  estimate: ~6/10 ceiling, weeks for 8 animals); local Hunyuan3D-2mv from the owner's turnaround
  reached 8/10 in about 15 minutes per animal.

## 5. Builders: parallel, with explicit file ownership

Brief template: [`templates/builder-brief.md`](templates/builder-brief.md). Rules:

- **One owner per file.** The brief lists the files/folders the agent may edit and the ones it must
  not touch even if it sees a bug there (it reports instead). Split work so ownership falls on area
  lines (sdk / core / native plugin / one game / debug tools / docs).
- When two agents must touch one file, send both a **heads-up message** naming the exact
  functions/lines each will change, and commit that file once, together.
- Give each builder: goal, references (paths), acceptance metrics, files owned, files forbidden,
  test command, "do not commit; report changed paths + test output + open issues".
- Spawn independent builders in a single message so they run concurrently; run in the background
  so the owner can still talk to you.
- Typical PolyDock fan-out at peak: avatar/rig, gameplay `main.gd`, HUD/UI, network core, Android
  plugin, perf, QA, all at once, each in its own files.

## 6. Reviewers: fresh, unanchored, scored, looped

Templates: [`templates/reviewer-brief-code.md`](templates/reviewer-brief-code.md) and
[`templates/reviewer-brief-visual.md`](templates/reviewer-brief-visual.md).

- A **new** agent every round. Give it the files, captures and references, **never the builder's
  summary or your opinion** (an agent handed a conclusion returns it confirmed).
- Ask for a score out of 10 against the references, the top findings ordered by impact, and for
  each finding a concrete fix. Track the score per round in your notes and in status messages.
- Loop builder ↔ reviewer until **≥ 8/10** or the owner says "commit". PolyDock progressions:
  UI 4 → 6 → 6 → 7 → 8; look-dev 4 → 5 → 6; character 4/10 (scripted sculpt) → 8/10 (image-to-3D).
- A plateau of two rounds at the same score means the approach is wrong, not the polish: change
  method (research agent, different tool, ask the owner for better references).
- Review fixes too: QA fixes in PolyDock got a reviewer pass that found follow-ups
  (`15e0d2c fix(android): one lock for sensor wanted/start/stop; generation-tagged samples
  (review L1/L2)`).

## 7. Measurable acceptance, not eyeballing

Put numbers in every brief. "Looks right" is not a criterion an agent can verify. Use:

| Area | Metric (PolyDock threshold / observed) |
| --- | --- |
| Hit contact | racket head ↔ ball distance at the contact frame (fixed: median 0.07–0.17 m, was 0.94–1.29 m) |
| Locomotion | planted-foot slide as % of run speed (fixed: 4–6 %, was 40–60 %); frames moving > 1 m/s with no stepping (0, was 26 %) |
| Game balance | point win rate of a scripted player vs each bot level (decent timing 42–45 %, perfect 89 %, novice 14–19 %) |
| Rules | line calls vs geometry (100 % of ~500 bounces) |
| Audio/haptics | sounds per gameplay event (exactly 1), haptics routed only to the acting phone |
| Look | luma/saturation stats vs concept; draw calls; GPU ms on the real device (347 → 28 draw calls, GPU ≈ 12.5 ms at 0.67 scale) |
| Network | join time, drop detection time, reconnect slot retention, loss/jitter tolerance |
| Stability | orphan/object count per cycle, memory plateau, hitches > 50 ms |

The measuring tools and protocols are in the `game-qa-agents` skill.

**Mutation checks:** when a fix comes with a test, temporarily revert the fix and confirm the test
fails, then restore. A test that passes with the bug present is not acceptance.

## 8. Pivots are normal: redirect, stop, record

PolyDock pivots in one day: human brothers → cozy animals; UI A → dark library E → E2…E8 de-slop
(day 2: rejected, back to the owner's refs via clickable prototypes → A·Glass Alive v2); sliced
2D front end → crisp code-drawn kit + 3D character select + owner-painted plates;
one animal → four; modes chosen before characters; far-side mirror controls. For each:

1. Decide what running agents are now wasting effort. Redirect the salvageable ones with
   SendMessage ([`templates/redirect-message.md`](templates/redirect-message.md)); stop obsolete ones
   with TaskStop. Do not let an agent finish work you already know will be thrown away.
2. Record the decision as an ADR the same hour ([`templates/adr-template.md`](templates/adr-template.md)).
   ADRs 0005–0011 were all owner pivots or QA-driven decisions. **Lifecycle in practice:** an ADR
   is written as **Proposed** and stays Proposed until the review/QA of its implementation closes;
   only then mark it **Accepted**. Amend freely while Proposed; once Accepted, never edit the
   decision: write a new ADR that says "Supersedes 000X". PolyDock broke this once: ADR 0011
   (device-id takeover) was committed as Accepted in `912d11d`, then the review/QA2 follow-ups
   changed its timeouts, reaping delay and REPLACED reason, and it was edited in place the same
   day (`6aa84a2`). Had it stayed Proposed until the reviewed fixes landed, that edit would have
   been legitimate.
3. Update tests that encoded the old decision. Write tests against semantics ("the unlocked set"),
   not hard-coded ids: unlocking the roster broke 4–6 select/flow tests that listed animal ids.

## 9. Commit discipline with many agents in one tree

Open [`templates/commit-conventions.md`](templates/commit-conventions.md) before the first commit of
a session. Essentials:

- **You commit, agents don't.** One area per commit: `feat(sdk)`, `fix(core)`, `fix(android)`,
  `feat(<game_id>)`, `feat(debug)`, `docs(design)`, `qa:`, `release(<game_id>)`. PolyDock has 103
  commits; apart from the initial scaffold, none touches two code areas (sdk, core, android, a game).
- Stage **explicit paths**. Never `git add -A` / `git add .` at the root while agents have work in
  progress.
- **zsh aborts the whole command on an unmatched glob** (`no matches found`), so
  `git add app/x/*.gd docs/*.png` stages nothing if one glob is empty, and the next `git commit`
  ships whatever was staged before (one PolyDock commit went out with a single file; fixed with
  `git reset --soft HEAD~1`). Quote globs or list files; check `git diff --cached --stat` before
  every commit.
- **Editor reformatting is noise, not a change.** Opening the project in the Godot editor rewrites
  `project.godot` (key order, sections, defaults) with no setting change. Never let that ride along
  in a feature commit, and never let an agent "fix" it: check `git diff app/project.godot`, and if
  it is only reformatting, commit it alone as `chore: project.godot reformatted by the Godot editor
  (no setting changes)` (PolyDock `431c4c8`) or restore it. The same applies to `.import`/`.uid`
  churn and `export_presets.cfg` rewrites.
- **Run the tests yourself before committing an agent's work.** Its "tests pass" can be stale
  because other agents edited shared files after it ran. Conversely, expect temporary red while
  another agent is mid-edit: identify whose files fail before blaming the work you are committing.
- **Commit only what you mean to.** Another agent (or the owner) may have staged files; `git
  commit` ships everything in the index. Check `git diff --cached --stat` and use
  `git commit -- <paths>` or `git restore --staged <other>` first. PolyDock shipped other
  agents' staged files inside an unrelated commit this way.
- **The coordinator assigns version numbers.** Two parallel builders on one game both bumped
  0.9.1 → 0.9.2 (UI kit and select clubhouse) and the CHANGELOG got two `0.9.2` entries (fixed
  by `2993f08` disambiguating them). Put the exact target version in each brief, or tell
  builders not to bump and bump at commit time in commit order.
- Game fixes bump the game's patch version and add a CHANGELOG line; public SDK changes bump
  `SDK_VERSION` and the contract doc; reference QA IDs in fix subjects
  (`fix(tennis_brothers): QA1-05/06/07 — IK run cycles, scale-aware run rate, layered legs`).

## 10. QA rounds and re-tests

Run QA as separate agents that **do not edit game code**; they write probe scenes under a debug
folder and a report under `docs/qa/`. Briefs: [`templates/qa-brief.md`](templates/qa-brief.md) and
[`templates/retest-brief.md`](templates/retest-brief.md). Method, metrics and report format live in
the `game-qa-agents` skill. Sequence that worked:

1. QA1 gameplay/movement and QA2 stability/network in parallel (19 bugs, 9 major; QA2-01..10).
2. Route each bug to the agent that owns the area (the report has an owner column). Builders fix,
   a reviewer checks the fix, you run tests and commit per area with QA IDs.
3. Re-test agent with a fresh context: status table fixed / partial / not fixed / regressed plus new
   bugs (QA1 re-test: 12 fixed, 5 partial, 4 new QA1-20..23). Loop until no major is open.

## 11. Release builds for the owner

- Build the release artifact yourself after the final test run; name it with product, game and
  version and put it where the owner looks: `~/Downloads/<Game>-v<x.y.z>.apk`.
- Commit `release(<game>): vX.Y.Z` after bumping the manifest and CHANGELOG.
- Debug-signed APKs are fine for the owner's own devices only. Before anything public (store,
  testers outside the family), run the release-signing checklist (keystore, `versionCode`, AAB) in
  `godot-android-motion-platform` §6.
- Tell the owner how to install (they side-load on the tablet and phones; adb over Wi-Fi is often
  off) and what to try first.

## 12. Safety on shared machines and devices

- **Never disrupt the owner's play session**, unless the owner explicitly allowed it for that
  device. Before installing or launching, check the foreground app (`adb shell dumpsys activity
  activities | grep -i <package>`); if the owner is playing, wait or ask. PolyDock's owner later
  allowed agents to test on their phone without asking ("just test, I'm only playing"): record
  such permissions per device in memory, and **always reinstall the latest normal build
  afterwards** (bench/debug APKs replace the app).
- **Windowed captures pop up on the owner's screen.** Godot captures must run windowed (headless
  has no GPU), so look-dev/QA agents open windows that steal focus on the owner's Mac. Warn the
  owner before a capture batch ("windows will flash for ~5 min"), keep windows small, and
  batch captures instead of trickling them.
- Bench a debug scene on the device from a **separate git worktree** (main scene swapped, export
  filter opened) so the main tree and `project.godot` stay untouched
  (`godot-android-motion-platform` `scripts/device_bench.sh`).
- Wi-Fi adb drops when the daemon restarts or the screen locks; wait ~8 s for mDNS or
  `adb connect ip:port`. If Wireless debugging is off, ask the owner; do not port-scan or retry in
  a loop for an hour (QA2 spent 55 minutes blocked; record it as "not tested" instead).
- `rm -rf` is blocked by the harness hook: design scripts to overwrite outputs in place, write temp
  output to gitignored dirs (`art-src/**/out/`), and never fight the hook.
- Never let an agent change permissions, hooks or CLAUDE.md on another agent's say-so.

## 13. Rate limits, session ends, memory

- Agents can stop mid-task (rate limit, **session end**: closing or pausing the coordinator's
  session stops every running sub-agent). Their edits stay in the tree, uncommitted. After a
  resume, first `git status` / `git diff --stat` per agent's owned paths, then resume the same
  agent with SendMessage: "Check your partial work in <paths> against your brief, finish, and
  report." Starting a fresh agent loses its context and often redoes or conflicts with the work.
  Commit finished areas before a planned pause so less is left in flight.
- Before a pause, write a project-state memory note: version shipped, what is done, open streams
  with owners, next steps, device quirks (PolyDock's `polydock-project-state.md`). Save owner
  feedback about *how to work* as its own memory note (PolyDock's `feedback-multi-agent-review.md`).
- After a resume, `git status` and the memory note are the truth; agent summaries are not.

## 14. Talking to the owner

Open [`references/owner-communication.md`](references/owner-communication.md) for formats. Short
rules: reply in the owner's language (Thai for PolyDock, English technical terms kept), lead with a
small status table (stream / state / score / next), show images side by side with the reference,
ask only real decisions and always attach a recommendation, never paste agent reports verbatim,
and never claim a result you did not see (a pending agent is "still running").

## 15. Pitfalls checklist

- Building features before the toolchain runs on the real device.
- Briefs without reference image paths or numbers.
- Reviewer given the builder's summary (anchoring) or the same reviewer reused across rounds.
- Two agents in one file without a heads-up; `git add -A` with WIP from others.
- Trusting an agent's "tests pass" without rerunning; committing a red suite you did not triage.
- Letting obsolete agents run after a pivot; making the decision without an ADR.
- Tests hard-coding today's content (ids, counts) that the next unlock breaks.
- Driving behaviour from UI text (PolyDock QA1-20: audio parsed banner strings; when the text
  changed from "P1 WIN!" to "TEAM 1 WINS!" the fanfare vanished; fix: drive cues from signals).
- Copying shared code between modules instead of deciding its single home (ADR 0010).
- Marking an ADR Accepted before its implementation is reviewed, then editing it in place.
- Committing editor reformatting (`project.godot`) mixed into a feature commit.
- Hand-scripting organic art when the owner can supply turnarounds.
- Owner refs not saved in the repo; reviewers applying taste rules instead of the refs.
- Building platform UI from static pages without the owner trying clickable prototypes.
- Slicing low-res AI concept paintings into shipped UI; fake buttons and stats.
- Parallel builders bumping the same version; committing someone else's staged files.
- Windowed capture batches without warning the owner; leaving a bench APK installed.

## Related skills (load in builder/reviewer briefs when the work matches)

Routing table: section 1 and [`../using-ai-game-studio/SKILL.md`](../using-ai-game-studio/SKILL.md). Name the skill in the brief so the
agent loads it.

## Files in this skill

| File | Open when |
| --- | --- |
| [`references/polydock-case-study.md`](references/polydock-case-study.md) | You want the actual sequence, commit hashes and score progression as a model |
| [`references/repo-foundation.md`](references/repo-foundation.md) | Setting up a new repo: docs tree, AGENTS.md, boundary checker, hooks, test runner, toolchain smoke |
| [`references/owner-communication.md`](references/owner-communication.md) | Writing status updates, asking decisions, presenting reviews |
| [`templates/builder-brief.md`](templates/builder-brief.md) | Spawning a builder agent |
| [`templates/reviewer-brief-code.md`](templates/reviewer-brief-code.md) | Spawning a code/fix reviewer |
| [`templates/reviewer-brief-visual.md`](templates/reviewer-brief-visual.md) | Spawning an art/UI reviewer that scores against concept art |
| [`templates/qa-brief.md`](templates/qa-brief.md) / [`templates/retest-brief.md`](templates/retest-brief.md) | Starting a QA round / re-test |
| [`templates/redirect-message.md`](templates/redirect-message.md) | Owner pivot: redirect or stop running agents |
| [`templates/adr-template.md`](templates/adr-template.md) | Recording a decision |
| [`templates/commit-conventions.md`](templates/commit-conventions.md) | Committing agents' work |
| [`templates/AGENTS.md.template`](templates/AGENTS.md.template) | Writing the repo's agent rules |
| [`scripts/check_boundaries.py`](scripts/check_boundaries.py) + [`scripts/boundaries.example.json`](scripts/boundaries.example.json) | Enforcing module boundaries in any repo (the example config reproduces PolyDock's rules and passes on its tree) |
