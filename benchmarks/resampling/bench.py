#!/usr/bin/env python3
"""CPU cost of each resampler: microseconds of one core per voice per second of sound. Runs every setup in turn for several
rounds (so drift hits all of them alike) and prints the median.

    python3 benchmarks/resampling/bench.py <build folder> [--rounds 7] [--seconds 2] > results.txt"""
import argparse
import os
import statistics
import subprocess

p = argparse.ArgumentParser()
p.add_argument("build")
p.add_argument("--rounds", type=int, default=7)
p.add_argument("--seconds", type=float, default=2.0)
a = p.parse_args()
exe = ".exe" if os.name == "nt" else ""
rs = os.path.join(a.build, "rs" + exe)
pffft = os.path.join(a.build, "rs_pffft" + exe)

METHODS = [(rs, "linear"), (rs, "sdl"), (rs, "src_fastest"), (rs, "src_medium"), (rs, "src_best"), (rs, "r8b16"), (rs, "r8b24"),
           (rs, "r8b"), (pffft, "r8b16"), (pffft, "r8b24")]
# Sound rate, output rate, pitch, channels, voices.
SETUPS = [(22050, 48000, 1.0, 1, 32), (44100, 48000, 1.0, 1, 32), (44100, 48000, 1.0, 2, 1), (44100, 48000, 1.02, 1, 32),
          (44100, 48000, 2.0, 1, 32)]

took = {}
made = {}
for _ in range(a.rounds):
    for setup in SETUPS:
        for program, method in METHODS:
            args = [program, "bench", method, *map(str, setup), str(a.seconds if "src_best" not in method else a.seconds / 4)]
            line = subprocess.run(args, check=True, capture_output=True, text=True).stdout.strip().split(",")
            key = (setup, method + ("+pffft" if program == pffft else ""))
            took.setdefault(key, []).append(float(line[6]))
            made.setdefault(key, []).append(float(line[7]))
print("sound,output,pitch,channels,voices,method,us_per_voice_second,min,max,create_ms")
for (setup, method), t in took.items():
    print(",".join(map(str, setup)) + f",{method},{statistics.median(t):.1f},{min(t):.1f},{max(t):.1f},{statistics.median(made[(setup, method)]):.3f}")
for src in (22050, 44100):
    print(subprocess.run([rs, "info", str(src), "48000"], check=True, capture_output=True, text=True).stdout, end="")
