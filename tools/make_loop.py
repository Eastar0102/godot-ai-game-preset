"""Turns a piece of music into a seamless game loop.

    python -I tools/make_loop.py <in.flac|wav> <out.ogg> --bpm 84 [--bars 16] [--start 0] [--xfade 2.0]

1. trims leading silence (plus --start seconds, e.g. to skip an intro) and stays --outro seconds
   clear of where the music ends (generated songs fade out)
2. cuts a whole number of 4/4 bars (so the beat grid lines up when it repeats) from the steadiest
   stretch of the song (sliding window over per-bar loudness), nudging the cut
   point by up to a quarter beat to where the audio best matches the loop start
3. crossfades the audio just past the cut into the first seconds (equal power) -> the wrap point is
   sample-continuous, so there is no click or gap when the game loops it
4. normalises loudness (RMS -18 dBFS, peaks below -1 dBFS) so tracks sit at the same level
5. encodes Ogg Vorbis with ffmpeg (small, and Godot loops it natively)
Prints a JSON line with the result (length, bars, cut nudge, seam jump) for the caller/tests.
"""
import argparse
import json
import os
import subprocess
import sys
import tempfile

import numpy as np
import soundfile as sf


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("dst")
    ap.add_argument("--bpm", type=float, required=True)
    ap.add_argument("--bars", type=int, default=0, help="loop length in bars (0 = as many as fit)")
    ap.add_argument("--start", type=float, default=0.0)
    ap.add_argument("--xfade", type=float, default=2.0)
    ap.add_argument("--outro", type=float, default=8.0, help="seconds before the music ends that the loop must not reach")
    a = ap.parse_args()

    audio, sr = sf.read(a.src, always_2d=True, dtype="float64")
    mono = audio.mean(axis=1)

    # 1. leading silence (-45 dBFS over 10 ms windows)
    win = max(1, sr // 100)
    env = np.sqrt(np.convolve(mono ** 2, np.ones(win) / win, mode="same"))
    loud = np.nonzero(env > 10 ** (-45 / 20))[0]
    start = (int(loud[0]) if len(loud) else 0) + int(a.start * sr)
    # generated songs end with an outro/fade and then silence: keep the loop clear of it
    usable = (int(loud[-1]) if len(loud) else len(mono)) - int(a.outro * sr)

    # 2. whole bars that fit (leaving room for the crossfade tail)
    bar = 4 * 60.0 / a.bpm * sr
    xf = int(a.xfade * sr)
    fit = int((usable - start - xf - bar / 16) // bar)
    bars = min(a.bars, fit) if a.bars > 0 else fit
    if bars < 2:
        sys.exit("make_loop: audio too short for a loop at %g bpm" % a.bpm)

    # pick which bars to use: generated songs build up, break down and fade, so slide the window
    # bar by bar and keep the steadiest one (low loudness spread, and the bar after the cut - which
    # is crossfaded into the head - about as loud as the first bar)
    total = int((usable - start) // bar)
    db = np.array([20 * np.log10(np.sqrt(np.mean(mono[int(start + i * bar):int(start + (i + 1) * bar)] ** 2)) + 1e-9)
                   for i in range(total)])
    best_s, best_score = 0, 1e9
    for s in range(0, total - bars):
        w = db[s:s + bars]
        score = float(np.std(w)) + abs(float(db[s + bars] - db[s])) + max(0.0, float(np.median(db) - np.median(w))) * 0.5
        if score < best_score:
            best_s, best_score = s, score
    start += int(round(best_s * bar))
    end = start + int(round(bars * bar))

    # nudge the cut to where the following audio best matches the loop start (+-1/4 beat)
    span = int(bar / 16)
    probe = min(xf, sr)  # compare 1 s
    ref = mono[start:start + probe]
    best, best_lag = -2.0, 0
    for lag in range(-span, span + 1, 16):
        seg = mono[end + lag:end + lag + probe]
        if len(seg) < probe:
            continue
        c = float(np.dot(ref, seg) / (np.linalg.norm(ref) * np.linalg.norm(seg) + 1e-9))
        if c > best:
            best, best_lag = c, lag
    end += best_lag

    # 3. equal-power crossfade of the tail into the head
    loop = audio[start:end].copy()
    t = np.linspace(0.0, 1.0, xf)[:, None]
    loop[:xf] = audio[start:start + xf] * np.sin(t * np.pi / 2) + audio[end:end + xf] * np.cos(t * np.pi / 2)

    # 4. loudness
    rms = np.sqrt(np.mean(loop ** 2)) + 1e-9
    loop *= 10 ** (-18 / 20) / rms
    peak = np.max(np.abs(loop))
    if peak > 10 ** (-1 / 20):
        loop *= 10 ** (-1 / 20) / peak

    seam = float(np.max(np.abs(loop[0] - loop[-1])))
    typical = float(np.percentile(np.abs(np.diff(loop[:, 0])), 99))

    # 5. encode
    os.makedirs(os.path.dirname(os.path.abspath(a.dst)), exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        wav = os.path.join(tmp, "loop.wav")
        sf.write(wav, loop, sr, subtype="PCM_16")
        if a.dst.lower().endswith(".wav"):
            os.replace(wav, a.dst)
        else:
            r = subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", wav, "-c:a", "libvorbis", "-q:a", "5", a.dst],
                               capture_output=True, text=True)
            if r.returncode != 0:
                sys.exit("make_loop: ffmpeg failed: " + r.stderr.strip())

    print(json.dumps({
        "out": a.dst, "seconds": round(len(loop) / sr, 2), "bars": bars, "bpm": a.bpm,
        "start_s": round(start / sr, 2), "steadiness": round(best_score, 2), "bar_db": [round(float(x), 1) for x in db[best_s:best_s + bars]], "cut_nudge_ms": round(best_lag / sr * 1000, 1), "match": round(best, 3),
        "seam_jump": round(seam, 4), "typical_step_p99": round(typical, 4), "kb": os.path.getsize(a.dst) // 1024,
    }))


if __name__ == "__main__":
    main()
