import json, os, subprocess, sys, tempfile
import numpy as np
import matplotlib; matplotlib.use("Agg")
import matplotlib.pyplot as plt

# RS_BUILD: where rs and gap were built. RS_OUT: where results go.
BUILD = os.environ.get("RS_BUILD", "build")
RS = os.path.join(BUILD, "rs")
OUT = os.environ.get("RS_OUT", "out")
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
CASES = [ # key, label, src, dst, pitch
    ("a", "22050 -> 48000", 22050, 48000, 1.0),
    ("b", "11025 -> 48000", 11025, 48000, 1.0),
    ("c", "44100 -> 48000", 44100, 48000, 1.0),
    ("d", "48000 -> 44100", 48000, 44100, 1.0),
    ("e", "22050 at pitch 1.5 -> 48000", 22050, 48000, 1.5),
    ("f", "44100 at pitch 0.75 -> 48000", 44100, 48000, 0.75),
    ("g", "44100 at pitch 1.02 (doppler) -> 48000", 44100, 48000, 1.02),
    ("h", "44100 at pitch 2 -> 48000", 44100, 48000, 2.0),
]
METHODS = ["linear", "sdl", "src_fastest", "src_medium", "src_best", "r8b16", "r8b24", "r8b"]
NAMES = {"linear": "Linear (compat mode)", "sdl": "SDL3 (ours)", "src_fastest": "libsamplerate fastest",
         "src_medium": "libsamplerate medium", "src_best": "libsamplerate best", "r8b16": "r8brain 16",
         "r8b24": "r8brain 24", "r8b": "r8brain default"}
tmp = tempfile.mkdtemp()

def conv(method, src, dst, pitch, x):
    i, o = tmp + "/i.f32", tmp + "/o.f32"
    x.astype(np.float32).tofile(i)
    subprocess.run([RS, "conv", method, str(src), str(dst), repr(pitch), i, o], check=True)
    return np.fromfile(o, np.float32).astype(np.float64)

def db(v):
    return 20 * np.log10(max(v, 1e-12))

def tone(method, src, dst, pitch, fo):
    """A tone that should come out at fo Hz. Returns (gain dB, everything-else dB re input rms)."""
    amp = 0.5
    fi = fo / pitch
    n = int(src * pitch * 0.7)
    y = conv(method, src, dst, pitch, amp * np.sin(2 * np.pi * fi * np.arange(n) / src))
    y = y[int(0.15 * dst): int(0.15 * dst) + int(0.35 * dst)]
    rms = amp / np.sqrt(2)
    if fo >= dst / 2:
        return None, db(np.sqrt(np.mean(y ** 2)) / rms)
    # The frequency ratio SDL takes is a float, so fit at the frequency it really makes.
    fr = fi * float(np.float32(pitch)) if method == "sdl" else fo
    t = np.arange(len(y)) / dst
    A = np.stack([np.sin(2 * np.pi * fr * t), np.cos(2 * np.pi * fr * t), np.ones_like(t)], 1)
    c = np.linalg.lstsq(A, y, rcond=None)[0]
    res = y - A @ c
    return db(np.hypot(c[0], c[1]) / amp), db(np.sqrt(np.mean(res ** 2)) / rms)

def main():
    os.makedirs(OUT, exist_ok=True)
    results = {}
    for key, label, src, dst, pitch in CASES:
        band = min(src * pitch / 2, dst / 2)
        rs = np.concatenate([np.linspace(0.02, 0.86, 29), [0.88, 0.9, 0.92, 0.94, 0.95, 0.96, 0.97, 0.98, 0.99]])
        over = [m * dst / 2 for m in (1.02, 1.05, 1.1, 1.2, 1.35, 1.5, 1.7, 1.9) if m * dst / 2 < 0.99 * src * pitch / 2]
        results[key] = {"label": label, "band": band, "methods": {}}
        for m in METHODS:
            inb = [(float(r * band), *tone(m, src, dst, pitch, float(r * band))) for r in rs]
            ob = [(float(f), tone(m, src, dst, pitch, float(f))[1]) for f in over]
            results[key]["methods"][m] = {"in": inb, "over": ob}
            print(key, m, flush=True)
    json.dump(results, open(OUT + "/tones.json", "w"))

    # Check: the SDL3_mixer path gives what the bare SDL stream gives.
    rng = np.random.default_rng(1)
    for _, label, src, dst, pitch in CASES:
        x = rng.uniform(-0.5, 0.5, src)
        a, b = conv("sdl", src, dst, pitch, x), conv("mixer", src, dst, pitch, x)
        n = min(len(a), len(b)) - 2000
        print("mixer vs sdl stream, %-40s max diff %.2e" % (label, np.max(np.abs(a[:n] - b[:n]))))

if __name__ == "__main__":
    main()
