#!/usr/bin/env python3
"""Checks that every C and C++ source of BlitzLLVM is formatted as .clang-format says (docs/Source-Cleanup.md, rule 15).

.clang-format needs clang-format 23 or newer (older versions refuse its options, such as BreakBeforeReturnType). This script uses
the clang-format that it is given, or else the first of clang-format-40 down to clang-format-23, then clang-format, on the PATH that
is 23 or newer. CI uses 23: the one of llvm-mingw on Windows, the one of apt.llvm.org on Linux.

Not checked: third_party, build folders, the code generator data in *.inc and the shader-language headers
code/runtime/shaders/bb_*.h, which are not C or C++ for clang-format.

Usage: check_format.py [--clang-format PATH] [repository root]  checks every source outside third_party
       check_format.py [--clang-format PATH] --files FILE...    checks the files given
Prints each file that clang-format would change and returns 1 if there is one, 77 (skipped, for ctest) if there is no clang-format
23 or newer.
"""
import concurrent.futures, os, re, shutil, subprocess, sys

ENDINGS = (".c", ".cc", ".cpp", ".cxx", ".h", ".hh", ".hpp", ".hxx", ".inl", ".m", ".mm")
SKIP = {"third_party", "third-party", "dist", ".git", ".tools", "node_modules"}  # and build* at the root: build folders
MINIMUM = 23

def skipped(relative):
    parts = relative.replace("\\", "/").split("/")
    if any(part in SKIP for part in parts):
        return True
    return relative.replace("\\", "/").startswith("code/runtime/shaders/bb_") and relative.endswith(".h")

def version(program):
    try:
        output = subprocess.run([program, "--version"], capture_output=True, text=True, timeout=30).stdout
    except (OSError, subprocess.SubprocessError):
        return 0
    found = re.search(r"version (\d+)", output)
    return int(found.group(1)) if found else 0

def find_clang_format(given):
    if given:
        return given if version(given) >= MINIMUM else None
    for name in ["clang-format-%d" % number for number in range(40, MINIMUM - 1, -1)] + ["clang-format"]:
        program = shutil.which(name)
        if program and version(program) >= MINIMUM:
            return program
    return None

def formatted(program, root, path):
    # Through stdin, with the line ends made LF first: Git checks the sources out with CRLF where core.autocrlf is on (Windows),
    # and .clang-format asks for LF, which is what the repository holds.
    with open(os.path.join(root, path), "rb") as f:
        text = f.read().replace(b"\r\n", b"\n")
    result = subprocess.run([program, "--assume-filename=" + path], input=text, cwd=root, capture_output=True)
    return result.returncode == 0 and result.stdout == text

def unformatted(program, root, files):
    with concurrent.futures.ThreadPoolExecutor(max_workers=os.cpu_count() or 4) as pool:
        results = list(pool.map(lambda path: formatted(program, root, path), files))
    return [path for path, good in zip(files, results) if not good]

def main(arguments):
    given = None
    if arguments[:1] == ["--clang-format"]:
        given, arguments = arguments[1], arguments[2:]
    program = find_clang_format(given)
    if not program:
        print("check_format: needs clang-format %d or newer (llvm-mingw 20261020 has 23); none found, so nothing was checked." % MINIMUM)
        return 77
    if arguments[:1] == ["--files"]:
        root = os.getcwd()
        files = [path for path in arguments[1:] if path.endswith(ENDINGS) and not skipped(path)]
    else:
        root = os.path.abspath(arguments[0] if arguments else os.path.join(os.path.dirname(__file__), ".."))
        files = []
        for folder, folders, names in os.walk(root):
            folders[:] = sorted(name for name in folders if name not in SKIP and not (folder == root and name.startswith("build")))
            for name in sorted(names):
                relative = os.path.relpath(os.path.join(folder, name), root).replace("\\", "/")
                if name.endswith(ENDINGS) and not skipped(relative):
                    files.append(relative)
    problems = unformatted(program, root, files)
    for path in problems:
        print("%s: not formatted as .clang-format says; run: clang-format -i %s" % (path, path))
    return 1 if problems else 0

if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
