"""Synthesise the game's sound effects and jingles with code (no samples). Recipe: tools/sfx_recipes.json.

    python -I tools/gen_sfx.py                 # all -> assets/sets/sfx/code/
    python -I tools/gen_sfx.py --only shard    # just the files whose name contains "shard"
    python -I tools/gen_sfx.py --use           # ... and make it the active sfx set

Deterministic: noise uses a fixed seed per file, so the same recipe gives the same sound.
"""
import argparse
import json
import pathlib
import subprocess
import sys
import zlib

import numpy as np
import soundfile as sf

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "sets" / "sfx" / "code"
R = json.loads((ROOT / "tools" / "sfx_recipes.json").read_text(encoding="utf-8"))
SR = int(R.get("rate", 44100))


def onepole_lp(x, hz):
    if not hz or hz >= SR / 2:
        return x
    a = np.exp(-2 * np.pi * hz / SR)
    y = np.empty_like(x)
    acc = 0.0
    for i, v in enumerate(x):
        acc = (1 - a) * v + a * acc
        y[i] = acc
    return y


def onepole_hp(x, hz):
    if not hz:
        return x
    return x - onepole_lp(x, hz)


def envelope(n, attack, curve):
    t = np.arange(n) / SR
    a = max(int(attack * SR), 1)
    env = np.ones(n)
    env[:a] = np.linspace(0, 1, a)
    rest = n - a
    if rest > 0:
        env[a:] = (1 - np.linspace(0, 1, rest)) ** curve
    return env


def layer(L, rng):
    dur = float(L["dur"])
    n = int(dur * SR)
    t = np.arange(n) / SR
    f0 = float(L.get("f0", 440))
    f1 = float(L.get("f1", f0))
    freq = f0 * (f1 / f0) ** (t / max(dur, 1e-6)) if f0 > 0 and f1 > 0 else np.full(n, f0)
    if "vib" in L:
        rate, depth = L["vib"]
        freq = freq * 2 ** (depth / 12 * np.sin(2 * np.pi * rate * t))
    phase = 2 * np.pi * np.cumsum(freq) / SR
    w = L.get("wave", "sine")
    if w == "sine":
        x = np.sin(phase)
    elif w == "triangle":
        x = 2 / np.pi * np.arcsin(np.sin(phase))
    elif w == "square":
        x = np.sign(np.sin(phase))
    elif w == "saw":
        x = 2 * ((phase / (2 * np.pi)) % 1) - 1
    elif w == "noise":
        x = rng.uniform(-1, 1, n)
    elif w == "bell":  # 2-operator FM, inharmonic ratio -> glassy
        mod = np.sin(phase * 3.5) * 2.2 * np.exp(-t * 6)
        x = np.sin(phase + mod)
    else:
        raise ValueError("unknown wave " + w)
    x = onepole_lp(x, L.get("lp"))
    x = onepole_hp(x, L.get("hp"))
    x = x * envelope(n, float(L.get("attack", 0.005)), float(L.get("decay", 1))) * float(L.get("vol", 1))
    return np.concatenate([np.zeros(int(float(L.get("delay", 0)) * SR)), x])


def mix(parts):
    n = max(len(p) for p in parts)
    out = np.zeros(n)
    for p in parts:
        out[: len(p)] += p
    return out


def normalise(x, peak):
    m = np.max(np.abs(x))
    x = x / m * peak if m > 0 else x
    fade = min(int(0.005 * SR), len(x))
    x[-fade:] *= np.linspace(1, 0, fade)
    return x


def midi(m):
    return 440.0 * 2 ** ((m - 69) / 12)


def note(m, dur, instrument, vol=1.0):
    if instrument == "pluck":
        return layer({"wave": "triangle", "f0": midi(m), "dur": dur, "attack": 0.003, "decay": 2.2, "vol": vol, "lp": 5000}, None) + \
            np.pad(layer({"wave": "sine", "f0": midi(m) * 2, "dur": dur * 0.5, "attack": 0.003, "decay": 3, "vol": vol * 0.3}, None),
                   (0, int(dur * SR) - int(dur * 0.5 * SR)))
    if instrument == "bell":
        return layer({"wave": "bell", "f0": midi(m), "dur": dur, "attack": 0.002, "decay": 1.8, "vol": vol}, None)
    return layer({"wave": "triangle", "f0": midi(m), "dur": dur, "attack": dur * 0.3, "decay": 1, "vol": vol, "lp": 1500}, None)


def jingle(J):
    beat = 60.0 / J["bpm"]
    parts = []

    def seq(notes, inst, vol, ring=1.6):
        t = 0.0
        for m, beats in notes:
            if m is not None:
                parts.append(np.concatenate([np.zeros(int(t * SR)), note(m, beats * beat * ring, inst, vol)]))
            t += beats * beat

    seq(J["notes"], J["instrument"], 1.0)
    seq(J.get("bass", []), "pluck", 0.5, ring=1.0)
    if "pad" in J:
        chord, beats = J["pad"]
        for m in chord:
            parts.append(note(m, beats * beat, "pad", 0.18))
    return normalise(mix(parts), J.get("peak", R["peak"]))


def sound(name, S):
    rng = np.random.default_rng(zlib.crc32(name.encode()))
    return normalise(mix([layer(L, rng) for L in S["layers"]]), S.get("peak", R["peak"]))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="")
    ap.add_argument("--use", action="store_true", help="make this the active sfx set")
    a = ap.parse_args()
    jobs = [(n, lambda n=n, s=s: sound(n, s)) for n, s in R["sounds"].items()]
    jobs += [(n, lambda j=j: jingle(j)) for n, j in R["jingles"].items()]
    for name, fn in jobs:
        if a.only and a.only not in name:
            continue
        x = fn().astype(np.float32)
        dst = OUT / name
        dst.parent.mkdir(parents=True, exist_ok=True)
        sf.write(str(dst), x, SR, format="OGG", subtype="VORBIS")
        print("ok %-22s %.2fs" % (name, len(x) / SR))
    if a.use:
        subprocess.run([sys.executable, "-I", str(ROOT / "tools" / "asset_sets.py"), "use", "sfx", "code"], check=True)


if __name__ == "__main__":
    main()
