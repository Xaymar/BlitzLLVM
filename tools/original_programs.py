#!/usr/bin/env python3
"""The sample programs, games and tutorials that came with the original Blitz3D and BlitzPlus (the third_party/blitz3d and third_party/blitzplus_msvc2017 submodules).

  original_programs.py list                    Print the programs, one per line (file names are relative to third_party/)
  original_programs.py compile-one BLITZCC PROGRAM OUT   Compile one program, print the output of the compiler when it fails
  original_programs.py run-one OUT PROGRAM     Run a compiled program without a window (BLITZLLVM_HEADLESS=1) for a few seconds: still running or exit code 0 is a pass
  original_programs.py compile BLITZCC [OUT]   Compile every program with BLITZCC, print a pass/fail list and the first error of each failure
  original_programs.py compatibility BLITZCC   Check every program in compatibility mode (-c --compatibility): it must only use what its original has

A program is a .bb file that no other .bb file of the same tree includes; the files that it includes are part of it.
"""
import os
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "."))
import procutil  # noqa: E402

REPO = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
ROOT = os.path.join(REPO, "third_party")
TREES = [
    "blitz3d/_release/samples",
    "blitz3d/_release/Games",
    "blitz3d/_release/tutorials",
    "blitzplus_msvc2017/_release/samples",
    "blitzplus_msvc2017/_release/games",
]
# Programs that use something their original doesn't have, so compatibility mode rejects them, and why. One that passes fails the check, so
# that the list stays true.
COMPATIBILITY_FAILURES = {
    # AnimateEntity is not a command of the original Blitz3D (it has Animate), so the sample doesn't build there either.
    "blitz3d/_release/samples/mak/anim/makbot/MAK-sfx.bb",
}
# Programs that give 0 to a sound or channel command, which only compatibility mode ignores like the original, so they are built in it to run.
# The others are built without it, as most people build them.
NEEDS_COMPATIBILITY = {
    # StopChannel and ChannelVolume before anything played.
    "blitzplus_msvc2017/_release/samples/Rob/BlitzAlarm/Blitz Alarm Clock.bb",
    "blitzplus_msvc2017/_release/samples/TeraBit/dj3/DJ3.bb",
    # ChannelVolume, ChannelPlaying and PauseChannel on what PlaySound gave, which is 0 without a sound device.
    "blitz3d/_release/samples/Hi-Toro/Death Island/deathisland.bb",
    "blitz3d/_release/samples/RobHutchinson/SkyPlateau/SkyPlateau.bb",
    "blitzplus_msvc2017/_release/games/Aristoids/aristoids.bb",
}
INCLUDE = re.compile(r'^\s*include\s+"([^"]+)"', re.IGNORECASE | re.MULTILINE)


def resolve(base, name):
    """Find a file below base the way Windows would, ignoring the case of every path component."""
    path = base
    for part in name.replace("\\", "/").split("/"):
        if part in ("", "."):
            continue
        if part == "..":
            path = os.path.dirname(path)
            continue
        try:
            entries = os.listdir(path)
        except OSError:
            return None
        match = next((e for e in entries if e.lower() == part.lower()), None)
        if match is None:
            return None
        path = os.path.join(path, match)
    return path


def programs():
    """Every program in TREES as a path relative to the folder of its original, sorted."""
    result = []
    for tree in TREES:
        top = os.path.join(ROOT, tree)
        files = [os.path.join(d, f) for d, _, fs in os.walk(top) for f in fs if f.lower().endswith(".bb")]
        included = set()
        for f in files:
            with open(f, "r", encoding="latin-1") as handle:
                for name in INCLUDE.findall(handle.read()):
                    target = resolve(os.path.dirname(f), name)
                    if target:
                        included.add(os.path.normcase(os.path.realpath(target)))
        result += [os.path.relpath(f, ROOT) for f in files if os.path.normcase(os.path.realpath(f)) not in included]
    return sorted(result, key=str.lower)


def exe_path(out, program):
    return os.path.join(out, re.sub(r"[^A-Za-z0-9_.-]", "_", program) + ".exe")


def snapshot(folder):
    """The files below folder with their contents, so that what a program writes there can be undone."""
    files = {}
    for directory, _, names in os.walk(folder):
        for name in names:
            path = os.path.join(directory, name)
            with open(path, "rb") as handle:
                files[path] = handle.read() if os.path.getsize(path) <= 1 << 20 else None
    return files


def restore(folder, files):
    for directory, _, names in os.walk(folder):
        for name in names:
            path = os.path.join(directory, name)
            if path not in files:
                os.remove(path)
    for path, data in files.items():
        if data is not None and (not os.path.exists(path) or open(path, "rb").read() != data):
            with open(path, "wb") as handle:
                handle.write(data)


def run_one(out, program, seconds=5):
    """Programs of the originals are games and demos that loop until a key is pressed, so one that is still running after a few
    seconds without a window has got past its start and counts as good. One that stops with an error, or crashes, does not.
    Some write their settings or scores next to themselves, and what they find there changes what they do, so the folder is put back
    afterwards. Programs of one folder must not run at the same time. Requesters (RequestFont, RequestColor) are accepted as they start."""
    source = os.path.join(ROOT, program)
    folder = os.path.dirname(source)
    env = dict(os.environ, BLITZLLVM_HEADLESS="1", BLITZLLVM_TEST_DIALOG_ANSWER="0")  # Requesters are accepted as they start.
    files = snapshot(folder)
    try:
        run = procutil.run([exe_path(out, program)], cwd=folder, env=env, capture_output=True, text=True, timeout=seconds, stdin=subprocess.DEVNULL)
    except subprocess.TimeoutExpired:
        return True, "still running"
    finally:
        restore(folder, files)
    return run.returncode == 0, (run.stdout + run.stderr).strip()


def compile_one(blitzcc, program, out):
    exe = exe_path(out, program)
    source = os.path.join(ROOT, program)
    try:
        # BlitzPlus kept images and fonts across Graphics, Blitz3D freed them.
        mode = ["--blitzplus"] if program.replace("\\", "/").startswith("blitzplus_msvc2017/") else []
        if program.replace("\\", "/") in NEEDS_COMPATIBILITY:
            mode.append("--compatibility")
        run = procutil.run([blitzcc, source, "-o", exe] + mode, cwd=os.path.dirname(source), capture_output=True, text=True, timeout=300)
        text = (run.stdout + run.stderr).strip()
        return program, run.returncode == 0, text
    except subprocess.TimeoutExpired:
        return program, False, "timeout"


def check_compatibility(blitzcc, program):
    source = os.path.join(ROOT, program)
    mode = ["--blitzplus"] if program.replace("\\", "/").startswith("blitzplus_msvc2017/") else []
    try:
        run = procutil.run([blitzcc, "-c", "-q", "--compatibility", source] + mode, cwd=os.path.dirname(source), capture_output=True, text=True, timeout=300)
        return program, run.returncode == 0, (run.stdout + run.stderr).strip()
    except subprocess.TimeoutExpired:
        return program, False, "timeout"


def main(argv):
    if len(argv) >= 2 and argv[1] == "list":
        print("\n".join(programs()))
        return 0
    if len(argv) == 5 and argv[1] == "compile-one":
        os.makedirs(argv[4], exist_ok=True)
        _, ok, text = compile_one(os.path.abspath(argv[2]), argv[3], os.path.abspath(argv[4]))
        if not ok:
            print(text)
        return 0 if ok else 1
    if len(argv) == 4 and argv[1] == "run-one":
        ok, text = run_one(os.path.abspath(argv[2]), argv[3])
        if not ok:
            print(text)
        return 0 if ok else 1
    if len(argv) >= 3 and argv[1] == "compile":
        out = argv[3] if len(argv) > 3 else "original_programs_out"
        os.makedirs(out, exist_ok=True)
        with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
            results = list(pool.map(lambda p: compile_one(os.path.abspath(argv[2]), p, os.path.abspath(out)), programs()))
        failed = [r for r in results if not r[1]]
        for program, ok, text in results:
            print(("PASS " if ok else "FAIL ") + program)
            if not ok:
                lines = [l for l in text.splitlines() if l.strip()]
                print("     " + (lines[-1] if lines else "(no output)"))
        print(f"{len(results) - len(failed)}/{len(results)} compile")
        return 1 if failed else 0
    if len(argv) == 3 and argv[1] == "compatibility":
        with ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
            results = list(pool.map(lambda p: check_compatibility(os.path.abspath(argv[2]), p), programs()))
        problems = 0
        for program, ok, text in results:
            expected = program.replace("\\", "/") not in COMPATIBILITY_FAILURES
            if ok != expected:
                problems += 1
                lines = [l for l in text.splitlines() if "error" in l]
                print(("FAIL " + program + "\n     " + (lines[0] if lines else text[-300:])) if not ok else
                      ("PASS " + program + " is in COMPATIBILITY_FAILURES but builds in compatibility mode now, take it out"))
        print(f"{len(results) - problems}/{len(results)} as expected in compatibility mode")
        return 1 if problems else 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
