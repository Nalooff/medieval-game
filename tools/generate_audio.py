#!/usr/bin/env python3
"""Génère les sons et musiques du jeu (synthèse procédurale, domaine public CC0).

Usage (depuis la racine du projet) :  python3 tools/generate_audio.py
Dépendances : numpy, scipy, ffmpeg (avec libvorbis).
Sortie : assets/audio/{sfx,music,ambience}/*.ogg  (noms attendus par scripts/autoload/audio_manager.gd)
Tout est SYNTHÉTISÉ (aucun échantillon tiers) : musique de style médiéval (mode dorien / éolien,
luth pincé, flûte, bourdon, tambour sur cadre). Remplace ces fichiers par de vrais enregistrements
(voir CREDITS.md) en gardant les mêmes noms pour améliorer la qualité.
"""
import os, subprocess, tempfile
import numpy as np
from scipy import signal
from scipy.io import wavfile

SR = 44100
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "audio")
rng = np.random.default_rng(20260)


# ----------------------------------------------------------------- utilitaires
def t_axis(dur):
    return np.arange(int(dur * SR)) / SR


def adsr(n, a=0.01, d=0.1, s=0.7, r=0.1):
    a_n, d_n, r_n = int(a * SR), int(d * SR), int(r * SR)
    s_n = max(n - a_n - d_n - r_n, 0)
    env = np.concatenate([
        np.linspace(0, 1, a_n, endpoint=False),
        np.linspace(1, s, d_n, endpoint=False),
        np.full(s_n, s),
        np.linspace(s, 0, r_n),
    ])
    if len(env) < n:
        env = np.pad(env, (0, n - len(env)))
    return env[:n]


def lowpass(x, fc, order=2):
    b, a = signal.butter(order, fc / (SR / 2), "low")
    return signal.lfilter(b, a, x)


def highpass(x, fc, order=2):
    b, a = signal.butter(order, fc / (SR / 2), "high")
    return signal.lfilter(b, a, x)


def bandpass(x, lo, hi, order=2):
    b, a = signal.butter(order, [lo / (SR / 2), hi / (SR / 2)], "band")
    return signal.lfilter(b, a, x)


def noise(dur):
    return rng.standard_normal(int(dur * SR))


def normalize(x, peak=0.89):
    m = np.max(np.abs(x))
    return x / m * peak if m > 0 else x


def reverb(x, seconds=1.8, wet=0.25):
    n = int(seconds * SR)
    ir = rng.standard_normal(n) * np.exp(-np.arange(n) / (SR * seconds / 5.0))
    ir = lowpass(ir, 5000)
    ir[0] = 0
    wetsig = signal.fftconvolve(x, ir)[: len(x) + n]
    wetsig = wetsig / (np.max(np.abs(wetsig)) + 1e-9) * np.max(np.abs(x)) * 1.0
    out = np.zeros(len(wetsig))
    out[: len(x)] += x * (1.0 - wet)
    out += wetsig * wet
    return out


def fold_loop(x, length):
    """Replie la queue (au-delà de `length`) sur le début : boucle sans coupure."""
    head = x[:length].copy()
    tail = x[length:]
    head[: len(tail)] += tail[: length]
    return head


def crossfade_loop(x, fade):
    """Rend un signal bouclable par fondu enchaîné fin -> début."""
    n = len(x) - fade
    out = x[:n].copy()
    w = np.linspace(0, 1, fade)
    out[:fade] = out[:fade] * w + x[n:] * (1 - w)
    return out


def save(x, folder, name, stereo_width=0.0):
    x = normalize(x)
    if stereo_width > 0:
        d = int(0.012 * SR)
        left = x
        right = np.concatenate([np.zeros(d), x[:-d]]) * (1 - stereo_width * 0.3)
        data = np.stack([left, right], axis=1)
    else:
        data = x
    pcm = (np.clip(data, -1, 1) * 32767).astype(np.int16)
    out_dir = os.path.join(ROOT, folder)
    os.makedirs(out_dir, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        wav = os.path.join(tmp, "x.wav")
        wavfile.write(wav, SR, pcm)
        out = os.path.join(out_dir, name + ".ogg")
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", wav, "-c:a", "libvorbis", "-q:a", "4", out], check=True)
    print("OK", folder, name, "%.1fs" % (len(x) / SR))


# ----------------------------------------------------------------- instruments
def midi_hz(m):
    return 440.0 * 2 ** ((m - 69) / 12.0)


def pluck(freq, dur, decay=0.996, bright=0.5):
    """Corde pincée (luth) : Karplus-Strong vectorisé par filtre récursif."""
    n = int(dur * SR)
    period = max(int(round(SR / freq)), 2)
    x = np.zeros(n)
    burst = rng.uniform(-1, 1, period)
    burst = lowpass(burst, 2000 + 6000 * bright)
    x[:period] = burst
    a = np.zeros(period + 2)
    a[0] = 1.0
    a[period] = -decay * 0.5
    a[period + 1] = -decay * 0.5
    y = signal.lfilter([1.0], a, x)
    y *= np.exp(-np.arange(n) / (SR * dur * 0.6))
    return y


def flute(freq, dur, vib=5.0, breath=0.06):
    n = int(dur * SR)
    t = np.arange(n) / SR
    f = freq * (1 + 0.004 * np.sin(2 * np.pi * vib * t) * np.minimum(t / 0.3, 1.0))
    ph = 2 * np.pi * np.cumsum(f) / SR
    y = np.sin(ph) + 0.28 * np.sin(2 * ph) + 0.08 * np.sin(3 * ph)
    y += breath * bandpass(rng.standard_normal(n), freq * 0.8, freq * 3.0)
    return y * adsr(n, 0.06, 0.1, 0.75, min(0.15, dur * 0.4))


def drone(freq, dur, amp=1.0):
    n = int(dur * SR)
    t = np.arange(n) / SR
    y = np.sin(2 * np.pi * freq * t) + 0.5 * np.sin(2 * np.pi * freq * 2 * t + 0.3) + 0.25 * np.sin(2 * np.pi * freq * 3 * t)
    y *= 0.8 + 0.2 * np.sin(2 * np.pi * 0.17 * t)
    return amp * y * adsr(n, 2.0, 1.0, 0.9, 2.0)


def frame_drum(dur=0.4, f0=140.0):
    n = int(dur * SR)
    t = np.arange(n) / SR
    f = f0 * (0.55 + 0.45 * np.exp(-t * 18))
    y = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 11)
    y += 0.25 * lowpass(rng.standard_normal(n), 1800) * np.exp(-t * 40)
    return y


def bell(freq, dur):
    n = int(dur * SR)
    t = np.arange(n) / SR
    y = np.zeros(n)
    for ratio, amp, dec in [(1.0, 1.0, 1.0), (2.76, 0.5, 1.6), (5.4, 0.25, 2.4), (8.93, 0.12, 3.5)]:
        y += amp * np.sin(2 * np.pi * freq * ratio * t) * np.exp(-t * (1.6 * dec))
    return y * np.minimum(t / 0.003, 1.0)


def place(buf, sig, start_s, gain=1.0):
    i = int(start_s * SR)
    if i >= len(buf):
        return
    j = min(i + len(sig), len(buf))
    buf[i:j] += sig[: j - i] * gain


# ----------------------------------------------------------------- musique
def music_day():
    """Air de style médiéval en ré dorien : luth + flûte + bourdon + tambour sur cadre. ~64 s en boucle."""
    bpm = 96
    beat = 60.0 / bpm
    bars = 26
    length = int(bars * 4 * beat * SR)
    buf = np.zeros(length + int(4 * SR))
    root = 50  # ré 3 (MIDI)
    scale = [0, 2, 3, 5, 7, 9, 10]            # dorien

    def note(deg, octave=0):
        return root + 12 * (deg // 7 + octave) + scale[deg % 7]

    # Progression (degrés des fondamentales) : Dm | C | Dm | Am ... en dorien : i, VII, i, v
    prog = [0, 6 - 7, 0, 4, 0, 6 - 7, 3, 4]
    # Phrase mélodique (degrés, durées en temps) – 4 mesures, variée ensuite
    phrases = [
        [(4, 1), (5, 0.5), (4, 0.5), (2, 1), (0, 1), (1, 1), (2, 0.5), (3, 0.5), (4, 2),
         (5, 1), (4, 0.5), (3, 0.5), (2, 1), (1, 1), (0, 4)],
        [(0, 1), (2, 1), (4, 1), (7, 1), (6, 1), (5, 0.5), (4, 0.5), (3, 1), (2, 1), (4, 2), (2, 0.5), (1, 0.5), (0, 3)],
    ]
    # Bourdon continu (ré + la)
    place(buf, drone(midi_hz(root - 12), bars * 4 * beat, 0.18), 0)
    place(buf, drone(midi_hz(root - 5), bars * 4 * beat, 0.10), 0)
    for bar in range(bars):
        t0 = bar * 4 * beat
        chord_root = prog[bar % len(prog)]
        # Arpège de luth : fondamentale, quinte, octave, quinte
        for k, (d, off) in enumerate([(0, 0.0), (4, 1.0), (7, 2.0), (4, 3.0)]):
            m = note(chord_root + d, -1)
            place(buf, pluck(midi_hz(m), 1.6, 0.995, 0.4), t0 + off * beat, 0.30 if k else 0.4)
        # Tambour sur cadre : temps 1 et 3, petit coup au 4 & de temps en temps
        place(buf, frame_drum(), t0, 0.5)
        place(buf, frame_drum(0.3, 170), t0 + 2 * beat, 0.32)
        if bar % 2 == 1:
            place(buf, frame_drum(0.25, 200), t0 + 3.5 * beat, 0.18)
    # Mélodie : sections A (flûte), A' (luth), B (flûte octave), A (flûte)
    sections = [(0, "flute", 0), (1, "lute", 0), (1, "flute", 0), (0, "flute", 0), (0, "lute", 1)]
    cursor_bar = 2
    for si, inst, octv in sections:
        t = cursor_bar * 4 * beat
        phrase = phrases[si]
        total = 0.0
        for deg, dur in phrase:
            m = note(deg, octv)
            d = dur * beat
            if inst == "flute":
                place(buf, flute(midi_hz(m + 12), d * 0.97 + 0.12), t + total * beat, 0.34)
            else:
                place(buf, pluck(midi_hz(m + 12), d + 0.9, 0.996, 0.7), t + total * beat, 0.5)
            total += dur
        cursor_bar += int(round(total / 4)) + 1
        if cursor_bar >= bars:
            break
    buf = reverb(buf, 1.8, 0.28)
    out = fold_loop(buf, length)
    return out


def music_night():
    """Ambiance nocturne en la éolien : nappes lentes, cloches espacées, luth rare. ~64 s en boucle."""
    bpm = 52
    beat = 60.0 / bpm
    bars = 14
    length = int(bars * 4 * beat * SR)
    buf = np.zeros(length + int(6 * SR))
    root = 45  # la 2
    scale = [0, 2, 3, 5, 7, 8, 10]            # éolien
    chords = [[0, 2, 4], [5, 7, 9], [2, 4, 6], [6, 8, 10]]  # Am, F, C, G (degrés étagés)

    def note(deg, octave=0):
        return root + 12 * (deg // 7 + octave) + scale[deg % 7]

    n_pad = int(4 * 4 * beat * SR)
    t = np.arange(n_pad) / SR
    for bar4 in range(0, bars, 4):
        for ci, ch in enumerate(chords):
            if bar4 + ci >= bars:
                break
            dur = 4 * beat + 3.0
            pad = np.zeros(int(dur * SR))
            tt = np.arange(len(pad)) / SR
            for d in ch:
                f = midi_hz(note(d, 1))
                pad += np.sin(2 * np.pi * f * tt) + 0.3 * np.sin(2 * np.pi * f * 2.003 * tt)
            pad *= adsr(len(pad), 2.5, 1.0, 0.8, 3.0) * (0.85 + 0.15 * np.sin(2 * np.pi * 0.11 * tt))
            place(buf, pad, (bar4 + ci) * 4 * beat, 0.11)
    place(buf, drone(midi_hz(root - 12), bars * 4 * beat, 0.22), 0)
    # Cloches espacées (pentatonique)
    penta = [0, 2, 4, 7, 9]
    pos = 3.0
    while pos < bars * 4 * beat - 6:
        d = penta[rng.integers(0, len(penta))]
        place(buf, bell(midi_hz(note(d, 3)), 5.0), pos, 0.16)
        pos += rng.choice([6.0, 7.5, 9.0, 4.5])
    # Luth rare, arpège lent sur chaque accord
    for bar in range(bars):
        ch = chords[bar % 4]
        if bar % 2 == 0:
            for k, d in enumerate(ch):
                place(buf, pluck(midi_hz(note(d, 1)), 3.0, 0.997, 0.3), bar * 4 * beat + k * beat * 0.9, 0.22)
    buf = reverb(buf, 3.0, 0.35)
    return fold_loop(buf, length)


# ----------------------------------------------------------------- ambiances (boucles ~24 s)
def amb_wind():
    dur = 26
    n = int(dur * SR)
    base = lowpass(noise(dur), 700, 2)
    mod = lowpass(noise(dur), 0.35, 1)
    mod = (mod - mod.min()) / (mod.max() - mod.min() + 1e-9)
    y = base * (0.25 + 0.9 * mod ** 1.5)
    y += 0.4 * bandpass(noise(dur), 300, 1200) * (0.2 + 0.8 * np.roll(mod, SR * 3))
    return crossfade_loop(y, 2 * SR)


def amb_rain():
    dur = 24
    y = highpass(noise(dur), 1200) * 0.5 + bandpass(noise(dur), 3000, 9000) * 0.5
    y += lowpass(noise(dur), 400) * 0.15
    # gouttes éparses
    drops = np.zeros(len(y))
    idx = rng.integers(0, len(y) - 400, 1200)
    for i in idx:
        drops[i:i + 200] += rng.uniform(0.2, 0.9) * np.exp(-np.arange(200) / 25.0) * rng.standard_normal(200)
    y += 0.6 * bandpass(drops, 2000, 7000)
    return crossfade_loop(y, 2 * SR)


def amb_crickets():
    dur = 22
    n = int(dur * SR)
    y = np.zeros(n)
    t = np.arange(n) / SR
    for c in range(6):
        f = 4100 + rng.uniform(-250, 250)
        rate = rng.uniform(2.0, 3.3)          # groupes par seconde
        phase = rng.uniform(0, 1)
        group = (np.sin(2 * np.pi * (rate * t + phase)) > 0.25).astype(float)
        pulses = (np.sin(2 * np.pi * 36 * t) > 0).astype(float)
        env = lowpass(group * pulses, 400)
        y += np.sin(2 * np.pi * f * t) * env * rng.uniform(0.4, 1.0)
    y += 0.03 * bandpass(noise(dur), 200, 2000)
    return crossfade_loop(y, 2 * SR)


def amb_birds():
    dur = 28
    n = int(dur * SR)
    y = np.zeros(n)
    pos = 0.5
    while pos < dur - 3:
        species = rng.integers(0, 3)
        nchirps = rng.integers(2, 6)
        f0 = rng.uniform(2200, 4200)
        for k in range(nchirps):
            d = rng.uniform(0.07, 0.16)
            m = int(d * SR)
            tt = np.arange(m) / SR
            sweep = f0 * (1 + (0.35 if species == 0 else -0.3 if species == 1 else 0.0) * tt / d)
            tone = np.sin(2 * np.pi * np.cumsum(sweep) / SR)
            if species == 2:
                tone *= 0.6 + 0.4 * np.sin(2 * np.pi * 40 * tt)
            tone *= np.hanning(m)
            place(y, tone, pos + k * (d + 0.05), rng.uniform(0.3, 0.7))
        pos += rng.uniform(1.2, 4.5)
    y += 0.01 * lowpass(noise(dur), 1500)
    return crossfade_loop(y, 2 * SR)


# ----------------------------------------------------------------- effets
def sfx_sword_swing():
    dur = 0.38
    n = int(dur * SR)
    t = np.arange(n) / SR
    x = noise(dur)
    out = np.zeros(n)
    # bande qui monte puis redescend (passage de la lame)
    for lo, hi, g in [(500, 1500, 1.0), (1500, 3500, 0.8), (3000, 7000, 0.5)]:
        out += bandpass(x, lo, hi) * g
    env = np.sin(np.pi * np.clip(t / dur, 0, 1)) ** 2.0
    out *= env
    return out


def sfx_hit():
    dur = 0.45
    n = int(dur * SR)
    t = np.arange(n) / SR
    thump = np.sin(2 * np.pi * np.cumsum(150 * np.exp(-t * 12) + 55) / SR) * np.exp(-t * 14)
    click = bandpass(noise(dur), 1500, 6000) * np.exp(-t * 60)
    ring = (np.sin(2 * np.pi * 1230 * t) + 0.6 * np.sin(2 * np.pi * 2140 * t) + 0.35 * np.sin(2 * np.pi * 3320 * t)) * np.exp(-t * 14) * 0.18
    return thump * 1.0 + click * 0.7 + ring


def sfx_bow_shot():
    dur = 0.6
    n = int(dur * SR)
    t = np.arange(n) / SR
    twang = np.sin(2 * np.pi * np.cumsum(260 * (1 + 0.08 * np.exp(-t * 30))) / SR) * np.exp(-t * 9)
    twang += 0.5 * np.sin(2 * np.pi * 520 * t) * np.exp(-t * 12)
    whoosh = bandpass(noise(dur), 1800, 6000) * np.exp(-t * 14) * (np.clip(t / 0.01, 0, 1))
    return twang * 0.8 + whoosh * 0.35


def sfx_ui_click():
    dur = 0.08
    t = np.arange(int(dur * SR)) / SR
    return (np.sin(2 * np.pi * 820 * t) + 0.5 * np.sin(2 * np.pi * 1640 * t)) * np.exp(-t * 55)


def sfx_hurt():
    dur = 0.35
    n = int(dur * SR)
    t = np.arange(n) / SR
    f = 150 * np.exp(-t * 2.5) + 70
    saw = signal.sawtooth(2 * np.pi * np.cumsum(f) / SR)
    y = bandpass(saw, 250, 1400) * np.exp(-t * 8) * np.minimum(t / 0.01, 1.0)
    y += 0.5 * np.sin(2 * np.pi * 70 * t) * np.exp(-t * 18)
    return y


def sfx_pickup():
    dur = 0.45
    n = int(dur * SR)
    y = np.zeros(n)
    place(y, np.sin(2 * np.pi * 880 * t_axis(0.3)) * np.exp(-t_axis(0.3) * 9), 0.0, 0.7)
    place(y, np.sin(2 * np.pi * 1318 * t_axis(0.35)) * np.exp(-t_axis(0.35) * 8), 0.08, 0.6)
    return y


def sfx_footstep():
    dur = 0.18
    n = int(dur * SR)
    t = np.arange(n) / SR
    return lowpass(noise(dur), 900) * np.exp(-t * 28) + 0.5 * np.sin(2 * np.pi * 70 * t) * np.exp(-t * 30)


if __name__ == "__main__":
    save(sfx_sword_swing(), "sfx", "sword_swing")
    save(sfx_hit(), "sfx", "hit")
    save(sfx_bow_shot(), "sfx", "bow_shot")
    save(sfx_ui_click(), "sfx", "ui_click")
    save(sfx_hurt(), "sfx", "hurt")
    save(sfx_pickup(), "sfx", "pickup")
    save(sfx_footstep(), "sfx", "footstep")
    save(amb_wind(), "ambience", "wind")
    save(amb_rain(), "ambience", "rain")
    save(amb_crickets(), "ambience", "crickets")
    save(amb_birds(), "ambience", "birds")
    save(music_day(), "music", "day", stereo_width=1.0)
    save(music_night(), "music", "night", stereo_width=1.0)
