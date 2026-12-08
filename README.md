# AI Game Studio

Skills that make a coding agent run like a small game studio. The agent becomes producer and tech
lead: it briefs parallel builder agents, has every result scored by a fresh reviewer that never saw
the builder's reasoning, treats your concept art as a 1:1 spec, and ships playable builds through
real QA rounds.

Distilled from building **PolyDock / Tennis Brothers**: an offline party game where an Android
tablet is the console and phones are motion-controller tennis rackets. It went from an idea
document to a released build with 4 animal characters made from the owner's drawings, 5 match
modes, LAN multiplayer and 244 passing tests in about 24 hours of wall time. Every rule in these
skills came from a real mistake on that project. The full story is in
[`docs/case-study-polydock.md`](docs/case-study-polydock.md).

## How it works

When a session starts, a hook gives the agent a short bootstrap (`using-ai-game-studio`). It
contains one rule: **before acting on game work, check the routing table and load the matching
skill.** You don't type skill names; the agent picks them from what you ask.

```
you: "the racket misses the ball on fast swings"
          │
          ▼
bootstrap routing table ──► loads motion-sports-gameplay
          │                   (+ game-qa-agents to measure it)
          ▼
measures racket-to-ball distance at the contact frame ─► fixes ─► re-measures ─► reports numbers
```

For bigger work, the process skill (`ai-game-studio-workflow`) drives this loop:

```
Kickoff ─► Foundation ─► Toolchain smoke on real devices ─► Vertical slice
                                                              │
            ┌──────────── per work item ──────────────┐       ▼
            │ brief ─► builder(s) ─► fresh reviewer ─► │   you play it
            │   ▲            score < 8 ─┘   score ≥ 8  │       │
            │   └────── findings back to builder       │       ▼
            └─► agent runs tests ─► commit per area ───┘  your pivots → redirect + ADR
QA rounds (gameplay, stability) ─► fixes ─► re-test ─► release build
```

Every skill is a folder with a `SKILL.md` (when to use it, the method, the numbers) plus
`references/`, `scripts/` and `templates/` that the agent opens only when it needs them, so they
cost little context until used.

## Requirements

The skills themselves are plain Markdown and scripts; what you need depends on the skills you use.

| You want to… | You need |
| --- | --- |
| Run the studio process, reviews, QA (`ai-game-studio-workflow`, `game-qa-agents`) | Any coding agent that supports sub-agents. Engine-agnostic |
| Build the Godot/Android motion platform and gameplay | Godot 4.7, JDK 17, Android SDK, real Android devices (tablet + phones) |
| Turn drawings into 3D characters, rig them | Blender 5.3, Python 3; Hunyuan3D-2mv locally needs an Apple Silicon Mac with ~16 GB RAM and ~25 GB disk (hosted fallbacks are described) |
| Cozy look-dev, UI from concept art | Godot 4.7; Python 3 with Pillow/numpy for slicing and image stats |
| Procedural audio | Python 3 with numpy (+ ffmpeg for encoding) |

The SessionStart hook is a bash script: macOS and Linux work out of the box; on Windows it needs
Git Bash (or WSL). Without the hook the skills still load on demand, just without the bootstrap.

## Installation

### Claude Code (recommended)

```
/plugin marketplace add KJ-AIML/ai-game-studio-skills
/plugin install ai-game-studio@ai-game-studio-skills
```

Restart the session. Check with `/plugin`: you should see `ai-game-studio` enabled with 10 skills
and one SessionStart hook. Skills appear as `ai-game-studio:<name>`.

The repo is private, so Claude Code clones it with your own git credentials (`gh auth login` or an
SSH key that can read the repo).

Update: `/plugin marketplace update ai-game-studio-skills`, then restart the session.
Uninstall: `/plugin uninstall ai-game-studio@ai-game-studio-skills`.

Try it without installing:

```
git clone https://github.com/KJ-AIML/ai-game-studio-skills.git
claude --plugin-dir ./ai-game-studio-skills
```

### Other agents (Codex, Cursor, Gemini CLI, …)

Any agent that reads Agent Skills folders (`<dir>/<name>/SKILL.md`) can use them. There's no
session hook outside Claude Code, so also point the agent at the bootstrap.

```
git clone https://github.com/KJ-AIML/ai-game-studio-skills.git
cd ai-game-studio-skills
scripts/install.sh <your agent's skills folder>          # copy
scripts/install.sh <your agent's skills folder> --link   # symlink; git pull updates them
```

Then add this line to the project's `AGENTS.md` (or your agent's rules file):

```
Before game or interactive-app work, read the `using-ai-game-studio` skill and load the skills it routes to.
```

The installer never overwrites or deletes an existing skill folder with the same name: it prints
`skip`. To update a copied install, delete those folders first and run it again (or use `--link`
and `git pull`). To uninstall, delete the 10 skill folders it created.

## Your first session

After installing, open a new session in your game project and just describe the work:

```
> I want a party game where phones are rackets and the tablet is the court.
  Here's my idea doc and a character turnaround (attached).

● Loading ai-game-studio:ai-game-studio-workflow for project kickoff.
  Reviewing the design doc before any code. 3 things the platform can't do as written:
  1. Godot can't read the rotation-vector sensor or play vibration patterns → small Kotlin plugin
  2. Android drops UDP broadcast without a MulticastLock → discovery needs it
  3. "Aim with the phone" needs synced clocks between devices → min-offset clock filter
  Proposed plan: foundation → smoke build on your real devices → vertical slice.
  I'll run 3 builders in parallel and have a separate reviewer score each against your drawing.
```

Things that should happen on their own: the agent names the skill it loads, asks for your
reference images and treats them as the spec, works with sub-agents in parallel, and reports
scores and measurements instead of "looks great". If it doesn't, say "use the AI game studio
skills" once; the bootstrap will take it from there.

## Basic workflow

1. **Tell the agent what you want to make.** It loads `ai-game-studio-workflow`, reviews your idea
   doc critically (what the engine/OS can't actually do, what numbers it implies), and writes the
   corrections into docs before any code.
2. **Give it your images.** Concept art, turnaround sheets, UI mockups and screenshots of apps you
   like are saved into the repo and used as the spec, 1:1. Not "inspiration", and no reviewer's
   taste rule overrides them. For app/platform UI you get 2–3 clickable prototypes to try on your
   own phone before anything is built.
3. **Foundation and a toolchain smoke test on real devices** before features.
4. **Parallel builders, each owning specific files.** Briefs name the skill each agent must load.
5. **Independent reviewers score each result (target 8/10)** against your references. Findings go
   back to the builder until it passes. You see side-by-sides and scores, not "looks great".
6. **You play the build and change your mind.** Pivots are normal: running agents are redirected,
   obsolete ones stopped, each decision recorded as an ADR.
7. **QA rounds by agents** with probes and numeric metrics, fixes by area owners, re-tests, then a
   versioned release build.

## What's inside

**Bootstrap**
- **using-ai-game-studio**: routing table (phase or symptom → skill), when loading is mandatory,
  how to brief sub-agents.

**Process**
- **ai-game-studio-workflow**: coordinator protocol: kickoff review, repo foundation (ADRs,
  AGENTS.md, boundary checker), builders with file ownership, scored reviewers, pivots, commit
  hygiene with many agents, QA rounds, releases, talking to a non-technical owner. Brief templates
  included. Engine-agnostic.
- **game-qa-agents**: QA done by agents: probe scenes, metrics catalogue, soak and network stress,
  device soak, graphics audit (upscale factors, 200 % crops, fake UI), report and re-test
  templates, mutation checks.

**Platform and gameplay**
- **godot-android-motion-platform**: tablet host + phones as 100 Hz motion controllers in Godot 4
  on Android: toolchain, Kotlin sensor/haptics plugin, LAN discovery, ENet sessions, protocol,
  SDK/cartridge boundaries, device testing, release signing.
- **motion-sports-gameplay**: phone-swing sports: swing detection (no accelerometer double
  integration), clock sync, timing as aim, ball contact, rules, bots, doubles, headless tests.

**Art**
- **image-to-3d-characters**: owner's turnaround drawing → local Hunyuan3D-2mv shape + the
  drawing projected as texture → retopo/UV/bake under 10k tris; fallbacks and license gates.
- **shared-character-rig-pipeline**: one skeleton and code-authored clip set for many characters
  in headless Blender, IK run cycles without foot slide, GLB → Godot, racket contact API.
- **cozy-lookdev-godot-mobile**: painterly look from concept art at 60 FPS on a mid-range tablet:
  toon/outline/foliage shaders, numeric look-dev loop, clay/soft look pass, camera framing fit,
  draw-call and GPU playbook.
- **concept-art-to-game-ui**: painted UI concepts → 1:1 game UI (slice only when the painting
  has the pixels, otherwise rebuild crisp in code / 3D / painted plates), verified by overlay;
  platform UI as clickable LAN prototypes on the owner's phone; Liquid Glass shader + spring
  motion kit for Godot.

**Audio**
- **procedural-game-audio**: synthesized SFX and music in Python (no license risk), loudness
  targets, Godot sound bank, cues driven by gameplay signals, audio tests for agents that can't
  hear.

### Optional companions

Some rows of the routing table suggest extra skill packs: Scenario Labs `scenario-blender-*` /
`scenario-godot-*` skills and UI anti-slop skills such as `kill-ai-slop`. They are installed
separately. The agent loads them when present and works without them, except for one thing: the
Blender scripts in `image-to-3d-characters` and `shared-character-rig-pipeline` import the `bx_*`
helper modules from the `scenario-blender-*` skills. They are looked up in
`$STUDIO_COMPANION_SKILLS` (default `~/.claude/skills`); set it if those skills live elsewhere.

## Philosophy

- **The owner's images are the spec.** Drift from them caused the strongest negative feedback.
- **Never work alone when the work splits.** Builders in parallel, an unanchored reviewer always.
- **Measure, don't eyeball.** Racket-to-ball distance, foot-slip %, GPU ms on the real device, bot
  win rates, loudness in LUFS.
- **Real devices early.** A toolchain smoke build on the actual tablet and phones before features.
- **Evidence over claims.** The coordinator runs the tests itself before committing an agent's
  work; QA fixes are proven with mutation checks.

## Repository layout

```
.claude-plugin/   plugin.json + marketplace.json (Claude Code)
hooks/            SessionStart hook that injects the bootstrap
skills/           10 skills, one folder each (SKILL.md + references/ scripts/ templates/)
scripts/          install.sh for agents without the plugin system
docs/             case study the skills were distilled from
AGENTS.md         instructions for agents reading or editing this repo
```

## Contributing

One skill per change. Keep the front-matter `name` equal to the folder name, keep `SKILL.md`
focused (detail goes in `references/`), add a line to `CHANGELOG.md`, and bump `version` in
`.claude-plugin/plugin.json` so installed users get the update. Validate with
`claude plugin validate .`.

## License

MIT. See [LICENSE](LICENSE).
