"""The start commit's gate judges the current commit. Run through scripts/checks/parity/start-gate.sh (usage, exit codes).

Where the start gate lies decides what it does: it takes its own folder's parent as the repository. So the files of the
start commit's `scripts/` lie directly in `.reference/` of a scratch clone, and the repository it judges is the clone, with
the checks of the current commit; the steps, their order and their commands are those of the start commit.
"""

import argparse
import os
import re
import subprocess
import sys
import tarfile
import io
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import parity_lib as lib  # noqa: E402
from parity_lib import ParityError, git  # noqa: E402

REFERENCE = ".reference"
CLASSIFIER_MODES = [[], ["--test-scope"], ["--ui-scope"], ["--ui-select"]]
RESULT = re.compile(r"^STATIC_EXIT (\d+) HEAD ([0-9a-f]{40})$")


def extract(root, commit, folder, target, strip):
    """Writes the files of `folder` at `commit` below `target`, without the leading `folder/` when `strip`."""
    raw = lib.git_bytes(root, "archive", "--format=tar", commit, "--", folder)
    with tarfile.open(fileobj=io.BytesIO(raw)) as archive:
        for member in archive.getmembers():
            name = member.name[len(folder) + 1:] if strip else member.name
            path = Path(target) / name
            if not name or member.isdir():
                continue
            path.parent.mkdir(parents=True, exist_ok=True)
            if member.issym():
                os.symlink(member.linkname, path)
            elif member.isfile():
                path.write_bytes(archive.extractfile(member).read())
                path.chmod(0o755 if member.mode & 0o100 else 0o644)


def scratch_clone(root, start, work):
    """The current commit on a branch of the same name, with the refs the gate looks for; returns (clone, head)."""
    clone = lib.init_repo(work / "clone")
    lib.borrow_objects(root, clone)
    head = git(root, "rev-parse", "HEAD")
    if not lib.git_ok(root, "rev-parse", "--verify", "--quiet", "refs/remotes/origin/main^{commit}"):
        raise ParityError("this clone has no refs/remotes/origin/main: the gate would have no base")
    refs = ["refs/remotes/origin/main"] + git(root, "for-each-ref", "--format=%(refname)", "refs/heads/feature/epic/").split()
    for ref in refs:
        git(clone, "update-ref", ref, git(root, "rev-parse", f"{ref}^{{commit}}"))
    if lib.git_ok(root, "symbolic-ref", "--quiet", "HEAD"):
        branch = git(root, "symbolic-ref", "HEAD")
        git(clone, "update-ref", branch, head)
        git(clone, "symbolic-ref", "HEAD", branch)
        git(clone, "reset", "-q", "--hard")
    else:
        git(clone, "checkout", "-q", "--detach", head)
    extract(root, start, "scripts", clone / REFERENCE, strip=True)
    exclude = clone / ".git" / "info" / "exclude"
    exclude.parent.mkdir(parents=True, exist_ok=True)
    with open(exclude, "a", encoding="utf-8") as handle:
        handle.write(f"/{REFERENCE}/\n")
    if git(clone, "status", "--porcelain", "--untracked-files=all"):
        raise ParityError(f"the scratch clone is not clean with {REFERENCE}/ in it")
    sdk = root / lib.LOCAL_SDK_FILE
    if os.path.lexists(sdk) and not (os.environ.get("ANDROID_HOME") or os.environ.get("ANDROID_SDK_ROOT")):
        os.symlink(sdk.resolve(), clone / lib.LOCAL_SDK_FILE)
        print(f"linked {lib.LOCAL_SDK_FILE}, not read: Android lint and detekt find the SDK through it")
    return clone, head


def bases(clone):
    """The bases the gate classifies from: the merge-base with origin/main and, for an epic subtask, the integration tip."""
    found = [("merge-base with origin/main", git(clone, "merge-base", "HEAD", "refs/remotes/origin/main"))]
    if lib.git_ok(clone, "symbolic-ref", "--quiet", "HEAD"):
        rest = git(clone, "symbolic-ref", "--short", "HEAD").partition("/")[2]
        for ref in git(clone, "for-each-ref", "--format=%(refname)", "refs/heads/feature/epic/").split():
            slug = ref[len("refs/heads/feature/epic/"):]
            if rest.startswith(slug + "-") and lib.git_ok(clone, "merge-base", "--is-ancestor", ref, "HEAD"):
                found.append((f"tip of feature/epic/{slug}", git(clone, "rev-parse", ref)))
    return found


def same_classification(clone, env):
    """Both classifiers for the same diff, in every mode the gate uses; prints both answers, False when one differs."""
    same = True
    for label, base in bases(clone):
        for mode in CLASSIFIER_MODES:
            answers = []
            for script in (f"{REFERENCE}/{Path(lib.CLASSIFIER).name}", lib.CLASSIFIER):
                done = lib.run(["bash", script, *mode, "--base", base], env=env, cwd=clone)
                if done.code != 0 or not done.out.strip():
                    raise ParityError(f"{script} {' '.join(mode)} gave no answer (exit {done.code}): {lib.short(done.err)}")
                answers.append(done.out)
            equal = answers[0] == answers[1]
            same = same and equal
            print(f"classifier {' '.join(mode) or 'default'}, {label}: start '{answers[0].splitlines()[0]}' "
                  f"current '{answers[1].splitlines()[0]}'" + ("" if equal else f"  DIFFERENT: {lib.first_difference(*answers)}"))
    return same


def run_start_gate(root, clone, env):
    """Runs the start gate under the lock, its output passed on; returns the last line."""
    last = ""
    process = subprocess.Popen([str(root / lib.HEAVY_RUN), str(clone / REFERENCE / Path(lib.GATE).name), "--static"],
                               cwd=str(clone), env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    for raw in process.stdout:
        line = raw.decode("utf-8", "replace").rstrip("\n")
        print(f"  | {line}", flush=True)
        last = line or last
    process.wait()
    return last, process.returncode


def prove_version(root, start, logs, witness, head, last):
    """The exit code of the run, or an error when it was not the start commit's gate that gave it. The evidence: the run's
    log folder is named after the process that made it and holds the same result line, and the last script that this
    process started as (an exec keeps the pid) has the content of the start commit's gate."""
    result = RESULT.match(last)
    if not result or result.group(2) != head:
        raise ParityError(f"the gate's last line is no STATIC_EXIT for {head}: {lib.short(last)}")
    runs = [p.parent for p in logs.glob("*/static-exit.log")]
    if len(runs) != 1 or not re.search(r"-\d+$", runs[0].name):
        raise ParityError(f"{len(runs)} log folders with a static result, expected one: which gate answered is unknown")
    if runs[0].joinpath("static-exit.log").read_text(encoding="utf-8").splitlines()[-1:] != [last]:
        raise ParityError("the log folder's result is not the printed one")
    pid = runs[0].name.rpartition("-")[2]
    starts = witness.starts(pid)
    want = git(root, "rev-parse", f"{start}:{lib.GATE}")
    if not starts:
        raise ParityError(f"nothing is known about the process {pid} that answered")
    for _, content, path in starts:
        print(f"process {pid} ran {path} with the content {content[:12]}")
    if starts[-1][1] != want:
        raise ParityError(f"another version answered: the content {starts[-1][1][:12]} of {starts[-1][2]}, "
                          f"not {want[:12]}, the gate of {start[:12]}")
    print(f"the gate of {start[:12]} answered (content {want[:12]})")
    return int(result.group(1))


def main(argv):
    parser = argparse.ArgumentParser(prog="scripts/checks/parity/start-gate.sh", allow_abbrev=False)
    parser.add_argument("start")
    parser.add_argument("--root", default=None)
    args = parser.parse_args(argv)
    root = Path(args.root).resolve() if args.root else lib.repo_root(__file__)
    start = head = "unknown"
    code = 2
    try:
        start = lib.resolve_commit(root, args.start)
        if git(root, "status", "--porcelain"):
            print("note: this checkout has uncommitted changes; the start gate judges HEAD, not them")
        with lib.Scratch() as work:
            clone, head = scratch_clone(root, start, work)
            logs = work / "logs"
            logs.mkdir()
            witness = lib.Witness(work, [Path(lib.GATE).name])
            env = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
            env.update(lib.state_vars(GATE_LOG_DIR=logs), PYTHONDONTWRITEBYTECODE="1")
            same = same_classification(clone, env)
            env.update(witness.env())
            last, _ = run_start_gate(root, clone, env)
            answer = prove_version(root, start, logs, witness, head, last)
            if not same:
                print("the two classifiers do not give the same answer")
            code = 0 if answer == 0 and same else 1
    except (ParityError, OSError, tarfile.TarError) as error:
        print(f"ERROR {error}")
        code = 2
    print(f"START_GATE {code} START {start} HEAD {head}")
    return code


# --- self-test --------------------------------------------------------------------------------------------------------

FAKE_GATE = r"""#!/usr/bin/env bash
# @VERSION@ gate of the self-test
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 9
if [ -z "${SELF_TEST_HELD:-}" ]; then exec "$ROOT/scripts/heavy-run.sh" "$ROOT/scripts/pre-push-check.sh" "$@"; fi
head="$(git rev-parse HEAD)"
dir="$TM_GATE_LOG_DIR/20260101-000000-$$"
mkdir -p "$dir"
echo "@VERSION@ gate on $(git symbolic-ref --short HEAD), status [$(git status --porcelain)], epic $(git rev-parse --verify --quiet refs/heads/feature/epic/demo | cut -c1-7), main $(git rev-parse --verify --quiet refs/remotes/origin/main | cut -c1-7)"
echo "STATIC_EXIT @CODE@ HEAD $head" | tee "$dir/static-exit.log"
exit @CODE@
"""
# The lock says that it is held, unless FORGETS names a file that is not there yet: then the first call does not.
FAKE_LOCK = """#!/usr/bin/env bash
if [ -n "${FORGETS:-}" ] && [ ! -e "$FORGETS" ]; then : >"$FORGETS"; exec "$@"; fi
export SELF_TEST_HELD=1
exec "$@"
"""
FAKE_CLASSIFIER = "#!/usr/bin/env bash\necho '@ANSWER@'\n"


def self_test():
    import contextlib
    failed = []

    def check(name, ok, detail=""):
        print(f"{'ok  ' if ok else '!! FAIL'} {name}")
        if not ok:
            failed.append(name)
            print("".join(f"!!      {line}\n" for line in detail.splitlines()[-12:]), end="")

    with lib.Scratch() as work:
        def project(name, start_code=0, new_answer="full"):
            """A repository whose start commit has the old gate and whose HEAD, an epic subtask, has a newer one."""
            repo = lib.init_repo(work / name)

            def write(version, code, answer):
                lib.write_executable(repo / lib.GATE, FAKE_GATE.replace("@VERSION@", version).replace("@CODE@", str(code)))
                lib.write_executable(repo / lib.HEAVY_RUN, FAKE_LOCK)
                lib.write_executable(repo / lib.CLASSIFIER, FAKE_CLASSIFIER.replace("@ANSWER@", answer))
                return lib.commit_all(repo, version)
            start = write("old", start_code, "full")
            git(repo, "update-ref", "refs/remotes/origin/main", start)
            git(repo, "branch", "feature/epic/demo")
            git(repo, "checkout", "-q", "-b", "chore/demo-s1")
            write("newer", 0, new_answer)
            return repo, start

        def run(repo, start, **env):
            out = io.StringIO()
            saved = dict(os.environ)
            os.environ.update(env)
            os.environ.pop("SELF_TEST_HELD", None)
            try:
                with contextlib.redirect_stdout(out):
                    code = main([start, "--root", str(repo)])
            finally:
                os.environ.clear()
                os.environ.update(saved)
            return code, out.getvalue()

        repo, start = project("good")
        before = git(repo, "status", "--porcelain")
        code, out = run(repo, start)
        head = git(repo, "rev-parse", "HEAD")
        check("the start gate answers for the current commit", code == 0 and out.splitlines()[-1] == f"START_GATE 0 START {start} HEAD {head}", out)
        check("it runs on the branch, in a clean tree, with the epic branch and origin/main",
              f"old gate on chore/demo-s1, status [], epic {start[:7]}, main {start[:7]}" in out, out)
        check("both classifiers are asked from both bases", out.count("classifier --ui-select, ") == 2, out)
        check("the checkout is left as it was", before == git(repo, "status", "--porcelain") and not (repo / REFERENCE).exists())
        code, out = run(repo, start, FORGETS=str(work / "forgot"))
        check("a planted newer version that answers is found", code == 2 and "another version answered" in out and "newer gate on" in out, out)
        repo, start = project("red", start_code=1)
        code, out = run(repo, start)
        check("a red start gate is exit 1 although the newer one is green", code == 1 and "the gate of" in out, out)
        repo, start = project("classifier", new_answer="light")
        code, out = run(repo, start)
        check("two classifier answers are exit 1", code == 1 and "start 'full' current 'light'" in out, out)
        code, out = run(repo, "no-such-commit")
        check("an unknown start commit is exit 2", code == 2 and out.splitlines()[-1].startswith("START_GATE 2 "), out)
    print(f"start-gate self-test: {'all passed' if not failed else f'{len(failed)} FAILED'}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(self_test() if sys.argv[1:] == ["--self-test"] else main(sys.argv[1:]))
