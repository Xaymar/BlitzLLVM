#!/usr/bin/env python3
"""
Builds benchmarks/camera_effects.bb with blitzcc and runs it once for each mode asked for: what Dither and AntiAlias cost with a world
camera and BENCH_EXTRA cameras on top of it, and what CameraDither and CameraAntiAlias save when the extra cameras leave them out.

    python3 benchmarks/camera_effects.py [--modes 0,1,2,3] [--aa 1] [--extra 3] [--cubes 24] [--no-camera-commands] [common options, see --help]

Modes: 0 nothing, 1 Dither and AntiAlias for every camera, 2 the same with CameraDither 0 and CameraAntiAlias 0 on the extra cameras,
3 only the world camera gets them by CameraDither 1 and CameraAntiAlias (the same picture as 2). --no-camera-commands builds without
the two commands (for a BlitzLLVM before them, to compare mode 1 with it); the original Blitz3D never has them. Modes 2 and 3 are
then the same as 1 and 0. Without a display the program runs under xvfb-run (llvmpipe): the times are then only a smoke test.
"""
import os
import tempfile

import benchutil


def main():
    runner = benchutil.Runner("camera_effects", __doc__, frames=600)
    p = runner.parser
    p.add_argument("--modes", default="0,1,2,3", help="modes to run, one run each (default %(default)s)")
    p.add_argument("--aa", type=int, default=1, help="mode of AntiAlias: 1 SMAA, 2 SMAA T2x (default %(default)s)")
    p.add_argument("--extra", type=int, default=3, help="cameras besides the world camera (default %(default)s)")
    p.add_argument("--cubes", type=int, default=24, help="cubes along each side of the field (default %(default)s)")
    p.add_argument("--no-camera-commands", action="store_true", help="build without CameraDither and CameraAntiAlias")
    args = runner.parse()
    with_commands = runner.llvm and not args.no_camera_commands
    here = os.path.dirname(os.path.abspath(__file__))
    with tempfile.TemporaryDirectory() as directory:
        override = os.path.join(directory, "camera_effects_override.bi")
        with open(os.path.join(here, "camera_effects_with.bi" if with_commands else "camera_effects_without.bi")) as source, open(override, "w") as target:
            target.write(source.read())
        for mode in (int(v) for v in args.modes.split(",")):
            env = {"BENCH_MODE": mode, "BENCH_AA": args.aa, "BENCH_EXTRA": args.extra, "BENCH_CUBES": args.cubes}
            runner.run(env, "mode %d (AntiAlias %d, %d extra cameras)" % (mode, args.aa, args.extra), [override])
            runner.report(["mode        %12d (AntiAlias %d, %d extra cameras, commands %s)" % (mode, args.aa, args.extra, "yes" if with_commands else "no")])
            runner.save("mode%d" % mode, ("mode", "aa", "extra", "cubes", "overrides"))


if __name__ == "__main__":
    main()
