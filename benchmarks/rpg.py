#!/usr/bin/env python3
"""
Builds benchmarks/rpg.bb with blitzcc, runs it and prints the frame times of every segment of the RPG journey: a scripted playthrough
of a role-playing game (hut, forest, city, sewer, dungeon), each segment behind its own loading screen, see rpg.bb. The result is also
saved as JSON (and added to a CSV) in benchmarks/results/.

    python3 benchmarks/rpg.py [--segments hut,forest,...] [--scale F] [--no-audio] [--shots PREFIX] [common options, see --help]

--frames (timed frames per segment; the script of a segment is stretched over them) defaults to $BENCH_FRAMES or 1000, --warmup (per
segment) to 60, --size to 1920x1080, --scale (the number of objects of every segment) to 1.0; "--quick" is 30 frames per segment at
scale 0.1, for a look whether it works. --profile (BlitzLLVM only) adds the CPU and GPU time per segment and which of them bounds it.

The headline is score_ms, the geometric mean of the average frame times of the segments that ran: every segment weighs the same,
whatever its frame rate. For ab.py it is the default metric (ms_avg is score_ms here); a single segment is --metric forest_ms_avg and
so on. load_ms is the time of the loading screens, which is not part of any frame.

The original Blitz3D works too, so that its speed can be compared: --blitzcc C:\\Blitz3D\\bin\\blitzcc.exe (BLITZPATH is set to the
folder with bin\\ in it unless it is set). It has no -O3, no --profile and no draw counters (they are 0), its window can be at most
2048 in each direction, it renders into textures through the back buffer and CopyRect, and it has no audio effects (journey_original.bi).
Its sounds are left out outside Windows (under Wine), as with --no-audio.

Without a display the program runs under xvfb-run, which with Mesa means llvmpipe: the times are then mostly the CPU rasterizing and
only a smoke test.
"""
import journey

SEGMENTS = ("hut", "forest", "city", "sewer", "dungeon")

# The segment's own counts, printed after its times.
COUNTS = {
    "hut": ("props", "aims", "picks", "taken", "level", "xp", "ui_quads", "ui_glyphs"),
    "forest": ("chunks", "active", "trees", "swaps", "animals", "fled", "insects", "sounds", "voices", "ui_quads"),
    "city": ("entities", "walkers", "guards", "bought", "turns", "sounds", "ui_quads"),
    "sewer": ("cells", "walkers", "waves", "drips", "splashes", "passes", "sounds", "ui_quads"),
    "dungeon": ("cells", "props", "torches", "lit", "guards", "searches", "expanded", "checks", "seen", "ui_quads"),
}

if __name__ == "__main__":
    journey.run("rpg", __doc__, SEGMENTS, COUNTS)
