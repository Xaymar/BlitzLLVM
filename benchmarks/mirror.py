#!/usr/bin/env python3
"""
Builds benchmarks/mirror.bb with blitzcc and runs it once for each number of mirrors and view asked for: what a floor mirror and a
wall mirror cost when the camera looks a little down, steeply down, or up (where no mirror can be seen). The window is 1920x1080 by
default, so that the GPU has work; add --profile for the GPU time of a frame.

    python3 benchmarks/mirror.py [--mirrors 0,1,2] [--views 0,1,2] [--cubes 24] [common options, see --help]

Views: 0 level (15 degrees down), 1 tilted (60 degrees down), 2 up (40 degrees up). Without a display the program runs under xvfb-run
(llvmpipe): the times are then only a smoke test.
"""
import benchutil


def main():
    runner = benchutil.Runner("mirror", __doc__, frames=600, size="1920x1080")
    p = runner.parser
    p.add_argument("--mirrors", default="0,1,2", help="numbers of mirrors to run, one run each (default %(default)s)")
    p.add_argument("--views", default="0,1,2", help="views to run, one run each (default %(default)s)")
    p.add_argument("--cubes", type=int, default=24, help="cubes along each side of the field (default %(default)s)")
    args = runner.parse()
    for view in (int(v) for v in args.views.split(",")):
        for mirrors in (int(v) for v in args.mirrors.split(",")):
            env = {"BENCH_MIRRORS": mirrors, "BENCH_VIEW": view, "BENCH_CUBES": args.cubes}
            runner.run(env, "%d mirrors, view %d" % (mirrors, view))
            runner.report(["mirrors     %12d (view %d)" % (mirrors, view)])
            runner.save("view%d_mirrors%d" % (view, mirrors), ("mirrors", "view", "cubes"))


if __name__ == "__main__":
    main()
