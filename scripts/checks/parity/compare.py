"""Compares what the workflow scripts decide in a working tree with what they decided at a start commit.

Run through scripts/checks/parity/compare.sh, whose header has the usage, the areas and the exit codes. How it works: both
versions become a scratch repository with one commit that holds all their files ("start" and "tree"); every case is run
with the scripts of each side, in scratch repositories made from that side; what differs between two runs of one script
(paths, SHAs, times) is replaced by a name; then the two answers are compared as text.
"""

import argparse
import hashlib
import json
import os
import queue
import re
import signal
import subprocess
import sys
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import parity_lib as lib  # noqa: E402
from parity_lib import ParityError, git, state_vars  # noqa: E402

HERE = Path(__file__).resolve().parent
AREAS = ["classifier", "gate", "hooks", "guard", "queue"]
# Where each side works, below the scratch directory. Equally long: the guard cuts what it logs to a number of characters.
SIDE_FOLDERS = {"start": "side-a", "tree": "side-b"}
EPIC = "feature/epic/demo"
JOBS = max(4, os.cpu_count() or 4)

# --- the recorded change sets -----------------------------------------------------------------------------------------

# The gate's and CI's cases: name -> the files the change touches (decision and platform scope in the name).
CHANGES = {
    "light-docs": ["docs/parity-probe.md"],
    "light-script": ["scripts/parity-probe.sh"],
    "test-only-kotlin-shared": ["domain/src/commonTest/kotlin/ParityProbe.kt"],
    "test-only-kotlin-android": ["androidApp/feature-route/src/test/kotlin/ParityProbe.kt"],
    "test-only-kotlin-support": ["androidApp/core-testing/src/main/kotlin/ParityProbe.kt"],
    "test-only-ios-package": ["iosApp/Packages/Route/Tests/RouteTests/ParityProbe.swift"],
    "test-only-ios-support": ["iosApp/Packages/TestSupport/Sources/TestSupport/ParityProbe.swift"],
    "test-only-both": ["domain/src/commonTest/kotlin/ParityProbe.kt",
                       "iosApp/Packages/Route/Tests/RouteTests/ParityProbe.swift"],
    "full-android": ["androidApp/app/src/main/kotlin/ParityProbe.kt"],
    "full-ios-app": ["iosApp/TrailMetrics/ParityProbe.swift"],
    "full-ios-one-feature": ["iosApp/Packages/Route/Sources/Route/ParityProbe.swift"],
    "full-ios-two-features": ["iosApp/Packages/Tracking/Sources/Tracking/ParityProbe.swift",
                              "iosApp/Packages/History/Sources/History/ParityProbe.swift"],
    "full-shared": ["domain/src/commonMain/kotlin/ParityProbe.kt"],
    "full-both-apps": ["androidApp/app/src/main/kotlin/ParityProbe.kt", "iosApp/TrailMetrics/ParityProbe.swift"],
    "full-neither": ["config/kover-floors.properties"],
    "full-workflow": [".github/workflows/ci.yml"],
    "full-ui-without-ios-path": ["config/swift-api/parity-probe.txt"],
    "full-heavy-file": ["design/tokens.json"],
}
QUICK_CHANGES = ["light-docs", "test-only-both", "full-ios-one-feature", "full-shared"]
GATE_EPIC = "feature/epic/parity-demo"
GATE_SUBTASK = "chore/parity-demo-s1"
GATE_PLAN = "docs/epics/parity-demo.md"
# The subtask that was merged before this one: it touches both platforms, so a wrong base shows.
EARLIER_SUBTASK = ["domain/src/commonMain/kotlin/ParityEarlier.kt"]
BRANCH_KINDS = ["ordinary", "integration", "subtask-risk-none", "subtask-risk-named", "subtask-without-line",
                "subtask-without-plan", "subtask-pair-risk-named"]

# A few files that every classifier rule has something to say about (--quick, the self-test).
QUICK_FILES = ["design/tokens.json", "README.md", "BOARD.md", "gradlew", "settings.gradle.kts", "scripts/README.md",
               "scripts/run-limited.sh", "config/kover-floors.properties", ".github/workflows/ci.yml"]
MODES = [[], ["--ci"], ["--ui-scope"], ["--ci-platform"], ["--test-scope"], ["--ui-select"]]


class Report:
    def __init__(self):
        self.cases = 0
        self.differences = []
        self.errors = []
        self.notes = []
        self.lock = threading.Lock()

    def diff(self, area, case, what):
        with self.lock:
            self.differences.append(f"DIFF {area}: {case}: {what}")

    def error(self, area, case, what):
        with self.lock:
            self.errors.append(f"ERROR {area}: {case}: {what}")

    def note(self, text):
        with self.lock:
            if text not in self.notes:
                self.notes.append(text)

    def compare(self, area, case, answers):
        """`answers`: {"start": [(aspect, text)], "tree": [...]}; one line per aspect that differs."""
        for (aspect, start), (_, tree) in zip(answers["start"], answers["tree"]):
            if start != tree:
                self.diff(area, case, f"{aspect}: {lib.first_difference(start, tree)}")


class Context:
    """The two sides, the scratch directory and the options."""

    def __init__(self, work, root, start, tree, args):
        self.work, self.root, self.start, self.tree, self.args = work, root, start, tree, args
        self.quick = args.quick
        self.sides = {}
        lib.make_fakes(work)

    def build_sides(self):
        self.sides["start"] = lib.side_from_commit(self.root, self.start, self.folder("start") / "side")
        self.sides["tree"] = lib.side_from_tree(self.tree, self.folder("tree") / "side")

    def script(self, side, name):
        path = self.sides[side] / name
        if not path.is_file():
            raise ParityError(f"the {side} side has no {name}")
        return path

    def folder(self, side, name=""):
        path = self.work / SIDE_FOLDERS[side] / name
        path.mkdir(parents=True, exist_ok=True)
        return path

    def env(self, home, **extra):
        return lib.scratch_env(self.work, home, **extra)


def run_cases(report, area, cases, answer):
    """Runs answer(side, case) for both sides of every (label, case); answer returns [(aspect, text)] or raises."""
    def one(item):
        label, case = item
        answers = {}
        for side in ("start", "tree"):
            try:
                answers[side] = answer(side, case)
            except ParityError as error:
                report.error(area, label, f"no answer from the {side} side: {error}")
        if len(answers) == 2:
            report.compare(area, label, answers)

    with ThreadPoolExecutor(JOBS) as pool:
        list(pool.map(one, cases))
    report.cases += len(cases)
    return len(cases)


# --- classifier -------------------------------------------------------------------------------------------------------

def commit_file_lists(context):
    """{the changed files of a first-parent commit: the commits with exactly these files}, the start commit's history."""
    shas = git(context.root, "rev-list", "--first-parent", context.start).split()
    if context.quick:
        shas = shas[:5]

    def files(sha):
        parents = git(context.root, "rev-list", "--parents", "-n", "1", sha).split()[1:]
        base = [parents[0], sha] if parents else ["--root", sha]
        raw = lib.git_bytes(context.root, "diff-tree", "-r", "--no-commit-id", "--no-renames", "--name-only", "-z", *base)
        return sha, tuple(os.fsdecode(name) for name in raw.split(b"\0") if name)

    lists = {}
    with ThreadPoolExecutor(JOBS) as pool:
        for sha, names in pool.map(files, shas):
            if names:
                lists.setdefault(names, []).append(sha[:12])
    return lists, len(shas)


def compare_classifier(context, report):
    lists, commits = commit_file_lists(context)
    tracked = [os.fsdecode(n) for n in
               lib.git_bytes(context.root, "ls-tree", "-r", "--name-only", "-z", context.start).split(b"\0") if n]
    if context.quick:
        tracked = [name for name in tracked if name in QUICK_FILES]
    for name in tracked:
        lists.setdefault((name,), []).append("file")
    cases = []
    for names, where in lists.items():
        found = [w for w in where if w != "file"]
        label = names[0] if "file" in where else f"commit {found[0]}"
        if found and "file" in where:
            label += f" (also commit {found[0]})"
        cases += [(f"{label} {' '.join(mode) or 'default'}", (mode, names)) for mode in MODES]
    env = {side: context.env(context.folder(side, "classifier-home")) for side in context.sides}

    def answer(side, case):
        mode, names = case
        done = lib.run(["bash", context.script(side, lib.CLASSIFIER), "--root", context.sides[side], *mode, "--files", *names],
                       env=env[side], cwd=context.sides[side])
        if not done.out.strip():
            raise ParityError(f"exit {done.code}, nothing on stdout: {lib.short(done.err)}")
        return [("exit", str(done.code)), ("answer", lib.normalise(done.out, [(context.sides[side], "<root>")]))]

    run_cases(report, "classifier", cases, answer)
    print(f"  classifier: {commits} commits and {len(tracked)} files, {len(lists)} different file lists", file=sys.stderr)
    compare_classifier_events(context, report)


def compare_classifier_events(context, report):
    """--base and --github on real commits: each case is a commit on top of the side's own files."""
    names = QUICK_CHANGES[:2] if context.quick else list(CHANGES)
    missing = "1" * 40
    cases = []
    for name in names:
        cases += [(f"--base {name} {' '.join(mode) or 'default'}", (name, ["--base", mode], None)) for mode in MODES]
        cases.append((f"--github push {name}", (name, None, dict(EVENT_NAME="push", PUSH_BEFORE_SHA="{BASE}", PUSH_FORCED="false"))))
        cases.append((f"--github pull request {name}", (name, None, dict(EVENT_NAME="pull_request", PR_BASE_SHA="{BASE}"))))
    first = names[0]
    own = dict(PR_HEAD_REPO="o/r", PR_BASE_REPO="o/r")
    cases += [
        (f"--github epic pull request {first}", (first, None, dict(EVENT_NAME="pull_request", PR_BASE_SHA="{BASE}", PR_HEAD_REF=EPIC, **own))),
        (f"--github epic branch of a fork {first}", (first, None, dict(EVENT_NAME="pull_request", PR_BASE_SHA="{BASE}", PR_HEAD_REF=EPIC, PR_HEAD_REPO="x/r", PR_BASE_REPO="o/r"))),
        ("--github push, before commit all zeros", (first, None, dict(EVENT_NAME="push", PUSH_BEFORE_SHA="0" * 40, PUSH_FORCED="false"))),
        ("--github push, before commit missing", (first, None, dict(EVENT_NAME="push", PUSH_BEFORE_SHA=missing, PUSH_FORCED="false"))),
        ("--github push, before commit empty", (first, None, dict(EVENT_NAME="push", PUSH_BEFORE_SHA="", PUSH_FORCED="false"))),
        ("--github forced push", (first, None, dict(EVENT_NAME="push", PUSH_BEFORE_SHA="{BASE}", PUSH_FORCED="true"))),
        ("--github pull request, base is no SHA", (first, None, dict(EVENT_NAME="pull_request", PR_BASE_SHA="main"))),
        ("--github workflow_dispatch", (first, None, dict(EVENT_NAME="workflow_dispatch"))),
        ("--base of a missing commit", (first, ["missing", []], None)),
    ]
    # One clone per change and side, so cases can run side by side.
    clones = {}
    for side in context.sides:
        for name in names:
            clone = lib.clone_side(context.sides[side], context.folder(side, "events") / name)
            base = git(clone, "rev-parse", "HEAD")
            lib.change_files(clone, CHANGES[name])
            clones[side, name] = (clone, base, lib.commit_all(clone, "change"))
    counter = iter(range(10 ** 9))

    def answer(side, case):
        name, base_mode, event = case
        clone, base, head = clones[side, name]
        home = context.folder(side, f"events-home-{next(counter)}")
        output, summary = home / "output", home / "summary"
        env = context.env(home, GITHUB_OUTPUT=output, GITHUB_STEP_SUMMARY=summary)
        args = ["--root", clone]
        if event is None:
            args += [*base_mode[1], "--base", missing if base_mode[0] == "missing" else base]
        else:
            args += ["--github"]
            env.update({key: value.replace("{BASE}", base) for key, value in event.items()})
        done = lib.run(["bash", context.script(side, lib.CLASSIFIER), *args], env=env, cwd=clone)
        if not done.out.strip():
            raise ParityError(f"exit {done.code}, nothing on stdout: {lib.short(done.err)}")
        pairs = [(base, "<base>"), (head, "<head>"), (clone, "<root>"), (context.sides[side], "<scripts>"), (home, "<home>")]
        texts = [done.out] + [p.read_text(encoding="utf-8") if p.exists() else "" for p in (output, summary)]
        return [("exit", str(done.code))] + [(aspect, lib.normalise(text, pairs)) for aspect, text in
                                             zip(("answer", "GITHUB_OUTPUT", "summary"), texts)]

    run_cases(report, "classifier", cases, answer)


# --- gate -------------------------------------------------------------------------------------------------------------

GATE_EXEC = re.compile(r"^gate_exec\(\) \{\n.*?^\}\n", re.MULTILINE | re.DOTALL)
RECORDER = r"""gate_exec() {
    local parity_note=-
    [ ! -e "$PARITY_GIT_DIR/.gate-running" ] || parity_note=running
    printf '%s\n' "$(printf '%q ' "$parity_note" "${GATE_CURRENT_STEP:-(no step name)}" "$@")" >>"$PARITY_RECORD"
    return 0
}
"""


def instrument_gate(text, side):
    """The gate with a gate_exec that records the step and its words and runs nothing."""
    found = GATE_EXEC.findall(text)
    if len(found) != 1:
        raise ParityError(f"the gate of the {side} side has {len(found)} top-level gate_exec functions, expected one: "
                          "its steps cannot be recorded")
    return GATE_EXEC.sub(lambda _: RECORDER, text)


def plan_text(kind):
    risk = {"subtask-risk-none": "  ui_risk: none\n", "subtask-risk-named": "  ui_risk: the map is drawn again\n",
            "subtask-pair-risk-named": "  ui_risk: none\n", "subtask-without-line": ""}[kind]
    pair = "  gate_with: [S2]\n" if kind == "subtask-pair-risk-named" else "  gate_with: []\n"
    other = "the sheet moves" if kind == "subtask-pair-risk-named" else "none"
    return (f"# Epic: demo\n\n```yaml\n- id: S1\n  branch: {GATE_SUBTASK}\n{pair}{risk}"
            f"- id: S2\n  branch: chore/parity-demo-s2\n  gate_with: []\n  ui_risk: {other}\n```\n")


class GateClone:
    """One clone of a side in which gate scenarios run one after another."""

    def __init__(self, context, side, number):
        self.context, self.side = context, side
        base = context.folder(side, f"gate-{number}")
        self.home = base / "home"
        self.repo = lib.clone_side(context.sides[side], base / "repo")
        gate = self.repo / lib.GATE
        if not gate.is_file():
            raise ParityError(f"the {side} side has no {lib.GATE}")
        gate.write_text(instrument_gate(gate.read_text(encoding="utf-8"), side), encoding="utf-8")
        self.base = lib.commit_all(self.repo, "instrumented")
        git(self.repo, "update-ref", "refs/remotes/origin/main", self.base)
        self.git_dir = self.repo / ".git"
        self.record = base / "record"
        self.env = context.env(self.home, PARITY_RECORD=self.record, PARITY_GIT_DIR=self.git_dir,
                               **state_vars(HEAVY_RUN_HELD=os.getpid(), GATE_SELF_TEST_JOBS=1))
        self.logs = Path(self.env[lib.STATE_PREFIXES[0] + "GATE_LOG_DIR"])

    def prepare(self, kind, change):
        """The branch of a scenario, checked out; sets self.tip and self.head."""
        git(self.repo, "checkout", "-q", "-f", "--detach", self.base)
        git(self.repo, "clean", "-q", "-f", "-d")
        for ref in git(self.repo, "for-each-ref", "--format=%(refname)", "refs/heads/").split():
            git(self.repo, "update-ref", "-d", ref)
        for name in (lib.MARKER, lib.PASSED_HEADS, lib.STATIC_PASSED, lib.GATE_RUNNING, lib.VERDICT):
            (self.git_dir / name).unlink(missing_ok=True)
        self.tip = self.base
        if kind == "ordinary":
            git(self.repo, "checkout", "-q", "-b", "chore/parity-ordinary")
        else:
            git(self.repo, "checkout", "-q", "-b", GATE_EPIC)
            lib.change_files(self.repo, EARLIER_SUBTASK)
            if kind.startswith("subtask-") and kind != "subtask-without-plan":
                (self.repo / GATE_PLAN).parent.mkdir(parents=True, exist_ok=True)
                (self.repo / GATE_PLAN).write_text(plan_text(kind), encoding="utf-8")
            self.tip = lib.commit_all(self.repo, "earlier subtask")
            if kind != "integration":
                git(self.repo, "checkout", "-q", "-b", GATE_SUBTASK)
        lib.change_files(self.repo, CHANGES[change])
        self.head = lib.commit_all(self.repo, "change")
        self.verdict(f"{self.head} APPROVE")

    def verdict(self, text):
        (self.git_dir / lib.VERDICT).write_text(text + "\n", encoding="utf-8")

    def normal(self, text):
        return lib.normalise(text, [(self.base, "<main>"), (self.tip, "<main>" if self.tip == self.base else "<tip>"),
                                    (self.head, "<head>"), (self.repo, "<repo>"), (self.home, "<home>")])

    def gate(self, *args):
        """One run of the whole script: {"exit", "last", "steps", "skips", "records"}."""
        self.record.write_text("", encoding="utf-8")
        marker = self.git_dir / lib.MARKER
        marker.write_text("", encoding="utf-8")
        os.utime(marker, (lib.FIXED_TIME - 1000, lib.FIXED_TIME - 1000))
        (self.git_dir / lib.PASSED_HEADS).unlink(missing_ok=True)
        done = lib.run(["bash", self.repo / lib.GATE, *args], env=self.env, cwd=self.repo)
        lines = done.out.splitlines()
        if not lines or not re.match(r"^(GATE|STATIC)_EXIT \d+ HEAD ", lines[-1]):
            raise ParityError(f"the gate ended without its result line (exit {done.code}): {lib.short((done.out + done.err)[-300:])}")
        steps = []
        for line in self.record.read_text(encoding="utf-8").splitlines():
            words = line.rstrip(" ")
            note, _, rest = words.partition(" ")
            steps.append((note, self.normal(rest)))
        state = "none" if not marker.exists() else \
            "written" if marker.stat().st_mtime > lib.FIXED_TIME else "of an earlier run"
        records = [f"push marker: {state}", f"running note left: {(self.git_dir / lib.GATE_RUNNING).exists()}"]
        for name in (lib.PASSED_HEADS, lib.STATIC_PASSED):
            path = self.git_dir / name
            records.append(f"{name}: " + (self.normal(path.read_text(encoding="utf-8")).strip() if path.exists() else "none"))
        skips = [self.normal(line).rstrip() for line in lines
                 if re.match(r"^\s+skip\s", line) or "skipped:" in line or line.startswith("Gate stopped")]
        return {"exit": str(done.code), "last": self.normal(lines[-1]), "steps": steps, "skips": skips, "records": records}

    def scenario(self, kind, change):
        """The three runs of one branch: without a static pass, --static, with that pass."""
        self.prepare(kind, change)
        yield "full, no static pass", self.gate()
        yield "--static", self.gate("--static")
        yield "full, static pass present", self.gate()

    def special(self, kind, change):
        """What the order and the records decide: the review precondition and a static pass that does not count."""
        self.prepare(kind, change)
        for name, text in (("no verdict", None), ("verdict CHANGES", f"{self.head} CHANGES"), ("verdict of another commit", f"{'1' * 40} APPROVE"),
                           ("malformed verdict", "APPROVE"), ("verdict ESCALATE_TO_HUMAN", f"{self.head} ESCALATE_TO_HUMAN")):
            if text is None:
                (self.git_dir / lib.VERDICT).unlink()
            else:
                self.verdict(text)
            yield f"full, {name}", self.gate()
        self.verdict(f"{self.head} APPROVE")
        note = self.git_dir / lib.STATIC_PASSED
        self.gate("--static")
        good = note.read_text(encoding="utf-8")
        note.write_text(good.replace(self.head, "1" * 40), encoding="utf-8")
        yield "full, static pass of another commit", self.gate()
        words = good.split()
        note.write_text(" ".join([words[0], words[1] + "x"] + words[2:]) + "\n", encoding="utf-8")
        yield "full, static pass of another scope", self.gate()
        note.write_text(" ".join(words[:3] + [str(self.home / "nowhere")]) + "\n", encoding="utf-8")
        yield "full, static pass whose log is gone", self.gate()
        note.write_text(good, encoding="utf-8")
        (self.repo / "parity-untracked.txt").write_text("x\n", encoding="utf-8")
        yield "full, static pass and a tree that is not clean", self.gate()
        yield "--static on a tree that is not clean", self.gate("--static")
        (self.repo / "parity-untracked.txt").unlink()
        yield "an unknown argument", self.gate("--no-such-option")


SELF_TEST_STEP = re.compile(r" --self-test$")


def step_name(step):
    """The step's name: the first word of the recorded line (bash's %q escapes a space with a backslash)."""
    found = re.match(r"(?:\\.|[^\\ ])+", step[1])
    return re.sub(r"\\(.)", r"\1", found.group()) if found else step[1]


def compare_gate_runs(report, label, start, tree, expected, seen):
    """Compares two results of GateClone.gate. `expected`: the names of --expect-added-step, `seen`: those found.
    A self-test that only the tree's list has is an addition of that list, not a changed decision: it is named once as
    `ADDED self-test` and left out; one that is gone, renamed or at another place is a difference."""
    known = {step_name(step) for step in start["steps"]}
    kept = []
    for step in tree["steps"]:
        name = step_name(step)
        if name in expected:
            if name in known:
                raise ParityError(f"the step '{name}' is expected as an added one, but the start commit has it")
            seen.add(name)
        elif name not in known and SELF_TEST_STEP.search(step[1]):
            report.note(f"ADDED self-test: {name}")
        else:
            kept.append(step)
    skips = []
    for line in tree["skips"]:
        added = [name for name in expected if re.match(r"^\s+skip\s+" + re.escape(name) + r"\s", line)]
        seen.update(added)
        if not added:
            skips.append(line)
    for aspect in ("exit", "last"):
        if start[aspect] != tree[aspect]:
            report.diff("gate", label, f"{aspect}: start '{lib.short(start[aspect])}' tree '{lib.short(tree[aspect])}'")
    start_names, tree_names = [step_name(s) for s in start["steps"]], [step_name(s) for s in kept]
    gone = [name for name in start_names if name not in tree_names]
    added = [name for name in tree_names if name not in start_names]
    for name in gone:
        report.diff("gate", label, f"step gone: '{name}'")
    for name in added:
        report.diff("gate", label, f"step added: '{name}'")
    if not gone and not added and start_names != tree_names:
        report.diff("gate", label, "order of the steps: " + lib.first_difference("\n".join(start_names), "\n".join(tree_names)))
    for name in dict.fromkeys(start_names):
        # A name may be used twice: its first, second, ... uses are compared with each other.
        pairs = zip([s for s in start["steps"] if step_name(s) == name], [s for s in kept if step_name(s) == name])
        for a, b in pairs:
            if a != b:
                report.diff("gate", label, f"step '{name}': start '{lib.short(' '.join(a), 300)}' tree '{lib.short(' '.join(b), 300)}'")
    for aspect, a, b in (("skip lines", start["skips"], skips), ("records", start["records"], tree["records"])):
        if a != b:
            report.diff("gate", label, f"{aspect}: " + lib.first_difference("\n".join(a), "\n".join(b)))
    return len(start["steps"])


def compare_gate(context, report):
    jobs = [("scenario", kind, change) for kind in BRANCH_KINDS for change in CHANGES]
    if context.quick:
        # Enough for the code paths of the harness; the whole product is the real run.
        jobs = [("scenario", "ordinary", "full-shared")]
        if not context.args.area:
            jobs += [("scenario", "ordinary", "light-docs"), ("scenario", "ordinary", "test-only-both"),
                     ("scenario", "subtask-risk-none", "full-shared"), ("scenario", "subtask-risk-named", "full-ios-one-feature"),
                     ("special", "ordinary", "full-shared")]
    else:
        jobs += [("special", kind, "full-android") for kind in ("ordinary", "subtask-risk-named")]
    count = max(2, min(JOBS // 2, 6, len(jobs)))
    pool_of = {}
    with ThreadPoolExecutor(JOBS) as pool:
        made = {side: [pool.submit(GateClone, context, side, n) for n in range(count)] for side in context.sides}
        for side, futures in made.items():
            pool_of[side] = queue.Queue()
            for future in futures:
                pool_of[side].put(future.result())
    expected, seen = set(context.args.expect_added_step), set()
    total = [0, 0]

    def side_runs(side, job):
        clone = pool_of[side].get()
        try:
            return list(getattr(clone, job[0])(job[1], job[2]))
        finally:
            pool_of[side].put(clone)

    with ThreadPoolExecutor(2 * count) as pool:
        futures = [(job, {side: pool.submit(side_runs, side, job) for side in context.sides}) for job in jobs]
        for (_, kind, change), pair in futures:
            runs = {}
            for side, future in pair.items():
                try:
                    runs[side] = future.result()
                except ParityError as error:
                    report.error("gate", f"{kind}, {change}", f"no answer from the {side} side: {error}")
            if len(runs) != 2:
                continue
            for (name, start), (_, tree) in zip(runs["start"], runs["tree"]):
                steps = compare_gate_runs(report, f"{kind}, {change}, {name}", start, tree, expected, seen)
                total[0] += 1
                total[1] += steps
    if total[0] and not total[1]:
        report.error("gate", "all", "no run recorded a single step")
    report.cases += total[0]
    for name in sorted(seen):
        report.note(f"ADDED gate step: {name}")
    for name in sorted(expected - seen):
        report.error("gate", "--expect-added-step", f"the step '{name}' never appeared")


# --- hooks ------------------------------------------------------------------------------------------------------------

def recorded_commands(context):
    commands = [line.split(" ", 1)[1] for line in
                (context.script("start", lib.PUSH_CORPUS)).read_text(encoding="utf-8").splitlines() if " " in line]
    own = lib.read_list(HERE / "commands.txt")
    if context.quick:
        commands, own = commands[::16], own[::18]
    for extra in context.args.commands:
        own += lib.read_list(extra)
    return list(dict.fromkeys(commands + own))


def fill(text, places):
    for name, value in places.items():
        text = text.replace("{" + name + "}", str(value))
    return text


def add_settings(side_dir, repo):
    """The project's settings are part of a scratch checkout, once the side has some: the scripts read them from there."""
    if (side_dir / lib.SETTINGS_DIR).is_dir():
        names = [n for n in lib.working_files(side_dir) if n.startswith(lib.SETTINGS_DIR + "/")]
        lib.copy_files(side_dir, repo, names)


def review_report(sha, verdict, *findings):
    return "\n".join([f"VERDICT: {verdict}", f"REVIEWED_SHA: {sha}", "PROTECTED: none", *(findings or ["No findings."])]) + "\n"


class HookState:
    """A scratch checkout (and a second one) in one of the states the push hooks tell apart."""

    def __init__(self, context, side, name, gate_pid=0, folder=None):
        self.base = context.folder(side, folder or f"hooks-{name}")
        self.repo, self.repo2 = self.base / "repo", self.base / "repo2"
        self.home = self.base / "home"
        for repo in (self.repo, self.repo2):
            lib.init_repo(repo)
            (repo / "README.md").write_text(f"{repo.name}\n", encoding="utf-8")
            add_settings(context.sides[side], repo)
            first = lib.commit_all(repo, "one")
            git(repo, "update-ref", "refs/remotes/origin/main", first)
            git(repo, "config", "--add", "credential.helper", "!gh auth git-credential")
        repo = self.repo
        git(repo, "config", "alias.sneak", "push origin HEAD")
        git(repo, "checkout", "-q", "-b", "other")
        self.other = lib.commit_all(repo, "side")
        git(repo, "checkout", "-q", "main")
        self.sha = lib.commit_all(repo, "two")
        self.sha2 = git(self.repo2, "rev-parse", "HEAD")
        git(repo, "branch", "cd")
        git(repo, "branch", "old")
        self.env = context.env(self.home)
        self.reviews = Path(self.env["LOCAL_REVIEWS_DIR"])
        self.reviews.mkdir(parents=True, exist_ok=True)
        getattr(self, "state_" + name.replace("-", "_"))(gate_pid)
        self.places = {"REPO": repo, "REPO2": self.repo2, "TMP": self.base, "SHA": self.sha, "OTHER": self.other,
                       "EPIC": EPIC, "REVIEWS": self.reviews, "WT": repo, "NL": "\n"}

    def normal(self, text, scripts):
        return lib.normalise(text, [(self.sha, "<head>"), (self.other, "<other>"), (self.sha2, "<head2>"),
                                    (self.base, "<tmp>"), (scripts, "<scripts>")])

    def marker(self, fresh=True):
        path = self.repo / ".git" / lib.MARKER
        path.write_text("", encoding="utf-8")
        at = lib.FIXED_TIME + (1000 if fresh else -1000)
        os.utime(path, (at, at))

    def verdict(self, verdict, sha=None):
        (self.repo / ".git" / lib.VERDICT).write_text(f"{sha or self.sha} {verdict}\n", encoding="utf-8")

    def review(self, sha, verdict, *findings, dispositions=None):
        folder = self.reviews / sha
        folder.mkdir(parents=True, exist_ok=True)
        text = review_report(sha, verdict, *findings)
        (folder / "report").write_text(text, encoding="utf-8")
        if dispositions:
            digest = hashlib.sha256(text.encode("utf-8")).hexdigest()
            (folder / "dispositions").write_text("\n".join([f"report {digest}", *dispositions]) + "\n", encoding="utf-8")

    def queue_rows(self, *rows):
        path = Path(self.env["QUEUE_FILE"])
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("".join("\t".join(row.split(" ")) + "\n" for row in rows), encoding="utf-8")

    # One method per state. "allowed" is what a push needs; most others take one thing away from it.
    def state_nothing(self, _):
        pass

    def state_allowed(self, _):
        self.marker()
        self.verdict("APPROVE")
        self.review(self.sha, "APPROVE")
        self.review(self.sha2, "APPROVE")

    def state_marker_stale(self, _):
        self.state_allowed(_)
        self.marker(fresh=False)

    def state_marker_absent(self, _):
        self.state_allowed(_)
        (self.repo / ".git" / lib.MARKER).unlink()

    def state_review_missing(self, _):
        self.marker()
        self.review(self.other, "APPROVE")
        self.verdict("APPROVE", self.other)

    def state_review_blocking(self, _):
        self.marker()
        self.verdict("CHANGES")
        self.review(self.sha, "CHANGES", "1. [blocking] a.kt (f): item 2: defect; fix")

    def state_review_important(self, _):
        self.state_allowed(_)
        self.review(self.sha, "ESCALATE_TO_HUMAN", "1. [important] a.kt (f): item 13: suspicion; fix")

    def state_review_disposed(self, _):
        self.state_allowed(_)
        self.review(self.sha, "ESCALATE_TO_HUMAN", "1. [important] a.kt (f): item 13: suspicion; fix",
                    dispositions=["board record some-slug"])

    def state_wrong_credential(self, _):
        self.state_allowed(_)
        git(self.repo, "config", "--add", "credential.helper", "osxkeychain")

    def state_queue_refuses(self, _):
        self.state_allowed(_)
        self.review(self.other, "APPROVE")
        self.queue_rows("1 a chore/a - agent pushed 386", "2 m main - owner ready -", "3 c chore/c - agent planned -")

    def state_queue_pushes(self, _):
        self.state_allowed(_)
        self.queue_rows("1 a chore/a - agent merged 386", "2 m main - owner ready -")

    def state_queue_unreadable(self, _):
        self.state_allowed(_)
        self.queue_rows("x a")

    def epic(self, pid, verdict="ESCALATE_TO_HUMAN"):
        git(self.repo, "checkout", "-q", "-b", EPIC)
        self.verdict(verdict)
        self.review(self.sha, verdict)
        (self.repo / ".git" / lib.GATE_RUNNING).write_text(f"{self.sha} {pid}\n", encoding="utf-8")

    def state_epic_gate_running(self, pid):
        self.epic(pid)

    def state_epic_gate_running_changes(self, pid):
        self.epic(pid, "CHANGES")

    def state_epic_gate_ended(self, _):
        self.epic(999999)

    def state_epic_gate_passed(self, _):
        self.epic(999999)
        (self.repo / ".git" / lib.GATE_RUNNING).unlink()
        self.marker()


PUSH_STATES = ["nothing", "allowed", "marker-stale", "marker-absent", "review-missing", "review-blocking", "review-important",
               "review-disposed", "wrong-credential", "queue-refuses", "queue-pushes", "queue-unreadable",
               "epic-gate-running", "epic-gate-running-changes", "epic-gate-ended", "epic-gate-passed"]
QUICK_STATES = ["nothing", "allowed", "review-blocking", "queue-refuses", "epic-gate-running"]
PUSH_WORDS = re.compile(r"push|pr|local-review|sneak")


def hook_answer(done, text_of):
    """The answer of a PreToolUse hook: exit 0 (no decision) or 2 (blocked, with a reason)."""
    if done.code not in (0, 2) or (done.code == 2 and not done.err.strip()):
        raise ParityError(f"exit {done.code}, which is no hook answer: {lib.short(done.err)}")
    return [("exit", str(done.code)), ("message", text_of(done.err)), ("output", text_of(done.out))]


class FakeGate:
    """A process that looks like a running gate (the push hook reads its command line), for a bounded time."""

    def __init__(self, work):
        script = work / "fake-gate" / Path(lib.GATE).name
        lib.write_executable(script, "#!/bin/bash\nsleep 1800\necho 'the fake gate ended'\n")
        self.process = subprocess.Popen(["bash", str(script)], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                        stderr=subprocess.DEVNULL, start_new_session=True)

    def __enter__(self):
        return self.process.pid

    def __exit__(self, *_):
        try:
            os.killpg(self.process.pid, signal.SIGKILL)
        except OSError:
            pass
        self.process.wait()


def compare_hooks(context, report):
    commands = recorded_commands(context)
    if not commands:
        raise ParityError("no recorded command")
    with FakeGate(context.work) as gate_pid:
        compare_push_hooks(context, report, commands, gate_pid)
    compare_branch_hook(context, report, commands)
    compare_review_capture(context, report)


def pre_tool_use(tool, tool_input, cwd):
    return json.dumps({"hook_event_name": "PreToolUse", "tool_name": tool, "tool_input": tool_input, "cwd": str(cwd)})


def compare_push_hooks(context, report, commands, gate_pid):
    names = QUICK_STATES if context.quick else PUSH_STATES
    with ThreadPoolExecutor(JOBS) as pool:
        made = {(side, name): pool.submit(HookState, context, side, name, gate_pid) for side in context.sides for name in names}
        states = {key: future.result() for key, future in made.items()}
    cases = []
    for name in names:
        for hook in (lib.PUSH_HOOK, lib.REVIEW_HOOK):
            short_hook = Path(hook).name
            # A command that names no push, PR or record is decided before any state is read: one state is enough.
            cases += [(f"{short_hook}, {name}: {lib.short(command, 100)}", (hook, name, "Bash", {"command": command}))
                      for command in commands if name == "nothing" or PUSH_WORDS.search(command)]
            cases.append((f"{short_hook}, {name}: an input that is no JSON that names git push", (hook, name, None, "git push, not json")))
    for tool in ("Write", "Edit", "MultiEdit", "NotebookEdit"):
        for target in ("{REVIEWS}/{SHA}/report", "{REPO}/README.md"):
            key = "notebook_path" if tool == "NotebookEdit" else "file_path"
            cases.append((f"{Path(lib.REVIEW_HOOK).name}, allowed: {tool} of {target}", (lib.REVIEW_HOOK, "allowed", tool, {key: target})))

    def answer(side, case):
        hook, name, tool, value = case
        state = states[side, name]
        if tool is None:
            text = value
        else:
            text = pre_tool_use(tool, {key: fill(part, state.places) for key, part in value.items()}, state.repo)
        done = lib.run(["bash", context.script(side, hook)], env=state.env, cwd=state.repo, stdin=text)
        return hook_answer(done, lambda out: state.normal(out, context.sides[side]))

    run_cases(report, "hooks", cases, answer)


BRANCH_STATES = {
    "a merged branch is left": {"old-merged": '[{"number":3,"state":"MERGED"}]', "open-b": '[{"number":5,"state":"OPEN"}]'},
    "no merged branch": {"open-b": '[{"number":5,"state":"OPEN"}]'},
    "a merged branch in a worktree": {"wt-merged-b": '[{"number":12,"state":"MERGED"}]'},
    "gh fails": None,
}


def compare_branch_hook(context, report, commands):
    repos = {}
    for side in context.sides:
        base = context.folder(side, "branch-hook")
        repo = lib.init_repo(base / "repo")
        add_settings(context.sides[side], repo)
        lib.commit_all(repo, "init")
        git(repo, "branch", "old-merged")
        git(repo, "branch", "open-b")
        git(repo, "worktree", "add", "-q", "-b", "wt-merged-b", base / "wt", "main")
        for number, answers in enumerate(BRANCH_STATES.values()):
            folder = base / f"prs-{number}"
            folder.mkdir()
            for branch, text in (answers or {}).items():
                (folder / branch).write_text(text + "\n", encoding="utf-8")
        repos[side] = (base, repo)
    names = list(BRANCH_STATES)
    cases = [(f"{Path(lib.BRANCH_HOOK).name}, {name}: {lib.short(command, 100)}", (number, command, "{REPO}"))
             for number, name in enumerate(names) for command in commands
             if number == 0 or re.search(r"switch|checkout|branch|worktree", command)]
    cases += [(f"{Path(lib.BRANCH_HOOK).name}: branch creation {what}", (0, "git switch -c new-b", cwd))
              for what, cwd in (("without a cwd", None), ("with a cwd that does not exist", "{TMP}/missing"), ("in an input that is no JSON", "raw"))]
    homes = iter(range(10 ** 9))

    def answer(side, case):
        number, command, cwd = case
        base, repo = repos[side]
        places = {"REPO": repo, "REPO2": base / "repo2", "TMP": base, "SHA": "1" * 40, "EPIC": EPIC, "WT": repo,
                  "REVIEWS": base / "reviews", "NL": "\n"}
        env = context.env(base / "homes" / str(next(homes)), PARITY_GH_DIR=base / f"prs-{number}")
        if BRANCH_STATES[names[number]] is None:
            env["PARITY_GH_FAIL"] = "1"
        data = {"tool_name": "Bash", "tool_input": {"command": fill(command, places)}}
        if cwd is not None:
            data["cwd"] = fill(cwd, places)
        done = lib.run(["bash", context.script(side, lib.BRANCH_HOOK)], env=env, cwd=repo,
                       stdin="not json" if cwd == "raw" else json.dumps(data))
        return hook_answer(done, lambda out: lib.normalise(out, [(base, "<tmp>"), (context.sides[side], "<scripts>")]))

    run_cases(report, "hooks", cases, answer)


def transcript(sha, message, plain=False):
    first = {"type": "user", "message": {"role": "user", "content": (f"SHA: {sha}\n" if sha else "") + "BASE: x\nTASK: t"}}
    rows = [first]
    if message is not None:
        part = {"type": "text", "text": message} if plain else \
            {"type": "tool_use", "name": "SubagentHandback", "input": {"message": message}}
        rows.append({"type": "assistant", "message": {"role": "assistant", "content": [part]}})
    return "".join(json.dumps(row) + "\n" for row in rows)


def compare_review_capture(context, report):
    """SubagentStop: whose report is recorded, and what the record then allows."""
    states = {}
    for side in context.sides:
        for name in ("at-head", "behind"):
            state = HookState(context, side, "nothing", folder="capture-at-head") if name == "at-head" else None
            if state is None:
                # A second checkout of the same shape whose review tree is at another commit.
                base = context.folder(side, "capture-behind")
                state = object.__new__(HookState)
                first = states[side, "at-head"]
                state.__dict__.update(first.__dict__)
                state.base, state.repo = base, base / "repo"
                git(base, "clone", "-q", "--shared", first.repo, state.repo)
            tree = lib.init_repo(state.repo / ".git" / "review-tree")
            lib.borrow_objects(state.repo, tree)
            git(tree, "checkout", "-q", "--detach", "--force", state.sha if name == "at-head" else state.sha + "^")
            state.review_tree = tree
            states[side, name] = state
    good = ("at-head", lib.REVIEWER_AGENT, "tree", True, "report", False)
    cases = [
        ("the reviewer's report", good),
        ("the reviewer's report as plain text", good[:5] + (True,)),
        ("another agent's report", ("at-head", "general-purpose", "tree", True, "report", False)),
        ("the worker's report", ("at-head", lib.WORKER_AGENT, "tree", True, "report", False)),
        ("an agent whose name only starts like the reviewer's", ("at-head", lib.REVIEWER_AGENT + "-two", "tree", True, "report", False)),
        ("no agent type", ("at-head", None, "tree", True, "report", False)),
        ("a report of another commit", ("at-head", lib.REVIEWER_AGENT, "tree", True, "other", False)),
        ("NO_VERDICT", ("at-head", lib.REVIEWER_AGENT, "tree", True, "NO_VERDICT: TREE_NOT_CLEAN", False)),
        ("a CHANGES report", ("at-head", lib.REVIEWER_AGENT, "tree", True, "changes", False)),
        ("no report", ("at-head", lib.REVIEWER_AGENT, "tree", True, None, False)),
        ("no SHA line", ("at-head", lib.REVIEWER_AGENT, "tree", False, "report", False)),
        ("started in the repository root", ("at-head", lib.REVIEWER_AGENT, "repo", True, "report", False)),
        ("started outside git", ("at-head", lib.REVIEWER_AGENT, "outside", True, "report", False)),
        ("a review tree at another commit", ("behind", lib.REVIEWER_AGENT, "tree", True, "report", False)),
        ("a missing transcript", ("at-head", lib.REVIEWER_AGENT, "tree", True, "missing", False)),
    ]
    numbers = iter(range(10 ** 9))

    def answer(side, case):
        name, agent, where, with_sha, message, plain = case
        state = states[side, name]
        home = state.base / f"stop-{next(numbers)}"
        env = context.env(home, LOCAL_REVIEW_CAPTURE_WAIT_SECONDS="0.5")
        texts = {"report": review_report(state.sha, "APPROVE"), "other": review_report(state.other, "APPROVE"),
                 "changes": review_report(state.sha, "CHANGES", "1. [blocking] a.kt (f): item 2: defect; fix")}
        path = home / "transcript.jsonl"
        if message != "missing":
            path.write_text(transcript(state.sha if with_sha else None, texts.get(message, message), plain), encoding="utf-8")
        data = {"hook_event_name": "SubagentStop", "agent_transcript_path": str(path),
                "cwd": str({"tree": state.review_tree, "repo": state.repo, "outside": home}[where])}
        if agent:
            data["agent_type"] = agent
        done = lib.run(["bash", context.script(side, lib.REVIEW_HOOK)], env=env, cwd=state.repo, stdin=json.dumps(data))
        if done.code != 0:
            raise ParityError(f"exit {done.code}: {lib.short(done.err)}")
        records = Path(env["LOCAL_REVIEWS_DIR"])
        stored = [f"{p.relative_to(records)}: {p.read_text(encoding='utf-8')}" for p in sorted(records.rglob("*")) if p.is_file()] \
            if records.is_dir() else []
        check = lib.run(["bash", context.script(side, lib.REVIEW_RECORDS), "check", state.sha], env=env, cwd=state.repo)
        if check.code not in (0, 1) or not (check.out + check.err).strip():
            raise ParityError(f"the record check gave no answer (exit {check.code})")
        pairs = [(home, "<home>")]
        normal = lambda text: state.normal(lib.normalise(text, pairs), context.sides[side])  # noqa: E731
        return [("message", normal(done.err)), ("records", normal("\n".join(stored) or "nothing recorded")),
                ("check afterwards", normal(f"{check.code} {check.out}{check.err}"))]

    run_cases(report, "hooks", [(f"{Path(lib.REVIEW_HOOK).name}, SubagentStop: {label}", case) for label, case in cases], answer)


# --- guard ------------------------------------------------------------------------------------------------------------

def guard_places(context, side):
    """A main clone, a worktree with the worker's record (made by the side's own tool), one without, a plain directory."""
    base = context.folder(side, "guard")
    repo = lib.init_repo(base / "repo")
    for name, text in (("src/a.txt", "one\n"), ("docs/b.txt", "two\n"),
                       (".gitignore", f"iosApp/TrailMetrics/Secrets.xcconfig\n{lib.LOCAL_SDK_FILE}\n")):
        (repo / name).parent.mkdir(parents=True, exist_ok=True)
        (repo / name).write_text(text, encoding="utf-8")
    add_settings(context.sides[side], repo)
    lib.commit_all(repo, "base")
    (repo / lib.LOCAL_SDK_FILE).write_text("", encoding="utf-8")
    worktrees = base / "wts"
    env = context.env(base / "home", **state_vars(WORKTREE_DIR=worktrees))
    made = lib.run(["bash", context.script(side, lib.WORKTREE_TOOL), "create", "impl", "--from", "main", "--allow", "src",
                    "--allow", "docs/new.txt", "--android"], env=env, cwd=repo)
    if made.code != 0:
        raise ParityError(f"the worktree tool of the {side} side made no worktree (exit {made.code}): {lib.short(made.err)}")
    os.symlink(base / "outside.txt", worktrees / "impl" / "src" / "link.txt")
    git(repo, "worktree", "add", "-q", "-b", "plain", base / "plain", "main")
    (base / "nongit").mkdir()
    return env, {"REPO": repo, "REPO2": base / "repo2", "WT": worktrees / "impl", "WTS": worktrees, "PLAIN": base / "plain",
                 "NONGIT": base / "nongit", "TMP": base, "SHA": git(repo, "rev-parse", "HEAD"), "EPIC": EPIC,
                 "REVIEWS": base / "reviews", "NL": "\n"}


def compare_guard(context, report):
    places = {side: guard_places(context, side) for side in context.sides}
    cases = []
    for line in lib.read_list(HERE / "tool-calls.txt"):
        parts = line.split("\t")
        if len(parts) != 3:
            raise ParityError(f"tool-calls.txt: not <cwd><TAB><tool><TAB><json>: {line}")
        cases.append((f"{parts[1]} from {parts[0]}: {lib.short(parts[2], 100)}", tuple(parts)))
    for command in recorded_commands(context):
        for cwd, text in (("{WT}", command), ("{REPO}", "cd {WT} && " + command)):
            cases.append((f"Bash from {cwd}: {lib.short(text, 100)}", (cwd, "Bash", json.dumps({"command": text}))))
    logs = iter(range(10 ** 9))

    def escape(value):
        return json.dumps(str(value))[1:-1]

    def answer(side, case):
        cwd, tool, tool_input = case
        env, where = places[side]
        log = where["TMP"] / "logs" / str(next(logs))
        env = dict(env, **state_vars(GUARD_LOG=log))
        data = {"tool_name": tool, "tool_input": json.loads(fill(tool_input, {k: escape(v) for k, v in where.items()})),
                "cwd": fill(cwd, where), "agent_id": "agent-1", "agent_type": lib.WORKER_AGENT}
        done = lib.run(["bash", context.script(side, lib.GUARD)], env=env, cwd=where["REPO"], stdin=json.dumps(data))
        logged = log.read_text(encoding="utf-8") if log.exists() else ""
        if not logged:
            raise ParityError(f"exit {done.code} and no line in the guard log: {lib.short(done.err)}")
        normal = lambda text: lib.normalise(text, [(where["TMP"], "<tmp>"), (where["SHA"], "<head>"), (context.sides[side], "<scripts>")])  # noqa: E731
        return hook_answer(done, normal) + [("log", normal(re.sub(r"^\S+\t", "", logged)))]

    run_cases(report, "guard", cases, answer)


# --- queue ------------------------------------------------------------------------------------------------------------

def compare_queue(context, report):
    files = [(path.stem, path) for path in sorted((HERE / "queue-files").glob("*.tsv"))]
    if not files:
        raise ParityError("no recorded queue file")
    files += [(f"given {Path(path).name}", Path(path)) for path in context.args.queue_file]
    files.append(("no queue file", None))
    cases = []
    for label, path in files:
        branches = ["feature/epic/outside", "refs/heads/chore/a"]
        if path is not None:
            try:
                text = path.read_text(encoding="utf-8")
            except OSError as error:
                raise ParityError(f"cannot read the queue file {path}: {error}")
            rows = [line.split("\t") for line in text.splitlines() if line and not line.startswith("#")]
            branches += [row[2] for row in rows if len(row) == 7]
        else:
            text = None
        for args in [["next"], ["show"]] + [["may-push", branch] for branch in dict.fromkeys(branches)]:
            cases.append((f"{label}: {' '.join(args)}", (text, args)))
    numbers = iter(range(10 ** 9))

    def answer(side, case):
        text, args = case
        home = context.folder(side, f"queue-{next(numbers)}")
        env = context.env(home)
        if text is not None:
            Path(env["QUEUE_FILE"]).parent.mkdir(parents=True, exist_ok=True)
            Path(env["QUEUE_FILE"]).write_text(text, encoding="utf-8")
        done = lib.run(["bash", context.script(side, lib.QUEUE), *args], env=env, cwd=context.sides[side])
        if done.code not in (0, 1, 2) or not (done.out + done.err).strip():
            raise ParityError(f"exit {done.code}, no answer")
        if text is not None and Path(env["QUEUE_FILE"]).read_text(encoding="utf-8") != text:
            raise ParityError("a reading command changed the queue file")
        normal = lambda out: lib.normalise(out, [(home, "<home>"), (context.sides[side], "<scripts>")])  # noqa: E731
        return [("exit", str(done.code)), ("answer", normal(done.out)), ("message", normal(done.err))]

    run_cases(report, "queue", cases, answer)


# --- main -------------------------------------------------------------------------------------------------------------

def parse(argv):
    parser = argparse.ArgumentParser(prog="scripts/checks/parity/compare.sh", allow_abbrev=False)
    parser.add_argument("start")
    parser.add_argument("--area", action="append", choices=AREAS, default=[])
    parser.add_argument("--tree", default=None)
    parser.add_argument("--queue-file", action="append", default=[])
    parser.add_argument("--commands", action="append", default=[])
    parser.add_argument("--expect-added-step", action="append", default=[])
    parser.add_argument("--root", default=None)
    parser.add_argument("--quick", action="store_true")
    return parser.parse_args(argv)


def compare(args):
    root = Path(args.root).resolve() if args.root else lib.repo_root(__file__)
    tree = Path(args.tree).resolve() if args.tree else root
    areas = args.area or AREAS
    report = Report()
    started = time.time()
    try:
        if not tree.is_dir():
            raise ParityError(f"--tree {tree} is no directory")
        if args.expect_added_step and "gate" not in areas:
            raise ParityError("--expect-added-step needs the area gate")
        start = lib.resolve_commit(root, args.start)
        with lib.Scratch() as work:
            context = Context(work, root, start, tree, args)
            context.build_sides()
            for area in AREAS:
                if area not in areas:
                    continue
                begun, before, known = time.time(), report.cases, len(report.differences)
                globals()[f"compare_{area}"](context, report)
                if report.cases == before:
                    report.error(area, "all", "0 cases")
                print(f"{area}: {report.cases - before} cases, {len(report.differences) - known} differences, "
                      f"{time.time() - begun:.0f}s", file=sys.stderr, flush=True)
    except (ParityError, OSError, ValueError) as error:
        report.error("harness", "all", str(error))
    for line in report.notes + sorted(report.differences) + sorted(report.errors):
        print(line)
    print(f"time: {time.time() - started:.0f}s", file=sys.stderr)
    if report.errors:
        print(f"PARITY not compared, {len(report.errors)} errors, {len(report.differences)} differences ({report.cases} cases)")
        return 2
    print(f"PARITY {len(report.differences)} differences ({report.cases} cases)")
    return 1 if report.differences else 0


if __name__ == "__main__":
    if sys.argv[1:] == ["--self-test"]:
        import compare_self_test
        sys.exit(compare_self_test.main())
    sys.exit(compare(parse(sys.argv[1:])))
