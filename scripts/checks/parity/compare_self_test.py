"""The self-test of scripts/checks/parity/compare.sh.

It makes a small repository from this checkout's own files (the scripts, the settings, a few product files) with a short
history, and compares it, in the reduced form (--quick), with copies of itself: an unchanged one must give 0 differences,
and a copy with one planted change per area must name that change and nothing of another area. The changes are planted
around the scripts (a line at their start), not in their text, so a later rewrite of a script does not break this test.
No history, no network and no real state is needed: it also runs in a shallow CI checkout.
"""

import contextlib
import io
import re
import shutil
import sys
from pathlib import Path

sys.dont_write_bytecode = True
import compare
import parity_lib as lib

ROOT = lib.repo_root(__file__)

# What the small repository holds: whole folders, and product files only by name.
FOLDERS = ("scripts/", "config/", ".github/", "design/tokens.json", "iosApp/TrailMetricsUITests/", "gradle/",
           "iosApp/TrailMetrics.xcodeproj/")
NAMES = re.compile(r"(^|/)(build\.gradle\.kts|settings\.gradle\.kts|gradle\.properties|gradlew|Package\.swift|BOARD\.md|README\.md|\.gitignore)$")


def small_repository(target):
    lib.init_repo(target)
    names = [n for n in lib.working_files(ROOT)
             if (n.startswith(FOLDERS) or NAMES.search(n)) and ("-fixtures/" not in n or n == lib.PUSH_CORPUS)
             and not n.startswith("scripts/checks/parity/review-seeds/")]
    lib.copy_files(ROOT, target, names)
    lib.commit_all(target, "one")
    for number, name in enumerate(("docs/a.md", "domain/src/commonMain/kotlin/A.kt", "androidApp/app/src/test/kotlin/B.kt")):
        lib.change_files(target, [name])
        lib.commit_all(target, f"change {number}")
    return target


def run_compare(*argv):
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        code = compare.compare(compare.parse([str(a) for a in argv]))
    return code, out.getvalue(), err.getvalue()


def at_start(path, snippet):
    """Plants `snippet` right after the first line of a script."""
    first, _, rest = path.read_text(encoding="utf-8").partition("\n")
    path.write_text(f"{first}\n{snippet}\n{rest}", encoding="utf-8")


ALLOW_ONE_INPUT = """if [ $# -eq 0 ]; then
    PLANTED="$(cat)"
    case "$PLANTED" in *'@TEXT@'*) exit 0 ;; esac
    exec 0<<<"$PLANTED"
fi"""


def plant_classifier(tree):
    at_start(tree / lib.CLASSIFIER, """case "$*" in *design/tokens.json) echo light; echo 'design/tokens.json  (planted)'; exit 0 ;; esac""")


def plant_gate(tree):
    """A self-test taken off its list, and a UI scope that is always none: a step less in the gate."""
    listed = tree / "scripts/checks/self-tests-tooling.list"
    lines = listed.read_text(encoding="utf-8").splitlines(keepends=True)
    entry = next(line for line in lines if line.startswith("tooling\t"))
    listed.write_text("".join(line for line in lines if line != entry), encoding="utf-8")
    at_start(tree / lib.CLASSIFIER, """case " $* " in *' --ui-scope '*) echo 'ui-scope: none'; exit 0 ;; esac""")
    return entry.split("\t")[1]


def plant_push_hook(tree):
    at_start(tree / lib.PUSH_HOOK, ALLOW_ONE_INPUT.replace("@TEXT@", "git push"))


def plant_guard(tree):
    at_start(tree / lib.GUARD, ALLOW_ONE_INPUT.replace("@TEXT@", "/etc/hosts").replace(
        "exit 0 ;;", r"""printf 'now\tALLOW\tRead\n' >>"${TM_GUARD_LOG:-/dev/null}"; exit 0 ;;"""))


def plant_queue(tree):
    at_start(tree / lib.QUEUE, """if [ "$*" = next ] && grep -q '^1.a.*pushed' "$QUEUE_FILE" 2>/dev/null; then echo 'PUSH planted'; exit 0; fi""")


class Checks:
    def __init__(self):
        self.failed = 0

    def check(self, name, ok, detail=""):
        print(f"{'ok  ' if ok else '!! FAIL'} {name}")
        if not ok:
            self.failed += 1
            for line in str(detail).splitlines()[:12]:
                print(f"!!      {line}")


def unit_checks(checks):
    """The comparison of two recorded gate runs, on written results."""
    base = {"exit": "0", "last": "GATE_EXIT 0 HEAD <head>", "records": ["push marker: written"], "skips": ["  skip  x  why"],
            "steps": [("-", r"board\ check scripts/a.sh"), ("-", r"tool\ self-test scripts/b.sh --self-test"), ("running", "lint ./gradlew lint")]}

    def result(expected=(), **changes):
        report, seen = compare.Report(), set()
        try:
            compare.compare_gate_runs(report, "case", base, dict(base, **changes), set(expected), seen)
        except lib.ParityError as error:
            return [f"error {error}"], report.notes, seen
        return report.differences, report.notes, seen

    steps = base["steps"]
    checks.check("gate: equal runs have no difference", result()[0] == [], result())
    found = result(steps=steps[1:])[0]
    checks.check("gate: a step that is gone is named", found == ["DIFF gate: case: step gone: 'board check'"], found)
    found = result(steps=steps + [("-", "new scripts/new.sh")])[0]
    checks.check("gate: a step nobody expects is a difference", found == ["DIFF gate: case: step added: 'new'"], found)
    found = result(expected=["new"], steps=steps + [("-", "new scripts/new.sh")])
    checks.check("gate: an expected step is taken out and noted", found[0] == [] and found[2] == {"new"}, found)
    found = result(expected=["new"], skips=base["skips"] + ["  skip  new      no file can disconnect a check"])
    checks.check("gate: an expected step that is skipped counts as seen", found[0] == [] and found[2] == {"new"}, found)
    found = result(expected=["lint"])[0]
    checks.check("gate: an expected step of the start commit is an error", found[:1] and found[0].startswith("error"), found)
    found = result(steps=[steps[1], steps[0], steps[2]])[0]
    checks.check("gate: another order is a difference", len(found) == 1 and "order of the steps" in found[0], found)
    found = result(steps=steps[:2] + [("running", "lint ./gradlew lint --offline")])[0]
    checks.check("gate: another command is a difference", len(found) == 1 and "step 'lint'" in found[0], found)
    twice = compare.Report()
    compare.compare_gate_runs(twice, "case", dict(base, steps=steps + [("-", "lint ./gradlew a")]),
                              dict(base, steps=steps + [("-", "lint ./gradlew b")]), set(), set())
    checks.check("gate: another command of a step whose name is used twice is a difference", len(twice.differences) == 1 and "step 'lint'" in twice.differences[0], twice.differences)
    found = result(steps=steps + [("-", r"more\ self-test scripts/c.sh --self-test")])
    checks.check("gate: an added self-test is noted, no difference", found[0] == [] and found[1] == ["ADDED self-test: more self-test"], found)
    found = result(steps=[steps[0], steps[2]])[0]
    checks.check("gate: a self-test that is gone is a difference", found == ["DIFF gate: case: step gone: 'tool self-test'"], found)
    found = result(records=["push marker: none"])[0]
    checks.check("gate: other records are a difference", len(found) == 1 and "records" in found[0], found)
    try:
        compare.instrument_gate("#!/bin/bash\necho no such function\n", "tree")
        checks.check("gate: a gate without gate_exec is an error", False)
    except lib.ParityError:
        checks.check("gate: a gate without gate_exec is an error", True)
    text = lib.normalise("a/b/c at 2026-01-02T03:04:05Z run 20260102-030405-77 " + "ab" * 20, [("a/b", "<x>"), ("ab" * 20, "<head>")])
    checks.check("paths, times and SHAs are replaced", text == "<x>/c at <time> run <run> <head>", text)


def queue_answers(checks):
    """The recorded queue files bring `next` to every answer it can give."""
    with lib.Scratch() as work:
        lib.make_fakes(work)
        said = set()
        for number, path in enumerate(sorted((compare.HERE / "queue-files").glob("*.tsv"))):
            home = work / str(number)
            env = lib.scratch_env(work, home)
            Path(env["QUEUE_FILE"]).parent.mkdir(parents=True)
            shutil.copy(path, env["QUEUE_FILE"])
            done = lib.run(["bash", ROOT / lib.QUEUE, "next"], env=env, cwd=work)
            said.add(done.out.split(" ")[0].strip() if done.code == 0 else f"exit {done.code}")
    want = {"PUSH", "FINISH_BUILD", "BUILD", "WAIT", "HOLD", "DONE", "exit 2"}
    checks.check("queue: the recorded files cover every answer of next", said == want, f"got {sorted(said)}, want {sorted(want)}")


def main():
    checks = Checks()
    unit_checks(checks)
    queue_answers(checks)
    with lib.Scratch() as work:
        repo = small_repository(work / "repo")
        start = lib.git(repo, "rev-parse", "HEAD")

        def planted(name, plant):
            copy = work / name
            shutil.copytree(repo, copy, symlinks=True)
            return copy, plant(copy)

        code, out, err = run_compare(start, "--root", repo, "--quick")
        checks.check("an unchanged tree: 0 differences in every area", code == 0 and re.search(r"^PARITY 0 differences \(\d+ cases\)$", out.splitlines()[-1]),
                     out + err)
        print("".join(f"     {line}\n" for line in err.splitlines()), end="")

        tree, _ = planted("planted-classifier", plant_classifier)
        code, out, err = run_compare(start, "--root", repo, "--tree", tree, "--quick", "--area", "classifier")
        checks.check("a planted classifier change is named", code == 1 and "DIFF classifier: design/tokens.json default: answer: start 'full' tree 'light'" in out, out + err)

        tree, name = planted("planted-gate", plant_gate)
        code, out, err = run_compare(start, "--root", repo, "--tree", tree, "--quick", "--area", "gate")
        checks.check("a self-test taken off the list is named", code == 1 and f"step gone: '{name}'" in out, out + err)
        checks.check("a step the gate no longer runs is named", "ordinary, full-shared, full, no static pass: step gone: 'Android UI tests'" in out, out + err)

        tree, _ = planted("planted-hook", plant_push_hook)
        code, out, err = run_compare(start, "--root", repo, "--tree", tree, "--quick", "--area", "hooks")
        checks.check("a push hook that lets a push through is named", code == 1 and
                     re.search(r"^DIFF hooks: block-git-push\.sh, nothing: git push: exit: start '2' tree '0'$", out, re.MULTILINE), out + err)
        checks.check("only that hook is named", "require-local-review" not in out, out)

        tree, _ = planted("planted-guard", plant_guard)
        code, out, err = run_compare(start, "--root", repo, "--tree", tree, "--quick", "--area", "guard")
        checks.check("a guard that allows a refused read is named", code == 1 and 'DIFF guard: Read from {REPO}: {"file_path": "/etc/hosts"}: exit: start \'2\' tree \'0\'' in out, out + err)

        tree, _ = planted("planted-queue", plant_queue)
        code, out, err = run_compare(start, "--root", repo, "--tree", tree, "--quick", "--area", "queue")
        checks.check("another answer of the queue is named", code == 1 and "DIFF queue: 07-wait: next: answer: start 'WAIT a #3 agent' tree 'PUSH planted'" in out, out + err)

        # What cannot be compared is an error, never an equality.
        tree, _ = planted("broken", lambda copy: (copy / lib.QUEUE).unlink())
        code, out, err = run_compare(start, "--root", repo, "--tree", tree, "--quick", "--area", "queue")
        checks.check("a missing script is an error, exit 2", code == 2 and "PARITY not compared" in out, out + err)
        tree, _ = planted("silent", lambda copy: at_start(copy / lib.CLASSIFIER, "exit 0"))
        code, out, err = run_compare(start, "--root", repo, "--tree", tree, "--quick", "--area", "classifier")
        checks.check("a script that says nothing is an error, exit 2", code == 2 and "no answer from the tree side" in out, out + err)
        code, out, err = run_compare("no-such-commit", "--root", repo, "--quick")
        checks.check("an unknown start commit is an error, exit 2", code == 2, out + err)
    print(f"compare self-test: {'all passed' if not checks.failed else f'{checks.failed} FAILED'}")
    return 1 if checks.failed else 0
