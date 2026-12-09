#!/usr/bin/env python3
"""
Builds benchmarks/tornado.bb with blitzcc, runs it and prints the frame times of every segment of the tornado: a storm that crosses a
farm and tears through a town of wooden houses, every wall panel, roof panel, board, fence, car, wheel, tree, lamp post, log and stone
of which is a physics body (about 18,400 at scale 1), see tornado.bb. It loads the physics and the renderer at once. There are no
loading screens between the segments (approach, impact, peak, aftermath): the town is built once at the start. The result is also
saved as JSON (and added to a CSV) in benchmarks/results/.

    python3 benchmarks/tornado.py [--segments approach,impact,...] [--scale F] [--detail F] [--no-audio] [--shots PREFIX] [common options, see --help]

--frames (timed frames per segment; each segment simulates 15 seconds of the storm, spread over them) defaults to $BENCH_FRAMES or
1000, --warmup to 60, --size to 1920x1080; --scale (the size of the town, and so the number of bodies, and the swirling particles) and
--detail (the detail of the meshes and the funnel cloud) to 1.0; "--quick" is 30 frames per segment at scale and detail 0.1, for a look whether it works.
--profile (BlitzLLVM only) adds the CPU and GPU time per segment and which of them bounds it.

Each segment reports the bodies, how many were released (broke off) in it, the houses that fell in, the bodies in the air and awake
(averaged over every fourth frame), and the time of the wind forces (wind_ms), of PhysicsUpdate (physics_ms) and of moving the funnel
and particles (look_ms) per frame. A segment run on its own starts with the whole town standing, so compare like with like.

It needs BlitzLLVM (physics bodies); everything is made in code.
"""
import journey

SEGMENTS = ("approach", "impact", "peak", "aftermath")

OWN = ("bodies", "houses", "constraints", "released", "released_here", "houses_down", "down_here", "airborne", "airborne_max", "awake",
       "pushed", "wind_ms", "physics_ms", "look_ms", "particles")
COUNTS = {s: OWN for s in SEGMENTS}

if __name__ == "__main__":
    journey.run("tornado", __doc__, SEGMENTS, COUNTS)
