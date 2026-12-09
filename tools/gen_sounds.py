#!/usr/bin/env python3
"""게임 효과음/배경음 WAV 합성 (표준 라이브러리만 사용).

Run: python3 tools/gen_sounds.py   (stroller_game/ 에서 실행)
출력: assets/sounds/*.wav  (22050Hz, 16-bit, mono)
"""
import math
import os
import random
import struct
import wave

RATE = 22050
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "sounds")


def midi(n):
    return 440.0 * 2 ** ((n - 69) / 12)


NOTE = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def note(name):
    """'C5', 'F#4' -> frequency"""
    letter, rest = name[0], name[1:]
    sharp = rest.startswith("#")
    octave = int(rest[1:] if sharp else rest)
    return midi(12 * (octave + 1) + NOTE[letter] + (1 if sharp else 0))


def osc(kind, phase, duty=0.5):
    p = phase % 1.0
    if kind == "sine":
        return math.sin(2 * math.pi * p)
    if kind == "square":
        return 1.0 if p < duty else -1.0
    if kind == "tri":
        return 4 * abs(p - 0.5) - 1
    if kind == "saw":
        return 2 * p - 1
    raise ValueError(kind)


def tone(freq, dur, kind="square", vol=0.5, attack=0.005, release=0.05,
         slide_to=None, vibrato=0.0, duty=0.5):
    n = int(dur * RATE)
    out = []
    phase = 0.0
    for i in range(n):
        t = i / RATE
        f = freq if slide_to is None else freq + (slide_to - freq) * (i / n)
        if vibrato:
            f *= 1 + vibrato * math.sin(2 * math.pi * 6 * t)
        phase += f / RATE
        env = min(1.0, t / attack) if attack > 0 else 1.0
        if t > dur - release:
            env *= max(0.0, (dur - t) / release)
        out.append(osc(kind, phase, duty) * vol * env)
    return out


def noise(dur, vol=0.3, smooth=0.0, decay=True, seed=1):
    rnd = random.Random(seed)
    n = int(dur * RATE)
    out = []
    prev = 0.0
    for i in range(n):
        v = rnd.uniform(-1, 1)
        prev = prev * smooth + v * (1 - smooth)
        env = (1 - i / n) if decay else 1.0
        out.append(prev * vol * env)
    return out


def mix(*tracks, offsets=None):
    offsets = offsets or [0] * len(tracks)
    length = max(int(o * RATE) + len(t) for t, o in zip(tracks, offsets))
    out = [0.0] * length
    for t, o in zip(tracks, offsets):
        s = int(o * RATE)
        for i, v in enumerate(t):
            out[s + i] += v
    return out


def seq(parts):
    out = []
    for p in parts:
        out.extend(p)
    return out


def save(name, samples):
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, name)
    peak = max(1e-9, max(abs(s) for s in samples))
    gain = min(1.0, 0.95 / peak)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, s * gain)) * 32767)) for s in samples))
    print(f"wrote {path} ({len(samples) / RATE:.2f}s)")


# ---------- sounds ----------

def sfx_hit():
    boing = tone(560, 0.28, "tri", 0.7, slide_to=240, vibrato=0.04, release=0.1)
    thud = tone(160, 0.12, "sine", 0.6, slide_to=60, release=0.06)
    click = noise(0.04, 0.4, smooth=0.3)
    return mix(boing, thud, click)


def sfx_plop():
    return mix(tone(950, 0.09, "sine", 0.7, slide_to=280, release=0.04), noise(0.03, 0.2, smooth=0.6))


def sfx_horn():
    a = tone(392, 0.7, "square", 0.35, attack=0.01, release=0.08, duty=0.4)
    b = tone(494, 0.7, "square", 0.3, attack=0.01, release=0.08, duty=0.4)
    raw = mix(a, b)
    # 단순 저역 통과로 거친 소리 완화
    out, prev = [], 0.0
    for v in raw:
        prev = prev * 0.55 + v * 0.45
        out.append(prev)
    return out


def sfx_success():
    arp = seq([tone(note(n), 0.11, "square", 0.35, duty=0.25, release=0.03) for n in ["C5", "E5", "G5", "C6"]])
    chord = mix(*[tone(note(n), 0.7, "square", 0.22, duty=0.25, release=0.4) for n in ["C5", "E5", "G5", "C6"]])
    sparkle = seq([tone(note(n), 0.06, "sine", 0.25, release=0.03) for n in ["G6", "C7", "E7", "G7"]])
    return mix(arp, chord, sparkle, offsets=[0, 0.44, 0.5])


def sfx_fail():
    notes = ["G4", "F#4", "F4"]
    head = seq([tone(note(n), 0.2, "tri", 0.5, release=0.05) for n in notes])
    tail = tone(note("E4"), 0.7, "tri", 0.5, vibrato=0.02, release=0.3)
    return seq([head, tail])


def sfx_click():
    return tone(1300, 0.035, "square", 0.3, release=0.02, duty=0.3)


def sfx_engine():
    # 1초 루프: 55Hz 정수 주기 → 이음매 없음
    dur = 1.0
    base = tone(55, dur, "saw", 0.35, attack=0, release=0)
    harm = tone(110, dur, "square", 0.12, attack=0, release=0, duty=0.3)
    rumble = noise(dur, 0.25, smooth=0.92, decay=False, seed=7)
    return mix(base, harm, rumble)


def bgm():
    """120bpm, 8마디(16초) 루프. C - G - Am - F 진행."""
    beat = 0.5
    eighth = beat / 2
    chords = [("C3", ["C4", "E4", "G4"]), ("G2", ["B3", "D4", "G4"]),
              ("A2", ["C4", "E4", "A4"]), ("F2", ["C4", "F4", "A4"])]
    melody_bars = [
        ["E5", "G5", "C6", "G5", "E5", "D5", "C5", "D5"],
        ["D5", "G5", "B5", "G5", "D5", "C5", "B4", "D5"],
        ["C5", "E5", "A5", "E5", "C5", "B4", "A4", "C5"],
        ["A4", "C5", "F5", "A5", "G5", "F5", "E5", "D5"],
        ["E5", "G5", "C6", "G5", "E5", "D5", "C5", "E5"],
        ["D5", "G5", "B5", "D6", "B5", "G5", "D5", "G5"],
        ["C5", "E5", "A5", "C6", "A5", "E5", "C5", "E5"],
        ["F5", "E5", "D5", "C5", "D5", "E5", "G5", None],
    ]
    melody, bass, pad, hats = [], [], [], []
    for bar in range(8):
        root, triad = chords[bar % 4]
        for n in melody_bars[bar]:
            if n is None:
                melody.extend([0.0] * int(eighth * RATE))
            else:
                melody.extend(tone(note(n), eighth, "square", 0.22, duty=0.25, release=0.06))
        for i in range(8):
            r = note(root) * (2 if i % 2 else 1)
            bass.extend(tone(r, eighth, "tri", 0.4, release=0.04))
        for i in range(4):
            pad.extend(mix(*[tone(note(n), beat, "sine", 0.08, attack=0.02, release=0.1) for n in triad]))
        for i in range(8):
            hats.extend(noise(0.03, 0.12 if i % 2 else 0.06, seed=bar * 8 + i) + [0.0] * (int(eighth * RATE) - int(0.03 * RATE)))
    return mix(melody, bass, pad, hats)


if __name__ == "__main__":
    save("hit.wav", sfx_hit())
    save("plop.wav", sfx_plop())
    save("horn.wav", sfx_horn())
    save("success.wav", sfx_success())
    save("fail.wav", sfx_fail())
    save("click.wav", sfx_click())
    save("engine.wav", sfx_engine())
    save("bgm.wav", bgm())
