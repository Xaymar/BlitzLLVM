#!/usr/bin/env python3
"""Publishes a GitHub release for a version tag.

    release.py <tag> [--prepare | --files DIR] [--repo OWNER/NAME] [--dry-run] [--notes-file FILE] [--timeout MINUTES]

With --files, every file in DIR (the clean build of the tag, made by the Release workflow) is attached, and the release is
published. Without it, the binaries that the Nightly workflow built for the tagged commit are used.

Every release is published as a pre-release, so a tag never takes "Latest" from the last full release. A full release is made by hand
on GitHub: edit the release, clear "Set as a pre-release" and tick "Set as the latest release".

The Release workflow publishes each platform on its own: --prepare first creates the release as a draft with its notes
and no files, then every platform that built calls --files with its own files. The first one publishes the draft, the
others add their files to it, so a platform that failed holds back nothing but its own files (re-run it to add them).

Needs git (with the full history and all tags) and, unless --dry-run is given, the GitHub CLI with GH_TOKEN set.
--dry-run only prints the release notes and what would be done, and touches neither the network nor GitHub, so it can be
tried against any local clone: .github/scripts/release.py 2026.11.5.19421 --dry-run  (the tag does not have to exist yet, then HEAD
is used as the tagged commit).
"""
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time

from download_table import table

NIGHTLY_WORKFLOW = "nightly.yml"
# Tags of releases: the version of the commit (2026.11.5.19421, see release_version.py), optionally with -rc1. Older ones were 0.12.0. The moving tags (nightly) do not match.
VERSION_TAG = re.compile(r"^(\d+(?:\.\d+){1,3})(?:-([0-9A-Za-z][0-9A-Za-z.-]*))?$")
# Commits that are noise in a changelog.
IGNORED_SUBJECTS = re.compile(r"^(Update copyright headers|Merge\b|Revert \"Update copyright headers)", re.IGNORECASE)
IGNORED_AUTHORS = re.compile(r"\[bot\]$", re.IGNORECASE)
# A trailing " (#123)" of squash merged pull requests stays, as GitHub turns it into a link.
GROUPS = [
    ("Added", re.compile(r"^(Add|Support|Implement|Introduce)\b", re.IGNORECASE)),
    ("Fixed", re.compile(r"^(Fix|Correct|Repair|Resolve)\b", re.IGNORECASE)),
    ("Documentation", re.compile(r"^(Document|Refresh the wiki|.*\bwiki\b)", re.IGNORECASE)),
    ("Changed", re.compile(r".*")),
]


class ReleaseError(Exception):
    pass


def git(*args):
    result = subprocess.run(["git", *args], capture_output=True, text=True)
    if result.returncode != 0:
        raise ReleaseError(f"git {' '.join(args)} failed: {result.stderr.strip()}")
    return result.stdout.strip()


def gh(*args, check=True):
    result = subprocess.run(["gh", *args], capture_output=True, text=True)
    if check and result.returncode != 0:
        raise ReleaseError(f"gh {' '.join(args)} failed: {result.stderr.strip() or result.stdout.strip()}")
    return result


def parse_tag(tag):
    """Returns (numbers, suffix) of a version tag, or None if it is not one."""
    match = VERSION_TAG.match(tag)
    if not match:
        return None
    return tuple(int(n) for n in match.group(1).split(".")), match.group(2)


def sort_key(tag):
    numbers, suffix = parse_tag(tag)
    numbers = numbers + (0,) * (4 - len(numbers))
    # 1.0.0-rc1 sorts before 1.0.0. Suffixes compare by their numeric and text parts.
    parts = [(0, int(p), "") if p.isdigit() else (1, 0, p) for p in re.findall(r"\d+|[A-Za-z]+", suffix)] if suffix else None
    return numbers, (1, []) if parts is None else (0, parts)


def full_release_tags(repo):
    """The tags of the full releases on GitHub: published and not pre-releases (made so by hand, see the top of this file)."""
    tags, page = set(), 1
    while True:
        batch = json.loads(gh("api", f"repos/{repo}/releases?per_page=100&page={page}").stdout)
        tags |= {r["tag_name"] for r in batch if not r["draft"] and not r["prerelease"]}
        if len(batch) < 100:
            return tags
        page += 1


def previous_tag(tag, full_releases=None):
    """The closest lower version tag of a full release, so that the notes list everything since the last full release (also those of a
    pre-release, which may become the next full release). Without the list of full releases (a dry run) the tags without a suffix count."""
    candidates = [t for t in git("tag", "--list").splitlines() if t != tag and parse_tag(t)]
    if full_releases is None:
        candidates = [t for t in candidates if not parse_tag(t)[1]]
    else:
        candidates = [t for t in candidates if t in full_releases]
    lower = [t for t in candidates if sort_key(t) < sort_key(tag)]
    return max(lower, key=sort_key) if lower else None


def changes(previous, target):
    """Groups the commit subjects in previous..target, oldest first, without merges and bot commits."""
    rng = f"{previous}..{target}" if previous else target
    out = git("log", "--no-merges", "--reverse", "--format=%an%x1f%s%x1e", rng)
    grouped = {name: [] for name, _ in GROUPS}
    seen = set()
    for entry in filter(None, (e.strip() for e in out.split("\x1e"))):
        author, subject = entry.split("\x1f", 1)
        subject = subject.strip()
        if IGNORED_AUTHORS.search(author) or IGNORED_SUBJECTS.match(subject) or subject in seen:
            continue
        seen.add(subject)
        for name, pattern in GROUPS:
            if pattern.match(subject):
                grouped[name].append(subject)
                break
    return grouped


def no_mentions(subject):
    """GitHub turns every @name in release notes into a mention and credits that user ("Add ;@pragma lines" credited a user named pragma).
    A zero width space after the @ ends the mention and shows the same text."""
    return subject.replace("@", "@\u200b")


def notes(repo, tag, previous, target, assets=()):
    """The download table of the assets (file names), then the changelog, folded away under it."""
    grouped = changes(previous, target)
    lines = [table(repo, tag, assets), "<details><summary>Changelog</summary>", ""]
    for name, subjects in grouped.items():
        if subjects:
            lines += [f"## {name}", ""] + [f"- {no_mentions(s)}" for s in subjects] + [""]
    if not lines:
        lines = ["No notable changes.", ""]
    if previous:
        lines.append(f"**Full changelog**: https://github.com/{repo}/compare/{previous}...{tag}")
    else:
        lines.append(f"**Full changelog**: https://github.com/{repo}/commits/{tag}")
    lines += ["", "</details>"]
    return "\n".join(lines) + "\n"


def find_nightly_run(repo, sha, timeout):
    """Waits for the Nightly run of the commit and returns its id. Raises a ReleaseError if there is none or it failed."""
    deadline = time.monotonic() + timeout * 60
    missing_since = time.monotonic()
    while True:
        data = json.loads(gh("api", f"repos/{repo}/actions/workflows/{NIGHTLY_WORKFLOW}/runs?head_sha={sha}&per_page=100").stdout)
        runs = sorted(data.get("workflow_runs", []), key=lambda r: r["run_number"], reverse=True)
        if not runs:
            # The Nightly run starts together with the push to root, so give it a few minutes to show up.
            if time.monotonic() - missing_since > 5 * 60:
                raise ReleaseError(
                    f"The Nightly workflow never ran for commit {sha}, so there are no binaries to release. "
                    "Tag a commit that was pushed to the root branch, or run the Nightly workflow for it first.")
            print("No Nightly run found yet, waiting ...")
        else:
            # The newest run counts, as a failed one may have been re-run.
            run = runs[0]
            if run["status"] == "completed":
                if run["conclusion"] == "success":
                    return run["id"]
                raise ReleaseError(
                    f"The Nightly run for commit {sha} ended with '{run['conclusion']}': {run['html_url']}\n"
                    "Fix or re-run it, then re-run this workflow.")
            print(f"Nightly run {run['id']} is {run['status']}, waiting ...")
        if time.monotonic() > deadline:
            raise ReleaseError(f"The Nightly run for commit {sha} did not finish within {timeout} minutes.")
        time.sleep(60)


def collect_assets(repo, run_id, directory):
    """Downloads the artifacts of the run and returns the paths of the files to release, named like the nightly release."""
    data = json.loads(gh("api", f"repos/{repo}/actions/runs/{run_id}/artifacts?per_page=100").stdout)
    artifacts = [a for a in data["artifacts"] if a["name"].startswith("blitzllvm-")]
    expired = [a["name"] for a in artifacts if a["expired"]]
    if expired:
        raise ReleaseError(f"These artifacts of the Nightly run have expired: {', '.join(expired)}. Re-run the Nightly workflow.")
    if not artifacts:
        raise ReleaseError(f"The Nightly run {run_id} has no blitzllvm-* artifacts.")
    downloads, release = os.path.join(directory, "artifacts"), os.path.join(directory, "release")
    os.makedirs(release)
    for artifact in artifacts:
        name = artifact["name"]
        target = os.path.join(downloads, name)
        gh("run", "download", str(run_id), "--repo", repo, "--name", name, "--dir", target)
        if name.endswith("-packages"):
            # Packages are already named after their version and platform.
            for file in os.listdir(target):
                shutil.move(os.path.join(target, file), release)
        else:
            subprocess.run(["zip", "-qr", os.path.join(release, name + ".zip"), "."], cwd=target, check=True)
    files = sorted(os.listdir(release))
    print("Release files:", *files, sep="\n  ")
    return [os.path.join(release, f) for f in files]


def release_exists(repo, tag):
    """Whether the release of the tag exists, also as a draft (gh finds drafts by their tag too)."""
    return gh("release", "view", tag, "--repo", repo, check=False).returncode == 0


def is_draft(repo, tag):
    """Whether the release of the tag is a draft (made by --prepare and not published yet)."""
    result = gh("release", "view", tag, "--repo", repo, "--json", "isDraft", check=False)
    return result.returncode == 0 and json.loads(result.stdout)["isDraft"]


def asset_names(repo, tag):
    """The names of the files that the release has, none if it does not exist."""
    result = gh("release", "view", tag, "--repo", repo, "--json", "assets", check=False)
    if result.returncode != 0:
        return []
    return sorted(a["name"] for a in json.loads(result.stdout)["assets"])


def asset_size(repo, tag, name):
    result = gh("release", "view", tag, "--repo", repo, "--json", "assets", check=False)
    if result.returncode != 0:
        return None
    return next((a["size"] for a in json.loads(result.stdout)["assets"] if a["name"] == name), None)


def upload(repo, tag, path, attempts=4):
    """Uploads one file, replacing an asset of the same name. gh retries an upload that timed out on its side, even when GitHub
    already has the file, and the retry then fails with "ReleaseAsset.name already exists" (see the Nightly workflow): an asset
    that is there with the right size counts as uploaded."""
    name, size = os.path.basename(path), os.path.getsize(path)
    for attempt in range(1, attempts + 1):
        result = gh("release", "upload", tag, "--repo", repo, "--clobber", path, check=False)
        if result.returncode == 0 or asset_size(repo, tag, name) == size:
            return
        print(f"Upload of {name} failed (attempt {attempt}): {result.stderr.strip() or result.stdout.strip()}")
        if attempt < attempts:
            time.sleep(attempt * 15)
    raise ReleaseError(f"Could not upload {name} to release {tag}.")


def write_notes(notes_file, text):
    with open(notes_file, "w", encoding="utf-8") as f:
        f.write(text)


def prepare(repo, tag, notes_file, make_notes):
    """Creates the release as a draft with its notes and no files, for the platforms to publish (see publish). A release that
    exists already (a re-run) only gets its notes and title replaced, and stays published if it was. make_notes(assets) gives the
    notes with the download table of these file names."""
    if release_exists(repo, tag):
        write_notes(notes_file, make_notes(asset_names(repo, tag)))
        print(f"Release {tag} exists, updating its notes.")
        gh("release", "edit", tag, "--repo", repo, "--title", tag, "--notes-file", notes_file)
    else:
        write_notes(notes_file, make_notes([]))
        gh("release", "create", tag, "--repo", repo, "--draft", "--prerelease", "--verify-tag", "--title", tag, "--notes-file", notes_file)


def publish(repo, tag, notes_file, files, make_notes):
    """Attaches the files (replacing assets of the same name) and publishes the release, also a draft made by prepare. The notes
    get the download table of every file that the release has then, so the platform that publishes last links all of them."""
    # Never --latest: a release is a pre-release until it is made a full release by hand (see the top of this file).
    flags = ["--prerelease", "--latest=false"]
    if release_exists(repo, tag):
        # A release that is published already (a re-run) keeps what it is, so one that was made a full release by hand stays one.
        if not is_draft(repo, tag):
            flags = []
        # A draft from prepare, another platform's release, or a re-run: replace these assets, keep the others.
        print(f"Release {tag} exists, adding the files to it.")
        for file in files:
            upload(repo, tag, file)
        # Only once every file of this platform is there, so a published release never has half of a platform.
        assets = asset_names(repo, tag)
        write_notes(notes_file, make_notes(assets))
        gh("release", "edit", tag, "--repo", repo, "--title", tag, "--notes-file", notes_file, "--draft=false", *flags)
        # Platforms publish at the same time: one that uploaded while this one wrote its notes is in the table when it publishes,
        # unless its notes were written first. Check once more, so the last notes link every file.
        if asset_names(repo, tag) != assets:
            write_notes(notes_file, make_notes(asset_names(repo, tag)))
            gh("release", "edit", tag, "--repo", repo, "--notes-file", notes_file)
    else:
        write_notes(notes_file, make_notes([os.path.basename(f) for f in files]))
        gh("release", "create", tag, "--repo", repo, "--verify-tag", "--title", tag, "--notes-file", notes_file, *flags, *files)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("tag")
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--files", help="directory with the files to attach, instead of the artifacts of the Nightly run")
    group.add_argument("--prepare", action="store_true", help="only create the release as a draft with its notes, for --files to publish")
    parser.add_argument("--repo", default=os.environ.get("GITHUB_REPOSITORY", "Xaymar/BlitzLLVM"))
    parser.add_argument("--dry-run", action="store_true", help="print the notes and the plan, change nothing")
    parser.add_argument("--notes-file", help="where to write the release notes (default: a temporary file)")
    parser.add_argument("--timeout", type=int, default=120, help="minutes to wait for the Nightly run (default 120)")
    args = parser.parse_args()
    tag = args.tag

    if tag == "nightly" or not parse_tag(tag):
        raise ReleaseError(f"'{tag}' is not a release tag. Release tags look like 1.2.3 or 1.2.3-rc1; the moving tags (nightly) are never released.")
    exists = subprocess.run(["git", "rev-parse", "-q", "--verify", f"refs/tags/{tag}^{{commit}}"], capture_output=True, text=True)
    if exists.returncode == 0:
        sha = exists.stdout.strip()
        target = tag
    elif args.dry_run:
        sha, target = git("rev-parse", "HEAD"), "HEAD"
    else:
        raise ReleaseError(f"Tag {tag} does not exist in this clone (fetch with full history and tags).")
    if git("rev-parse", "--is-shallow-repository") == "true" and not args.dry_run:
        raise ReleaseError("The clone is shallow, the changelog needs the full history (fetch-depth: 0).")

    previous = previous_tag(tag, None if args.dry_run else full_release_tags(args.repo))

    def make_notes(assets):
        return notes(args.repo, tag, previous, target, assets)

    # The files that a dry run with --files would attach, to show their table; the real runs read the assets of the release.
    shown = sorted(os.listdir(args.files)) if args.dry_run and args.files else []
    text = make_notes(shown)
    print(f"Pre-release {tag} of {sha}")
    print(f"Previous release tag: {previous or 'none, listing the whole history'}\n")
    print(text)

    if args.dry_run:
        if args.prepare:
            print(f"Dry run: would create release {tag} as a draft with these notes, or update the notes of the existing release.")
            return
        if args.files:
            print(f"Dry run: would publish release {tag} with the files in {args.files}.")
            return
        print(f"Dry run: would wait for the {NIGHTLY_WORKFLOW} run of {sha}, zip its artifacts and publish release {tag}.")
        return

    with tempfile.TemporaryDirectory() as directory:
        notes_file = args.notes_file or os.path.join(directory, "notes.md")
        if args.prepare:
            prepare(args.repo, tag, notes_file, make_notes)
            print(f"Prepared https://github.com/{args.repo}/releases/tag/{tag}")
            return
        if args.files:
            files = sorted(os.path.join(args.files, f) for f in os.listdir(args.files))
            if not files:
                raise ReleaseError(f"{args.files} has no files to release.")
            print("Release files:", *files, sep="\n  ")
        else:
            run_id = find_nightly_run(args.repo, sha, args.timeout)
            print(f"Using Nightly run {run_id}")
            files = collect_assets(args.repo, run_id, directory)
        publish(args.repo, tag, notes_file, files, make_notes)
    print(f"Published https://github.com/{args.repo}/releases/tag/{tag}")


if __name__ == "__main__":
    try:
        main()
    except ReleaseError as error:
        print(f"error: {error}", file=sys.stderr)
        sys.exit(1)
