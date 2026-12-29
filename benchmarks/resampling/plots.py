import json, subprocess, sys, os, tempfile, numpy as np
import matplotlib; matplotlib.use("Agg")
import matplotlib.pyplot as plt
from scipy import signal
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import measure as m
R = json.load(open(m.OUT + "/tones.json"))
show = ["linear", "sdl", "src_fastest", "src_medium", "src_best", "r8b24"]
col = dict(zip(show, ["#257de0", "#f47230", "#00b894", "#f2a600", "#ee7fac", "#008a17"]))
plt.rcParams.update({"font.size": 10, "axes.grid": True, "grid.alpha": .25, "axes.spines.top": False, "axes.spines.right": False})

fig, ax = plt.subplots(2, 1, figsize=(9, 8), sharex=True)
d = R["c"]
for n in show:
    pts = d["methods"][n]["in"]
    f = [p[0] / 1000 for p in pts]
    ax[0].plot(f, [p[1] for p in pts], color=col[n], lw=2, label=m.NAMES[n])
    ax[1].plot(f, [p[2] for p in pts], color=col[n], lw=2, label=m.NAMES[n])
ax[0].set_ylim(-24, 1); ax[0].set_ylabel("level of the tone (dB)"); ax[0].set_title("44100 to 48000 Hz: level kept (higher is better)", loc="left")
ax[1].set_ylabel("everything else (dB below tone)"); ax[1].set_title("Distortion and images added (lower is better)", loc="left")
ax[1].set_xlabel("tone frequency (kHz)"); ax[0].legend(frameon=False, ncol=2)
fig.tight_layout(); fig.savefig(m.OUT + "/response-44100-48000.png", dpi=130); plt.close(fig)

cases = [("22050 to 48000", 22050, 48000, 1.0), ("44100 to 48000", 44100, 48000, 1.0), ("44100 at pitch 2 to 48000", 44100, 48000, 2.0)]
meth = ["linear", "sdl", "src_fastest", "src_medium", "r8b24"]
fig, ax = plt.subplots(len(cases), len(meth), figsize=(17, 9.5), sharex=True, sharey=True, layout="constrained")
for row, (label, src, dst, p) in enumerate(cases):
    T = 4.0
    t = np.arange(int(src * p * T)) / src          # sound time
    f1 = src / 2 * 0.999
    x = 0.5 * np.sin(2 * np.pi * (f1 / (2 * t[-1])) * t ** 2)
    for c, n in enumerate(meth):
        y = m.conv(n, src, dst, p, x)
        f, tt, S = signal.spectrogram(y, dst, window=("kaiser", 20), nperseg=1024, noverlap=768, mode="magnitude")
        ref = 0.5 / 2
        im = ax[row][c].pcolormesh(tt, f / 1000, 20 * np.log10(S / ref + 1e-9), vmin=-150, vmax=0, cmap="magma", rasterized=True)
        ax[row][c].grid(False)
        if row == 0: ax[row][c].set_title(m.NAMES[n])
        if c == 0: ax[row][c].set_ylabel(label + "\nkHz")
        if row == len(cases) - 1: ax[row][c].set_xlabel("seconds")
fig.colorbar(im, ax=ax, label="dB relative to the sweep", shrink=.8)
fig.savefig(m.OUT + "/sweeps.png", dpi=110); plt.close(fig)

# The hole at the start of a sound. With RS_PATCHED=<gap program built against a patched SDL> it is shown below for comparison.
exes = [(os.path.join(m.BUILD, "gap"), "SDL3 as pinned: silence at the end of the first mixed block", "#f47230")]
if os.environ.get("RS_PATCHED"):
    exes.append((os.environ["RS_PATCHED"], "Same, with the trial SDL3 patch", "#257de0"))
fig, ax = plt.subplots(len(exes), 1, figsize=(9, 2.6 * len(exes)), sharex=True, sharey=True, squeeze=False)
raw = os.path.join(tempfile.mkdtemp(), "g.f32")
for a, (exe, title, c) in zip(ax[:, 0], exes):
    subprocess.run([exe, "22050", raw, "480", "1", "0"], check=True)
    y = np.fromfile(raw, np.float32)[380:580]
    a.plot(np.arange(380, 580) / 48, y, color=c, lw=2)
    a.set_title(title, loc="left"); a.set_ylabel("sample")
ax[-1][0].set_xlabel("milliseconds after PlaySound (1 kHz tone, 22050 Hz sound, 48000 Hz output, 10 ms blocks)")
fig.tight_layout(); fig.savefig(m.OUT + "/start-gap.png", dpi=130)
