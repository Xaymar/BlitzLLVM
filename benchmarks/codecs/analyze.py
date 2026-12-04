#!/usr/bin/env python3
# Statistics for codecbench results: one or more CSV files (one per machine) in, a Markdown report out.
#
# For every machine, category and codec it takes the time of each round for the whole category (the sum over its files of the time of
# one call), so that every round gives one sample per codec. From those samples it gives:
#
#   - the median speed in MB/s (bytes of uncompressed data per second, 1 MB = 10^6 bytes) with a bootstrap 95% confidence interval,
#   - the ratio (uncompressed / compressed bytes, over the whole category; the same in every round),
#   - the Pareto front: codecs that no other codec beats in ratio and in speed at once,
#   - against the formats that CompressBank has (zlib-ng level 6 and our LZ4): how much faster or slower, with a bootstrap 95% CI of the
#     ratio of medians and a Mann-Whitney U p-value, Holm-corrected over all codecs of the category. A difference counts only if p < 0.05
#     and the CI does not include 1.
#
#   analyze.py results-*.csv [--out report.md] [--baseline zlib-ng:6] [--baseline ours-lz4:0]
#
# Only the Python standard library, so that it runs anywhere.

import argparse
import csv
import math
import random
import statistics
import sys
from collections import defaultdict
from pathlib import Path


def bootstrap_ci(values, stat=statistics.median, n=2000, seed=1):
    rng = random.Random(seed)
    k = len(values)
    if k < 2:
        return (stat(values), stat(values))
    stats = sorted(stat([values[rng.randrange(k)] for _ in range(k)]) for _ in range(n))
    return (stats[int(0.025 * n)], stats[int(0.975 * n) - 1])


def bootstrap_ratio_ci(a, b, n=2000, seed=2):
    """CI of median(a) / median(b), resampling both."""
    rng = random.Random(seed)
    ka, kb = len(a), len(b)
    if ka < 2 or kb < 2:
        r = statistics.median(a) / statistics.median(b)
        return (r, r)
    stats = sorted(
        statistics.median([a[rng.randrange(ka)] for _ in range(ka)]) / statistics.median([b[rng.randrange(kb)] for _ in range(kb)])
        for _ in range(n)
    )
    return (stats[int(0.025 * n)], stats[int(0.975 * n) - 1])


def mann_whitney_p(a, b):
    """Two-sided Mann-Whitney U test, normal approximation with tie correction (fine from about 8 samples each)."""
    n1, n2 = len(a), len(b)
    if n1 == 0 or n2 == 0:
        return 1.0
    combined = sorted([(v, 0) for v in a] + [(v, 1) for v in b])
    ranks = [0.0] * len(combined)
    ties = 0.0
    i = 0
    while i < len(combined):
        j = i
        while j + 1 < len(combined) and combined[j + 1][0] == combined[i][0]:
            j += 1
        rank = (i + j) / 2 + 1
        for k in range(i, j + 1):
            ranks[k] = rank
        t = j - i + 1
        ties += t**3 - t
        i = j + 1
    r1 = sum(r for r, (_, g) in zip(ranks, combined) if g == 0)
    u1 = r1 - n1 * (n1 + 1) / 2
    mu = n1 * n2 / 2
    n = n1 + n2
    sigma = math.sqrt(n1 * n2 / 12 * ((n + 1) - ties / (n * (n - 1))))
    if sigma == 0:
        return 1.0
    z = (abs(u1 - mu) - 0.5) / sigma
    return max(0.0, min(1.0, math.erfc(max(z, 0) / math.sqrt(2))))


def holm(pvalues):
    """Holm-Bonferroni adjusted p-values, in the order given."""
    order = sorted(range(len(pvalues)), key=lambda i: pvalues[i])
    adjusted = [1.0] * len(pvalues)
    running = 0.0
    m = len(pvalues)
    for rank, i in enumerate(order):
        running = max(running, min(1.0, (m - rank) * pvalues[i]))
        adjusted[i] = running
    return adjusted


def mbps(size, ns):
    return size / ns * 1e3  # bytes per ns * 1e9 / 1e6


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("csv", nargs="+", type=Path)
    parser.add_argument("--out", type=Path)
    parser.add_argument("--baseline", action="append", default=None, help="codec:level to compare with (default zlib-ng:6, ours-lz4:0)")
    parser.add_argument("--skip-rounds", type=int, default=0, help="drop the first N rounds")
    args = parser.parse_args()
    baselines = args.baseline or ["zlib-ng:6", "ours-lz4:0"]

    # rows[(machine, category, codec)][round] = [size, compressed, c_ns, d_ns] summed over the files of the category
    rows = defaultdict(lambda: defaultdict(lambda: [0, 0, 0.0, 0.0]))
    files = defaultdict(set)
    for path in args.csv:
        with path.open(newline="") as f:
            for r in csv.DictReader(f):
                rnd = int(r["round"])
                if rnd <= args.skip_rounds:
                    continue
                key = (r["machine"], r["category"], f"{r['codec']}:{r['level']}")
                acc = rows[key][rnd]
                acc[0] += int(r["size"])
                acc[1] += int(r["compressed"])
                acc[2] += float(r["compress_ns"])
                acc[3] += float(r["decompress_ns"])
                files[(r["machine"], r["category"])].add(r["file"])

    machines = sorted({k[0] for k in rows})
    categories = sorted({k[1] for k in rows})
    out = []
    out.append("# codecbench results\n")
    out.append(f"Machines: {', '.join(machines)}. Speeds are medians over rounds of MB/s (10^6 bytes of uncompressed data per second) "
               "for the whole category, [bootstrap 95% CI]. Ratio = uncompressed / compressed. "
               "Pareto = no other codec is both smaller and faster (compress or decompress).\n")

    for machine in machines:
        for category in categories:
            codecs = sorted(k[2] for k in rows if k[0] == machine and k[1] == category)
            if not codecs:
                continue
            stats = {}
            for codec in codecs:
                rounds = rows[(machine, category, codec)]
                size, comp = next(iter(rounds.values()))[:2]
                c = [mbps(v[0], v[2]) for v in rounds.values()]
                d = [mbps(v[0], v[3]) for v in rounds.values()]
                stats[codec] = {
                    "ratio": size / comp,
                    "size": size,
                    "c": c,
                    "d": d,
                    "c_med": statistics.median(c),
                    "d_med": statistics.median(d),
                    "c_ci": bootstrap_ci(c),
                    "d_ci": bootstrap_ci(d),
                    "n": len(c),
                }

            def pareto(speed):
                front = set()
                for a in codecs:
                    sa = stats[a]
                    if not any(
                        stats[b]["ratio"] >= sa["ratio"] and stats[b][speed] >= sa[speed]
                        and (stats[b]["ratio"] > sa["ratio"] or stats[b][speed] > sa[speed])
                        for b in codecs if b != a
                    ):
                        front.add(a)
                return front

            pc, pd = pareto("c_med"), pareto("d_med")
            nfiles = len(files[(machine, category)])
            total = stats[codecs[0]]["size"]
            out.append(f"\n## {machine} / {category} ({nfiles} files, {total / 1e6:.3f} MB, {stats[codecs[0]]['n']} rounds)\n")
            header = "| codec | ratio | compress MB/s | decompress MB/s | Pareto |"
            out.append(header)
            out.append("|---|---:|---:|---:|---|")
            for codec in sorted(codecs, key=lambda k: -stats[k]["ratio"]):
                s = stats[codec]
                mark = " ".join(x for x, ok in (("C", codec in pc), ("D", codec in pd)) if ok)
                out.append(f"| {codec} | {s['ratio']:.3f} | {s['c_med']:.1f} [{s['c_ci'][0]:.1f}, {s['c_ci'][1]:.1f}] | "
                           f"{s['d_med']:.1f} [{s['d_ci'][0]:.1f}, {s['d_ci'][1]:.1f}] | {mark} |")

            for base in baselines:
                if base not in stats:
                    continue
                b = stats[base]
                others = [c for c in codecs if c != base]
                pc_raw = [mann_whitney_p(stats[c]["c"], b["c"]) for c in others]
                pd_raw = [mann_whitney_p(stats[c]["d"], b["d"]) for c in others]
                pc_adj, pd_adj = holm(pc_raw), holm(pd_raw)
                out.append(f"\nAgainst **{base}** (speed x = codec / {base}; * = p < 0.05 after Holm and CI excludes 1):\n")
                out.append("| codec | size vs base | compress x [CI] | p | decompress x [CI] | p |")
                out.append("|---|---:|---:|---:|---:|---:|")
                for i, codec in enumerate(others):
                    s = stats[codec]
                    rc = s["c_med"] / b["c_med"]
                    rd = s["d_med"] / b["d_med"]
                    cic = bootstrap_ratio_ci(s["c"], b["c"])
                    cid = bootstrap_ratio_ci(s["d"], b["d"])
                    sc = "*" if pc_adj[i] < 0.05 and not (cic[0] <= 1 <= cic[1]) else ""
                    sd = "*" if pd_adj[i] < 0.05 and not (cid[0] <= 1 <= cid[1]) else ""
                    out.append(f"| {codec} | {b['ratio'] / s['ratio'] * 100:.1f}% | {rc:.2f}{sc} [{cic[0]:.2f}, {cic[1]:.2f}] | "
                               f"{pc_adj[i]:.2g} | {rd:.2f}{sd} [{cid[0]:.2f}, {cid[1]:.2f}] | {pd_adj[i]:.2g} |")

    if len(machines) > 1:
        out.append("\n## Across machines\n")
        out.append("Compress and decompress speed relative to zlib-ng:6 per machine (all categories together), to see whether the ranking "
                   "holds everywhere.\n")
        allcodecs = sorted({k[2] for k in rows})
        out.append("| codec | " + " | ".join(f"{m} C | {m} D" for m in machines) + " |")
        out.append("|---|" + "---:|---:|" * len(machines))
        for codec in allcodecs:
            cells = []
            for m in machines:
                def total(cd, k):
                    per_round = defaultdict(float)
                    size = 0
                    for (mm, cat, cc), rounds in rows.items():
                        if mm == m and cc == k:
                            for rnd, v in rounds.items():
                                per_round[rnd] += v[cd]
                            size += next(iter(rounds.values()))[0]
                    return size, statistics.median(per_round.values()) if per_round else None
                sb, cb = total(2, "zlib-ng:6")
                sc, cc = total(2, codec)
                _, db = total(3, "zlib-ng:6")
                _, dc = total(3, codec)
                if cb and cc:
                    cells.append(f"{cb / cc:.2f} | {db / dc:.2f}")
                else:
                    cells.append("- | -")
            out.append(f"| {codec} | " + " | ".join(cells) + " |")

    text = "\n".join(out) + "\n"
    if args.out:
        args.out.write_text(text)
    else:
        sys.stdout.write(text)


if __name__ == "__main__":
    main()
