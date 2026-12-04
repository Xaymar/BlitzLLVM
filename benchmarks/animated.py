#!/usr/bin/env python3
"""
Builds benchmarks/animated.bb with blitzcc, runs it and prints the frame times: many skinned tubes (.b3d) and wavy flags (.md2), each
playing its animation from another point. UpdateWorld and drawing are timed.

    python3 benchmarks/animated.py [--kind skin|md2|both] [--count N] [--rings N] [--sides N] [--bones N] [--flag N]
                                   [--gpu-posing 0|1] [common options, see --help]

--gpu-posing sets BLITZLLVM_GPU_POSING for BlitzLLVM: 1 (the default) poses for drawing on the GPU, 0 draws the vertices the CPU
posed, as before #959. The original Blitz3D ignores it and can be used with --blitzcc (see flythrough.py); it keeps 4 bones a vertex,
and this benchmark gives a vertex 2.

Without a display the program runs under xvfb-run, which with Mesa means llvmpipe: the times are then mostly the CPU rasterizing
and only a smoke test. Run each setting a few times and alternate them. --profile adds the GPU time of the passes per frame.
"""
import benchutil


def main():
    runner = benchutil.Runner("animated", __doc__, frames=300, quick_frames=20, warmup=5)
    p = runner.parser
    p.add_argument("--kind", default="both", choices=("skin", "md2", "both"), help="which models (default %(default)s)")
    p.add_argument("--count", type=int, default=200, help="models of each kind (default %(default)s)")
    p.add_argument("--rings", type=int, default=64, help="rings of a tube (default %(default)s)")
    p.add_argument("--sides", type=int, default=32, help="corners of a ring (default %(default)s)")
    p.add_argument("--bones", type=int, default=16, help="bones of a tube (default %(default)s)")
    p.add_argument("--flag", type=int, default=24, help="squares per side of a flag, at most 44 (default %(default)s)")
    p.add_argument("--gpu-posing", default="1", choices=("0", "1"), help="BLITZLLVM_GPU_POSING (default %(default)s)")
    args = runner.parse()
    if args.quick:
        args.count, args.rings, args.sides = 20, 16, 12
    env = {"BENCH_KIND": args.kind, "BENCH_COUNT": args.count, "BENCH_RINGS": args.rings, "BENCH_SIDES": args.sides,
           "BENCH_BONES": args.bones, "BENCH_FLAG": args.flag, "BLITZLLVM_GPU_POSING": args.gpu_posing}
    tube = (args.rings + 1) * (args.sides + 1)
    flag = (args.flag + 1) ** 2
    what = "%d %s, tubes of %d vertices and %d bones, flags of %d vertices, GPU posing %s" % (
        args.count, args.kind, tube, args.bones, flag, args.gpu_posing if runner.llvm else "n/a")
    runner.run(env, what)
    runner.report(["models      %d of each kind (%s)" % (args.count, args.kind),
                   "tube        %d vertices, %d bones" % (tube, args.bones),
                   "flag        %d vertices" % flag,
                   "gpu posing  %s" % (args.gpu_posing if runner.llvm else "n/a")])
    runner.save("%s-%d-gpu%s" % (args.kind, args.count, args.gpu_posing), ("count", "rings", "sides", "bones", "flag"))


if __name__ == "__main__":
    main()
