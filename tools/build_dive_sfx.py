"""Trim recorded CC0 dive sources into game WAVs. Not used at runtime."""

import math
import os
import struct
import wave

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "tools", "output", "dive_sfx_probe")
OUT = os.path.join(ROOT, "assets", "sfx")


def read_wav(name):
    path = os.path.join(SRC, name)
    with wave.open(path, "rb") as wav:
        channels = wav.getnchannels()
        rate = wav.getframerate()
        frames = wav.readframes(wav.getnframes())
    samples = struct.unpack("<" + "h" * (len(frames) // 2), frames)
    if channels == 2:
        mono = [0.5 * (samples[i] + samples[i + 1]) for i in range(0, len(samples), 2)]
    else:
        mono = list(samples)
    return rate, mono


def write_wav(name, rate, samples):
    path = os.path.join(OUT, name)
    clipped = [max(-32767, min(32767, int(round(s)))) for s in samples]
    with wave.open(path, "wb") as wav:
        wav.setnchannels(1)
        wav.setsampwidth(2)
        wav.setframerate(rate)
        wav.writeframes(struct.pack("<" + "h" * len(clipped), *clipped))
    print("wrote", name, "sec", round(len(clipped) / rate, 2))


def trim(samples, floor=180.0):
    start = 0
    end = len(samples) - 1
    while start < end and abs(samples[start]) < floor:
        start += 1
    while end > start and abs(samples[end]) < floor:
        end -= 1
    pad = 80
    start = max(0, start - pad)
    end = min(len(samples) - 1, end + pad)
    return samples[start : end + 1]


def lowpass(samples, rate, cutoff):
    if not samples:
        return samples
    rc = 1.0 / (2.0 * math.pi * cutoff)
    dt = 1.0 / rate
    alpha = dt / (rc + dt)
    out = []
    acc = samples[0]
    for sample in samples:
        acc += alpha * (sample - acc)
        out.append(acc)
    return out


def fade(samples, rate, fade_in, fade_out):
    out = list(samples)
    n_in = min(len(out), int(rate * fade_in))
    n_out = min(len(out), int(rate * fade_out))
    for i in range(n_in):
        out[i] *= i / max(1, n_in)
    for i in range(n_out):
        out[-1 - i] *= i / max(1, n_out)
    return out


def peak_norm(samples, peak):
    current = max((abs(s) for s in samples), default=1.0)
    if current < 1.0:
        return samples
    gain = (peak * 32767.0) / current
    return [s * gain for s in samples]


def loopify(samples, rate, fade_sec):
    n = min(len(samples) // 3, int(rate * fade_sec))
    if n < 8:
        return samples
    body = samples[n:-n]
    head = samples[:n]
    tail = samples[-n:]
    mixed = []
    for i in range(n):
        u = i / n
        mixed.append(tail[i] * (1.0 - u) + head[i] * u)
    return mixed + body


def resample(samples, ratio):
    if ratio == 1.0 or not samples:
        return samples
    out_len = max(1, int(len(samples) / ratio))
    out = []
    for i in range(out_len):
        src = i * ratio
        left = int(src)
        right = min(len(samples) - 1, left + 1)
        frac = src - left
        out.append(samples[left] * (1.0 - frac) + samples[right] * frac)
    return out


def slice_sec(samples, rate, start, length):
    a = int(rate * start)
    b = min(len(samples), a + int(rate * length))
    return samples[a:b]


def main():
    rate, water_fast = read_wav("loop_water_01.wav")
    _, water_deep = read_wav("loop_water_02.wav")
    _, splash = read_wav("splash_09.wav")
    _, rock = read_wav("rock_break.wav")
    bubbles = [read_wav("bubbles-single%d.wav" % i)[1] for i in (1, 2, 3)]

    rush = loopify(lowpass(trim(water_fast, 120.0), rate, 2400.0), rate, 0.35)
    ocean = loopify(lowpass(trim(water_deep, 80.0), rate, 900.0), rate, 0.45)
    write_wav("dive_rush.wav", rate, peak_norm(rush, 0.55))
    write_wav("dive_ocean.wav", rate, peak_norm(ocean, 0.42))

    down = fade(lowpass(slice_sec(trim(water_fast, 120.0), rate, 0.15, 1.35), rate, 2800.0), rate, 0.06, 0.28)
    up_src = resample(slice_sec(trim(water_fast, 120.0), rate, 0.4, 1.25), 1.08)
    up = fade(lowpass(up_src, rate, 3000.0), rate, 0.05, 0.3)
    write_wav("dive_descend.wav", rate, peak_norm(down, 0.62))
    write_wav("dive_ascend.wav", rate, peak_norm(up, 0.62))

    near = fade(lowpass(trim(splash, 140.0), rate, 3200.0), rate, 0.01, 0.08)
    write_wav("dive_near.wav", rate, peak_norm(near, 0.58))
    hit = fade(lowpass(trim(rock, 160.0), rate, 1800.0), rate, 0.004, 0.08)
    write_wav("dive_rock.wav", rate, peak_norm(hit, 0.7))

    for i, bubble in enumerate(bubbles, start=1):
        clip = fade(lowpass(trim(bubble, 90.0), rate, 2600.0), rate, 0.008, 0.05)
        write_wav("dive_bubble_%d.wav" % i, rate, peak_norm(clip, 0.48))


if __name__ == "__main__":
    main()
