# Rules, scoring, special meter, bots, doubles, presentation

Worked example: `logic/line_calls.gd`, `logic/match_score.gd`, `logic/special_meter.gd`,
`logic/bot_brain.gd`, `logic/match_modes.gd`, `main.gd` (`_point_over`, `_separate_partners`,
`_prepare_serve`, `_gain`, `_end_match`), `audio/match_audio.gd`. Design docs:
`docs/games/tennis_brothers/{design,modes,2v2-plan}.md`.

## 1. Modes and slots

| id | near side (backs to screen) | far side | humans min/max |
| --- | --- | --- | --- |
| `1vbot` | P1 | bot | 1/1 |
| `1v1` | P1 | P2 | 2/2 |
| `2vbot` | P1 + P3 | bot + bot | 2/2 |
| `2v2` | P1 + P3 | P2 + P4 | 4/4 |
| `1b_1b` | P1 + bot | P2 + bot | 2/2 |

- Odd slots near, even slots far. Empty slots are bots in **neutral grey** (never a player color).
- **Slot ≠ phone**: `set_match_setup({mode, near:[slots], far:[slots], bots:{slot: animal},
  animals:{slot: animal}, players:{slot: phone_id}})`. In 2vbot phone P2 plays slot 3. Every lookup
  from a swing goes phone → slot; every haptic goes slot → phone.
- A phone that drops keeps its slot; a stand-in bot plays it until the phone is back
  (`_pd_player_changed`, `connected=false/true`). If it drops while its ball is pending, the bot takes
  that ball immediately.
- The game picks the mode (game menu), not the platform; the game tells the lobby min/max players.

## 2. Line calls (ITF)

Lines are painted **inside** the boundary, so court dimensions are outer edges; a ball is IN if any
part touches: centre within boundary + ball radius (0.033 m).

```text
rally_call(x, z, receiving_side, doubles):
    wrong half (z·sign < 0) → NET            # bounced on the hitter's own side
    |x| > half_width(+alleys if doubles) + r → WIDE
    |z| > 11.885 + r → LONG
    else IN
serve_call(x, z, server_side, deuce_court):
    wrong half → NET;  |z| > 6.40 + r → LONG
    box is diagonal: box_x = −server_right × (deuce ? 1 : −1), server_right = +1 near / −1 far
    cx = x·box_x;  cx < −line_w/2 − r → WIDE (crossed the centre service line);  cx > 4.115 + r → WIDE
```

Doubles alleys count only when **both** sides have two players. Called balls stop where they bounced
(no rolling through the net, no further bounce events) and hide after 0.35 s.

Court: 23.77 × 8.23 (singles) / 10.97 (doubles), service line 6.40 from the net, net 0.914 centre /
1.07 posts. Test boundary cases at ±radius, on the line, centre service line, both sides, both courts.

## 3. Scoring

```gdscript
func point_won(team) -> {game, set, match}:
    points[team] += 1
    if points[team] < 4 or points[team] - points[other] < 2: return    # deuce/advantage
    game: points = [0,0]; games[team] += 1; serve_turns[serving]++; serving = 1 - serving
    if games[team] < games_per_set or (win_by_two and lead < 2): return
    set: history.append(games); games = [0,0]; sets[team] += 1
    if sets[team] >= sets_to_win: match, winner = team
point_text: "0","15","30","40", "AD" for the advantage team; DEUCE when ≥ 3 all and equal
server_slot(team_slots) = team_slots[serve_turns[serving_team] % size]   # doubles rotation
deuce_court() = (points[0] + points[1]) % 2 == 0
```

Kids' defaults: first to 2 games, one set, no tie-break, far side serves first (humans receive
first). Make win-by-two and best-of-three switches, not forks. Results screen shows the winner's
score first (QA1-23 "FINAL 0 - 2" when team 2 won).

## 4. Special meter (one per team)

| Event | Gain |
| --- | --- |
| Human PERFECT hit / good hit | +0.25 / +0.12 |
| Bot hit | +0.08 |
| Each hit from the 4th in a rally | +0.04 |
| Winner (opponent could not return) | +0.15 |

Anti-snowball and fairness rules:
- An **all-bot** team gets no winner bonus from a child's miss.
- A bot spends the team special only on an all-bot team; it never spends a human teammate's.
- No `special_changed` spam once full; `special_ready` once when it fills (+ CHARGE haptic to the team).
- The special shrinks the receiver's window (0.7×) instead of being unreturnable.
- Meter position on the HUD next to its team panel (QA1-16: diagonal placement confused kids).

## 5. Bots that kids can beat

Per incoming ball:

```gdscript
difficulty = clamp(0.45·pace + 0.30·wide + 0.15·deep + spin, 0, 1)
  pace = clamp((1.35 − flight_time)/0.6)   wide = clamp((|contact.x − home.x| − 1)/2.5)
  deep = clamp((|contact.z| − (11.885 − 0.5))/2)   spin = 0.25 for topspin/slice
miss = clamp(miss_base + miss_per_difficulty · difficulty, 0, 0.95)
r < miss → MISS (no plan; the miss is called at contact time, the bot still swings at air)
r < miss + weak → WEAK return (power 0.15, centre lane, flat or lob)
else NORMAL (random lane, power 0.35–0.75, shot mix 3 flat : 2 topspin : 1 slice : 1 lob,
             7 % chance of an error offset like a human's → ~2 % of bot shots land out in singles)
```

| Level | miss_base | per difficulty | weak | run m/s |
| --- | --- | --- | --- | --- |
| friendly (default) | 0.04 | 0.20 | 0.30 | 6.0 |
| normal | 0.02 | 0.10 | 0.15 | 6.5 |
| hard | 0.01 | 0.05 | 0.05 | 7.0 |
| wall (tests / ball machine) | 0 | 0 | 0 | 7.0 |

The bot must physically reach its stand point (≤ 0.5 m at contact) or it misses. Bots get no
hit-window: they're planned exactly (timing spread ±40 ms is cosmetic).

**Tune by measured win rate** (statistical test, seeded): simulated kid with ±150 ms timing and
10 % whiffs vs friendly → 30–70 % of points (shipped 42–45 %); perfect timing ~89 % (→ offer
"normal" next); beginner ±320 ms, 15 % whiffs → 14–19 %; four bots → ~22 s per point; average
rally ~12 s per point. Auto-move means a kid only loses points by timing, so the bot's per-shot
miss rate must be close to a kid's.

## 6. Doubles positioning

- Each side's players own screen-x halves (`zone` ±1, home x = ±2.2 m). The receiver for a ball is
  the one whose half the contact falls in.
- Partners never closer than `PARTNER_MIN_SEP = 1.0 m`: if closer, push both apart by half the
  overlap each tick (sideways by zone). **If they are crossing** (each heading to the other's side),
  push front/back instead, so they pass rather than block.
- When the server must change halves (deuce ↔ ad), the server walks along the baseline and the
  partner goes **to the net on the other half** (`PARTNER_NET_Z = 4.5 m`); halves/homes follow for
  the rest of the point.
- The toss waits for the server to be on the spot (≤ 0.15 m), with a 2.5 s fallback placement.

Failure history: walked through each other 34 times in 27 points (QA1-08) → sideways separation →
deadlock mid-court, running in place 2.3 s, serve from the wrong half 3–4 / 35 (QA1-21) → net-path
partner + crossing rule + wait-for-spot → 0 off-spot serves, no stall > 0.3 s over 240 s.

Labels: one P badge per player; when far partners are close, badges overlap ("P4P2"): offset them.

## 7. Signals for HUD, audio, haptics

Emit from gameplay, once per event, with everything consumers need:

| Signal | Payload | Consumers |
| --- | --- | --- |
| `match_started()` | | music, banner "PLAY!" |
| `serve_toss(slot, apex_ms, window_ms)` | human toss only | toss cue, ring |
| `ball_hit(slot, shot, power, grade, pos)` | grade −1 for serves/bots | hit sound by power, trail color |
| `ball_bounced(pos, index)` | | bounce sound |
| `ball_net_touch(pos)` | | net sound |
| `call_made(kind, info)` | out / net / fault / double_fault + side, slot, call, x, z, serve_no | umpire voice, landing mark |
| `point_ended(winner_side, reason, {game,set,match,pvp})` | reason miss / winner / out / net / double_fault | point cue, banner, crowd |
| `special_changed / special_ready / special_fired` | team (, slot) | meter, charge cue |
| `match_ended(summary)` | mode, winner team/slots/phones, final, sets, time | results screen, fanfare |

Rules:
- Never derive cues from UI strings (QA1-20: audio matched `ends_with(" WIN!")`; the text became
  "TEAM 1 WINS!" and the fanfare vanished; PvP points went silent).
- One trigger per cue: the countdown "go" played twice when both the select screen's start button
  and the "PLAY!" banner fired it (QA1-14).
- Wording from the child's side: sad cue only when a human team lost to an all-bot team; PvP →
  "P2 POINT!" in the winner's color; a bot's miss → "WINNER!".
- Banner text must be true: "swing to play again" was shown while swings were locked and the results
  screen took over (QA1-13). Same words on banner and results.
- Banners and feedback text must not cover players or slot badges (QA1-15); text that must fit
  ("CAPYBARA") gets measured, not clipped (QA1-12).
- Portraits / names come from the character actually chosen per slot (QA1-11: every portrait was the
  red panda).

## 8. Haptic map

| Moment | Pattern | Who |
| --- | --- | --- |
| Your hit | HIT, intensity 0.4 + 0.6 × power, 60 ms | the hitter's phone |
| Point lost | TAP 0.5, 80 ms | every human phone on the losing side |
| Meter full | CHARGE 0.8, 250 ms | the team's phones |
| Special fired | HEAVY 1.0, 200 ms | the team's phones |
| Match over | HEAVY 1.0, 300 ms | everyone (player id 0) |
| Served in for you after 2 dropped tosses | TAP 0.6, 60 ms | the server |

Test: in 2vbot with phone 2 on slot 3, the HIT buzz goes to phone 2 and losing a point taps phones
[1, 2], never "3".

## 9. Kid-friendly defaults checklist

Auto-move on; power floor; forgiving ease-out power curve; land-in assist; far-side window; first
serve assist; dropped toss never a fault; short sets; friendly bots at ~45 %; big drawn ball (3.4×);
landing ring with in-window flash; readable from 1.5 m on an 11" screen (≥ 40 px text at 3:2);
restart only by players; no punishment wording against siblings.
