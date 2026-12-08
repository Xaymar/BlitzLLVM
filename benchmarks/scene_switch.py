#!/usr/bin/env python3
"""
Builds benchmarks/scene_switch.bb with blitzcc and runs it: what hidden scene branches and extra RenderWorld passes with the whole
world hidden cost the CPU (issue 1056). Several branches of rooms and meshes, one shown at a time, plus post passes that only see a quad.

    python3 benchmarks/scene_switch.py [--posts 0,3] [--branches 4] [--rooms 50] [--meshes 100] [--switch 30] [common options, see --help]

One run for each number of post passes asked for: what --posts 3 costs over --posts 0 is what the hidden world costs three more times
per frame. Without a display the program runs under xvfb-run (llvmpipe): the times are then only a smoke test.
"""
import benchutil


def main():
    runner = benchutil.Runner("scene_switch", __doc__, frames=600)
    p = runner.parser
    p.add_argument("--posts", default="0,3", help="post passes with the world hidden, one run each (default %(default)s)")
    p.add_argument("--branches", type=int, default=4, help="scene branches, one shown at a time (default %(default)s)")
    p.add_argument("--rooms", type=int, default=50, help="room pivots in each branch (default %(default)s)")
    p.add_argument("--meshes", type=int, default=100, help="meshes in each room (default %(default)s)")
    p.add_argument("--switch", type=int, default=30, help="frames between two switches of the shown branch, 0 never (default %(default)s)")
    args = runner.parse()
    for posts in (int(v) for v in args.posts.split(",")):
        env = {"BENCH_POSTS": posts, "BENCH_BRANCHES": args.branches, "BENCH_ROOMS": args.rooms, "BENCH_MESHES": args.meshes,
               "BENCH_SWITCH": args.switch}
        result = runner.run(env, "%d post passes (%d branches of %d x %d meshes)" % (posts, args.branches, args.rooms, args.meshes))
        lines = ["posts       %12d (%d meshes in all, one of %d branches shown)" % (posts, args.branches * args.rooms * args.meshes, args.branches)]
        if args.profile:
            lines.append("scene walk  collect %.3f ms, lights+cameras %.3f ms per frame (ProfileValue)" % (float(result.get("collect_ms", 0)), float(result.get("scan_ms", 0))))
        runner.report(lines)
        runner.save("posts%d" % posts, ("branches", "rooms", "meshes", "total_meshes", "posts", "switch", "switches", "collect_ms", "scan_ms"))


if __name__ == "__main__":
    main()
