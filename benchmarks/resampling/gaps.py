#!/usr/bin/env python3
"""Counts the runs of silence that SDL3_mixer puts into a playing 1 kHz tone, for several sound rates and block sizes, and
through the device path with SDL's disk driver. python3 benchmarks/resampling/gaps.py <path of the gap program>"""
import os
import subprocess
import sys
import tempfile

import numpy as np


def runs(y):
    """Runs of exact zeros between the first and the last sample that is not zero."""
    nz = np.flatnonzero(y)
    y = y[nz[0]:nz[-1] + 1]
    d = np.diff(np.concatenate([[0], (y == 0).astype(int), [0]]))
    return [(int(s), int(e - s)) for s, e in zip(np.flatnonzero(d == 1), np.flatnonzero(d == -1)) if e - s >= 2]


raw = os.path.join(tempfile.mkdtemp(), "gap.f32")
# Sound rate, block size (0: the device path), pitch ratio, whether the pitch changes every block.
for src, block, ratio, vary in [(44100, 480, 1, 0), (44100, 128, 1, 0), (44100, 1024, 1, 0), (44100, 4096, 1, 0), (22050, 480, 1, 0),
                                (11025, 480, 1, 0), (48000, 480, 1, 0), (48000, 480, 1.1, 0), (44100, 480, 1, 1), (48000, 480, 1, 1),
                                (44100, 0, 1, 0), (22050, 0, 1, 0), (48000, 0, 1, 0), (44100, 0, 1, 1)]:
    env = dict(os.environ)
    if os.path.exists(raw):
        os.remove(raw)
    if block == 0:
        env.update(SDL_AUDIO_DRIVER="disk", SDL_AUDIO_DISK_OUTPUT_FILE=raw)
    subprocess.run([sys.argv[1], str(src), raw, str(block), str(ratio), str(vary)], env=env, check=True)
    found = runs(np.fromfile(raw, np.float32))
    print(f"sound {src} Hz, block {block or 'device'}, pitch {ratio}{' changing' if vary else ''}: {len(found)} gaps (start, length) {found[:4]}")
