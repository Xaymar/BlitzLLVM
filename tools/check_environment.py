#!/usr/bin/env python3
"""Checks that the environment variables of BlitzLLVM follow one scheme (see the wiki page Environment-Variables):

* the runtime reads them only through bb_env* (core/environment.cpp), with names that start with BLITZLLVM_;
* every BLITZLLVM_ name that the runtime or the compiler reads is listed on the wiki page;
* the runtime names BLITZLLVM_TEST_ variables only inside #if defined(BB_TEST_HOOKS), in sources that code/runtime/CMakeLists.txt
  lists in BLITZRT_TEST_HOOK_SOURCES, so that the hooks of the tests are only in the runtime of the tests (blitzrt_test);
* the sources that differ in compatibility mode are the ones in BLITZRT_COMPATIBILITY_SOURCES, which are compiled for both modes.

Usage: check_environment.py [repository root]
"""
import os, re, sys

root = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), ".."))
problems = []

def read(path):
    with open(os.path.join(root, path), encoding="utf-8", errors="replace") as f:
        return f.read()

page = read("tools/wiki/pages/Environment-Variables.md")
documented = set(re.findall(r"`(BLITZLLVM_[A-Z0-9_]+)(?:=[^`]*)?`", page))

read_names = set()
def sources(directory, endings):
    """The files of a source folder and its subfolders (the runtime has one per area), by their path from the root."""
    found = []
    for folder, _, names in os.walk(os.path.join(root, directory)):
        found += [os.path.relpath(os.path.join(folder, name), root).replace("\\", "/") for name in names if name.endswith(endings)]
    return sorted(found)

for directory in ("code/runtime/source", "code/frontend/source", "code/compiler/source", "code/tidy/source", "code/format/source"):
    for path in sources(directory, (".c", ".cpp", ".h", ".hpp", ".inc")):
        text = read(path)
        for call in re.finditer(r"\b(bb_env(?:_bool|_int|_double)?|getenv|SDL_getenv|std::getenv)\(\s*\"([A-Za-z0-9_]+)\"", text):
            function, variable = call.groups()
            if function.startswith("bb_env"):
                if not variable.startswith("BLITZLLVM_"):
                    problems.append("%s: %s reads %s, which does not start with BLITZLLVM_" % (path, function, variable))
                read_names.add(variable)
            elif variable.startswith("BLITZ_") or variable.startswith("BLITZLLVM_"):
                if path != "code/runtime/source/core/environment.cpp" and not variable.startswith("BLITZLLVM_") or directory == "code/runtime/source":
                    problems.append("%s: reads %s with %s; use bb_env* so the switch rules apply" % (path, variable, function))
                if variable.startswith("BLITZLLVM_"):
                    read_names.add(variable)

# The hooks of the tests: only inside #if defined(BB_TEST_HOOKS), and only in the sources that blitzrt_test compiles with it.
cmake = read("code/runtime/CMakeLists.txt")
hook_list = re.search(r"set\(BLITZRT_TEST_HOOK_SOURCES(.*?)\)", cmake, re.S)
hook_sources = set(re.findall(r'"source/([^"]+)"', hook_list.group(1))) if hook_list else set()
if not hook_list:
    problems.append("code/runtime/CMakeLists.txt has no BLITZRT_TEST_HOOK_SOURCES")
for path in sources("code/runtime/source", (".c", ".cpp")):
    name = path[len("code/runtime/source/"):]
    stack = []  # One entry per open #if: whether it is the hook switch and its #if branch is the one that is open.
    uses_switch = False
    for number, line in enumerate(read(path).split("\n"), 1):
        directive = line.strip()
        if directive.startswith("#if"):
            hook = "BB_TEST_HOOKS" in directive
            uses_switch = uses_switch or hook
            stack.append(hook and not directive.startswith("#ifndef") and "!" not in directive)
        elif directive.startswith(("#else", "#elif")) and stack:
            stack[-1] = False
        elif directive.startswith("#endif") and stack:
            stack.pop()
        elif '"BLITZLLVM_TEST_' in line and not any(stack):
            problems.append("%s:%d: names a BLITZLLVM_TEST_ variable outside #if defined(BB_TEST_HOOKS)" % (path, number))
    if uses_switch and name not in hook_sources:
        problems.append("%s uses BB_TEST_HOOKS but is not in BLITZRT_TEST_HOOK_SOURCES of code/runtime/CMakeLists.txt" % path)
    if not uses_switch and name in hook_sources:
        problems.append("%s is in BLITZRT_TEST_HOOK_SOURCES but has no hook: it would be compiled twice for nothing" % path)
for name in sorted(hook_sources):
    if not os.path.exists(os.path.join(root, "code/runtime/source", name)):
        problems.append("BLITZRT_TEST_HOOK_SOURCES lists %s, which does not exist" % name)

# Compatibility mode is a define of the compiler (core/compatibility.hpp), so only the sources that the runtime compiles for both modes can
# ask about it, and no header, which others include too.
compatibility_list = re.search(r"set\(BLITZRT_COMPATIBILITY_SOURCES(.*?)\)", cmake, re.S)
compatibility_sources = set(re.findall(r'"source/([^"]+)"', compatibility_list.group(1))) if compatibility_list else set()
if not compatibility_list:
    problems.append("code/runtime/CMakeLists.txt has no BLITZRT_COMPATIBILITY_SOURCES")
for path in sources("code/runtime/source", (".c", ".cpp", ".h", ".hpp", ".inc")):
    name = path[len("code/runtime/source/"):]
    if name == "core/compatibility.hpp":
        continue
    code = re.sub(r"//[^\n]*|/\*.*?\*/", "", read(path), flags=re.S)
    uses_mode = re.search(r"\b(BB_COMPATIBILITY|BLITZLLVM_COMPATIBILITY)\b", code) is not None
    if uses_mode and name.endswith((".h", ".hpp", ".inc")):
        problems.append("%s asks about compatibility mode: a header can't, as sources that are only compiled for one mode include it" % path)
    elif uses_mode and name not in compatibility_sources:
        problems.append("%s asks about compatibility mode but is not in BLITZRT_COMPATIBILITY_SOURCES of code/runtime/CMakeLists.txt" % path)
    if not uses_mode and name in compatibility_sources:
        problems.append("%s is in BLITZRT_COMPATIBILITY_SOURCES but does not ask about the mode: it would be compiled twice for nothing" % path)
    if "BB_COMPATIBILITY" in code and '#include "core/compatibility.hpp"' not in code:
        problems.append("%s uses BB_COMPATIBILITY without including core/compatibility.hpp" % path)
for name in sorted(compatibility_sources):
    if not os.path.exists(os.path.join(root, "code/runtime/source", name)):
        problems.append("BLITZRT_COMPATIBILITY_SOURCES lists %s, which does not exist" % name)

for variable in sorted(read_names - documented):
    problems.append("%s is read but not on the wiki page Environment-Variables" % variable)

for problem in problems:
    print("environment: " + problem)
sys.exit(1 if problems else 0)
