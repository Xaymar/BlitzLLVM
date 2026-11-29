#!/usr/bin/env python3
"""Puts CHANGELOG.md together from the files in changelog.d/. CHANGELOG.md is not kept in the repository: the build makes it.

  changelog.py assemble [--out FILE]   Writes the whole changelog, or prints it.
  changelog.py check                   Fails if a file in changelog.d is not where or what it should be.
  changelog.py release VERSION HEADING  Makes changelog.d/unreleased the release VERSION, under "## HEADING".

changelog.d/header.md is the top of the changelog. Every release is a directory: changelog.d/unreleased (the next one),
and changelog.d/<version> (2.0, 1.0) for the released ones, newest first. Its release.md holds the "## heading" of the
release and whatever is not an entry (a line under the heading, the text at the start of a "###" part). Every entry is a
file of its own, changelog.d/<release>/<section>/<name>.md, so that two pull requests never change the same line. The
section directories and their headings are in SECTIONS. The file holds one or more list entries ("- **What** ([#807](...)).
Was: ... Now: ... When: ..."); see changelog.d/README.md.

Entries go at the top of the list of their "###" part, which is made in the order of SECTIONS when release.md has none.
In the unreleased release the newest pull request is first: a name without a number (a pull request that does not exist
yet) first, then the higher number at the start of the name. In a released release the names are in alphabetical
order: 'release' puts a position in front of every name (01_807-gosub-stall.md), so the order stays as it was.
"""
import argparse
import os
import re
import sys

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
FRAGMENTS = os.path.join(ROOT, "changelog.d")
UNRELEASED = "unreleased"

# The sections: the directory in a release and the heading in CHANGELOG.md. The first ones are the ones for new entries, in
# the order a release has them; the rest are the parts that only 1.0 has.
SECTIONS = [
    ("breaking", "Things that can break existing programs"),
    ("compatibility", "Compatibility with the original Blitz3D and BlitzPlus"),
    ("added", "Added"),
    ("new-commands", "New commands and language features"),
    ("renderers", "Renderers"),
    ("tooling", "Tooling and debugging"),
    ("fixes", "Fixes"),
    ("docs", "Samples, tutorials and documentation"),
    ("internal", "Internal, no change for programs"),
    ("language", "Language and compiler"),
    ("graphics", "Graphics"),
    ("input", "Input, windows, audio and network"),
    ("rebase", "Also in 1.0: pull requests merged by rebase"),
    ("builds", "Builds and packaging"),
]
SECTION_ORDER = {key: i for i, (key, _) in enumerate(SECTIONS)}
SECTION_TITLE = dict(SECTIONS)
VERSION = re.compile(r"^\d+(\.\d+)*$")


class ChangelogError(Exception):
    pass


def read(path):
    """The lines of a file without the copyright header of tools/pre-commit.sh (HTML comments at the start) and trailing blank lines."""
    with open(path, encoding="utf-8") as f:
        lines = f.read().replace("\r\n", "\n").split("\n")
    i = 0
    while i < len(lines):
        s = lines[i].strip()
        if not s:
            i += 1
        elif s.startswith("<!--"):
            while i < len(lines) and "-->" not in lines[i]:
                i += 1
            i += 1
        else:
            break
    body = lines[i:]
    while body and not body[-1].strip():
        body.pop()
    return body


def check_fragment(rel, body):
    problems = []
    if not body:
        return [f"{rel}: is empty"]
    if not body[0].startswith("- "):
        problems.append(f"{rel}: has to start with a list entry, '- **What changed**'")
    for n, line in enumerate(body, 1):
        if line.startswith("#"):
            problems.append(f"{rel}:{n}: no headings in an entry, the directory is the section")
        elif line and not line.startswith(("- ", "  ")):
            problems.append(f"{rel}:{n}: continuation lines of an entry are indented by two spaces")
    return problems


def unreleased_key(name):
    """Larger is newer: no number (no pull request yet) is the newest, then the higher pull request number."""
    m = re.match(r"(\d+)", name)
    return (float("inf") if m is None else int(m.group(1)), name)


def release_order(name):
    return (1,) if name == UNRELEASED else (0,) + tuple(int(p) for p in name.split("."))


def load(root=FRAGMENTS):
    """(header lines, [(release name, release.md lines, {section: [(rel, body)] in order})] newest first, problems)."""
    problems = []
    if not os.path.isfile(os.path.join(root, "header.md")):
        raise ChangelogError("changelog.d/header.md is missing")
    header = read(os.path.join(root, "header.md"))
    releases = []
    for entry in sorted(os.listdir(root)):
        path = os.path.join(root, entry)
        if os.path.isfile(path):
            if entry.lower() not in ("readme.md", "header.md"):
                problems.append(f"changelog.d/{entry}: an entry goes into a section of a release, such as changelog.d/{UNRELEASED}/fixes/{entry}")
            continue
        if entry != UNRELEASED and not VERSION.match(entry):
            problems.append(f"changelog.d/{entry}/: not a release; new entries go into changelog.d/{UNRELEASED}")
            continue
        info = os.path.join(path, "release.md")
        if not os.path.isfile(info):
            problems.append(f"changelog.d/{entry}/release.md is missing (the '## heading' of the release)")
            continue
        head = read(info)
        if not head or not head[0].startswith("## "):
            problems.append(f"changelog.d/{entry}/release.md: has to start with the '## heading' of the release")
        sections = {}
        for section in sorted(os.listdir(path)):
            spath = os.path.join(path, section)
            if os.path.isfile(spath):
                if section != "release.md":
                    problems.append(f"changelog.d/{entry}/{section}: an entry goes into a section directory, such as changelog.d/{entry}/fixes/{section}")
                continue
            if section not in SECTION_ORDER:
                problems.append(f"changelog.d/{entry}/{section}/: not a section; use one of {', '.join(k for k, _ in SECTIONS)}")
                continue
            items = []
            for name in os.listdir(spath):
                rel = f"changelog.d/{entry}/{section}/{name}"
                if name.startswith("."):
                    continue
                if not name.endswith(".md") or not os.path.isfile(os.path.join(spath, name)):
                    problems.append(f"{rel}: entries are .md files")
                    continue
                body = read(os.path.join(spath, name))
                problems += check_fragment(rel, body)
                items.append((name, rel, body))
            if entry == UNRELEASED:
                items.sort(key=lambda i: unreleased_key(i[0]), reverse=True)
            else:
                items.sort(key=lambda i: i[0])
            if items:
                sections[section] = [(rel, body) for _, rel, body in items]
        releases.append((entry, head, sections))
    releases.sort(key=lambda r: release_order(r[0]), reverse=True)
    return header, releases, problems


def trim(lines):
    lines = list(lines)
    while lines and not lines[0].strip():
        lines.pop(0)
    while lines and not lines[-1].strip():
        lines.pop()
    return lines


def assemble_release(head, sections):
    """The lines of one release: release.md with the entries at the top of the list of their "###" part."""
    first = next((i for i, l in enumerate(head) if l.startswith("### ")), len(head))
    top, parts = trim(head[:first]), []
    i = first
    while i < len(head):
        end = next((j for j in range(i + 1, len(head)) if head[j].startswith("### ")), len(head))
        parts.append([head[i][4:].strip(), head[i + 1:end]])
        i = end
    titles = [t.lower() for t, _ in parts]
    for section in sorted(sections, key=SECTION_ORDER.get):
        title = SECTION_TITLE[section]
        if title.lower() in titles:
            continue
        # A new part, before the first part that comes after it in SECTIONS (parts that are not in SECTIONS keep their place).
        pos = len(parts)
        for n, (t, _) in enumerate(parts):
            other = next((k for k, h in SECTIONS if h.lower() == t.lower()), None)
            if other is not None and SECTION_ORDER[other] > SECTION_ORDER[section]:
                pos = n
                break
        parts.insert(pos, [title, []])
        titles.insert(pos, title.lower())
    by_title = {SECTION_TITLE[s].lower(): s for s in sections}
    out = top
    for title, content in parts:
        content = trim(content)
        section = by_title.get(title.lower())
        if section is not None:
            entries = [line for _, body in sections[section] for line in body]
            at = next((n for n, l in enumerate(content) if l.startswith("- ")), None)
            if at is None:
                content = content + ([""] if content else []) + entries
            else:
                content = content[:at] + entries + content[at:]
        out += ["", f"### {title}"] + ([""] + content if content else [])
    return out


def assemble(header, releases):
    out = trim(header)
    for _, head, sections in releases:
        out += [""] + assemble_release(head, sections)
    return out + [""]


def release(version, heading, root=FRAGMENTS):
    """Makes changelog.d/unreleased the release 'version' and starts an empty changelog.d/unreleased."""
    if not VERSION.match(version):
        raise ChangelogError(f"'{version}' is not a version such as 2.1")
    src, dst = os.path.join(root, UNRELEASED), os.path.join(root, version)
    if os.path.exists(dst):
        raise ChangelogError(f"changelog.d/{version} exists already")
    _, releases, _ = load(root)
    sections = next(s for name, _, s in releases if name == UNRELEASED)
    os.rename(src, dst)
    for section, items in sections.items():
        width = max(2, len(str(len(items))))
        for n, (rel, _) in enumerate(items, 1):
            name = rel.rsplit("/", 1)[1]
            os.rename(os.path.join(dst, section, name), os.path.join(dst, section, f"{n:0{width}d}_{name}"))
    info = os.path.join(dst, "release.md")
    with open(info, encoding="utf-8") as f:
        lines = f.read().split("\n")
    at = next(i for i, l in enumerate(lines) if l.startswith("## "))
    lines[at] = f"## {heading}"
    with open(info, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines))
    os.makedirs(src)
    with open(os.path.join(src, "release.md"), "w", encoding="utf-8", newline="\n") as f:
        f.write(f"## Unreleased\n\nEverything merged into `root` since {version}.\n")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("assemble", help="write the whole changelog")
    p.add_argument("--out", help="the file to write, standard output without one")
    sub.add_parser("check", help="check changelog.d")
    p = sub.add_parser("release", help="make changelog.d/unreleased a release")
    p.add_argument("version", help="the name of its directory, such as 2.1")
    p.add_argument("heading", help='its heading, such as "2.1 (2026.12.3.12345)"')
    args = parser.parse_args(argv)

    try:
        header, releases, problems = load()
        if problems:
            raise ChangelogError("\n".join(problems))
        if args.command == "check":
            count = sum(len(items) for _, _, s in releases for items in s.values())
            print(f"{len(releases)} releases with {count} entries, all fine.")
            return 0
        if args.command == "assemble":
            text = "\n".join(assemble(header, releases))
            if args.out:
                os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
                with open(args.out, "w", encoding="utf-8", newline="\n") as f:
                    f.write(text)
            else:
                sys.stdout.write(text)
            return 0
        release(args.version, args.heading)
        print(f"changelog.d/{UNRELEASED} is now changelog.d/{args.version} ('## {args.heading}'). Commit the renames and the new changelog.d/{UNRELEASED}/release.md together.")
        return 0
    except ChangelogError as e:
        print(f"changelog: {e}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
