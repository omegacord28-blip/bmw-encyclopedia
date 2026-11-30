#!/usr/bin/env python3
"""Synthesises the car-radio stations (standard library only, deterministic).

Output: ../assets/audio/radio_<name>.wav  (16 kHz, mono, 16-bit, seamless loops of 60-64 s):

    rock  "Philly Rock 101.1"   128 bpm, A minor: pumping bass, driving drums, guitar stabs, arpeggio lead
    jazz  "Jazz Avenue 89.5"     96 bpm swing:   walking bass, electric-piano comping, ride cymbal, a wandering line
    beat  "Beat Block 95.3"      90 bpm boom-bap: 808 bass, snappy snare, swung hats, bell melody

Run:  python3 make_radio.py [rock] [jazz] [beat]
"""
import math
import os
import random
import struct
import sys
import wave

RATE = 16000
OUT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'assets', 'audio'))


def hz(m):
    return 440.0 * 2.0 ** ((m - 69) / 12.0)


class Track:
    """A mono float buffer for a whole loop; notes past the end wrap round to the start (seamless loop)."""

    def __init__(self, seconds):
        self.n = int(seconds * RATE)
        self.buf = [0.0] * self.n

    def add(self, start, samples):
        n = self.n
        i = int(start * RATE)
        for k, v in enumerate(samples):
            self.buf[(i + k) % n] += v

    def finish(self, gain=0.8):
        peak = max(abs(v) for v in self.buf) or 1.0
        k = gain / peak
        return [math.tanh(v * k * 1.25) / math.tanh(1.25) for v in self.buf]


# ------------------------------------------------------------------ instruments (each returns a list of samples)
def tone(freq, dur, amp, shape='sine', attack=0.005, decay=3.0, harm=None, detune=0.0, bright=1.0):
    n = int(dur * RATE)
    out = [0.0] * n
    ph1 = 0.0
    ph2 = 0.0
    d1 = freq / RATE
    d2 = freq * (1.0 + detune) / RATE
    att = max(1, int(attack * RATE))
    for i in range(n):
        env = (i / att if i < att else 1.0) * math.exp(-decay * i / RATE)
        if i > n - 120:
            env *= (n - i) / 120.0                  # no click at the end
        if shape == 'sine':
            v = math.sin(6.2831853 * ph1)
            if harm:
                for h, a in harm:
                    v += a * math.sin(6.2831853 * ph1 * h)
        elif shape == 'saw':
            v = (2.0 * (ph1 % 1.0) - 1.0) * 0.6
            if detune:
                v += (2.0 * (ph2 % 1.0) - 1.0) * 0.6
            v *= 0.55 * bright + 0.45
        elif shape == 'square':
            v = 0.5 if (ph1 % 1.0) < 0.35 else -0.5
        else:                                       # triangle
            p = ph1 % 1.0
            v = 4.0 * abs(p - 0.5) - 1.0
        out[i] = v * env * amp
        ph1 += d1
        ph2 += d2
    return out


def kick(amp=1.0):
    n = int(0.32 * RATE)
    out = [0.0] * n
    ph = 0.0
    for i in range(n):
        t = i / RATE
        f = 42.0 + 120.0 * math.exp(-t * 28.0)
        ph += f / RATE
        out[i] = math.sin(6.2831853 * ph) * math.exp(-t * 11.0) * amp
    return out


def snare(rng, amp=1.0, tone_hz=190.0):
    n = int(0.2 * RATE)
    out = [0.0] * n
    for i in range(n):
        t = i / RATE
        out[i] = (rng.uniform(-1, 1) * math.exp(-t * 22.0) * 0.8 + math.sin(6.2831853 * tone_hz * t) * math.exp(-t * 30.0) * 0.5) * amp
    return out


def hat(rng, amp=1.0, decay=70.0, dur=0.07):
    n = int(dur * RATE)
    out = [0.0] * n
    last = 0.0
    for i in range(n):
        x = rng.uniform(-1, 1)
        hp = x - last                               # crude high-pass: brightness
        last = x
        out[i] = hp * 0.5 * math.exp(-decay * i / RATE) * amp
    return out


def bell(freq, dur, amp):
    return tone(freq, dur, amp, 'sine', 0.002, 5.0, harm=[(2.76, 0.35), (5.4, 0.12)])


def epiano(freq, dur, amp):
    return tone(freq, dur, amp, 'sine', 0.004, 3.2, harm=[(2.0, 0.45), (3.0, 0.18), (4.0, 0.07)])


def pad(freq, dur, amp):
    return tone(freq, dur, amp, 'sine', 0.35, 0.6, harm=[(2.0, 0.2)], detune=0.003)


# ------------------------------------------------------------------ stations
def station_rock():
    bpm = 128.0
    beat = 60.0 / bpm
    bars = 32
    t = Track(bars * 4 * beat)
    rng = random.Random(101)
    # Am - F - C - G, two bars each
    prog = [(57, [57, 60, 64]), (53, [53, 57, 60]), (48, [48, 52, 55]), (55, [55, 59, 62])]
    for bar in range(bars):
        root, chord = prog[(bar // 2) % 4]
        b0 = bar * 4 * beat
        cycle = bar // 8
        for q in range(8):                                                 # bass: pumping eighths
            t.add(b0 + q * beat * 0.5, tone(hz(root - 12), beat * 0.45, 0.55, 'saw', 0.004, 5.0, bright=0.4))
        for q in (0, 2):
            t.add(b0 + q * beat, kick(0.9))
        t.add(b0 + 1.75 * beat, kick(0.5)) if bar % 2 else None
        for q in (1, 3):
            t.add(b0 + q * beat, snare(rng, 0.7))
        for q in range(8):
            t.add(b0 + q * beat * 0.5, hat(rng, 0.35 if q % 2 else 0.22))
        if cycle >= 1:                                                     # guitar stabs
            for q, ln in ((0, 0.9), (1.5, 0.4), (2.5, 0.4)):
                for note in (chord[0], chord[0] + 7, chord[0] + 12):
                    t.add(b0 + q * beat, tone(hz(note), beat * ln, 0.13, 'saw', 0.003, 4.0, detune=0.006, bright=0.7))
        if cycle in (1, 3):                                                # arpeggio lead
            pat = [0, 1, 2, 1, 2, 1, 0, 1]
            for q, p in enumerate(pat):
                t.add(b0 + q * beat * 0.5, tone(hz(chord[p % 3] + 24), beat * 0.42, 0.16, 'square', 0.003, 5.5))
        if bar % 4 == 0:
            for note in chord:
                t.add(b0, pad(hz(note + 12), beat * 4 * 4, 0.05))
    return t.finish()


def station_jazz():
    bpm = 96.0
    beat = 60.0 / bpm
    bars = 24
    t = Track(bars * 4 * beat)
    rng = random.Random(202)
    # Dm7 - G7 - Cmaj7 - Am7
    chords = [(50, [53, 57, 60, 64]), (55, [53, 59, 62, 65]), (48, [52, 55, 59, 62]), (57, [55, 60, 64, 67])]
    scale = [62, 64, 65, 67, 69, 72, 74, 76]
    swing = 0.62
    last_note = 69
    for bar in range(bars):
        root, ch = chords[bar % 4]
        b0 = bar * 4 * beat
        walk = [root, root + 4 if bar % 2 else root + 3, root + 7, root + 9 if bar % 3 else root + 5]
        for q in range(4):                                                 # walking bass
            t.add(b0 + q * beat, tone(hz(walk[q] - 12), beat * 0.9, 0.5, 'triangle', 0.01, 2.2))
        for q, off in ((1, 0.0), (1.5 + (swing - 0.5), 0.0), (3, 0.0)):    # comping on 2, the swung "and" of 2, 4
            for note in ch:
                t.add(b0 + q * beat, epiano(hz(note), beat * 0.8, 0.07))
        for q in range(8):                                                 # ride: swung eighths
            pos = (q // 2) + (swing if q % 2 else 0.0)
            amp = 0.28 if q % 2 else 0.4
            if q % 2 == 0 or rng.random() < 0.7:
                t.add(b0 + pos * beat, hat(rng, amp, 30.0, 0.16))
        t.add(b0 + 1 * beat, hat(rng, 0.5, 45.0, 0.1))
        t.add(b0 + 3 * beat, hat(rng, 0.5, 45.0, 0.1))
        if bar % 8 >= 4:                                                   # a wandering line over the changes
            pos = 0.0
            for _ in range(4):
                if rng.random() < 0.75:
                    i = scale.index(last_note) if last_note in scale else 3
                    i = max(0, min(len(scale) - 1, i + rng.choice([-2, -1, 1, 2])))
                    last_note = scale[i]
                    t.add(b0 + pos * beat, epiano(hz(last_note + 12), beat * rng.choice([0.9, 1.4, 0.5]), 0.11))
                pos += rng.choice([0.5, 1.0, 1.0, 1.5])
                if pos >= 4:
                    break
        if bar % 4 == 0:
            for note in ch[:3]:
                t.add(b0, pad(hz(note), beat * 4 * 4, 0.035))
    return t.finish()


def station_beat():
    bpm = 90.0
    beat = 60.0 / bpm
    bars = 24
    t = Track(bars * 4 * beat)
    rng = random.Random(303)
    # Fm - Db - Ab - Eb, one bar each
    prog = [(41, [53, 56, 60]), (37, [49, 53, 56]), (44, [56, 60, 63]), (39, [51, 55, 58])]
    melody = [0, 2, 1, 2, 0, 1, 2, 1]
    for bar in range(bars):
        root, chord = prog[bar % 4]
        b0 = bar * 4 * beat
        cycle = bar // 8
        # kick: boom-bap
        for q in (0.0, 1.75, 2.5) if bar % 2 == 0 else (0.0, 2.25, 2.75):
            t.add(b0 + q * beat, kick(1.0))
        for q in (1, 3):
            t.add(b0 + q * beat, snare(rng, 0.8, 170.0))
        for q in range(16):                                                # swung sixteenth hats with accents
            pos = q * 0.25 + (0.04 if q % 2 else 0.0)
            amp = 0.34 if q % 4 == 0 else (0.2 if q % 2 == 0 else 0.12)
            if cycle == 0 and q % 2:
                continue
            t.add(b0 + pos * beat, hat(rng, amp, 90.0, 0.05))
        # 808 bass: a long root note with a little glide
        t.add(b0, tone(hz(root), beat * 2.2, 0.75, 'sine', 0.004, 1.4, harm=[(2.0, 0.12)]))
        if bar % 2:
            t.add(b0 + 2.5 * beat, tone(hz(root + 7), beat * 1.3, 0.5, 'sine', 0.004, 2.0))
        if cycle >= 1:                                                     # bells
            for q in range(8):
                if rng.random() < 0.8 - 0.3 * (q % 2):
                    n = chord[melody[q] % 3] + 12 + (12 if q % 4 == 3 else 0)
                    t.add(b0 + q * beat * 0.5, bell(hz(n), beat * 0.6, 0.12))
        if bar % 4 == 0:
            for note in chord:
                t.add(b0, pad(hz(note), beat * 4 * 4, 0.04))
    return t.finish()


STATIONS = {'rock': station_rock, 'jazz': station_jazz, 'beat': station_beat}


def write_wav(name, samples):
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, 'radio_%s.wav' % name)
    with wave.open(path, 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b''.join(struct.pack('<h', int(max(-1.0, min(1.0, v)) * 32000)) for v in samples))
    return path


def main():
    only = sys.argv[1:] or list(STATIONS)
    for name in only:
        samples = STATIONS[name]()
        print('%s: %.1f s -> %s' % (name, len(samples) / RATE, write_wav(name, samples)))


if __name__ == '__main__':
    main()
