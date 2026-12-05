#!/usr/bin/env python3
"""Prints the download table at the top of the nightly and the release notes.

    download_table.py <tag> [DIR] [--repo OWNER/NAME]

The table links the files of the release with the tag (nightly, or a version tag such as 2026.12.4.25447). The links are made
from the names of the files that the release has, never by hand, because asset names contain the version and the commit. The
names are the files in DIR; release.py passes the names of the release's assets instead (see table()).

Windows, the macOS installer, the Linux installer and the VS Code extension hold both architectures and go into the Universal
column; only the Linux archives are made per architecture. The macOS .pkg is not notarized, so macOS refuses it when a browser
downloaded it: when there is one, its row shows the Terminal command of packaging/macos/install.sh too (curl does not quarantine the file).
"""
import argparse
import fnmatch
import html
import os

# The columns after "Platform": (title, width of the spacer image).
COLUMNS = [("Universal (x86-64 + arm64)", 400), ("x86-64", 200), ("arm64", 200)]
# Each row: the platform (HTML) and one list of (pattern, link text) per column. An empty list is a column that the platform has
# no files for; None spans the cell before it over the rest of the row.
ROWS = [
    ("Windows", [[("blitzllvm-*-windows-setup.exe", "Installer (.exe)"), ("blitzllvm-*-windows.zip", "Archive (.zip)")], [], []]),
    ("macOS", [[("blitzllvm-*-macos-universal.pkg", "Installer (.pkg)")], None, None]),
    ("Linux", [[("blitzllvm-*-linux-installer.sh", "Installer (.sh)")],
               [("blitzllvm-*-linux-x64.tar.gz", "Archive (.tar.gz)")],
               [("blitzllvm-*-linux-arm64.tar.gz", "Archive (.tar.gz)")]]),
    ('Visual Studio Code<br/><a href="https://vscodium.com/">VSCodium</a>',
     [[("blitzllvm-*-vscode.vsix", "Extension for Manual Install")], [], []]),
]
MISSING = "Not in this build"


def install_command(repo, tag):
    """The Terminal command that installs the macOS package of the release with the tag."""
    return f"curl -fsSL https://raw.githubusercontent.com/{repo}/root/packaging/macos/install.sh | sh -s -- --release {tag}"


def links(repo, tag, names, files):
    """The links of the files that the patterns find, or MISSING when there is none."""
    base = f"https://github.com/{repo}/releases/download/{tag}"
    found = []
    for pattern, text in files:
        matches = sorted(n for n in names if fnmatch.fnmatchcase(n, pattern))
        if matches:
            found.append(f'<a href="{base}/{html.escape(matches[0])}">{text}</a>')
    return ", ".join(found) if found else MISSING


def table(repo, tag, names):
    """The text above the changelog: the itch.io line and the table, for the release with the tag and the file names."""
    names = list(names)
    out = [
        '<p align="middle"><strong>Check out our <a href="https://xaymar.itch.io/blitzllvm">itch.io page</a> with fancy image'
        ' examples and more!</strong></p>',
        "",
        "<table>",
        "<tr>",
        '<th>Platform<br><img width="200px" height="1"/></th>',
    ]
    out += [f'<th>{title}<br><img width="{width}px" height="1"/></th>' for title, width in COLUMNS]
    out.append("</tr>")
    for platform, cells in ROWS:
        out += ["", "<tr>", f"<td>{platform}</td>"]
        row = ""
        for i, files in enumerate(cells):
            if files is None:
                continue
            span = 1 + sum(1 for c in cells[i + 1:] if c is None)
            attribute = f" colspan={span}" if span > 1 else ""
            content = links(repo, tag, names, files) if files else ""
            # Without a package (no macOS runner was free) the command would fail as well.
            if platform == "macOS" and content != MISSING:
                content += f"<br>\n<code>{html.escape(install_command(repo, tag))}</code>"
            row += f"<td{attribute}>{content}</td>"
        out.append(row)
        out.append("</tr>")
    out.append("</table>")
    return "\n".join(out) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("tag", help="nightly, or the version tag of the release")
    parser.add_argument("dir", nargs="?", help="the folder with the files of the release (default: none, every cell is missing)")
    parser.add_argument("--repo", default=os.environ.get("GITHUB_REPOSITORY", "Xaymar/BlitzLLVM"))
    args = parser.parse_args()
    names = [f for f in os.listdir(args.dir) if os.path.isfile(os.path.join(args.dir, f))] if args.dir else []
    print(table(args.repo, args.tag, names), end="")


if __name__ == "__main__":
    main()
