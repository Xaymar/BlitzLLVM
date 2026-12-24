#!/usr/bin/env python3
"""Checks that every C and C++ source of BlitzLLVM is formatted as .clang-format says (docs/Source-Cleanup.md, rule 15).

.clang-format needs clang-format 22 or newer (older versions refuse its options). This script uses the clang-format that it is
given, or else the newest of clang-format-23, clang-format-22 and clang-format on the PATH that is 22 or newer.

Not checked: third_party, build folders, the code generator data in *.inc and the shader-language headers
code/runtime/shaders/bb_*.h, which are not C or C++ for clang-format.

Usage: check_format.py [--clang-format PATH] [repository root]  checks every source outside third_party
       check_format.py [--clang-format PATH] --files FILE...    checks the files given
Prints each file that clang-format would change and returns 1 if there is one, 2 if there is no clang-format 22 or newer.
"""
import os, re, shutil, subprocess, sys

ENDINGS = (".c", ".cc", ".cpp", ".cxx", ".h", ".hh", ".hpp", ".hxx", ".inl", ".m", ".mm")
SKIP = {"third_party", "third-party", "dist", ".git", ".tools", "node_modules"}  # and build* at the root: build folders
MINIMUM = 22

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
    for name in ("clang-format-23", "clang-format-22", "clang-format"):
        program = shutil.which(name)
        if program and version(program) >= MINIMUM:
            return program
    return None

def unformatted(program, root, files):
    found = []
    for start in range(0, len(files), 100):  # In groups, so that the command line stays short enough for Windows.
        group = files[start:start + 100]
        result = subprocess.run([program, "--dry-run", "--Werror", "--ferror-limit=1"] + group, cwd=root, capture_output=True, text=True)
        if result.returncode == 0:
            continue
        for path in group:  # Each file again on its own, as the output names only the first difference of each file.
            if subprocess.run([program, "--dry-run", "--Werror", "--ferror-limit=1", path], cwd=root, capture_output=True).returncode != 0:
                found.append(path)
    return found

def main(arguments):
    given = None
    if arguments[:1] == ["--clang-format"]:
        given, arguments = arguments[1], arguments[2:]
    program = find_clang_format(given)
    if not program:
        print("check_format: needs clang-format %d or newer (llvm-mingw 20261020 has 23); none found." % MINIMUM)
        return 2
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
