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

The people, animals and props are glTF models from benchmarks/assets/journey (see journey_assets.py and CREDITS.md there). The
journeys are for finding the weak spots of BlitzLLVM; the original Blitz3D (--blitzcc .../bin/blitzcc.exe) runs them for a comparison
only, with .b3d copies of the models (journey_b3d.py) and stand-ins for what it does not have (journey_original.bi): no
post-processing, no audio effects, a simple stand-in for the physics (Jolt in BlitzLLVM) and the sky of the sewer copied into its
texture. Compare it with BlitzLLVM run with --no-post.

Without a display the program runs under xvfb-run, which with Mesa means llvmpipe: the times are then mostly the CPU rasterizing and
only a smoke test.
"""
import journey

SEGMENTS = ("hut", "forest", "city", "sewer", "dungeon")

# The segment's own counts, printed after its times.
COUNTS = {
    "hut": ("props", "clutter", "candles", "bodies", "chips", "respawns", "fallen", "boards", "fades", "near", "aims", "picks", "taken", "level", "xp", "ui_quads", "ui_glyphs"),
    "forest": ("chunks", "props", "plants", "floratris", "active", "trees", "swaps", "animals", "fled", "insects", "sounds", "voices", "ui_quads"),
    "city": ("entities", "houses", "props", "greens", "walkers", "guards", "bought", "turns", "sounds", "ui_quads"),
    "sewer": ("cells", "walkers", "branches", "panels", "fades", "rubble", "ground", "waves", "drips", "splashes", "passes", "sounds", "ui_quads"),
    "dungeon": ("cells", "panels", "ground", "fades", "near", "props", "rubble", "torches", "lit", "guards", "searches", "expanded", "checks", "seen", "ui_quads"),
}

if __name__ == "__main__":
    journey.run("rpg", __doc__, SEGMENTS, COUNTS)
