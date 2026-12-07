# Synth recipes

All recipes are numpy at 44.1 kHz, mono for SFX, stereo for music. Source of truth in PolyDock:
`art-src/tennis_brothers/audio/synth.py` (663 lines). The generic version is
`../scripts/synth.py`. Numbers below are the shipped values; treat them as starting points.

Notation: `t` = time axis in seconds, `f` = fundamental Hz, `hz(midi) = 440·2^((m-69)/12)`,
`env = exp(-t·d)` = exponential decay with rate `d` (higher = shorter; d=5.5 ≈ 0.4 s to -20 dB).

## Building blocks

| Helper | What | Why |
| --- | --- | --- |
| `fade(x, fin, fout)` | linear fade in/out | removes clicks at both ends; every recipe ends with it |
| `lay(a, b, gb)` | sum padded to the longer | layer two instruments for one note |
| `mix_at(dst, src, start_s, gain)` | add at a time offset, clipped to dst | sequences, chords, crowds |
| `lp/hp/bp` | Butterworth, order 1–2 (scipy `sosfilt`) | softening; the generic script falls back to an FFT filter with the same magnitude |
| `pitch_drop(f_end, f_extra, rate)` | phase of a sine falling from f_end+f_extra to f_end | thumps, kicks, bounces: the drop is what reads as "impact" |
| `noise(dur)` | uniform noise from the seeded `rng` | every random source is seeded |

Determinism: PolyDock seeds one global `rng` (seed 7) and per-variant generators
(`default_rng(100 + seed)` for hits, `200 +` bounces, `300 +` cheers, `600 +` steps). The generic
script seeds `rng` from a hash of the cue name, so adding or reordering cues does not change others.

## Tonal instruments

### Marimba (wooden bar) — the house sound
```
x  = sin(2π f t)·exp(-5.5 t)
x += 0.35·bright·sin(2π·3.93 f·t)·exp(-22 t)     # bar's 2nd mode (~4th partial), dies fast
x += 0.10·bright·sin(2π·9.2 f·t)·exp(-60 t)      # 3rd mode, very short
x[:12 ms] += lp(noise, 3 kHz)·exp(-400 t)·0.25·bright   # mallet click
fade(x·vel, 1 ms, 20 ms)
```
`bright` 0.3–0.6 for UI and muted "deny"; 1.0 for leads. Inharmonic ratios (3.93, 9.2) are what
make it wood rather than an organ.

### Kalimba
```
sin(2π f t)·exp(-3.2 t) + 0.22·sin(2π·5.4 f t)·exp(-18 t) + 0.08·sin(2π·2 f t)·exp(-6 t)
```
Layer one octave above a marimba note at gain 0.25–0.5 for a sparkly attack.

### Music-box bell
Partials (ratio, amp, decay): (1.0, 1.0, 3), (2.76, 0.35, 6), (5.40, 0.15, 11), (8.93, 0.06, 18).
High notes (MIDI 84–108) for sparkles; layered with marimba on the same pitch for referee chimes.

### Ukulele pluck (Karplus-Strong)
Period `p = SR/f` samples; excitation = low-passed noise burst (cutoff 1200 + 5000·bright Hz,
mean removed); each new period = `damp · 0.5 · (prev + prev shifted by one)`, `damp` 0.996;
final low-pass 3.5 kHz; normalize. Vectorised one period at a time (a per-sample Python loop is
~100× slower). Strum = notes offset by 11–18 ms, down-strum low→high, up-strum reversed.

### Soft bass, pad, shaker, soft kick
- Bass: f + 0.25·2f + 0.08·3f, 8 ms attack, decay 2.2.
- Pad: each chord tone as two sines detuned ±0.4% with random phase, low-pass 1.4 kHz, slow
  trapezoid envelope (35% in, 35% out).
- Shaker: high-pass 5 kHz noise, 6 ms attack, decay 45; eighths at 0.14/0.22 alternating.
- Soft kick: `pitch_drop(50, 70, 35)` with decay 14 (no click layer: "felt", not "punch").

### Cartoon voice ("yay", "ooh", "aww")
Band-limited buzz (11 harmonics, 1/k) with vibrato (1.2%, 4–8 Hz) and a pitch glide, through two
band-passes at vowel formants: oo (350, 800), ah (800, 1250), ay (550, 1900), ee (300, 2300).
Envelope 40 ms in, 120 ms out. A falling-glide "ah" at gain 0.35 is the "aww" in `point_lost`:
sympathetic, never a buzzer (kids' audience).

## SFX

| Id | Recipe | Key numbers |
| --- | --- | --- |
| `hit_soft/hit/hit_power_N` | thump `pitch_drop(170, 60, 60)`·exp(-40 t) + FM pock `sin(2π fp t + 0.6 sin(2π·1.5 fp t))`·exp(-55 t) + bp(1.2–4.2 kHz) fuzz·exp(-90 t); mix 0.9/0.55/0.5 | (vel, pock Hz, dur): soft (0.55, 700, 0.10), normal (0.8, 900, 0.16), power (1.0, 1050, 0.24); pock ±6% per variant; power adds an "air puff" bp 0.6–2.4 kHz Gaussian at 50 ms and slower thump decay 28 |
| `bounce_N` | pitch 120+90·exp(-50 t), ±8% per variant, decay 32 + bp 0.7–2.6 kHz tick decay 140 | 0.16 s |
| `step_N` | thump 150–210 Hz with a 60% upward blip, decay 60 + scuff bp 0.8–3 kHz | 0.07 s, mixed at -22 dB with ±12% pitch |
| `net` | bp 0.3–1.8 kHz noise with 23 Hz flutter + 140 Hz thud, 9 Hz wobble | 0.45 s |
| `call_out` | bell+marimba MIDI 79 then 72 at +0.2 s (descending fifth "ding-dong") | friendly referee |
| `call_fault` | two chirps (0.14 s, 0.26 s) of 1.85 kHz sine with a 28 Hz square trill ±1.5% + breath bp 1.5–3 kHz, low-passed 2.6 kHz | "pea whistle, not shrill"; mixed at -11 dB |
| `perfect` | bells 84, 88, 91, 96 every 55 ms + hp 6 kHz shimmer with 17 Hz tremolo | timing reward |
| `point_won` | marimba+kalimba arpeggio 72-76-79-84 at 90 ms steps | rising = good |
| `point_lost` | 76 → 72 + "aww" voice | falling, gentle |
| `point` | bell+marimba 79 → 84 at 100 ms | neutral PvP: neither happy nor sad |
| `game_win` / `set_win` / `match_win` | `fanfare(notes, chord, dur, sparkle)`: lead line, then uke strum of the chord + bass on the last note; set/match add bell sparkle; match adds soft kicks on beats and 10 shaker hits | 1.6 s / 2.2 s / 3.4 s |
| `crowd_cheer_N` | bp 0.5–2.5 kHz noise bed (attack 0.15 s, decay after 0.4 s) + 9 voices (380–620 Hz, ay/ee/ah, upward glide) + 26 claps | 1.8 s, seeds 300+N |
| `crowd_ooh` | 7 "oo" voices 240–420 Hz, glide up, within 120 ms | 1.3 s |
| `crowd_clap` | 40 claps (bp noise, random 0.9–1.3 / 2.5–3.5 kHz band, decay 70–110) with start times skewed early (`u^1.3`) | 1.6 s |
| `special_ready` | pad maj7 + rising bells 79…95 + rising hp 7 kHz air | 1.4 s |
| `special_whoosh` | 512-sample blocks of noise band-passed at a centre rising 300 Hz → 3.6 kHz (`300·12^(p^1.4)`), sin^1.5 envelope + 220→880 Hz sine sweep at 0.25 | 0.7 s |
| `ui_move` | marimba MIDI 91, 60 ms, bright 0.6 + tiny noise tick | mixed -10 dB, ±5% pitch |
| `ui_confirm` / `ui_back` | `two_note(76, 83)` up / `two_note(79, 72)` down, 70 ms apart | |
| `ui_deny` | two muted marimba boops 55 → 53, low-passed 900 Hz | "uh-uh", not an error buzzer |
| `ui_soon` | kalimba 79-74-81 (question shape) | "coming soon" tiles |
| `countdown_tick` / `countdown_go` | marimba 81 + bell 93 / marimba 88 + bell 100 + uke strum | the tick also plays at the serve toss apex to help timing |

Design heuristics that came out of the project:
- Rising = success, falling = miss, same-pitch/up-a-fourth = neutral.
- Keep harsh energy out: low-pass whistles and clicks; no square/saw buzzers.
- Information first, decoration second: a hit's loudness/pitch tracks shot power
  (`pitch = lerp(0.96, 1.05, power)` at play time), bounces quieter each dribble.

## Music loops

`render_song(bpm, prog, melody, bars, lead, density, seed, swing=0.58, kick, lead_gain)`:

- Progression cycled per bar, chord qualities maj7/m7/7/6/sus/maj/m.
- Bass: root two octaves down on beat 1, fifth on beat 3 (fourth on every 4th bar = walk-up).
- Uke strum pattern D . D U . U D U with per-strum velocity, 11 ms roll, random 0–4 ms humanize;
  sparser pattern when `density < 1`.
- Shaker eighths, soft kick on 1 and 3 (off for the match loop: lighter under gameplay).
- Pad under every bar at gain 0.35; melody marimba (+kalimba octave) or kalimba (+bell octave).
- Swing: off-eighths land at 0.58 of the beat.
- "Room": three cross-fed stereo echoes (110, 173, 290 ms at 0.18/0.14/0.09), then low-pass 9 kHz.
- Seamless loop: render `bars` + 2.5 s tail, apply all filters, then `L[:tail] += L[n:]`, cut at n.

PolyDock tracks: `music_menu` F major 88 BPM 32 bars ≈ 87 s (Fmaj7 Dm7 Bbmaj7 C7sus | Am7 Dm7 Gm7
C7, marimba lead, AABA-ish melody); `music_match` C major 100 BPM 28 bars ≈ 67 s (C6 Am7 Fmaj7
Gsus | Em7 Am7 Dm7 G7, kalimba lead, no kick, sparser). Tests require loops of 60–90 s: long
enough not to grate, short enough for the budget.

Melodies are written as phrases of `(midi|None, beats)` and flattened by `melody_from`, which
keeps composing readable and editable by a human.

## Output stage

- SFX: subtract mean, normalize to -1.5 dBFS, Vorbis via libsndfile (`soundfile`,
  `compression_level` 0.6 ≈ q4). Decoded peak verified ≤ -1 dBFS.
- Music: normalize, `tanh(1.2x)/tanh(1.2)·0.7`, measure with `ffmpeg -af ebur128=peak=true`,
  static gain `min(-16 - LUFS, -1.5 - truepeak)`, Vorbis `compression_level` 0.7 (≈ q3).
  If the gain is peak-limited, the loop is too spiky: raise the drive (the generic script steps
  1.2 → 3.0) or thin the arrangement.
- Homebrew ffmpeg ships only the experimental native `vorbis` encoder, not `libvorbis`; use
  `soundfile` for encoding and ffmpeg only for measuring.
