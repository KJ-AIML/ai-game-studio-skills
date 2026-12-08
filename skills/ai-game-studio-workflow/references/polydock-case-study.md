# Case study: PolyDock + Tennis Brothers, zero to playable v0.7.0

Repo: `PolyDock` (Godot 4.7, Mobile renderer, GDScript + Kotlin Android plugin). Product: an
Android tablet is the console (Host, shared screen), phones are motion controllers over offline
LAN, one APK. First game ("cartridge"): Tennis Brothers, cozy animal tennis for kids.
Wall time: 2026-12-06 21:57 → 2026-12-07 22:41 (103 commits up to the retrospective `a31976f`, ~24 h). Primary narrative:
`docs/case-study-polydock.md` at the root of the ai-game-studio-skills repo.

## Timeline with commits

| When | Phase | Key commits | What mattered |
| --- | --- | --- | --- |
| 12-06 21:57 | M-1 foundation | `b26b8d1 chore: scaffold PolyDock repo structure, docs and tooling` | docs tree, ADRs 0001–0004, AGENTS.md, `tools/check_boundaries.py`, `.githooks/pre-commit`, `tools/new_cartridge.sh` |
| 21:59 | Toolchain smoke | `403f9d2 chore: set up Android toolchain and smoke-test APK` | Godot 4.7.2 + SHA-512-verified templates, OpenJDK 17, debug keystore, build template unzipped by hand (headless install hangs) |
| 22:03–22:26 | M0 platform, parallel by area | `d3f7783 feat(sdk)`, `9929e6a feat(core): LAN discovery, ENet session…`, `425068e feat(core): motion pipeline…`, `3cfa68d feat(android)`, `69abdc2 feat(core): device layer…`, `ef76d31 feat(debug): Gyro Sandbox` | SDK, core network, motion, Android plugin, debug sandbox built by separate agents in separate folders; committed one area each within ~25 minutes |
| 22:26 | Real-device fix | `d2943ad fix(core): keep sensor stream at full rate and report windowed loss` | ENet adaptive throttle dropped 11.8 % unreliable packets |
| 23:28 | M0 done | `537a2df docs: M0 done on real swings…; ADR 0005` | Owner swung a real phone: "โอเคมาก" |
| 23:42–03:16 | Art direction churn + pivots | `6967b09` (UI E, ADR 0006), `d2606c1`/`b2149d7` (scripted Blender dioramas), `93f1a6c docs(research)`, `ca11baf docs(tennis_brothers): pivot to cozy animal roster`, `0e2cef9 ADR 0007`, `01a278d UI E6 + ADR 0008`, `5feaf0b UI E8 final spec` | Most expensive phase. See score table below |
| 00:41 | First playable | `5411f28 feat(tennis_brothers): playable rally slice (M2) v0.2.0`, `132f4f1 feat(debug): tennis playtest harness…` | Playable while art was still in review |
| 00:54 | Spec saved | `a9a9209 art(tennis_brothers): owner concept art incl. main menu and box cover (source of truth)` | Concept art committed as the spec |
| 03:24–03:47 | Rig + front end + modes | `c2a8f70` rigged red panda, `0e84ba2 front end 1:1 from concept`, `f7ec2b6`/`b3c30fb` image-to-3D red panda, `d93b0e2 match modes v0.4.0`, `756fc5e ADR 0009 mirror controls`, `f2eb591` | Image-to-3D replaced the hand sculpt the same hour |
| 03:57–11:46 | Court, HUD, audio, perf, rules | `820eb3e` v0.5.0 court, `7a06c70` ADR 0010 single render kit, `41ebaee HUD 1:1`, `02a110e synthesized SFX + music`, `4d153a0 perf: prewarm, shader baker, adaptive scale`, `30060aa real serve + faults… v0.6.0` | Builders in parallel: env, HUD, audio, perf, gameplay |
| 12:01–16:44 | Roster | `e19a4ce` capybara, `b585be7` otter, `70c1884`/`e71da29` arctic fox | ~15 min per animal mesh, shared 31-bone rig pipeline |
| 16:59 | QA1 | `357ec88 qa: gameplay & movement QA report (19 bugs, 9 major) + probe scenes` | |
| 17:12–17:20 | QA1 fixes (avatar, HUD) | `6b99fdb fix: QA1-05/06/07`, `1e97767 fix: QA1-11/12/14/15/16`, `3ecaf89` | Fixes routed by area owner |
| 17:25 | QA2 | `643ebaf qa: stability & network QA report (QA2-01..07) + soak/net stress scenes` | |
| 17:28–18:02 | QA2 fixes, reviewed | `ca75ce9` (kick-off hitch 316 → 45 ms), `7e163ee fix(android)`, `0824a7c fix(core)`, `76ba01c fix(debug)`, `912d11d ADR 0011`, then review follow-ups `15e0d2c`, `5715cd1`, `b014144`, `6aa84a2` | One commit per area for one QA finding set (android / core / debug / docs) |
| 17:40–18:01 | QA1 gameplay fixes | `72af21d … planned hits off the racket head, friendly bots v0.6.2`, `df5d2a7 serve/special contact off the racket (0.54 -> 0.12 m median)` | |
| 18:05 | Re-test | `97eba3d qa: QA1 re-test (12 fixed, 5 partial, 4 new: QA1-20..23)` | |
| 18:09–22:03 | Re-test fixes | `183c013`, `498a06d` (QA1-20 audio via signals), `9fe5ad0` (QA1-21/22) | |
| 22:03 | Release | `f3f322c release(tennis_brothers): v0.7.0` → `~/Downloads/PolyDock-TennisBrothers-v0.7.0.apk` | 244 tests green |
| 22:41 | Retrospective | `a31976f docs: zero-to-playable retrospective` | Source for these skills |

Commit scope distribution (the 102 commits through `release(tennis_brothers): v0.7.0`): `feat(tennis_brothers)` 14, `docs(design)` 14,
`fix(tennis_brothers)` 9, `feat(debug)` 9, `docs(tennis_brothers)` 9, `feat(core)` 5,
`art(tennis_brothers)` 5, `chore(debug)` 4, `fix(core)` 3, `docs(adr)` 2, `fix(android)` 2,
`feat(sdk)` 2, `perf` 2, `qa:` 3, `release` 1. Apart from the initial scaffold `b26b8d1`, no commit
touches two code areas (sdk, core, android-plugin, a cartridge); verified with `git show --name-only`.

## Review score progression

| Stream | Rounds | What moved the score |
| --- | --- | --- |
| Platform UI (HTML concepts E → E8) | 4 → 6 → 6 → 7 → 8 /10 | E2 scored 4 ("looks like a settings/finance app"); E3 put life into content (game art, characters), not chrome; then de-slop passes; E8 accepted as implementation spec |
| Look-dev (Godot court) | 4 → 5 → 6 /10 | v1–v11 iterations; side-by-side vs `court-park.png`; regrade, outlines, crowd, value pass |
| Character | scripted sculpt 4/10 (plateau ~6) → image-to-3D 8/10 | Changed method, not polish. Arctic fox ~7/10 (tail drawn on opposite sides in front vs back views) |

Plateau rule observed: UI sat at 6 for two rounds until the approach changed ("content carries
color, chrome stays quiet").

## Pivots and how they were absorbed

| Pivot | Running agents | Record |
| --- | --- | --- |
| Human brothers → cozy animals | Character/art agents redirected to animal references | `ca11baf`, `ebaa06f` (kept the name) |
| UI style A (Toy Arcade) → E Dark Game Library → warm graphite E2…E8 | UI agent redirected each round with reviewer findings | ADR 0006 |
| Platform avatar = game animal → game owns characters | UI + SDK agents redirected; SDK 1.1.0 slot colors | ADR 0007, `0b29cf7`, `57f1c9d` |
| Platform mode screen → game's own main menu picks mode | UI spec E6 → E7 | ADR 0008 |
| Red panda only → four animals | Rig pipeline generalised to landmark JSON per animal | `15c07ef`, `6d72d37` |
| Far-side "puppet" controls → mirror controls (owner choice) | Gameplay agent redirected | ADR 0009, `f2eb591` |
| Render kit duplicated in addon and cartridge | Single source in the cartridge | ADR 0010 |
| QA2 reconnect findings | Core + Android agents | ADR 0011 |

## QA numbers

- QA1 (gameplay): 19 bugs (9 major). Racket↔ball at contact ~1 m (near) / 1.3 m (far); balls
  returned from 2–3.3 m away; foot slide 40–60 % of run speed; gliding in swing poses 26 % of moving
  frames; teammates walking through each other 34 times in 27 points; bots never missed (one rally
  of 140–154 hits in 200 s).
- Re-test: 12 fixed, 5 partial, 4 new (QA1-20 regression: win fanfare gone because audio parsed
  banner text; QA1-21 doubles serve deadlock created by the partner-separation fix; QA1-22 ball
  hovering mid-air created by the remote-hit fix). Lesson: every fix that adds a constraint
  (separation, waiting for contact) needs a check for the deadlock/hover it can create.
- QA2 (stability): 33 min / 14 matches Mac soak with no errors; leak of 2 orphan `TextureRect`
  per match; Android sensors not resumed after pause (QA2-01, found by reading code because adb
  was unreachable); half-open connects blocking joins for 31.6 s; restarted phone getting a new slot
  or "room full" for 6–10 s; no auto-reconnect. After fixes: C4b 31.6 s → ~20 ms; drop detection
  9.1 s → ~5 s; same slot on rejoin.

## Day 2 (2026-12-08): v0.7.1 → Tennis Brothers 0.9.7 + platform shell

About 80 commits in one day, after the owner played v0.7.0 and reviewed the platform UI.

| Time | Event | Commits |
| --- | --- | --- |
| 13:36 | ADR 0012 platform shell (Proposed), SDK 1.2.0 additive, protocol v2, E8 tokens | `aab3061`, `487ccf3`, `4f3a339` |
| 14:21 | E8 phone + tablet shell built and reviewed | `9374e8c`, `ce32700`, `b567ccc` |
| 14:28 | Owner: "nothing like my UI references". Refs saved as spec for the first time | `b70cbc5` |
| 14:50–14:58 | Three clickable prototypes (A Dark Library, B Store, C Cozy Library), served on the LAN | `e415a88`, `800e261`, `5c25be1` |
| 15:00 | Owner picks A + iOS Liquid Glass | `08be2db` |
| 15:03 | QA3 graphics audit: the sliced front end is blurred 1.4–2.8x, every select animal missing a leg/foot, fake buttons | `1ae97a3` |
| 15:17 | Liquid Glass spike on the owner's phone: +1.3–1.8 ms GPU for 6 elements | `71c627f` |
| 15:23–16:04 | A·Glass → A·Glass Alive (motion) → v2 dark graphite (owner: "is it really that white?" + Control Center / Letterboxd refs) | `a579e68`, `dce7df3`, `d18a6eb` |
| 15:36–15:50 | Crisp UI rebuild (0.8.3), 3D character select (0.9.0–0.9.2) in parallel | `30dbbb0`, `da2c15a`, `8c031ad`, `949deee` |
| 16:01 | Scripted Blender 3D title background: owner rejected ("PS2"), parked | `c294661` |
| 16:11 | Owner approves A·Glass Alive v2; sends a painted title background | `eac12c4` |
| 20:45–20:56 | Owner's painted plates 2720x1530 → Real-ESRGAN 4x, alive (Ken Burns, lamp, leaves) | `4f57452`, `174035f` |
| 20:54–21:15 | ui_kit glass + motion in core, tablet shell + phone in v2, captures vs prototype | `a5c7f3e`, `0865fb4`, `515d5e8`, `c2c2393` |
| 21:12 | Clay look-dev pass with numbers vs concept (0.9.6), camera framing study → 0.9.7 | `def3adc`, `b305976` |
| 21:38 | Duplicate 0.9.2 CHANGELOG entries (parallel builders) disambiguated | `2993f08` |

Day-2 lessons:
1. Save owner refs the hour they arrive; without them reviewers optimise generic taste.
2. A clickable prototype on the owner's phone converged in 4 iterations in an afternoon; static
   pages had not converged in 7 rounds.
3. Concept paintings are the look spec, not shippable pixels, unless they have the resolution.
4. When the owner names a feeling ("too white", "hard, not like clay"), measure the reference and
   the build and put both in the brief.
5. Assign versions centrally when builders work in one game in parallel.

## Lessons that generalise

1. Prove the pipeline on the device before the first feature; the device finds bugs the desktop
   cannot.
2. Owner art is the spec; save it first, cite it always, compare side by side every round.
3. Change method on a plateau (image-to-3D beat weeks of scripted sculpting).
4. Parallel builders only work with file ownership and a coordinator who commits per area.
5. Fresh reviewers with scores keep quality honest; reviewers also catch fix side effects.
6. Measured QA (distances, percentages, win rates, counts) turns "feels off" into routable bugs.
7. Pivots are cheap when agents are redirected immediately and the decision lands in an ADR.
8. Fixes create new bugs at constraint boundaries; always re-test with fresh eyes.
