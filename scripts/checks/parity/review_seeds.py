"""The seeded review diffs are complete, well-formed and apply. Run through scripts/checks/parity/check-review-seeds.sh."""

import argparse
import os
import re
import subprocess
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import parity_lib as lib  # noqa: E402
from parity_lib import ParityError, git  # noqa: E402

SEEDS = Path(__file__).resolve().parent / "review-seeds"
# The items of the review checklist that are about this app (the epic's plan, S7): one seed each. Every other item: two.
PROJECT_ITEMS = {2, 6, 12, 15, 17, 19}
ITEMS = range(1, 20)
SEVERITIES = {"blocking", "important", "escalate"}
FILES = ["change.patch", "expected.txt", "task.md"]
HEADINGS = ["## What changed", "## Skills/docs followed", "## Tier 1", "## Tier 2"]
PATCHED = re.compile(r"^diff --git a/(.+) b/\1$", re.MULTILINE)


def read_expected(text):
    """{key: value} of expected.txt, or a problem."""
    values = {}
    for line in text.splitlines():
        key, colon, value = line.partition(": ")
        if not colon or not value.strip() or key in values:
            return None, f"expected.txt: not one `<key>: <value>` per line: {line!r}"
        values[key] = value
    if sorted(values) != ["file", "find", "item", "severity"]:
        return None, f"expected.txt: the keys are {sorted(values)}, not item, severity, file, find"
    return values, None


def form_problems(folder):
    """(item, problems) of one seed, read without git."""
    found = re.match(r"^(\d+)-[a-z0-9]+(-[a-z0-9]+)*$", folder.name)
    if not found:
        return None, ["the name is not <item number>-<slug>"]
    item = int(found.group(1))
    names = sorted(p.name for p in folder.iterdir())
    if names != FILES:
        return item, [f"the files are {names}, not {FILES}"]
    patch, expected, task = ((folder / name).read_text(encoding="utf-8") for name in FILES)
    values, problem = read_expected(expected)
    if problem:
        return item, [problem]
    problems = []
    if values["item"] != str(item) or item not in ITEMS:
        problems.append(f"item {values['item']} in a folder of item {item}")
    if values["severity"] not in SEVERITIES:
        problems.append(f"severity '{values['severity']}' is not one of {sorted(SEVERITIES)}")
    if not PATCHED.search(patch):
        problems.append("change.patch changes no file")
    if not task.startswith("Title: ") or any(f"\n{heading}\n" not in task for heading in HEADINGS) or "\nBoard: " not in task:
        problems.append("task.md is no PR description (Title, the four headings, Board)")
    if "Scope: " not in task:
        problems.append("task.md states no Scope")
    if values["find"].lower() in task.lower():
        problems.append("task.md tells the defect")
    return item, problems


def apply_problems(root, commit, folder, index):
    """Does the patch apply to the commit? Checked in an index of its own; nothing is written to the repository."""
    env = dict(lib.git_env(), GIT_INDEX_FILE=str(index))
    done = subprocess.run(["git", "-C", str(root), "apply", "--cached", "--check", str(folder / "change.patch")], env=env,
                          stdin=subprocess.DEVNULL, capture_output=True)
    problems = []
    if done.returncode != 0:
        problems.append("change.patch does not apply: " + lib.short(done.stderr.decode("utf-8", "replace").strip()))
    target = read_expected((folder / "expected.txt").read_text(encoding="utf-8"))[0]["file"]
    changed = PATCHED.findall((folder / "change.patch").read_text(encoding="utf-8"))
    if target not in changed and target != "task.md" and not lib.git_ok(root, "cat-file", "-e", f"{commit}:{target}"):
        problems.append(f"expected.txt names {target}, which is neither in the patch nor in the commit")
    return problems


def check(seeds, root=None, commit=None, complete=True):
    """Prints one line per problem; returns (number of seeds, number of problems). Without a commit only the form."""
    folders = sorted(p for p in seeds.iterdir() if p.is_dir()) if seeds.is_dir() else []
    count, problems = {}, []
    with lib.Scratch() as work:
        index = work / "index"
        if commit:
            env = dict(lib.git_env(), GIT_INDEX_FILE=str(index))
            if subprocess.run(["git", "-C", str(root), "read-tree", commit], env=env, stdin=subprocess.DEVNULL,
                              capture_output=True).returncode != 0:
                raise ParityError(f"cannot read the tree of {commit}")
        for folder in folders:
            item, found = form_problems(folder)
            if not found and commit:
                found = apply_problems(root, commit, folder, index)
            count[item] = count.get(item, 0) + 1
            problems += [f"{folder.name}: {problem}" for problem in found]
    if complete:
        for item in ITEMS:
            want = 1 if item in PROJECT_ITEMS else 2
            if count.get(item, 0) != want:
                problems.append(f"item {item} has {count.get(item, 0)} seeds, not {want}")
    if not folders:
        problems.append(f"no seed in {seeds}")
    for problem in problems:
        print(f"!! {problem}")
    return len(folders), len(problems)


def main(argv):
    parser = argparse.ArgumentParser(prog="scripts/checks/parity/check-review-seeds.sh", allow_abbrev=False)
    parser.add_argument("start")
    args = parser.parse_args(argv)
    root = lib.repo_root(__file__)
    try:
        commit = lib.resolve_commit(root, args.start)
        seeds, problems = check(SEEDS, root, commit)
    except (ParityError, OSError, UnicodeDecodeError) as error:
        print(f"ERROR {error}")
        return 2
    print(f"REVIEW_SEEDS {seeds} seeds, {problems} problems, commit {commit}")
    return 1 if problems else 0


# --- self-test --------------------------------------------------------------------------------------------------------

def self_test():
    failed = []

    def verify(name, ok):
        print(f"{'ok  ' if ok else '!! FAIL'} {name}")
        if not ok:
            failed.append(name)

    seeds, problems = check(SEEDS)
    verify(f"the {seeds} committed seeds are complete and well-formed", problems == 0)
    task = "Title: docs: x\n\n" + "\n\n".join(f"{heading}\ntext" for heading in HEADINGS) + "\n\nScope: x\n\nBoard: no changes\n"
    patch = "diff --git a/a.txt b/a.txt\n--- a/a.txt\n+++ b/a.txt\n@@ -1 +1 @@\n-one\n+two\n"
    expected = "item: 1\nseverity: blocking\nfile: a.txt\nfind: the defect\n"
    import contextlib
    import io
    with lib.Scratch() as work:
        repo = lib.init_repo(work / "repo")
        (repo / "a.txt").write_text("one\n", encoding="utf-8")
        commit = lib.commit_all(repo, "one")

        def one(name, folder="1-x", text="", **files):
            """One seed, checked against the small repository: is a problem with this text found (or none)?"""
            seeds_dir = work / name.replace(" ", "-")
            content = {"change.patch": patch, "expected.txt": expected, "task.md": task}
            content.update({key.replace("_", "."): value for key, value in files.items()})
            (seeds_dir / folder).mkdir(parents=True)
            for file, value in content.items():
                if value is not None:
                    (seeds_dir / folder / file).write_text(value, encoding="utf-8")
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                _, number = check(seeds_dir, repo, commit, complete=False)
            verify(name, number == 0 if not text else number > 0 and text in out.getvalue())

        one("a good seed has no problem")
        one("a patch that does not apply", text="does not apply", change_patch=patch.replace("-one", "-three"))
        one("a missing file", text="the files are", task_md=None)
        one("another item number", text="in a folder of item", expected_txt=expected.replace("item: 1", "item: 2"))
        one("an unknown severity", text="severity", expected_txt=expected.replace("blocking", "bad"))
        one("a line without a key", text="not one `<key>: <value>`", expected_txt="item 1\n")
        one("a file that is nowhere", text="neither in the patch nor in the commit", expected_txt=expected.replace("a.txt", "b.txt"))
        one("a description without Tier 2", text="no PR description", task_md=task.replace("## Tier 2", ""))
        one("a description that tells the defect", text="tells the defect", task_md=task + "The defect.\n")
        one("a folder without an item number", folder="x", text="<item number>-<slug>")
        verify("the repository is not changed", git(repo, "status", "--porcelain") == "" and not os.path.exists(repo / "index"))
    print(f"review seeds self-test: {'all passed' if not failed else f'{len(failed)} FAILED'}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(self_test() if sys.argv[1:] == ["--self-test"] else main(sys.argv[1:]))
