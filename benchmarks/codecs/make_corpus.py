#!/usr/bin/env python3
# Puts together the data that codecbench compresses, in one folder per category:
#
#   maps/       Stranded II maps (.s2) from third_party/Stranded2: terrain heights, colour map, objects, units, items, scripts.
#   snapshots/  per-frame game state as a game would send it every frame: unit id, position, yaw, health, flags, written like
#               PokeInt / PokeFloat. "raw" is the state itself, "delta" the state XORed with the frame before, which is what a game
#               that sends changes would compress. Synthetic, with units walking smoothly; sizes from 16 to 1024 units.
#   assets/     other game data from Stranded II: a mesh, textures (.bmp), a sound (.wav), definition text (.inf), Blitz source.
#   random/     data that does not compress, to see what each codec costs when it cannot win anything.
#   extra/      anything given with --extra (for example real Stranded 2.5 saves and snapshots), copied as they are.
#
#   make_corpus.py <out folder> [--extra <folder> ...]

import argparse
import random
import math
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
STRANDED = ROOT / "third_party" / "Stranded2"
MOD = STRANDED / "mods" / "Stranded II"

MAPS = [
    "maps/adventure/map01.s2",
    "maps/Survival Guide.s2",
    "maps/adventure/map04.s2",
    "maps/menu/menu.s2",
    "maps/adventure/map02.s2",
    "maps/adventure/map05.s2",
]

ASSETS = [
    "gfx/broken_well.b3d",
    "gfx/floracarnivora.b3d",
    "gfx/struc5.bmp",
    "sys/gfx/terrainstructure.bmp",
    "sfx/eat.wav",
]


def snapshot(units, frame, rng_seed):
    """The state of every unit at a frame, 24 bytes each: id, x, y, z, yaw, health (Int and Floats) and flags (Int)."""
    rng = random.Random(rng_seed)
    out = bytearray()
    t = frame / 60.0
    for i in range(units):
        # Every unit walks its own slow circle around its home; a third stand still; health drops now and then.
        hx, hz = rng.uniform(-2000, 2000), rng.uniform(-2000, 2000)
        speed = 0.0 if i % 3 == 0 else rng.uniform(0.05, 0.4)
        radius = rng.uniform(5, 60)
        angle = rng.uniform(0, 6.283) + speed * t
        x = hx + radius * math.cos(angle)
        z = hz + radius * math.sin(angle)
        y = 20.0 + 3.0 * math.sin(hx * 0.01 + hz * 0.013)
        yaw = (angle * 57.29578 + 90.0) % 360.0 - 180.0
        health = max(0.0, 100.0 - (frame // 37 if i % 7 == 0 else 0) * 2.5)
        flags = (1 if speed > 0 else 0) | ((i % 4) << 4)
        out += struct.pack("<ifffffi", 1000 + i, x, y, z, yaw, health, flags)
    return bytes(out)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    parser.add_argument("--extra", type=Path, action="append", default=[])
    args = parser.parse_args()

    if not MOD.is_dir():
        sys.exit(f"make_corpus: {MOD} is missing")
    if args.out.exists() and any(args.out.iterdir()):
        sys.exit(f"make_corpus: {args.out} is not empty")

    def put(category, name, data):
        path = args.out / category / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)

    for rel in MAPS:
        put("maps", Path(rel).name.replace(" ", "_"), (MOD / rel).read_bytes())
    for rel in ASSETS:
        put("assets", Path(rel).name, (MOD / rel).read_bytes())
    put("assets", "sys.inf", b"".join(p.read_bytes() for p in sorted((MOD / "sys").glob("*.inf"))))
    put("assets", "source.bb", b"".join(p.read_bytes() for p in sorted((STRANDED / "includes").glob("*.bb"))))

    for units in (16, 64, 256, 1024):
        before = snapshot(units, 599, units)
        now = snapshot(units, 600, units)
        put("snapshots", f"raw_{units:04d}.bin", now)
        put("snapshots", f"delta_{units:04d}.bin", bytes(a ^ b for a, b in zip(now, before)))

    rng = random.Random(883)
    put("random", "random_4k.bin", rng.randbytes(4096))
    put("random", "random_256k.bin", rng.randbytes(262144))

    for folder in args.extra:
        for path in sorted(folder.rglob("*")):
            if path.is_file():
                put("extra", str(path.relative_to(folder)), path.read_bytes())

    total = sum(p.stat().st_size for p in args.out.rglob("*") if p.is_file())
    print(f"{sum(1 for p in args.out.rglob('*') if p.is_file())} files, {total / 1048576:.2f} MiB in {args.out}")


if __name__ == "__main__":
    main()
