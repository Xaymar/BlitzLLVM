#!/usr/bin/env python3
"""
Builds benchmarks/space.bb with blitzcc, runs it and prints the frame times of every segment of the space journey: a scripted flight
from the galaxy map down to a city on a planet (galaxy, system, battle, approach, landing, flyover, city), see space.bb. There are no
loading screens between the segments: one world is made at the start, and everything after that streams in and out while the frames
are timed. The result is also saved as JSON (and added to a CSV) in benchmarks/results/.

    python3 benchmarks/space.py [--segments galaxy,system,...] [--scale F] [--detail F] [--no-audio] [--shots PREFIX] [common options, see --help]

--frames (timed frames per segment; the script of a segment is stretched over them) defaults to $BENCH_FRAMES or 1000, --warmup to
60, --size to 1920x1080, --scale (what costs the CPU) and --detail (what costs the GPU) to 1.0; "--quick" is 30 frames per segment
at scale and detail 0.1, for a look whether it works. --profile (BlitzLLVM only) adds the CPU and GPU time per segment and which of
them bounds it.

Warmup frames are only drawn before the first segment that runs (and before a segment that does not follow the one before it, while
the streaming fills in what is around it): a segment that follows on is timed from its first frame, hitches of the streaming
included. A segment run on its own therefore streams differently from the same segment in the whole journey, so compare like with
like.

The headline is score_ms, the geometric mean of the average frame times of the segments that ran. load_ms is the time of making the
world at the start, which is not part of any frame.

The walkers and the scanned rocks are glTF models from benchmarks/assets/journey (see journey_assets.py and CREDITS.md there); the
ships, planets, galaxy, ground and city are made in code. The journeys are for finding the weak spots of BlitzLLVM; the original
Blitz3D (--blitzcc .../bin/blitzcc.exe) runs them for a comparison only, with .b3d copies of the models (journey_b3d.py) and stand-ins
for what it does not have (journey_original.bi): no post-processing, no audio effects, render targets drawn into the back buffer.
Compare it with BlitzLLVM run with --no-post.
"""
import journey

SEGMENTS = ("galaxy", "system", "battle", "approach", "landing", "flyover", "city")

COMMON = ("dust", "trail_verts", "cubes", "brackets", "level", "xp", "gold", "ui_quads")
# What --hide can leave out, to find what a hitch is.
PARTS = ("smog", "search", "walkers", "cars", "signs", "near", "city", "near-trees", "bushes", "far-forest", "grass", "clouds", "sea", "trails")

COUNTS = {
    "galaxy": ("stars", "bodies", "clouds", "steps", "pairs", "written", "sky_stars", "sky_galaxies", "sky_clouds") + COMMON,
    "system": ("bodies", "belt", "solved", "planet_swaps", "field_made", "field_freed", "rocks", "rock_swaps", "shots", "mined") + COMMON,
    "battle": ("ships", "jumps", "left", "shots", "hits", "kills", "player_kills", "ship_swaps") + COMMON,
    "approach": ("solved", "planet_swaps", "jumps", "left", "orbit_quads", "patches_built", "patches_shown") + COMMON,
    "landing": ("chunks_built", "chunks_freed", "chunks_shown", "ground_tris", "trees", "full_trees", "model_chunks", "cards", "grass", "waves", "clouds", "orbit_quads", "patches_built", "patches_shown") + COMMON,
    "flyover": ("chunks_built", "chunks_freed", "chunks_shown", "ground_tris", "trees", "full_trees", "model_chunks", "cards", "grass", "waves", "clouds") + COMMON,
    "city": ("chunks_built", "chunks_freed", "trees", "full_trees", "model_chunks", "cards", "grass", "city_built", "city_freed", "towers", "signs", "bands", "walkers", "cars", "spawned", "turns", "streets", "lamps", "facades", "facades_now", "windows", "rooms") + COMMON,
}

if __name__ == "__main__":
    journey.run("space", __doc__, SEGMENTS, COUNTS, parts=PARTS)
