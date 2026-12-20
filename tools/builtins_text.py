"""The table of builtins of blitzcc as one text: code/frontend/source/builtins.inc with every file of builtins/ that it
includes put in its place, in the same order. The tools that read the rows of the table (suite_functions.py,
suite_signatures.py, entity_entries.py, blitz_exe_info.py) read it through this, as the rows are kept in one file per
area."""

import os
import re

INCLUDE = re.compile(r'^#include "(builtins/[A-Za-z0-9_]+\.inc)"\s*$', re.M)


def read(root):
    """The text of builtins.inc with its includes expanded. root is the root of the repository."""
    folder = os.path.join(root, "code", "frontend", "source")
    with open(os.path.join(folder, "builtins.inc"), encoding="utf-8") as f:
        text = f.read()

    def expand(match):
        with open(os.path.join(folder, match.group(1)), encoding="utf-8") as part:
            return part.read()

    return INCLUDE.sub(expand, text)
