"""What the tools of scripts/checks/parity/ share: the names they depend on, a scratch environment, scratch repositories.

Not a program: compare.py, start_gate.py, start_hooks.py and rule_ledger.py import it. Standard library only (the stock
python3 of macOS and ubuntu-latest).

The names below are the one place that a rename of a script, a skill or a state variable has to touch. A state variable is
set under each of its prefixes (STATE_PREFIXES), so a tree before and a tree after such a rename are both redirected.
"""

import os
import re
import shutil
import subprocess
import tempfile
import time
from pathlib import Path

# --- names ------------------------------------------------------------------------------------------------------------

GATE = "scripts/pre-push-check.sh"
CLASSIFIER = "scripts/classify-changes.sh"
HEAVY_RUN = "scripts/heavy-run.sh"
PUSH_HOOK = "scripts/claude-hooks/block-git-push.sh"
REVIEW_HOOK = "scripts/claude-hooks/require-local-review.sh"
BRANCH_HOOK = "scripts/claude-hooks/block-branch-create-while-merged-branches.sh"
GUARD = "scripts/subagent/guard.sh"
WORKTREE_TOOL = "scripts/subagent/worktree.sh"
REVIEW_RECORDS = "scripts/local-review-gate.sh"
QUEUE = "scripts/queue/queue.sh"
RULE_CHANGES = "scripts/check-skill-rule-changes.py"
PUSH_CORPUS = "scripts/claude-hooks/push-commands-fixtures/corpus"
SETTINGS_DIR = "config/workflow"          # the project's settings, once they exist: part of every scratch repository
REVIEWER_AGENT = "pr-reviewer"
WORKER_AGENT = "implementer"
LOCAL_SDK_FILE = "local.properties"       # git-ignored; Android lint and detekt need its SDK path
STATE_PREFIXES = ("TM_", "WF_")

MARKER = ".pre-push-check-passed"
PASSED_HEADS = ".gate-passed-heads"
STATIC_PASSED = ".static-passed"
GATE_RUNNING = ".gate-running"
VERDICT = ".review-verdict"

FIXED_DATE = "2026-01-01T00:00:00+00:00"
FIXED_TIME = 1767225600


class ParityError(Exception):
    """The comparison could not be made. Always exit 2, never an equality."""


# --- environment and processes ----------------------------------------------------------------------------------------

def state_vars(**values):
    """{name under every prefix: value}; LOCK_DIR="x" gives TM_LOCK_DIR and WF_LOCK_DIR."""
    return {prefix + name: str(value) for name, value in values.items() for prefix in STATE_PREFIXES}


FAKE_FAILING = ("curl", "wget", "ssh", "scp", "rsync", "xcodebuild", "xcrun", "adb", "emulator", "claude")

FAKE_GH = """#!/bin/bash
# The harness's gh: `pr list --head <branch>` answers from a file named after the branch; nothing leaves the machine.
if [ -n "${PARITY_GH_FAIL:-}" ]; then echo "fake gh: simulated failure" >&2; exit 1; fi
head=""
while [ $# -gt 0 ]; do
    if [ "$1" = "--head" ]; then head="$2"; fi
    shift
done
f="${PARITY_GH_DIR:-/nonexistent}/${head//\\//_}"
if [ -f "$f" ]; then cat "$f"; else echo '[]'; fi
"""


def write_executable(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")
    path.chmod(0o755)


def make_fakes(work):
    """A directory that goes first on PATH: a fake gh, a swiftlint that is found, network and device tools that fail."""
    fakes = work / "fakes"
    write_executable(fakes / "gh", FAKE_GH)
    write_executable(fakes / "swiftlint", "#!/bin/bash\necho 'fake swiftlint'\n")
    for name in FAKE_FAILING:
        write_executable(fakes / name, f"#!/bin/bash\necho 'parity: {name} is not available in the harness' >&2\nexit 97\n")
    return fakes


def scratch_env(work, home, **extra):
    """An environment built from nothing but PATH and the locale: no state variable of the caller reaches a copy."""
    home = Path(home)
    tmp = home / "tmp"
    tmp.mkdir(parents=True, exist_ok=True)
    env = {
        "PATH": f"{work / 'fakes'}:{os.environ.get('PATH', '/usr/bin:/bin')}",
        "HOME": str(home), "TMPDIR": str(tmp), "TERM": "dumb", "LANG": os.environ.get("LANG", "en_US.UTF-8"),
        "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_TERMINAL_PROMPT": "0",
        "GIT_ALLOW_PROTOCOL": "file", "PYTHONDONTWRITEBYTECODE": "1",
        "QUEUE_FILE": str(home / "state" / "queue" / "queue.tsv"),
        "LOCAL_REVIEWS_DIR": str(home / "state" / "reviews"),
    }
    env.update(state_vars(LOCK_DIR=home / "state" / "locks", GATE_LOG_DIR=home / "state" / "gate-logs",
                          GUARD_LOG=home / "state" / "guard.log"))
    env.update({key: str(value) for key, value in extra.items()})
    return env


class Answer:
    """What one run answered: exit code, stdout, stderr."""

    def __init__(self, code, out, err):
        self.code, self.out, self.err = code, out, err


def run(args, env=None, cwd=None, stdin=None, timeout=600):
    try:
        done = subprocess.run([str(a) for a in args], env=env, cwd=None if cwd is None else str(cwd), timeout=timeout,
                              input=None if stdin is None else stdin.encode("utf-8"),
                              stdin=subprocess.DEVNULL if stdin is None else None, capture_output=True)
    except subprocess.TimeoutExpired:
        return Answer(124, "", f"no answer within {timeout} s")
    except OSError as error:
        return Answer(127, "", f"cannot run {args[0]}: {error}")
    return Answer(done.returncode, done.stdout.decode("utf-8", "replace"), done.stderr.decode("utf-8", "replace"))


# --- git --------------------------------------------------------------------------------------------------------------

GIT_ENV = dict(GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL="/dev/null", GIT_OPTIONAL_LOCKS="0", GIT_TERMINAL_PROMPT="0",
               GIT_AUTHOR_NAME="parity", GIT_AUTHOR_EMAIL="parity@example.invalid", GIT_AUTHOR_DATE=FIXED_DATE,
               GIT_COMMITTER_NAME="parity", GIT_COMMITTER_EMAIL="parity@example.invalid", GIT_COMMITTER_DATE=FIXED_DATE)


def git_env():
    """The caller's environment without its GIT_* variables (a hook's GIT_DIR would redirect every call)."""
    env = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
    env.update(GIT_ENV)
    return env


def git_bytes(repo, *args, stdin=None):
    done = subprocess.run(["git", "-C", str(repo)] + [str(a) for a in args], env=git_env(), input=stdin,
                          stdin=subprocess.DEVNULL if stdin is None else None, capture_output=True)
    if done.returncode != 0:
        first = done.stderr.decode("utf-8", "replace").strip().splitlines()
        raise ParityError(f"git {args[0]} failed in {repo}: {first[0] if first else 'no message'}")
    return done.stdout


def git(repo, *args):
    return git_bytes(repo, *args).decode("utf-8", "surrogateescape").strip()


def git_ok(repo, *args):
    return subprocess.run(["git", "-C", str(repo)] + [str(a) for a in args], env=git_env(), stdin=subprocess.DEVNULL,
                          capture_output=True).returncode == 0


def resolve_commit(repo, ref):
    if not ref or ref.startswith("-") or not git_ok(repo, "rev-parse", "--verify", "--quiet", f"{ref}^{{commit}}"):
        raise ParityError(f"'{ref}' is not a commit of {repo}")
    return git(repo, "rev-parse", f"{ref}^{{commit}}")


def repo_root(script_file):
    """The checkout a tool of this folder lies in (scripts/checks/parity/<tool>)."""
    return Path(script_file).resolve().parents[3]


def borrow_objects(source, repo):
    """`repo` reads the objects of `source` (never writes them): git's alternates file."""
    objects = git(source, "rev-parse", "--path-format=absolute", "--git-path", "objects")
    info = Path(repo) / ".git" / "objects" / "info"
    info.mkdir(parents=True, exist_ok=True)
    (info / "alternates").write_text(objects + "\n", encoding="utf-8")


def init_repo(path, branch="main"):
    path = Path(path)
    path.mkdir(parents=True, exist_ok=True)
    git(path, "init", "-q")
    git(path, "symbolic-ref", "HEAD", f"refs/heads/{branch}")
    for key, value in (("user.name", "parity"), ("user.email", "parity@example.invalid"), ("commit.gpgsign", "false"),
                       ("gc.auto", "0"), ("maintenance.auto", "false"), ("core.hooksPath", "/dev/null")):
        git(path, "config", key, value)
    return path


def commit_all(repo, message):
    git(repo, "add", "-A", "-f")
    git(repo, "commit", "-q", "--allow-empty", "-m", message)
    return git(repo, "rev-parse", "HEAD")


SKIPPED_DIRS = {".git", "build", ".gradle", ".kotlin", "__pycache__", "node_modules"}


def working_files(tree):
    """The files of a working tree: what git would commit (tracked and untracked, not ignored), or, for a directory that
    is no checkout, every file outside the build folders."""
    tree = Path(tree)
    if git_ok(tree, "rev-parse", "--git-dir") and \
            Path(git(tree, "rev-parse", "--show-toplevel")).resolve() == tree.resolve():
        names = git_bytes(tree, "ls-files", "-co", "--exclude-standard", "-z").split(b"\0")
        return [n for n in sorted({os.fsdecode(name) for name in names if name}) if os.path.lexists(tree / n)]
    found = []
    for base, dirs, files in os.walk(tree):
        dirs[:] = sorted(d for d in dirs if d not in SKIPPED_DIRS)
        found += [os.path.relpath(os.path.join(base, name), tree) for name in files]
    return sorted(found)


def copy_files(source, target, names):
    for name in names:
        src, dst = Path(source) / name, Path(target) / name
        dst.parent.mkdir(parents=True, exist_ok=True)
        if src.is_symlink():
            os.symlink(os.readlink(src), dst)
        elif src.is_file():
            shutil.copy2(src, dst)


def side_from_commit(source, commit, target):
    """A repository whose one commit has exactly the files of `commit`."""
    init_repo(target)
    borrow_objects(source, target)
    git(target, "checkout", "-q", commit, "--", ".")
    commit_all(target, "side")
    return Path(target)


def side_from_tree(tree, target):
    """The same for the files of a working tree, uncommitted changes included."""
    init_repo(target)
    copy_files(tree, target, working_files(tree))
    commit_all(target, "side")
    return Path(target)


def clone_side(side, target):
    """A clone of a side with its own git directory; `origin` leads nowhere, refs/remotes/origin/main is the side."""
    git(Path(side).parent, "clone", "-q", "--shared", side, target)
    target = Path(target)
    for key, value in (("user.name", "parity"), ("user.email", "parity@example.invalid"), ("commit.gpgsign", "false"),
                       ("gc.auto", "0"), ("maintenance.auto", "false"), ("core.hooksPath", "/dev/null"),
                       ("remote.origin.url", str(target / ".git" / "no-remote"))):
        git(target, "config", key, value)
    return target


def change_files(repo, paths):
    """Changes every path: a line more at the end of a file that exists, else a new file."""
    for name in paths:
        path = Path(repo) / name
        path.parent.mkdir(parents=True, exist_ok=True)
        with open(path, "a", encoding="utf-8") as handle:
            handle.write("# parity probe\n")


# --- text -------------------------------------------------------------------------------------------------------------

TIMES = [
    (re.compile(r"\b\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:Z|[+-]\d\d:?\d\d)?"), "<time>"),
    (re.compile(r"\b\d{8}-\d{6}-\d+\b"), "<run>"),
    (re.compile(r"\btmp\.[A-Za-z0-9]{6,}\b"), "<tmp>"),
]
SHA = re.compile(r"\b[0-9a-f]{40}\b")


def normalise(text, replacements=()):
    """Replaces what differs between two runs of the same script: the given (value, name) pairs, longest value first,
    then times, run directories and any other full SHA. A named SHA is replaced in its 12 and 7 character forms too."""
    pairs = []
    for value, name in replacements:
        value = str(value)
        if not value:
            continue
        pairs.append((value, name))
        if SHA.fullmatch(value):
            pairs += [(value[:12], name), (value[:7], name)]
    for value, name in sorted(set(pairs), key=lambda pair: (-len(pair[0]), pair)):
        text = text.replace(value, name)
    for pattern, name in TIMES:
        text = pattern.sub(name, text)
    return SHA.sub("<sha>", text)


def short(text, limit=160):
    text = text.replace("\n", "\\n")
    return text if len(text) <= limit else text[:limit - 3] + "..."


def first_difference(start, tree):
    """The first line in which two texts differ, as "start '<a>' tree '<b>'"."""
    left, right = start.split("\n"), tree.split("\n")
    for index in range(max(len(left), len(right))):
        a = left[index] if index < len(left) else "(nothing)"
        b = right[index] if index < len(right) else "(nothing)"
        if a != b:
            same = len(os.path.commonprefix([a, b]))
            if same > 60:   # long and alike at the start: show the place where they part
                a, b = "..." + a[same - 40:], "..." + b[same - 40:]
            return f"start '{short(a)}' tree '{short(b)}'"
    return "equal"


def read_list(path):
    """The entries of a list file: one per line, `#` comments and empty lines ignored."""
    try:
        lines = Path(path).read_text(encoding="utf-8").splitlines()
    except (OSError, UnicodeDecodeError) as error:
        raise ParityError(f"cannot read {path}: {error}")
    return [line for line in lines if line.strip() and not line.startswith("#")]


# --- scratch directory ------------------------------------------------------------------------------------------------

class Scratch:
    """A temporary directory with its real path, removed at the end whatever happened."""

    def __enter__(self):
        self.path = Path(tempfile.mkdtemp(prefix="parity-")).resolve()
        return self.path

    def __exit__(self, *_):
        for attempt in range(5):
            shutil.rmtree(self.path, ignore_errors=True)
            if not self.path.exists():
                return
            time.sleep(0.2)
        print(f"parity: could not remove {self.path}", flush=True)


# --- which version answered -------------------------------------------------------------------------------------------

class Witness:
    """Evidence of which file bash really ran. Every non-interactive bash reads the file BASH_ENV names before its script,
    so each start of a watched script, a restart through `exec` included, appends its pid, the path it was started by and
    the hash of that file's content. A script cannot give another version's hash."""

    def __init__(self, folder, names):
        self.log = Path(folder) / "witness.log"
        self.file = Path(folder) / "witness.sh"
        self.log.write_text("", encoding="utf-8")
        cases = "|".join(f"*/{name}|{name}" for name in names)
        self.file.write_text(
            f'case "$0" in {cases})\n'
            f'    printf \'%s\\t%s\\t%s\\n\' "$$" "$(git hash-object --no-filters -- "$0" 2>/dev/null)" "$0" '
            f">>'{self.log}' ;;\nesac\n", encoding="utf-8")

    def env(self):
        return {"BASH_ENV": str(self.file)}

    def starts(self, pid=None):
        """[(pid, hash, path)], in order."""
        rows = [line.split("\t") for line in self.log.read_text(encoding="utf-8").splitlines()]
        return [tuple(row) for row in rows if len(row) == 3 and (pid is None or row[0] == str(pid))]


def content_hash(path):
    return git(Path(path).parent, "hash-object", "--no-filters", "--", Path(path).name)
