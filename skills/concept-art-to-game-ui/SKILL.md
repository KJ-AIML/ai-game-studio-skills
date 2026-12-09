---
name: concept-art-to-game-ui
description: "Use when painted UI concept images (menus, character select, HUD, results) must become real game UI that matches them 1:1: deciding per element whether to slice the painting, rebuild it crisp in code (SDF boards, vector icons, 3D portraits) or ask for a painted plate; hotspots, live text in a matching font, fitting 16:9 art onto 3:2, and proving the match with diff captures. Also when designing platform/shell UI (library, lobby, onboarding, pause, results) as clickable HTML prototypes from reference screenshots, for Apple-style Liquid Glass in Godot, when UI looks blurry, cut out or fake, when text must read from a sofa, when phones act as remotes, or when reviewers score UI rounds against reference images. Godot 4 worked example; engine-agnostic method."
license: MIT
---

# Concept art to game UI (1:1)

The owner's images are the spec, not inspiration, and **reviewers score against the owner's
images, never against generic taste rules** (anti-slop, "quiet chrome"): PolyDock's platform UI
drifted E2 → E8 under such rules and the owner rejected it as "nothing like my references".
Two routes reach 1:1:

- **Slice the painting** when it has the pixels: every element shows at ≤ 1.0x upscale on the
  largest target screen. Cut it at its painted position, put live text on top, verify by overlay.
- **Rebuild crisp** when it does not (AI concepts are usually ~1376x768): the painting becomes
  the look spec; boards/icons are drawn in code, portraits and character screens come from the
  real 3D models, backgrounds are purpose-made painted plates upscaled to the screen. PolyDock's
  sliced front end failed QA3 with cut legs, floating heads, ghosted plates and 1.4–2.8x blur.
  Decision table: [`references/concept-art-as-reference.md`](references/concept-art-as-reference.md).

Drawing a "similar" UI from generic StyleBoxes still drifts; either route must end in a
side-by-side against the owner's image.

Worked example throughout: **PolyDock / Tennis Brothers** (Godot 4.7 Mobile, Xiaomi Pad 7 3:2
tablet as the shared screen, phones as motion remotes). Paths are cited as `PolyDock: path`.

Related skills (load them, do not redo their work here):
- `scenario-godot-ui` for Control/Theme/anchors/containers mechanics.
- `kill-ai-slop` and `audit-ai-design-slop` for the full catalogue of AI-design tells. They
  never override an owner reference: if the refs use glass, gradients or pills, so does the UI.
- `better-interface` (and `better-typography`, `better-accessibility`) for a general UI pass.

## When this skill applies (full trigger list)

The front-matter description is kept under the 1024-character limit of the skill spec; this is the complete list it summarises.

Use when an owner or art director hands over painted UI concept images (menus, character select, HUD, results) and the real game UI must match them 1:1: deciding per element whether to slice the painting (only when it shows at <= 1.0x on the largest screen), rebuild it crisp in code (SDF boards, vector icons, 3D-rendered portraits, 3D character select) or ask for a purpose-made painted plate (Real-ESRGAN upscaled backgrounds); hotspots with hover/focus/press feedback, live text in a matching font, fitting 16:9 art onto 3:2, caching a HUD into one texture, and proving the match with side-by-side and diff captures. Also when designing platform/shell UI (library, lobby, onboarding, pause, results) from the owner's reference screenshots as 2-3 clickable HTML prototypes served over the home LAN for the owner to try on their phone and tablet, when the owner wants Apple-style Liquid Glass in Godot (shader, costs, dark graphite tuning, spring motion), when UI looks blurry, cut out or fake, when text must read from a sofa, when phones act as remotes, or when a reviewer scores UI rounds against reference images. Godot 4 worked example; engine-agnostic method.

## 1. Two kinds of UI, two workflows

| | Game UI from painted concepts | Platform / shell UI with no painting |
| --- | --- | --- |
| Source of truth | owner's images, pixel positions | owner's reference screenshots (saved in the repo), then the prototype the owner approved |
| Build method | slice (if ≤ 1.0x) or rebuild crisp → hotspots → text overlay → nav → verify | 2–3 clickable HTML prototypes on the owner's phone → iterate → engine build vs prototype shots |
| Failure mode | drift (re-drawn "similar" buttons, wrong font), or blur/cut-outs from slicing a low-res painting | drift away from the refs under generic taste rules, AI slop, missing flows |
| Reference | sections 2–6, `references/concept-art-as-reference.md`, `references/slicing-pipeline.md`, `references/godot-implementation.md` | section 7, `references/clickable-prototypes.md`, `references/liquid-glass-godot.md`, `references/platform-ui-design-process.md` |

Decide the split explicitly and write it down (PolyDock ADR 0007: the platform knows slot, slot
color, name and handedness only; characters and their pick screen belong to the game; ADR 0008:
the game's own painted main menu picks the mode, the platform has no mode page).

## 2. Intake: lock the spec before any code

1. Save every reference image the owner sends, immediately, into a dated folder
   (`PolyDock: docs/design/concept-art/2026-12-07-animals/` holds `main-menu.png`,
   `character-select.png`, `character-select-4p.png`, `doubles-2v2-hud.png`, `court-park.png`,
   `box-cover.png`, turnarounds). Copy the ones used as real art into the game
   (`PolyDock: app/cartridges/tennis_brothers/art/concept/`). Cite them in every brief.
2. Record the concept resolution. All layout lives in **concept pixels** (PolyDock: 1376x768).
3. Inventory every element per screen: static art, interactive (button, tile, arrow),
   dynamic (names, scores, stats, tags, portraits), states the painting does not show
   (focused, pressed, disabled, locked, empty slot, "coming soon").
4. List what the painting cannot provide: other player counts (the 4P painting vs the 1P one),
   other characters' portraits, blank signs for new text, a wider canvas for other aspects.
   Each gets a recipe from the painting itself (section 3), never a new style.
5. Write the target device numbers: aspect, physical size, viewing distance (section 6).

## 3. Slice the painting (offline, deterministic, re-runnable)

**Gate first:** compute the on-screen upscale of every element at the largest target resolution
(`game-qa-agents` `scripts/upscale_audit.py`). Anything > 1.0x: rebuild instead
([`references/concept-art-as-reference.md`](references/concept-art-as-reference.md)). Never mask
organic subjects with a single cut line (QA3-01: every animal lost a leg or foot); inspect every
mask at 200 % on magenta.

One generator script owns all UI art and a generated layout file. Run it again whenever the
concept changes; never hand-edit its outputs.
PolyDock: `art-src/tennis_brothers/ui_slices/slice_concepts.py` writes
`app/cartridges/tennis_brothers/ui/art/**` and `ui/concept_layout.gd` ("GENERATED ... do not edit").
Generic version: [`scripts/slice_ui.py`](scripts/slice_ui.py) driven by a JSON spec
(`--preview` draws every measured rect on the painting); a working spec with real PolyDock
measurements is [`assets/example-slice-spec.json`](assets/example-slice-spec.json) and reproduces
the production `rect`/`hit` values exactly.

Recipes (details and parameters in [`references/slicing-pipeline.md`](references/slicing-pipeline.md)):
- **Button sprite:** GrabCut from a rect (seeded RNG, 8 iterations), clean the mask (drop specks,
  fill holes), clamp it between a hand-measured rounded "core" rect and that rect dilated by 7 px,
  crop with 2 px pad and a 0.8 px feathered alpha. Record `rect` (sprite) and `hit` (core) in
  concept px.
- **Glow sprite:** dilate the alpha 8–10 px, blur sigma 6, white; record its margin. Focus and
  hover tint it warm and pulse it.
- **Organic subjects** (characters on stumps): GrabCut with mask seeds (ellipses/lines for sure
  foreground, polygons for sure background, a "feet line" below which is background). Record a
  feet anchor so code can stand any character on any stump.
- **Clean plate:** remove what code will draw (characters, labels, tags) by pulling pixels from a
  sibling painting of the same room where possible, inpainting only the remainder
  (`cv2.xphoto.inpaint` FSR_FAST, or `cv2.inpaint` Telea), then soft-blending and blurring the seam.
- **Blank sign / plank:** remove lettering by a horizontal running average of the unmasked wood
  (widening windows 121 → 241 → 481 px) so the grain continues; stretchable planks are 9-slice
  with end caps measured from the painting.
- **Recolor a frame per player slot:** circular-mean hue shift plus mean/std match of S and V,
  applied only to saturated pixels, so wood and outlines stay put.
- **Portraits for characters the HUD painting lacks:** their head from the roster tile composited
  on the HUD portrait's own disc color; a desaturated `_bot` twin; one atlas for batching.
- **Extended background for other aspects:** replicate-pad (not mirror: mirroring ghosts painted
  buttons into the margin), blend to progressively stronger blurs with distance (sigma 5/12/26/45),
  darken up to 22 %, paste the original back untouched (PolyDock margins: 240 x 200 concept px).

## 4. Rebuild the screen on a concept-space stage

Full code patterns in [`references/godot-implementation.md`](references/godot-implementation.md).

- **Stage:** one Control holding a `canvas` in concept px, scaled by
  `min(screen.x / 1376, screen.y / 768)` and centred; the extended background sits at
  `-BG_MARGIN` under it. Nothing is cropped; the extra band is painted blur, not black bars.
  PolyDock: `ui/stage.gd` (51 lines).
- **Sprite button:** idle = the painted pixels exactly. Hover/phone focus: scale 1.07 with
  TRANS_BACK, modulate 1.13, glow alpha pulsing 0.62 ± 0.28. Press: scale 1.03, modulate 0.92.
  Activate: flash pop + sound. Disabled: deny sound + 4-step 7 px shake. Hit test on the painted
  core rect grown 4 px, not the sprite bounds. PolyDock: `ui/sprite_button.gd`.
- **Text overlay:** pick the closest open font to the painted lettering (PolyDock: Fredoka, OFL)
  and import it as **MSDF** (pixel range 32 ≥ 2x the thickest outline, size 64) so labels stay sharp
  inside a scaled stage. Cream fill `#fff1d6`, dark wood outline `#3b2114` 8 px, shadow 0/2.
  Fit long names by stepping the font size down until the measured width fits (QA1-12:
  "CAPYBARA" was clipped to "CAPYBA").
- **Feedback states the painting lacks** are made from the painting: "COMING SOON!" toast = the
  4P VERSUS plank with its lettering removed + the READY! plank's leaf clusters on its ends.

## 5. Remote navigation (phones as controllers on a shared screen)

- Inputs are **tilt left/right + A (confirm) + B (back)**. Touch on the big screen still works.
- **Never browse menus with swings.** A swing also tilts the phone, so it double-steps; swings
  are strokes and are only routed during play (PolyDock `flow.gd` `_pd_swing` + test
  "swings never browse" in `tests/test_front_end_flow.gd`).
- Tilt as discrete steps with hysteresis: step when `|angle - anchor| >= 20°`, re-arm under 9°,
  no auto-repeat. The anchor is the **first sample after the screen opens** (a phone already
  tilted does not step) and drifts toward the resting pose at 0.8/s while idle. Sum yaw and roll
  (no axis switching, so the sign never flips mid-gesture); fade yaw out when the phone points at
  floor or ceiling. PolyDock: `logic/tilt_nav.gd`, `tests/test_tilt_nav.gd`.
- The first A on a screen only reveals the highlight; the next A activates.
- B means "undo my last choice" before "leave the screen"; only P1/host (or nobody ready) can back
  out of a shared screen. B was "kicking everyone out" until an independent review caught it.
- Per-player cursors when each player owns a slot (character select); one shared highlight
  otherwise. Haptic tap on every step (0.3 intensity, 25 ms) so the phone confirms the move.

## 6. Fit, legibility and the HUD

- **16:9 art on a 3:2 screen:** fit whole, fill the top/bottom bands (≈ 8 % of height each) with
  the blurred extension. Reserve those bands for platform chips (connection, pause hint) so they
  never sit on game art (PolyDock E8 spec).
- **Sofa math** (11" 3:2 tablet at 1.5 m): 1 frame px ≈ 0.156 mm on a 1490 px-wide frame.
  Status/names ≥ 40 px, primary commands ≥ 56 px (≈ 8.7 mm), main button 96 px, secondary 28 px
  (read only up close). Phones ≥ 16 px, hints ≥ 18 px. HUD elements keep their painted positions
  but draw `HUD_SCALE = 1.4`x bigger.
- **HUD cost:** draw static-ish panels (team panels, plaque, meter ownership marks) into a
  `SubViewport` with `UPDATE_ONCE`, re-rendered only when a value changes; show its texture once.
  PolyDock: ~210 → ~5–8 draw calls during play. Live labels skip drop shadows (a shadow doubles
  their draw calls). Portraits from one atlas.
- **Signs never cover players:** place match banners below the far players' projected feet
  (+10 px) and above the near players' heads, clamped to the stage; feedback text lives in the
  lane under the net (QA1-15).
- **Results:** winner's score first ("FINAL 2 - 0" under "TEAM 2 WINS!", QA1-23), winners'
  portraits in slot colors (bots grey), two planks PLAY AGAIN (A) / MENU (B), 2 s of cheering on
  court before the sign. Remove stale instructions ("swing to play again", QA1-13).
- **Per-character portraits** everywhere a face appears (HUD ring, mini rows, meters, results);
  QA1-11 shipped the red panda for every animal.

## 7. Platform UI: owner refs → clickable prototypes → build

Process and tooling: [`references/clickable-prototypes.md`](references/clickable-prototypes.md);
older static-page method and rubrics: [`references/platform-ui-design-process.md`](references/platform-ui-design-process.md).

1. **Save every reference screenshot the owner sends the same hour** into
   `docs/design/references/<surface>/` with a README line per image (what it shows, which parts
   are spec). PolyDock's first platform refs were never saved; seven rounds later nobody was
   scoring against them.
2. Build **2–3 options as clickable HTML prototypes** (same flows, different looks), phone and
   tablet flows in one file, deep links per screen, demo controls for other players. Serve over
   the home LAN (`scripts/serve_lan.sh`); the owner tries them on the real phone and tablet.
3. The owner picks and redirects in a sentence; iterate in new folders (PolyDock: A → A·Glass →
   A·Glass Alive → A·Glass Alive v2 in one afternoon). When the owner says a value is wrong
   ("too white"), get a reference product and **measure** it.
4. Capture every screen and 2–3 motion clips (`scripts/proto_capture.py`), measure contrast with
   text removed (≥ 4.5:1) and frame time; then the owner approves one folder = the spec.
5. Build in the engine 1:1 against the approved folder, side-by-side vs its shots at the same
   stage size. Liquid Glass in Godot (shader, ≤ 6 elements, no glass on glass, dark graphite
   values, springs): [`references/liquid-glass-godot.md`](references/liquid-glass-godot.md), code in
   [`scripts/godot/glass/`](scripts/godot/glass/).
6. Kids and families: looped Thai (IBM Plex Sans Thai Looped), short copy, actionable safety
   screens, the flow checklist (pause, controller lost, results, exit, first run, full room, low
   battery, permissions) before calling a spec final.

## 8. Verify like a reviewer, not like the builder

- Capture the real build at the target aspect (PolyDock: `godot --path app --resolution 1500x1000
  res://debug/tennis_menus/menus_capture.tscn -- --out=/abs/dir`, content scale 1920x1080) and
  compose **concept | build | 50/50 overlay | abs diff x2** with
  [`scripts/compare_ui.py`](scripts/compare_ui.py). A sliced UI shows only edge noise in the diff;
  anything solid in the diff is drift.
- Capture every state, not just idle: focus, toast, each player count, all ready, every HUD
  call (serve, fault, out, deuce, special ready, results). PolyDock filenames:
  `docs/design/art-tests/menus_vs_concept_*.jpg`, `hud_vs_concept_*.jpg`, `device_tablet_*.png`.
- Photograph or screen-capture on the real device at least once per release
  (`device_tablet_match_2v2_v051.png`, 3200x2136).
- A fresh reviewer agent gets the concept images and the captures (not the builder's summary),
  scores /10, lists findings; the builder fixes; repeat. Stop at ≥ 8/10 with no blocking findings.
- Automated tests for behavior the pictures cannot show: nav steps, swing ignored, B semantics,
  every ready → start, winner-first score text, portrait per animal.

## 9. Checklist before handing a UI screen over

- [ ] Idle screen overlays the concept with no solid areas in the abs diff.
- [ ] Every image-derived element shows at ≤ 1.0x on the largest target screen; no cut-off
      limbs, ghosted plates or 9-slice centres stretched > 2x (200 % crops checked).
- [ ] No fake UI: every visible button works, every stat affects gameplay, nothing says
      "coming soon".
- [ ] Every interactive element: hover, phone focus, press, disabled/locked, sound, haptic.
- [ ] Remote: tilt steps once per gesture, already-tilted phone does not step, swings ignored,
      first A shows the highlight, B undoes before it leaves.
- [ ] Dynamic text in the painted style (MSDF), long names fit, numbers tabular where they change.
- [ ] Every player count / mode variant of the screen exists and was captured.
- [ ] 3:2 (and 16:9, 4:3 if supported) captures: no black bars, no cropped art, chips in bands.
- [ ] Legibility: status ≥ 40 px, commands ≥ 56 px on the 3:2 frame (or recomputed for the device).
- [ ] HUD draw calls measured (target single digits), signs never over players.
- [ ] Generator re-run from clean produces identical files (seeded GrabCut, pinned versions).
- [ ] Independent review ≥ 8/10 against the references; captures saved in the repo.

## 10. PolyDock numbers to calibrate against

| Item | Value |
| --- | --- |
| Platform UI review rounds | E2 → E8 scored 4 → 8/10 by reviewers, then **rejected by the owner** (drifted from the refs) |
| Platform prototypes | A Dark Library / B Store / C Cozy Library → A·Glass → Alive → v2 approved the same day (`docs/design/onboarding-prototypes/`) |
| Liquid Glass cost | first element ≈ 1.3–1.7 ms GPU on a phone, more elements ≈ free; ≤ 6 per screen, ≤ 3 lens |
| QA3 slicing audit | 1.40x @1080p, 1.86x @2560x1600, 2.33x @3200x2136, 2.79x @4K; 9-slice centres up to 13x |
| Crisp rebuild | `ui/kit/` SDF boards + vector leaves/icons + 3D portraits; HUD draw calls 6 → 4 |
| Game UI | front end sliced 1:1 (commit `0e84ba2`, later replaced by the crisp rebuild), HUD 1:1 + results (`41ebaee`) |
| HUD draw calls | ~210 → ~8 (cached strip) → ~5 (meter deco cached too, `538a003`) |
| Tilt nav | enter 20°, exit 9°, anchor follow 0.8/s, yaw fade 0.45–0.75 |
| Button feedback | hover 1.07, press 1.03, glow pulse 0.62 ± 0.28 at 5 rad/s |
| Sofa rule | 0.156 mm/px, ≥ 40 px status, ≥ 56 px commands, 96 px main button |
| HUD scale | 1.4x inside the 16:9 area; banner 0.8x of the menu sign |
| UI QA bugs | QA1-11 portraits, QA1-12 name clip, QA1-13 stale banner text, QA1-15 signs over players, QA1-16 meter corners, QA1-23 winner score first, QA2-05 orphan TextureRect per `Stage.new(null)` |

## Files in this skill

| File | Open when |
| --- | --- |
| [`references/concept-art-as-reference.md`](references/concept-art-as-reference.md) | Deciding slice vs rebuild vs painted plate; QA3 failure list; asking the owner for plates |
| [`references/slicing-pipeline.md`](references/slicing-pipeline.md) | Slicing a painting that has enough pixels |
| [`references/godot-implementation.md`](references/godot-implementation.md) | Stage, sprite buttons, MSDF text, HUD cache code |
| [`references/clickable-prototypes.md`](references/clickable-prototypes.md) | Platform/onboarding UI: prototypes on the owner's phone, LAN serving, shots and motion clips |
| [`references/liquid-glass-godot.md`](references/liquid-glass-godot.md) | Liquid Glass in Godot: shader, measured cost, budgets, dark graphite values, springs |
| [`references/platform-ui-design-process.md`](references/platform-ui-design-process.md) | Static concept pages, colour system, sofa math, kids typography, flow checklist, review rubric |
| `scripts/slice_ui.py`, `assets/example-slice-spec.json` | Slicing from a JSON spec |
| `scripts/compare_ui.py` | concept / build / overlay / diff strips |
| `scripts/serve_lan.sh` | Serving prototypes to the owner's devices |
| `scripts/proto_capture.py` | Screens and motion clips of prototypes with headless Chromium |
| `scripts/godot/glass/` | `glass.gdshader`, `glass_panel.gd` (regular / clear / sheet), `spring.gd`, `sheet_drag.gd` |
| `assets/concept-page-template.html` | Starting a static concept page |
