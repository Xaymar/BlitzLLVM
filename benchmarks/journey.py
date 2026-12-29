#!/usr/bin/env python3
# The shared runner of the journey benchmarks (rpg.py, space.py): scripted playthroughs made of segments that are timed one by one,
# see journey_frame.bi. A journey's runner only names its segments and their counts and calls run().
import glob
import math
import os
import platform
import benchutil

HERE = os.path.dirname(os.path.abspath(__file__))


def run(name, doc, segments, counts, frames=1000, warmup=60, parts=()):
    """Builds and runs the journey benchmarks/<name>.bb with its segments (names in order) and prints each segment's times and its
    counts (segment -> names of its own values)."""
    runner = benchutil.Runner(name, doc, frames=frames, quick_frames=30, warmup=warmup, size="1920x1080", own="journey")
    parser = runner.parser
    parser.add_argument("--segments", default=os.environ.get("BENCH_SEGMENTS", ""), help="the segments to run, separated by commas (default all: %s)" % ",".join(segments))
    parser.add_argument("--scale", type=float, default=float(os.environ.get("BENCH_SCALE", 1.0)), help="multiplies what costs the CPU every frame: walkers, animals, guards, particles, physics (default %(default)s)")
    parser.add_argument("--detail", type=float, default=float(os.environ.get("BENCH_DETAIL", 1.0)), help="multiplies what costs the GPU: static models, plants, clutter, polygons (default %(default)s)")
    parser.add_argument("--no-audio", action="store_true", help="leave the sounds out")
    parser.add_argument("--no-post", action="store_true", help="leave the post-processing out (bloom, god rays, depth of field)")
    parser.add_argument("--shot-every", type=int, default=0, help="with --shots, also save a picture every N frames, to look at the script (not for measuring)")
    if parts:
        parser.add_argument("--hide", default="", help="leave parts out, separated by commas, to find what a hitch is: %s" % ", ".join(parts))
    parser.add_argument("--as-original", action="store_true", help="BlitzLLVM only: run what the original Blitz3D runs (its stand-ins, the .b3d models, "
                        "no post-processing; space without audio), to compare the two evenly")
    parser.add_argument("--shots", help="save a picture of every segment as <SHOTS><segment>.webp (lossless; .bmp on the original and with --as-original), such as --shots /tmp/shot-")
    args = runner.parse()
    if args.quick:
        args.scale = min(args.scale, 0.1)
        args.detail = min(args.detail, 0.1)
    wanted = [s.strip().lower() for s in args.segments.split(",") if s.strip()]
    unknown = [s for s in wanted if s not in segments]
    if unknown:
        parser.error("unknown segment %s, the segments are %s" % (", ".join(unknown), ", ".join(segments)))
    # The journeys are for finding the weak spots of BlitzLLVM. The original Blitz3D can run them for a comparison, with what it has
    # (see journey_original.bi): .b3d models made from the glTF ones, no post-processing (it has no render targets), no audio effects,
    # a stand-in for the physics. Compare it with BlitzLLVM run with --no-post.
    assets = os.path.join(HERE, "assets", "journey") + os.sep
    if args.as_original and runner.llvm:
        runner.own_variant = "original"
    if not runner.llvm or args.as_original:
        import journey_b3d
        b3d = os.path.join(HERE, "assets", "journey_b3d")
        journey_b3d.convert_all(os.path.join(HERE, "assets", "journey"), b3d)
        assets = b3d + os.sep
        if not args.no_post:
            print("note       the original Blitz3D has no render targets: post-processing is off (compare with BlitzLLVM --no-post)")
            args.no_post = True
        # The Blitz3D 1.118 SoLoud runtime spins forever in the ship hum's ChannelPitch (space_world.bi, ShipUpdate).
        if name == "space" and not args.no_audio:
            print("note       the original Blitz3D hangs in ChannelPitch of the space journey: audio is off (compare with BlitzLLVM --no-audio)")
            args.no_audio = True
    hide = [p.strip().lower() for p in getattr(args, "hide", "").split(",") if p.strip()]
    if [p for p in hide if p not in parts]:
        parser.error("unknown part %s, the parts are %s" % (", ".join(p for p in hide if p not in parts), ", ".join(parts)))
    audio = not args.no_audio
    env = {"BENCH_SEGMENTS": ",".join(wanted), "BENCH_SCALE": args.scale, "BENCH_DETAIL": args.detail, "BENCH_AUDIO": int(audio),
           "BENCH_POST": int(not args.no_post), "BENCH_HIDE": "," + ",".join(hide) + ",",
           "BENCH_ASSETS": assets}
    if args.shots:
        env["BENCH_SHOTS"] = os.path.abspath(args.shots) + (os.sep if args.shots.endswith(("/", os.sep)) else "")
        # The program writes the pictures but makes no folders: the folder of the prefix is made here.
        os.makedirs(os.path.dirname(env["BENCH_SHOTS"]) or ".", exist_ok=True)
        # journey_original.bi saves .bmp, the only format the original Blitz3D writes.
        print("pictures   %s<segment>.%s" % (env["BENCH_SHOTS"], "bmp" if not runner.llvm or args.as_original else "webp"))
    if args.shots and args.shot_every:
        env["BENCH_SHOT_EVERY"] = args.shot_every
    files = sorted(glob.glob(os.path.join(HERE, "journey_*.bi")) + glob.glob(os.path.join(HERE, name + "_*.bi")))
    files = [f for f in files if not f.endswith(("_llvm.bi", "_original.bi"))]
    v = runner.run(env, "%s at scale %g, detail %g%s%s%s" % (", ".join(wanted) or "all segments", args.scale, args.detail, "" if audio else ", no audio",
                                                           ", without " + ", ".join(hide) if hide else "", ", as the original" if args.as_original else ""), files)

    ran = [s for s in segments if s + "_ms_avg" in v]
    # ms_avg, fps, tris and draws of the whole journey, for ab.py and the common columns of the CSV.
    v["ms_avg"] = v["score_ms"]
    v["fps"] = v["score_fps"]
    v["tris"] = sum(v.get(s + "_tris", 0) for s in ran) / max(1, len(ran))
    v["draws"] = sum(v.get(s + "_draws", 0) for s in ran) / max(1, len(ran))

    print()
    print("  %-10s %9s %9s %9s %9s %9s %8s %9s %9s %10s %7s  %s" % ("segment", "avg ms", "median", "1% low", "0.1% low", "max", "fps", "update", "load", "tris", "draws",
                                                                   "bound" if runner.args.profile else ""))
    for s in ran:
        g = lambda k: v.get("%s_%s" % (s, k), 0)
        bound = ""
        if "%s_gpu_bound" % s in v:
            bound = "GPU (gpu %.2f, cpu %.2f ms)" % (g("gpu_frame_ms"), g("cpu_ms")) if g("gpu_bound") else "CPU (cpu %.2f, gpu %.2f ms)" % (g("cpu_ms"), g("gpu_frame_ms"))
        print("  %-10s %9.2f %9.2f %9.2f %9.2f %9.2f %8.1f %9.2f %9.0f %10.0f %7.0f  %s" % (s, g("ms_avg"), g("ms_median"), g("ms_low1"), g("ms_low01"), g("ms_max"), g("fps"),
                                                                                       g("update_ms"), g("load_ms"), g("tris"), g("draws"), bound))
    print()
    for s in ran:
        line = ", ".join("%s %g" % (k, v["%s_%s" % (s, k)]) for k in counts.get(s, ()) if "%s_%s" % (s, k) in v)
        print("  %-10s %s" % (s, line))
    print()
    for s in ran:
        slow = []
        for k in range(1, 5):
            key = "%s_slow%d_" % (s, k)
            if key + "ms" not in v:
                continue
            text = "%.1f ms at %d%%" % (v[key + "ms"], v[key + "at"])
            if key + "update" in v:
                # What that frame spent its time on: the game code, RenderWorld on the CPU, waiting for the GPU, the GPU (-1: not back).
                parts = ["update %.1f" % v[key + "update"]]
                if key + "rw" in v:
                    parts += ["render %.1f" % v[key + "rw"], "wait %.1f" % v[key + "wait"], "gpu %.1f" % v[key + "gpu"] if v[key + "gpu"] >= 0 else "gpu ?"]
                if key + "tris" in v:
                    parts += ["%.1fM tris" % (v[key + "tris"] / 1e6), "%d draws" % v[key + "draws"]]
                text += " (" + ", ".join(parts) + ")"
            slow.append(text)
        if slow:
            print("  %-10s slowest: %s" % (s, "; ".join(slow)))
    print()
    print("  score       %.2f ms (%.1f fps), geometric mean of the %d segments" % (v["score_ms"], v["score_fps"], len(ran)))
    print("  run         %.1f s, of which %.1f s loading screens, %.0f ms for the files at the start; %d timed frames per segment, %d warmup, scale %g, detail %g, audio %s"
          % (v["total_s"], v["load_ms"] / 1000, v["assets_ms"], v["frames"], v["warmup"], v["scale"], v.get("detail", 1), "on" if v["audio"] else "off"))
    print("  window      %.0fx%.0f, depth %.0f" % (v["width"], v["height"], v["depth"]))
    print("  build       %s (%s)" % (" ".join(runner.flags) or "no options", runner.version or "unknown compiler"))
    fields = ["segments", "scale", "detail", "audio", "score_ms", "score_fps", "load_ms", "total_s"]
    for s in segments:
        fields += ["%s_ms_avg" % s, "%s_ms_low1" % s, "%s_ms_low01" % s]
    runner.save("%s-%g-%g" % ("+".join(wanted) if wanted else "all", args.scale, args.detail), fields)

