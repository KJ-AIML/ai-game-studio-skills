---
name: concept-art-to-game-ui
description: "Use when an owner or art director hands over painted UI concept images (menus, character select, HUD, results) and the real game UI must match them 1:1: slicing painted buttons, frames and signs into sprites at their painted positions, cleaning plates for dynamic text, hotspots with hover/focus/press feedback, live text in a matching font, fitting 16:9 art onto 3:2 or other aspects, caching a HUD into one texture, and proving the match with side-by-side and diff captures. Also when designing platform/shell UI (library, lobby, onboarding, pause, disconnect, results) as HTML concept pages before building, when text must read from a sofa on a tablet or TV, when phones act as remotes (tilt or d-pad, A/B), or when a reviewer scores UI rounds against reference images. Godot 4 worked example; engine-agnostic method."
license: MIT
---

# Concept art to game UI (1:1)

The owner's painted images are the spec, not inspiration. The fastest way to match a painting 1:1
is to make the painting the UI: cut every painted element out of it at its painted position,
put live text and state on top, and verify by overlaying the build on the painting. Drawing a
"similar" UI from StyleBoxes or vector shapes always drifts, and drift from the owner's images
is what draws the strongest negative feedback.

Worked example throughout: **PolyDock / Tennis Brothers** (Godot 4.7 Mobile, Xiaomi Pad 7 3:2
tablet as the shared screen, phones as motion remotes). Paths are cited as `PolyDock: path`.

Related skills (load them, do not redo their work here):
- `scenario-godot-ui` for Control/Theme/anchors/containers mechanics.
- `kill-ai-slop` and `audit-ai-design-slop` for the full catalogue of AI-design tells.
- `better-interface` (and `better-typography`, `better-accessibility`) for a general UI pass.

## 1. Two kinds of UI, two workflows

| | Game UI from painted concepts | Platform / shell UI with no painting |
| --- | --- | --- |
| Source of truth | owner's images, pixel positions | HTML concept pages you design, then the owner picks |
| Build method | slice → plate → hotspots → text overlay → nav → verify | variants as HTML pages + screenshots → review loop → Theme |
| Failure mode | drift (re-drawn "similar" buttons, wrong font, moved items) | AI slop, then "tasteful SaaS", then missing flows |
| Reference | sections 2–6, `references/slicing-pipeline.md`, `references/godot-implementation.md` | section 7, `references/platform-ui-design-process.md` |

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

## 7. Platform UI with no painting: design as HTML pages first

Full process in [`references/platform-ui-design-process.md`](references/platform-ui-design-process.md);
starting file [`assets/concept-page-template.html`](assets/concept-page-template.html).

1. 4–5 contrasting directions, each one self-contained HTML page with every screen at device
   resolution, the design rationale on top and tokens at the bottom; screenshot full-page with
   headless Chrome. Owner picks a direction; iterate the chosen one as E2, E3 ... in new files,
   keeping old ones as decision history.
2. De-slop, then avoid the **tasteful SaaS trap**: content (game art, characters, celebrations)
   carries the color and life; chrome stays quiet and warm; one accent, used on one thing.
3. Kids and families: looped Thai (IBM Plex Sans Thai Looped) for all Thai text; short copy;
   safety screens that are actionable ("2 arm lengths apart", "no strap? hold with two hands,
   swing gently"), shown before every match, skippable.
4. Flow completeness checklist (pause, controller lost, results, exit, first run, full room,
   low battery, app update, permissions denied) before calling a spec final.
5. Independent review every round, scored /10 against the references.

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
| Platform UI review rounds | 4 → 6 → 6 → 7 → 8/10: E2 4/10 ("a settings/finance app") ... E7 8/10; E8 final spec |
| Concept pages | A–D, E, E2–E8 in `docs/design/onboarding-concepts/` (+ `index.html`, PNG per page) |
| Game UI | front end sliced 1:1 (commit `0e84ba2`), HUD 1:1 + results (`41ebaee`) |
| HUD draw calls | ~210 → ~8 (cached strip) → ~5 (meter deco cached too, `538a003`) |
| Tilt nav | enter 20°, exit 9°, anchor follow 0.8/s, yaw fade 0.45–0.75 |
| Button feedback | hover 1.07, press 1.03, glow pulse 0.62 ± 0.28 at 5 rad/s |
| Sofa rule | 0.156 mm/px, ≥ 40 px status, ≥ 56 px commands, 96 px main button |
| HUD scale | 1.4x inside the 16:9 area; banner 0.8x of the menu sign |
| UI QA bugs | QA1-11 portraits, QA1-12 name clip, QA1-13 stale banner text, QA1-15 signs over players, QA1-16 meter corners, QA1-23 winner score first, QA2-05 orphan TextureRect per `Stage.new(null)` |
