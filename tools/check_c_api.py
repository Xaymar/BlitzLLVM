#!/usr/bin/env python3
"""Checks that the C API of the runtime (code/runtime/include/blitzllvm.h) declares every function of the table of builtins.

blitzcc calls the runtime by the symbols in code/frontend/source/builtins.inc (and its builtins/ files). Each of them has to be
declared in blitzllvm.h, the one public header of the runtime; the runtime's sources include it where they define the functions,
so that a definition that does not match its declaration does not compile. A function that is missing here would be called by
programs but checked by nothing.

Usage: check_c_api.py [repository root]
"""
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import builtins_text  # noqa: E402

ROW = re.compile(r'^\s*\{\s*"[^"]*"\s*,\s*"(bb_[A-Za-z0-9_]+)"', re.M)


def main(arguments):
    root = os.path.abspath(arguments[0] if arguments else os.path.join(os.path.dirname(__file__), ".."))
    symbols = sorted(set(ROW.findall(builtins_text.read(root))))
    with open(os.path.join(root, "code", "runtime", "include", "blitzllvm.h"), encoding="utf-8") as f:
        header = f.read()
    declared = set(re.findall(r"\b(bb_[A-Za-z0-9_]+)\s*\(", header))
    missing = [symbol for symbol in symbols if symbol not in declared]
    for symbol in missing:
        print("code/runtime/include/blitzllvm.h: %s is in the table of builtins but not declared" % symbol)
    if not symbols:
        print("check_c_api.py: no rows found in builtins.inc")
        return 1
    print("check_c_api.py: %d builtins, %d missing" % (len(symbols), len(missing)))
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
