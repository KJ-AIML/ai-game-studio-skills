#!/usr/bin/env python3
"""Procedural game audio generator: original SFX + seamless music loops, no samples.

Trimmed, generic version of PolyDock's art-src/tennis_brothers/audio/synth.py.
Edit CUES (bottom) for your game; keep the instruments and the output stage.

  python3 -m venv /tmp/audio-venv && /tmp/audio-venv/bin/pip install numpy scipy soundfile
  /tmp/audio-venv/bin/python synth.py --out path/to/audio            # everything
  /tmp/audio-venv/bin/python synth.py --out /tmp/x --only hit        # ids starting with "hit"
  /tmp/audio-venv/bin/python synth.py --out /tmp/x --wav             # WAV only (no encoder)
  /tmp/audio-venv/bin/python synth.py --out /tmp/x --report          # print peak / loudness table

Requirements: numpy (required). Optional: scipy (proper IIR filters; otherwise an FFT
filter with the same Butterworth magnitude is used), soundfile (OGG Vorbis encoder;
otherwise ffmpeg with libvorbis; otherwise WAV only), pyloudnorm (BS.1770 loudness;
otherwise ffmpeg ebur128; otherwise an RMS ESTIMATE, labelled "~rms" in the report).

Targets (from PolyDock): SFX mono 44.1 kHz, peak -1.5 dBFS before encoding so the
decoded OGG peak stays <= -1 dBFS. Music stereo, -16 LUFS integrated, true peak
<= -1.5 dBFS, loop seam sample-exact (tail wrapped onto head). Deterministic: every
random source is seeded from the cue name, so re-running reproduces the same files
and adding a cue never changes the others.
"""
import argparse
import hashlib
import os
import shutil
import subprocess
import sys
import tempfile
import wave

import numpy as np

try:
    from scipy import signal as _sig
except ImportError:  # numpy-only fallback below
    _sig = None

SR = 44100
SFX_PEAK_DB = -1.5
MUSIC_LUFS = -16.0
MUSIC_TP_DB = -1.5

rng = np.random.default_rng(0)   # re-seeded per cue in render()


def seed_for(name):
    return int.from_bytes(hashlib.sha1(name.encode()).digest()[:4], "little")


# ---------------------------------------------------------------- primitives

def t_axis(dur):
    return np.arange(int(dur * SR)) / SR


def silence(dur):
    return np.zeros(int(dur * SR))


def hz(midi):
    return 440.0 * 2 ** ((midi - 69) / 12.0)


def noise(dur):
    return rng.uniform(-1, 1, int(dur * SR))


def fade(x, fin=0.002, fout=0.01):
    """Always fade both ends: a click at sample 0 is the most common synth bug."""
    x = x.copy()
    a, b = int(fin * SR), int(fout * SR)
    if a:
        x[:a] *= np.linspace(0, 1, a)
    if b:
        x[-b:] *= np.linspace(1, 0, b)
    return x


def lay(a, b, gb=1.0):
    n = max(len(a), len(b))
    out = np.zeros(n)
    out[:len(a)] += a
    out[:len(b)] += b * gb
    return out


def mix_at(dst, src, start_s, gain=1.0):
    i = int(start_s * SR)
    if i < 0:
        src, i = src[-i:], 0
    if i >= len(dst):
        return dst
    n = min(len(src), len(dst) - i)
    dst[i:i + n] += src[:n] * gain
    return dst


def _fft_filter(x, kind, f, order):
    """Zero-phase FFT filter with a Butterworth magnitude (numpy-only fallback)."""
    n = len(x)
    pad = int(0.05 * SR)
    X = np.fft.rfft(np.concatenate([x, np.zeros(pad)]))
    fr = np.fft.rfftfreq(n + pad, 1 / SR) + 1e-9
    if kind == "low":
        h = 1 / np.sqrt(1 + (fr / f) ** (2 * order))
    elif kind == "high":
        h = 1 / np.sqrt(1 + (f / fr) ** (2 * order))
    else:
        lo, hi = f
        h = (1 / np.sqrt(1 + (fr / hi) ** (2 * order))) * (1 / np.sqrt(1 + (lo / fr) ** (2 * order)))
    return np.fft.irfft(X * h, n + pad)[:n]


def _filt(x, kind, f, order=2):
    if _sig is not None:
        sos = _sig.butter(order, f, btype={"low": "low", "high": "high", "band": "band"}[kind], fs=SR, output="sos")
        return _sig.sosfilt(sos, x)
    return _fft_filter(x, kind, f, order)


def lp(x, f, order=2):
    return _filt(x, "low", f, order)


def hp(x, f, order=2):
    return _filt(x, "high", f, order)


def bp(x, lo, hi, order=2):
    return _filt(x, "band", [lo, hi], order)


def pitch_drop(f_end, f_extra, rate, dur):
    """Phase of a sine whose pitch falls from f_end+f_extra to f_end (thumps, kicks)."""
    t = t_axis(dur)
    return 2 * np.pi * np.cumsum(f_end + f_extra * np.exp(-t * rate)) / SR


# ---------------------------------------------------------------- instruments

def marimba(f, dur=0.8, vel=1.0, bright=1.0):
    """Wooden bar: fundamental + 3.93x and 9.2x partials that die fast + mallet click."""
    t = t_axis(dur)
    x = np.sin(2 * np.pi * f * t) * np.exp(-t * 5.5)
    x += 0.35 * bright * np.sin(2 * np.pi * f * 3.93 * t) * np.exp(-t * 22)
    x += 0.10 * bright * np.sin(2 * np.pi * f * 9.2 * t) * np.exp(-t * 60)
    click = lp(noise(0.012), 3000) * np.exp(-t_axis(0.012) * 400) * 0.25 * bright
    x[:len(click)] += click
    return fade(x * vel, 0.001, 0.02)


def kalimba(f, dur=1.0, vel=1.0):
    t = t_axis(dur)
    x = np.sin(2 * np.pi * f * t) * np.exp(-t * 3.2)
    x += 0.22 * np.sin(2 * np.pi * f * 5.4 * t) * np.exp(-t * 18)
    x += 0.08 * np.sin(2 * np.pi * f * 2.0 * t) * np.exp(-t * 6)
    return fade(x * vel, 0.001, 0.03)


def bell(f, dur=1.2, vel=1.0):
    """Soft music-box bell: inharmonic partials (ratio, amp, decay)."""
    t = t_axis(dur)
    parts = [(1.0, 1.0, 3.0), (2.76, 0.35, 6.0), (5.40, 0.15, 11.0), (8.93, 0.06, 18.0)]
    x = sum(a * np.sin(2 * np.pi * f * r * t) * np.exp(-t * d) for r, a, d in parts)
    return fade(x * vel, 0.0015, 0.03)


def pluck(f, dur=1.2, vel=1.0, bright=0.5, damp=0.996):
    """Karplus-Strong nylon pluck (ukulele-ish), vectorised one period at a time."""
    n = int(dur * SR)
    p = max(2, int(round(SR / f)))
    out = np.zeros(n + p)
    exc = lp(rng.uniform(-1, 1, p), 1200 + 5000 * bright, 1)
    out[:p] = exc - exc.mean()
    i = p
    while i < n + p:
        j = min(i + p, n + p)
        prev = out[i - p:j - p]
        prev1 = np.concatenate(([out[i - p - 1] if i - p - 1 >= 0 else 0.0], prev[:-1]))
        out[i:j] = damp * 0.5 * (prev + prev1)
        i = j
    y = lp(out[p:], 3500)
    return fade(y * vel / (np.max(np.abs(y)) + 1e-9), 0.001, 0.04)


def soft_bass(f, dur, vel=1.0):
    t = t_axis(dur)
    x = np.sin(2 * np.pi * f * t) + 0.25 * np.sin(4 * np.pi * f * t) + 0.08 * np.sin(6 * np.pi * f * t)
    return fade(x * np.minimum(1, t / 0.008) * np.exp(-t * 2.2) * vel, 0.002, 0.05)


def pad(freqs, dur, vel=1.0):
    t = t_axis(dur)
    x = np.zeros_like(t)
    for f in freqs:
        for det in (-0.004, 0.004):
            x += np.sin(2 * np.pi * f * (1 + det) * t + rng.uniform(0, 6.28))
    env = np.minimum(1, t / (dur * 0.35)) * np.minimum(1, (dur - t) / (dur * 0.35))
    return lp(x, 1400) * env * vel / (2 * len(freqs))


def shaker(dur=0.09, vel=1.0):
    t = t_axis(dur)
    return hp(noise(dur), 5000) * np.exp(-t * 45) * np.minimum(1, t / 0.006) * vel


def soft_kick(vel=1.0):
    t = t_axis(0.25)
    return fade(np.sin(pitch_drop(50, 70, 35, 0.25)) * np.exp(-t * 14) * vel, 0.001, 0.02)


def voice(f, dur, vowel="oo", glide=0.0, vib=5.5, vel=1.0):
    """Cartoon 'yay/ooh' voice: band-limited buzz through two vowel formants."""
    t = t_axis(dur)
    fr = f * (1 + glide * np.sin(np.pi * t / dur)) * (1 + 0.012 * np.sin(2 * np.pi * vib * t))
    ph = 2 * np.pi * np.cumsum(fr) / SR
    src = sum(np.sin(k * ph) / k for k in range(1, 12))
    f1, f2 = {"oo": (350, 800), "ah": (800, 1250), "ay": (550, 1900), "ee": (300, 2300)}[vowel]
    y = bp(src, f1 * 0.75, f1 * 1.3) + 0.6 * bp(src, f2 * 0.85, f2 * 1.15)
    env = np.minimum(1, t / 0.04) * np.minimum(1, (dur - t) / 0.12)
    return fade(y * env * vel, 0.005, 0.03)


def clap_one():
    t = t_axis(0.06)
    return bp(noise(0.06), rng.uniform(900, 1300), rng.uniform(2500, 3500)) * np.exp(-t * rng.uniform(70, 110))


# ---------------------------------------------------------------- SFX recipes

def sfx_hit(power=0.8, dur=0.16, pock_f=900.0):
    """Ball on strings / paddle: pitch-dropping thump + FM 'pock' + band-passed fuzz."""
    t = t_axis(dur)
    pock_f *= rng.uniform(0.94, 1.06)
    thump = np.sin(pitch_drop(170, 60, 60, dur)) * np.exp(-t * 40)
    pock = np.sin(2 * np.pi * pock_f * t + 0.6 * np.sin(2 * np.pi * pock_f * 1.5 * t)) * np.exp(-t * 55)
    fuzz = bp(noise(dur), 1200, 4200) * np.exp(-t * 90)
    return fade((0.9 * thump + 0.55 * pock + 0.5 * fuzz) * power, 0.0008, 0.02)


def sfx_bounce():
    dur = 0.16
    t = t_axis(dur)
    f = (120 + 90 * np.exp(-t * 50)) * rng.uniform(0.92, 1.08)
    body = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 32)
    tick = bp(noise(dur), 700, 2600) * np.exp(-t * 140) * 0.45
    return fade(body + tick, 0.0008, 0.02)


def sfx_step():
    t = t_axis(0.07)
    thud = np.sin(pitch_drop(rng.uniform(150, 210), 100, 80, 0.07)) * np.exp(-t * 60)
    scuff = bp(noise(0.07), 800, 3000) * np.exp(-t * 120) * 0.35
    return fade(thud + scuff, 0.0008, 0.01)


def sfx_chime(notes, gap=0.1, dur=0.8):
    """Referee / point chime: bell + marimba layered per note."""
    x = silence(dur + gap * len(notes))
    for i, m in enumerate(notes):
        mix_at(x, lay(bell(hz(m), dur * 0.8, 0.8), marimba(hz(m), dur * 0.8, 0.6), 0.5), i * gap)
    return fade(x, 0.001, 0.08)


def sfx_point(won=True):
    x = silence(1.0)
    seq = ((72, 0.0), (76, 0.09), (79, 0.18), (84, 0.27)) if won else ((76, 0.0), (72, 0.16))
    for m, st in seq:
        mix_at(x, lay(marimba(hz(m), 0.7, 0.8), kalimba(hz(m + 12), 0.5, 0.5), 0.3), st)
    if not won:   # gentle "aww", never a buzzer (kids' game)
        mix_at(x, voice(hz(64), 0.5, "ah", glide=-0.06, vel=0.35) * np.exp(-t_axis(0.5) * 2), 0.32)
    return fade(x, 0.001, 0.12)


def fanfare(notes, chord, dur, sparkle=False):
    """notes: (midi, start_s, len_s). Marimba+kalimba lead, uke strum + bass at the end."""
    x = silence(dur)
    for m, st, ln in notes:
        mix_at(x, lay(marimba(hz(m), ln + 0.5, 0.8), kalimba(hz(m + 12), ln + 0.4, 0.6), 0.45), st)
    end = notes[-1][1]
    for i, m in enumerate(chord):
        mix_at(x, pluck(hz(m), dur - end, 0.45, 0.6), end + i * 0.018)
    mix_at(x, soft_bass(hz(chord[0] - 12), dur - end, 0.5), end)
    if sparkle:
        for i, m in enumerate((96, 100, 103, 108)):
            mix_at(x, bell(hz(m), 0.6, 0.25), end + 0.05 + i * 0.07)
    return fade(x, 0.002, 0.3)


def sfx_crowd_cheer(dur=1.8, voices=9, claps=26):
    t = t_axis(dur)
    env = np.minimum(1, t / 0.15) * np.exp(-np.maximum(0, t - 0.4) * 2.2)
    x = bp(noise(dur), 500, 2500) * env * 0.25
    for _ in range(voices):
        v = voice(rng.uniform(380, 620), rng.uniform(0.3, 0.55), str(rng.choice(["ay", "ee", "ah"])),
                  glide=rng.uniform(0.08, 0.2), vib=rng.uniform(5, 8), vel=rng.uniform(0.25, 0.45))
        mix_at(x, v, rng.uniform(0.02, 0.5))
    for _ in range(claps):
        mix_at(x, clap_one() * 0.35, rng.uniform(0.15, dur - 0.4))
    return fade(x, 0.003, 0.2)


def sfx_crowd_ooh(dur=1.3, voices=7):
    x = silence(dur)
    for _ in range(voices):
        mix_at(x, voice(rng.uniform(240, 420), 1.0, "oo", glide=rng.uniform(0.1, 0.18),
                        vib=rng.uniform(4, 6), vel=rng.uniform(0.3, 0.45)), rng.uniform(0, 0.12))
    return fade(x, 0.01, 0.2)


def sfx_whoosh(dur=0.7, f0=300.0, ratio=12.0):
    """Rising band-passed noise, built block-wise, plus a quiet sine sweep."""
    t = t_axis(dur)
    n = noise(dur)
    out = np.zeros_like(n)
    blk = 512
    for i in range(0, len(n), blk):
        c = f0 * (ratio ** ((i / len(n)) ** 1.4))
        seg = n[max(0, i - 2048):i + blk]
        y = bp(seg, c * 0.7, min(c * 1.5, 16000))
        out[i:i + blk] = y[-len(n[i:i + blk]):]
    env = np.sin(np.pi * np.clip(t / dur, 0, 1)) ** 1.5
    sweep = np.sin(2 * np.pi * np.cumsum(220 * 4 ** (t / dur)) / SR) * env * 0.25
    return fade(out * env * 0.9 + sweep, 0.005, 0.05)


def sfx_ui_move():
    t = t_axis(0.06)
    return fade(marimba(hz(91), 0.06, 0.8, 0.6) + bp(noise(0.06), 1500, 5000) * np.exp(-t * 200) * 0.3, 0.0005, 0.01)


def two_note(a, b, gap=0.07, dur=0.4):
    """UI confirm (up) / back (down)."""
    x = silence(dur)
    mix_at(x, lay(marimba(hz(a), dur, 0.9), kalimba(hz(a + 12), dur * 0.7, 0.6), 0.35), 0)
    mix_at(x, lay(marimba(hz(b), dur - gap, 1.0), kalimba(hz(b + 12), (dur - gap) * 0.7, 0.6), 0.35), gap)
    return fade(x, 0.001, 0.06)


def sfx_ui_deny():
    x = silence(0.35)
    for st, m in ((0, 55), (0.13, 53)):
        mix_at(x, lp(marimba(hz(m), 0.2, 0.9, 0.3), 900), st)
    return fade(x, 0.001, 0.04)


# ---------------------------------------------------------------- music

CHORDS = {"maj7": (0, 4, 7, 11), "m7": (0, 3, 7, 10), "7": (0, 4, 7, 10), "maj": (0, 4, 7),
          "6": (0, 4, 7, 9), "sus": (0, 5, 7, 10), "m": (0, 3, 7)}


def render_loop(bpm, prog, melody, bars, swing=0.58, kick=True, lead_gain=0.5):
    """prog: [(root_midi, quality)] cycled per bar. melody: [(bar, beat, beats_len, midi)].
    Stereo. Renders `bars` bars + a tail, then adds the tail onto the head so the loop
    point is sample-exact (no click, no silence gap)."""
    beat = 60.0 / bpm
    total = bars * 4 * beat
    L, R = silence(total + 2.5), silence(total + 2.5)

    def place(x, st, pan, gain):
        mix_at(L, x, st, np.cos((pan + 1) * np.pi / 4) * gain)
        mix_at(R, x, st, np.sin((pan + 1) * np.pi / 4) * gain)

    def at(b):   # swing the off-eighths
        w = np.floor(b)
        return (w + (swing if abs(b - w - 0.5) < 1e-6 else b - w)) * beat

    for bar in range(bars):
        root, q = prog[bar % len(prog)]
        tones = [root + i for i in CHORDS[q]]
        bs = bar * 4
        place(soft_bass(hz(root - 24), beat * 1.8, 0.8), at(bs), 0.0, 0.55)
        place(soft_bass(hz(root - 24 + (7 if bar % 4 != 3 else 5)), beat * 1.6, 0.6), at(bs + 2), 0.0, 0.5)
        voicing = [m + 12 for m in tones]
        for b, v, d in [(0, 1.0, 1), (1, 0.7, 1), (1.5, 0.45, -1), (2.5, 0.5, -1), (3, 0.65, 1), (3.5, 0.4, -1)]:
            notes = voicing if d > 0 else list(reversed(voicing[1:]))
            for k, m in enumerate(notes):
                place(pluck(hz(m), beat * 1.6, v * rng.uniform(0.85, 1.0) * 0.32, 0.35 + 0.15 * rng.random()),
                      at(bs + b) + k * 0.011 + rng.uniform(0, 0.004), -0.35, 1.0)
        for e in range(8):
            place(shaker(0.08, 0.22 if e % 2 else 0.14), at(bs + e * 0.5), 0.45, 1.0)
        if kick:
            for b in (0, 2):
                place(soft_kick(0.55), at(bs + b), 0.0, 1.0)
        place(pad([hz(m) for m in tones], 4 * beat + 0.4, 0.9), max(0.0, at(bs) - 0.05), 0.0, 0.35)

    for bar, b, ln, m in melody:
        x = lay(marimba(hz(m), max(0.5, ln * beat + 0.4), 0.9), kalimba(hz(m + 12), 0.6, 0.6), 0.25)
        place(x, at(bar * 4 + b), 0.3, lead_gain)

    for d, g in ((0.11, 0.18), (0.173, 0.14), (0.29, 0.09)):   # cheap stereo "room"
        k = int(d * SR)
        L[k:] += R[:-k] * g
        R[k:] += L[:-k] * g * 0.9
    L, R = lp(L, 9000), lp(R, 9000)   # filter BEFORE the wrap (no filter-state seam)
    n = int(total * SR)
    L[:len(L) - n] += L[n:]
    R[:len(R) - n] += R[n:]
    return np.stack([L[:n], R[:n]], axis=1)


def melody_from(phrases):
    """[(start_bar, [(midi|None, beats), ...])] -> [(bar, beat, len, midi)]."""
    out = []
    for bar0, notes in phrases:
        pos = 0.0
        for m, ln in notes:
            if m is not None:
                out.append((bar0 + int(pos // 4), pos % 4, ln, m))
            pos += ln
    return out


def music_demo():
    """C major, 100 BPM, 8 bars (~19 s). Real loops in PolyDock are 28-32 bars (67-87 s)."""
    prog = [(60, "6"), (57, "m7"), (53, "maj7"), (55, "sus")]
    N = None
    a = [(N, 2), (76, 1), (79, 1), (N, 2), (81, 1), (79, 1), (N, 2), (77, 1), (76, 1), (74, 2), (N, 2),
         (N, 2), (72, 1), (74, 1), (N, 2), (76, 1), (74, 1), (N, 2), (72, 1), (71, 1), (72, 4)]
    return render_loop(100, prog, melody_from([(0, a)]), 8, kick=False, lead_gain=0.4)


# ---------------------------------------------------------------- output stage

def write_wav(path, x):
    x = np.clip(x, -1, 1)
    ch = 1 if x.ndim == 1 else x.shape[1]
    with wave.open(path, "wb") as w:
        w.setnchannels(ch)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes((x * 32767).astype("<i2").tobytes())


def write_ogg(path, x, quality):
    """Vorbis quality 0..10 (PolyDock: SFX ~4, music ~3). Returns False if no encoder."""
    try:
        import soundfile as sf
        sf.write(path, np.clip(x, -1, 1).astype(np.float32), SR, format="OGG", subtype="VORBIS",
                 compression_level=1.0 - quality / 10.0)
        return True
    except ImportError:
        pass
    # ffmpeg only if built with libvorbis (Homebrew's bottle ships just the experimental
    # native "vorbis" encoder, which sounds worse; we do not use it).
    if shutil.which("ffmpeg") and "libvorbis" in subprocess.run(
            ["ffmpeg", "-hide_banner", "-encoders"], capture_output=True, text=True).stdout:
        with tempfile.TemporaryDirectory() as td:
            w = os.path.join(td, "x.wav")
            write_wav(w, x)
            r = subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", w, "-c:a", "libvorbis",
                                "-q:a", str(quality), path], capture_output=True, text=True)
            return r.returncode == 0
    if not getattr(write_ogg, "warned", False):
        write_ogg.warned = True
        print("note: no Vorbis encoder (pip install soundfile); writing WAV instead", file=sys.stderr)
    return False


def loudness(x):
    """(integrated LUFS, method). Method 'bs1770' or 'ffmpeg' is real; '~rms' is an estimate
    (no K-weighting, no gating) and can be off by several dB on bass-heavy material."""
    try:
        import pyloudnorm as pyln
        return pyln.Meter(SR).integrated_loudness(x), "bs1770"
    except ImportError:
        pass
    if shutil.which("ffmpeg"):
        with tempfile.TemporaryDirectory() as td:
            w = os.path.join(td, "m.wav")
            write_wav(w, x)
            err = subprocess.run(["ffmpeg", "-hide_banner", "-i", w, "-af", "ebur128", "-f", "null", "-"],
                                 capture_output=True, text=True).stderr
            lines = [ln for ln in err.splitlines() if ln.strip().startswith("I:")]
            if lines:
                return float(lines[-1].split()[1]), "ffmpeg"
    rms = np.sqrt(np.mean(np.square(x)) + 1e-12)
    return 20 * np.log10(rms) - 0.691 + (3.0 if x.ndim == 2 else 0.0), "~rms"


def peak_db(x):
    return 20 * np.log10(np.max(np.abs(x)) + 1e-12)


def finish_sfx(x):
    x = x - np.mean(x)                                  # no DC offset
    return x / (np.max(np.abs(x)) + 1e-9) * 10 ** (SFX_PEAK_DB / 20)


def finish_music(st):
    # Stateless tanh saturation lowers crest factor so -16 LUFS fits under the peak
    # ceiling; no compressor attack/release state, so the loop seam stays exact.
    # PolyDock's full arrangements reached -16 at drive 1.2; sparse loops need more,
    # so raise the drive until the static gain is no longer peak-limited.
    st = st / (np.max(np.abs(st)) + 1e-9)
    for drive in (1.2, 1.6, 2.0, 2.5, 3.0):
        y = np.tanh(drive * st) / np.tanh(drive) * 0.7
        lufs, _ = loudness(y)
        gain = min(MUSIC_LUFS - lufs, MUSIC_TP_DB - peak_db(y))   # static gain only
        if MUSIC_LUFS - lufs <= MUSIC_TP_DB - peak_db(y):
            break
    else:
        print("warning: music is peak-limited at %.1f LUFS; thin the arrangement or lower the target"
              % (lufs + gain), file=sys.stderr)
    return y * 10 ** (gain / 20)


# ---------------------------------------------------------------- cue table
# id -> (kind, render fn). Variants are separate ids with a _N suffix; the runtime bank
# groups them. Each cue gets its own seed from its name (stable across edits).

CUES = {
    "hit_soft_1": ("sfx", lambda: sfx_hit(0.55, 0.10, 700)),
    "hit_soft_2": ("sfx", lambda: sfx_hit(0.55, 0.10, 700)),
    "hit_1": ("sfx", lambda: sfx_hit(0.8, 0.16, 900)),
    "hit_2": ("sfx", lambda: sfx_hit(0.8, 0.16, 900)),
    "hit_3": ("sfx", lambda: sfx_hit(0.8, 0.16, 900)),
    "bounce_1": ("sfx", sfx_bounce),
    "bounce_2": ("sfx", sfx_bounce),
    "step_1": ("sfx", sfx_step),
    "step_2": ("sfx", sfx_step),
    "call_out": ("sfx", lambda: sfx_chime([79, 72], gap=0.2)),
    "point": ("sfx", lambda: sfx_chime([79, 84], gap=0.1)),          # neutral (PvP)
    "point_won": ("sfx", lambda: sfx_point(True)),
    "point_lost": ("sfx", lambda: sfx_point(False)),
    "game_win": ("sfx", lambda: fanfare([(72, 0, .1), (76, .1, .1), (79, .2, .1), (84, .32, .3)], [60, 64, 67, 72], 1.6)),
    "match_win": ("sfx", lambda: fanfare([(67, 0, .14), (72, .3, .14), (76, .46, .14), (79, .62, .22), (84, .9, .5)],
                                         [60, 64, 67, 72, 76, 79], 3.0, True)),
    "crowd_cheer_1": ("sfx", sfx_crowd_cheer),
    "crowd_ooh": ("sfx", sfx_crowd_ooh),
    "special_whoosh": ("sfx", sfx_whoosh),
    "ui_move": ("sfx", sfx_ui_move),
    "ui_confirm": ("sfx", lambda: two_note(76, 83)),
    "ui_back": ("sfx", lambda: two_note(79, 72, 0.07, 0.35)),
    "ui_deny": ("sfx", sfx_ui_deny),
    "music_demo": ("music", music_demo),
}


def render(name):
    global rng
    rng = np.random.default_rng(seed_for(name))
    kind, fn = CUES[name]
    x = fn()
    return kind, (finish_sfx(x) if kind == "sfx" else finish_music(x))


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--out", required=True, help="output dir (sfx/ and music/ are created inside)")
    ap.add_argument("--only", default="", help="render only ids starting with this prefix")
    ap.add_argument("--wav", action="store_true", help="write WAV instead of OGG")
    ap.add_argument("--report", action="store_true", help="print duration / peak / loudness per file")
    a = ap.parse_args()
    if _sig is None:
        print("note: scipy missing, using FFT filters (output differs slightly from the scipy build)", file=sys.stderr)
    for name in CUES:
        if not name.startswith(a.only):
            continue
        kind, x = render(name)
        d = os.path.join(a.out, "sfx" if kind == "sfx" else "music")
        os.makedirs(d, exist_ok=True)
        ext = "wav"
        if not a.wav and write_ogg(os.path.join(d, name + ".ogg"), x, 4 if kind == "sfx" else 3):
            ext = "ogg"
        else:
            write_wav(os.path.join(d, name + ".wav"), x)
        line = "%-6s %-16s %6.2fs  .%s" % (kind, name, len(x) / SR, ext)
        if a.report:
            line += "  peak %6.2f dBFS" % peak_db(x)
            if len(x) >= 0.4 * SR:   # BS.1770 gating blocks are 400 ms; shorter clips read -70
                lufs, how = loudness(x)
                line += "  %6.1f LUFS (%s)" % (lufs, how)
            else:
                line += "  (too short for LUFS)"
        print(line)


if __name__ == "__main__":
    main()
