#!/usr/bin/env python3
"""Checks that no C or C++ source of BlitzLLVM has an unnamed namespace (docs/Source-Cleanup.md, "No unnamed namespaces").

File-local functions and variables are `static`, and file-local types get a name in a namespace of their own (usually named
after the file), so that two files never have a type of the same name: with unnamed namespaces they did, and an inline member
of two such types is one symbol to the linker.

Usage: check_unnamed_namespaces.py [repository root]  checks every source outside third_party
       check_unnamed_namespaces.py --files FILE...    checks the files given (the pre-commit hook passes the staged ones)
"""
import os, re, sys

ENDINGS = (".c", ".cc", ".cpp", ".cxx", ".h", ".hh", ".hpp", ".hxx", ".inc", ".inl", ".m", ".mm", ".c.in", ".cpp.in", ".h.in", ".hpp.in")
SKIP = {"third_party", "third-party", "dist", ".git", ".tools", "node_modules"}  # and build* at the root: build folders
UNNAMED = re.compile(r"^\s*(inline\s+)?namespace\s*\{")

def offenders(path, shown):
    found = []
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            for number, line in enumerate(f, 1):
                if UNNAMED.match(line):
                    found.append("%s:%d: unnamed namespace; make its functions and variables static and give its types a namespace of their own" % (shown, number))
    except OSError as error:
        found.append("%s: cannot read it (%s)" % (shown, error.strerror))
    return found

def main(arguments):
    problems = []
    if arguments[:1] == ["--files"]:
        for path in arguments[1:]:
            if path.endswith(ENDINGS) and not any(part in SKIP for part in path.replace("\\", "/").split("/")):
                problems += offenders(path, path)
    else:
        root = os.path.abspath(arguments[0] if arguments else os.path.join(os.path.dirname(__file__), ".."))
        for folder, folders, names in os.walk(root):
            folders[:] = sorted(name for name in folders if name not in SKIP and not (folder == root and name.startswith("build")))
            for name in sorted(names):
                if name.endswith(ENDINGS):
                    path = os.path.join(folder, name)
                    problems += offenders(path, os.path.relpath(path, root).replace("\\", "/"))
    for problem in problems:
        print(problem)
    return 1 if problems else 0

if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
