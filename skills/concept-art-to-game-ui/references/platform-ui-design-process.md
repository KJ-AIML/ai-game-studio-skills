# Platform / shell UI design process (no painting to slice)

For the parts of a product the owner has not painted: game library, lobby, onboarding, pause,
disconnect, results hand-off, phone controller screens. Worked example: PolyDock
`docs/design/onboarding-concepts/` (A–D, E, E2–E8; `README.md`, `index.html`, one PNG per page).

> **Read first (2026-12-08 lesson).** This file records the static-page process that took
> PolyDock from concept E to E8, scored 4 → 8/10 by reviewers, and was then **rejected by the
> owner**: each de-slop round removed what the owner's reference screenshots had (art-first
> cards, tinted bottom sheets, a white "Play Now" pill, carousels) until it read as a settings
> page. The refs had never been saved in the repo, so no reviewer scored against them.
> Use the current process in [`clickable-prototypes.md`](clickable-prototypes.md): save refs →
> 2–3 clickable prototypes on the owner's phone → iterate → build. The sections below remain
> useful for sofa math, colour per player slot, kids typography, safety copy and flow
> completeness. Sections 3–4 (slop checklist, "quiet chrome") apply **only where the owner's
> refs say nothing**; a ref always wins.

## Contents
1. Concept variants as HTML pages
2. Picking and iterating a direction
3. AI-slop removal checklist
4. The "tasteful SaaS" trap
5. Color system for a multi-player shared screen
6. Sofa legibility math
7. Typography for kids (Thai looped and beyond)
8. Safety copy for motion games
9. Flow completeness checklist
10. Platform vs game ownership
11. Independent review loop and rubric
12. Hand-off: from HTML spec to engine

## 1. Concept variants as HTML pages

- One self-contained `.html` per direction (CSS inline, fonts from Google Fonts or embedded).
  Start from `assets/concept-page-template.html`.
- Every page: same flow and copy, different style, so the owner compares style, not content.
  PolyDock round 1: A Toy Arcade (clay buttons, Mitr), B Clean Console (graphite, 1 px lines,
  one orange, IBM Plex Sans Thai), C Sport Court (broadcast scoreboard, Kanit Italic + Barlow
  Condensed), D Sticker Book (tape, doodles, Mali + Noto Sans Thai Looped).
- Each screen is a frame at the **real device aspect and a known frame width** (PolyDock tablet
  frame 1490 px wide for 3:2; phones portrait), labelled with an id (T1, T3, C5b ...) and one
  line of intent.
- Top of page: design rationale (color, type, shape, motion). Bottom: design tokens (hex,
  sizes, radius, spacing, contrast ratios, engine mapping, e.g. "StyleBoxFlat + Tween TRANS_BACK").
- Interactive where behaviour matters (PolyDock: the recenter hold button really fills its ring
  over 1.5 s in the browser).
- Screenshot every page full-length with headless Chrome so reviewers and the owner can look
  without a browser:
  `chrome --headless --screenshot=e8.png --window-size=1650,24000 e8-warm-library.html`
  (or Playwright `page.screenshot(full_page=True)`).
- An `index.html` with thumbnails and a comparison table: feel, pros, cons/risks, engine effort.

## 2. Picking and iterating a direction

- The owner may pick none of yours and send a reference instead (PolyDock: owner sent a premium
  dark game-library reference → concept E, ADR 0006). Build it faithfully, then fix it.
- Iterate in **new files** (E → E2 → ... → E8), never overwrite: the history is the decision
  record. README states which file is the final spec and what each round changed.
- Record decisions that change scope as ADRs (PolyDock 0006 style, 0007 characters belong to the
  game, 0008 the game's menu picks the mode). Each ADR usually deletes screens from the platform.
- Final spec = every screen + edge case + a work list referencing real files (PolyDock E8: SDK
  1.2 / core / Android plugin tasks against `app/sdk/` files).

## 3. AI-slop removal checklist

Run `kill-ai-slop` / `audit-ai-design-slop` for the full catalogue. The tells PolyDock actually
removed from concept E:

- [ ] cyan → magenta / blue → violet gradients (tabs, selected states)
- [ ] radial glows in screen corners
- [ ] glassmorphism / frosted blur panels **unless the owner's refs ask for it** (PolyDock later
      adopted iOS Liquid Glass on the owner's request; cost and budget in
      [`liquid-glass-godot.md`](liquid-glass-godot.md))
- [ ] blue-black "premium dark" neutrals → warm graphite (3 solid levels)
- [ ] pills/capsules on everything → capsule only for the primary button
- [ ] neon green with several meanings → green = ready/connected only
- [ ] soft oversized shadows; 1 px borders instead
- [ ] invented stats and badges (LEVEL, XP) that the product does not have
- [ ] emoji as icons; AI-drawn SVG icons that do not match the art

## 4. The "tasteful SaaS" trap

After de-slopping, E2 scored **4/10**: "looks like a settings or finance app". Stat strips,
radio lists, tidy cards and muted chrome read as a dashboard, not a game.

Fix (E3, E4): **quiet chrome, alive content.**
- Full-bleed game art as the hero; art crops per game (hero / banner / icon).
- Characters instead of initials where the game owns them; a celebration pose when a player is
  ready; trophies/medals as objects, not numbers.
- One bounce per screen (one motion moment), not motion everywhere.
- Color comes from the art; the UI has one accent used on one kind of thing.
- Big, few words; tap targets sized for kids.

Then watch ownership (section 10): E4 used the red panda as P1's platform avatar and as the game
icon; the reviewer flagged it and ADR 0007 moved characters back into the game.

## 5. Color system for a multi-player shared screen

PolyDock final (E6–E8):
- Background: warm graphite, 3 solid levels, no blue cast.
- Platform accent: **dark brick `#A8462B`, only as the fill of the primary capsule button.**
  E2's brick `#C0522F` was too close to P1 red `#E5503C` (oklch 0.63 / 0.19 / 31°); separating by
  lightness and shape fixed it.
- Selection / ready state: white, not the accent.
- Ready/connected green `#5FAF4A` with ink text (≥ 4.6:1).
- Player slot colors come from the SDK (`PDPlayer.SLOT_COLORS`), used on avatars, rings and tags,
  never on buttons or status.
- Check every text/background pair ≥ 4.5:1 and record ratios in the tokens table.
- Game meters with red-yellow-green collide with platform meaning: note it, let the game own them.

## 6. Sofa legibility math

Shared-screen UI is read from 1.5–3 m. Convert frame px to millimetres on the real screen:

```
screen_width_mm = diagonal_in * 25.4 * aspect_w / sqrt(aspect_w² + aspect_h²)
mm_per_frame_px = screen_width_mm / frame_width_px
```

PolyDock: 11" 3:2 → 232.5 mm wide; frame 1490 px → **1 px ≈ 0.156 mm**.

| Role | Minimum on the frame | On screen | Notes |
| --- | --- | --- | --- |
| Anything read from the sofa (names, status, slots, room name, who paused) | 40 px | ≈ 6.2 mm | every state on the tablet |
| Primary command ("who presses start", game title) | 56 px | ≈ 8.7 mm | |
| Main button height | 96 px | ≈ 15 mm | |
| Secondary text (read only up close) | 28 px | ≈ 4.4 mm | never needed to play |
| Phone text / hints | 16 px / 18 px | | hand distance |

For other devices recompute `mm_per_frame_px` and keep the mm values, not the px. A rough
angular check: cap height ≥ 0.3° of visual angle at the farthest seat.

In-game HUDs follow the same rule: PolyDock draws the painted HUD 1.4x bigger inside the 16:9 area.

## 7. Typography for kids

- Thai: use a **looped** face (with head loops), easier for children learning to read: IBM Plex
  Sans Thai Looped for all Thai text (bold for names, status, buttons). Loopless Thai (Prompt,
  Kanit, Anuphan) only for brand names and English game titles.
- Latin display: a rounded, chunky face matching the game art (Fredoka for Tennis Brothers).
- Count name length in grapheme clusters, not code points ("ข้าว" = 3, limit 10); no emoji in names.
- Short sentences, verbs first, no jargon ("recenter" → "hold the phone like a racket, point at the
  screen, hold 1.5 s").
- Other scripts: apply the same rule (the most legible-for-learners variant; avoid condensed and
  italic for body copy).

## 8. Safety copy for motion games

Shown on the phone during onboarding and as a 3 s card on the shared screen before every match
(the game calls the platform's `match_starting` hook; skippable):
- Wrist strap: "Put on the strap and pull it tight. Hold firmly, never let go while swinging."
- Space: "2+ arm lengths from each other and from the TV; away from tables and breakables;
  nothing hanging from the ceiling." A doable check: "stretch your arms and turn around: touch
  nothing." Make it a read-only list, not checkboxes nobody reads.
- No strap branch: "Hold with two hands, thumbs in front, swing gently, not full arm."
- People, pets or a small sibling walk in → "hold the pause button". An adult nearby.
- 4 players: two rows, one team per row, 2 arm lengths apart.
- Low battery: tell an adult, pause before plugging in (chip < 15 %, auto-pause < 5 %).

## 9. Flow completeness checklist

A UI spec is not final until each of these has a screen (tablet and phone) or an explicit
"not needed because":

- [ ] First launch on the shared screen; first launch on a phone (and "phone cannot be the game screen")
- [ ] Empty room (0 players); join by QR / code; app not installed; other OS (iPhone)
- [ ] Camera permission explained before the OS prompt; denied → code entry
- [ ] Cannot find the room / different Wi-Fi
- [ ] Name + handedness (no default hand); slot color assigned, not chosen
- [ ] Safety + space check; no-strap alternative
- [ ] Recenter (hold to confirm)
- [ ] Waiting in the lobby; leave the lobby; who can start (any ready player / menu leader)
- [ ] Game library with one game (no carousel for one item) and space for the next
- [ ] Game info → lobby → launch (one place launches)
- [ ] The game's own menu, mode select, character select driven by phones (remote states:
      taken, locked, confirmed/waiting); menu leader + "let me choose"
- [ ] In-play phone (calm screen; special button at the thumb edge; main gauge on the HUD)
- [ ] Pause (who paused, resume, restart → confirm, exit → confirm)
- [ ] Controller lost (phone call, screen off): game pauses, countdown, rejoin, bot takes over on timeout
- [ ] Someone else disconnected (others' view)
- [ ] 5th player / room full → spectator + queue; rejoin from another device
- [ ] Low battery
- [ ] Match end: game celebration → platform sheet (play again / change game / game menu)
- [ ] Exit the game (hold + confirm on the phone, or SDK `request_exit()`)
- [ ] Adult lock for room settings (math question or PIN)
- [ ] App version mismatch → update
- [ ] Player profile (platform: name, color, hand, recent games; in-game stats belong to the game)

## 10. Platform vs game ownership

Write one table and keep it in the spec:

| Platform owns | Game owns |
| --- | --- |
| library, lobby, room code, join, slots P1–P4, slot colors, names, handedness | characters and character select, modes, HUD, in-game results art |
| pause / exit / disconnect overlays, safety card, chips in the 3:2 bands | everything inside the 16:9 game area |
| neutral avatars (slot-color circle + initial) | portraits, mascots, game icon art (must not reuse a player avatar) |

Consequences become SDK requests (min/max players per mode, game → phone UI state, match summary
signal) and need an SDK version bump.

## 11. Independent review loop and rubric

- Builder agent(s) produce the round; a **fresh** reviewer agent gets the reference images, the
  page/captures and the rubric, never the builder's own summary (it anchors the reviewer).
- Reviewer returns a /10 score, blocking issues, non-blocking issues. Findings go back to the
  builder; repeat. Track scores per round in commit messages.
- PolyDock platform UI: **4 → 6 → 6 → 7 → 8/10** across the review rounds, from E2 (4/10,
  "settings/finance app") to E7 (8/10); E5 was built "per review round 3", E8 resolved the
  reviewer's remaining short list. Each round added content life, ownership fixes or flow coverage.
  Game UI sliced from paintings needed fewer rounds; its review found behaviour bugs instead
  (tilt drift, auto-repeat, axis flip, swing-to-browse, B kicking everyone out, MSDF, audio bus).

Rubric (score each 0–2, total /10; the reviewer opens the owner's refs first, and a round that
drifts from them cannot pass however clean it looks):
1. **Fidelity:** matches the owner's references / chosen direction; nothing drifted.
2. **Legibility:** sofa sizes met; contrast ≥ 4.5:1; kids can read it.
3. **Flow:** every state in section 9 exists; one obvious next action per screen.
4. **Character:** content carries the color; no slop tells; not a SaaS dashboard.
5. **Buildability:** maps to engine primitives and real files; performance-safe on the target device.

Stop at ≥ 8 with no blocking issue, then show the owner side by side.

## 12. Hand-off: from HTML spec to engine

- Tokens → engine Theme (`.tres`): StyleBoxFlat per surface level, font sizes per role, the accent.
- Screens → scenes with the same ids (T3 lobby, C5 recenter) so QA reports can cite them.
- Keep the HTML spec and its PNG in the repo; link the ADRs; the spec page lists the work items
  with file paths.
