#!/usr/bin/env python3
"""Checks the project's settings in config/workflow/ and lists what became weaker since a base commit.

Run through scripts/check-workflow-config.sh (the entry point; its header has the options and exit codes). Standard
library only, so it runs on the stock python3 of macOS and ubuntu-latest.

The settings files, by name (FILES below). Any other file in config/workflow/ is a problem: nothing would check it.

  project.json        required. Read by scripts/lib/project-config.sh only, which also holds its form. --validate adds that it
                      fits the repository: each platform's build job is a job name in .github/workflows/ci.yml, each limit key
                      has a number in config/ui-test-limits.properties, each suite's command starts with an executable file of
                      the repository, and each open skill folder exists.
  scope.json          the classifier's rules. Nothing is said about it while neither the tree nor the base has it.
  gate-steps.sh       the project's gate steps. The same.
  neutral-files.txt   the list of the method's files, one per line, `#` for a comment. The same.
  plan-checks.json    the plan checks of scripts/epic/start-check.py: `path_rules` (id, reaches, requires, why) and
                      `owner_names`; any other key or shape is a problem. The same.

A file that the base has must still be there: when it is gone, --base prints a WEAKER line and exits 1.

What --base calls weaker:

  project.json        another owner_login, bot_login, reviewer_agent or worker_agent; a required check, platform, UI suite or
                      secret file that is gone; another build job of a platform; another command of a suite; a shared
                      daemon or an open skill folder that was added; a classifier check or a kept process that is gone;
                      a pattern not yet tracked, a worktree leftover folder or a self-test group that was added
                      (SHORTER_IS_WEAKER, LONGER_IS_WEAKER_PROJECT). Not: order and layout, additions to the other lists, a
                      label, a limit key, a log suffix, a worktree flag, the name, the two folders. A key that is gone is
                      no weakening but invalid settings: every key is required.
  scope.json          by the name of the list an entry is in, at any depth (LONGER_IS_WEAKER, LONGER_IS_STRICTER): an entry
                      added to `allowlist`; an entry gone from `heavy_scripts`, `gate_only_heavy_scripts` or `heavy_files` (a
                      gate-only script that moves to heavy_scripts is stricter). For every other rule this check cannot know
                      which answer is the stricter one, so each change of it is listed, another order of rules that are
                      objects too. The texts `reason`, `why` and `comment` do not count. Entries may be strings or objects.
  gate-steps.sh       a function that is gone; a step that is gone or is called at fewer places. A step is a call of one of
                      STEP_CALLS with the step's name in quotes. Not: another command of a step that stays.
  neutral-files.txt   a line that is gone.
  plan-checks.json    a path rule that is gone, a folder gone from its `reaches`, another `requires`, an owner name added.

A new kind of file or rule joins in FILES: a function that returns the problems of its form, and one that yields
`(what, old, new)` for each weakening between two valid versions.
"""

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from collections import Counter
from pathlib import Path

USAGE = "usage: check-workflow-config.sh [--root <dir>] (--validate | --base <ref>) | --self-test"
SCRIPTS = Path(__file__).resolve().parent
READER = SCRIPTS / "lib" / "project-config.sh"
FOLDER = "config/workflow"
CI_FILE = ".github/workflows/ci.yml"
LIMITS_FILE = "config/ui-test-limits.properties"
NONE = "(none)"


class Invalid(Exception):
    """A settings file that cannot be used; the reason is one line."""


class CannotCompare(Exception):
    """The question cannot be answered: exit 2."""


def run(args):
    return subprocess.run([str(a) for a in args], capture_output=True)


def git(root, *args):
    result = run(["git", "-C", root, "--literal-pathspecs", *args])
    if result.returncode != 0:
        message = result.stderr.decode("utf-8", "replace").strip().splitlines()
        raise CannotCompare(f"git {args[0]} failed: {message[0] if message else 'no message'}")
    return result.stdout


def names(data):
    return [raw.decode("utf-8", "surrogateescape") for raw in data.split(b"\0") if raw]


def decoded(path):
    try:
        return path.read_bytes().decode("utf-8")
    except UnicodeDecodeError:
        raise Invalid("is not UTF-8")
    except OSError as error:
        raise Invalid(f"cannot be read: {error.strerror}")


# --- project.json -----------------------------------------------------------------------------------------------------

def read_project(path):
    """({name: string}, {list name: [fields, ...]}) from the reader's --dump."""
    result = run(["bash", READER, "--file", path, "--dump"])
    if result.returncode != 0:
        reason = result.stderr.decode("utf-8", "replace").strip() or f"the reader exited {result.returncode}"
        raise Invalid(re.sub(r"^project-config: (config/workflow/project\.json: )?", "", reason))
    strings, lists = {}, {}
    lines = result.stdout.decode("utf-8").split("\n")
    if lines[0] != "BEGIN" or lines[-2:] != ["END", ""]:
        raise Invalid("the reader gave no complete answer")
    for line in lines[1:-2]:
        kind, key, *fields = line.split("\t")
        if kind == "S":
            strings[key] = fields[0]
        elif kind == "N":
            lists[key] = []
        else:
            lists[key].append(tuple(fields))
    return strings, lists


def job_names(text):
    """The names of a workflow file's jobs, in the layout `jobs:`, a job at two spaces, its `name:` at four."""
    found, in_jobs = [], False
    for line in text.splitlines():
        if re.match(r"[^\s#]", line):
            in_jobs = re.fullmatch(r"jobs:\s*(#.*)?", line) is not None
        match = re.fullmatch(r"""    name:\s+(?:"([^"]*)"|'([^']*)'|(.*?))\s*(?:\s#.*)?""", line) if in_jobs else None
        if match:
            found.append(next(group for group in match.groups() if group is not None))
    return found


def optional_text(path):
    return path.read_text(encoding="utf-8", errors="replace") if path.is_file() else ""


def project_form(path):
    read_project(path)
    return []


def project_fit(root, path):
    """The problems of a valid project.json in this repository."""
    _, lists = read_project(path)
    problems = []
    jobs = job_names(optional_text(root / CI_FILE))
    limits = re.findall(r"(?m)^([A-Z][A-Z0-9_]*)=[0-9]+$", optional_text(root / LIMITS_FILE))
    for platform, _, job in lists["platforms"]:
        if job not in jobs:
            problems.append(f"platform {platform}: '{job}' is not the name of a job in {CI_FILE}")
    for platform, label, limit, _, *command in lists["ui_suites"]:
        if limit not in limits:
            problems.append(f"platform {platform}, suite '{label}': no whole number {limit} in {LIMITS_FILE}")
        script = root / command[0]
        if not script.is_file() or not os.access(script, os.X_OK):
            problems.append(f"platform {platform}, suite '{label}': {command[0]} is not an executable file")
    for (folder,) in lists["open_skill_folders"]:
        if not (root / folder.strip("/")).is_dir():
            problems.append(f"open skill folder {folder} does not exist")
    return problems


# The keys that a base commit may lack because they came after it (owner decision D16 of docs/epics/neutral-workflow.md):
# a base without one is read as if it had it empty, and that key is not compared (a key the base never had is new, not
# weakened). The head's own settings stay strict: there a missing key is an error (--validate, the reader).
KEYS_A_BASE_MAY_LACK = ("not_yet_tracked_patterns", "classifier_checks", "worktree_leftover_dirs", "kept_processes",
                        "self_test_groups")


def read_base_project(path):
    """read_project of a base's settings, and the KEYS_A_BASE_MAY_LACK that the base lacks. The base is read as it is first;
    only when that fails and it lacks some of these keys is it read again with them empty (a reader that does not know a
    key would refuse it)."""
    try:
        return read_project(path), ()
    except Invalid as error:
        first = error
    try:
        data = json.loads(decoded(Path(path)))
    except (ValueError, Invalid):
        raise first
    lacking = tuple(key for key in KEYS_A_BASE_MAY_LACK if key not in data) if isinstance(data, dict) else ()
    if not lacking:
        raise first
    with tempfile.TemporaryDirectory(prefix="workflow-config-base-") as tmp:
        copy = Path(tmp) / "project.json"
        copy.write_text(json.dumps(dict(data, **{key: [] for key in lacking})), encoding="utf-8")
        return read_project(str(copy)), lacking


def project_weaker(old_path, new_path):
    ((old_strings, old), lacking), (new_strings, new) = read_base_project(old_path), read_project(new_path)
    for key in ("owner_login", "bot_login", "reviewer_agent", "worker_agent"):
        if old_strings[key] != new_strings[key]:
            yield key, old_strings[key], new_strings[key]
    for (name,) in old["required_checks"]:
        if (name,) not in new["required_checks"]:
            yield "required check removed", name, NONE
    jobs = {platform: job for platform, _, job in new["platforms"]}
    for platform, label, job in old["platforms"]:
        if platform not in jobs:
            yield "platform removed", f"{platform} ({label})", NONE
        elif jobs[platform] != job:
            yield f"build job of platform {platform}", job, jobs[platform]
    for platform, label, _, _, *command in old["ui_suites"]:
        now = {row[1]: list(row[4:]) for row in new["ui_suites"] if row[0] == platform}
        if command in now.values():
            continue
        words = " ".join(command)
        if label in now:
            yield f"command of UI suite '{label}' of platform {platform}", words, " ".join(now[label])
        else:
            yield f"UI suite removed from platform {platform}", f"{label}: {words}", NONE
    paths = [path for path, _ in new["secret_files"]]
    for path, _ in old["secret_files"]:
        if path not in paths:
            yield "secret file removed", path, NONE
    for entry in new["shared_daemons"]:
        if entry not in old["shared_daemons"]:
            yield "shared daemon added", NONE, " ".join(entry)
    for (folder,) in new["open_skill_folders"]:
        if (folder,) not in old["open_skill_folders"]:
            yield "open skill folder added", NONE, folder
    for key, what in SHORTER_IS_WEAKER:
        if key in lacking:
            continue
        for entry in old.get(key, []):  # a list the reader does not give counts as empty
            if entry not in new.get(key, []):
                yield what, entry[0], NONE
    for key, what in LONGER_IS_WEAKER_PROJECT:
        if key in lacking:
            continue
        for entry in new.get(key, []):
            if entry not in old.get(key, []):
                yield what, NONE, entry[0]


# The lists of strings of project.json whose removed entry is weaker (a check the classifier no longer runs first, a process
# a worktree's removal no longer keeps), and those whose added entry is (a pattern that may match nothing, a folder that a
# worktree's creation clears, a group of the self-test lists that --check accepts).
SHORTER_IS_WEAKER = (("classifier_checks", "classifier check removed"), ("kept_processes", "kept process removed"))
LONGER_IS_WEAKER_PROJECT = (("not_yet_tracked_patterns", "pattern not yet tracked added"),
                            ("worktree_leftover_dirs", "worktree leftover folder added"),
                            ("self_test_groups", "self-test group added"))


# --- scope.json -------------------------------------------------------------------------------------------------------

LONGER_IS_WEAKER = ("allowlist",)
LONGER_IS_STRICTER = ("heavy_scripts", "gate_only_heavy_scripts", "heavy_files")
NOTES = ("reason", "why", "comment")


def read_scope(path):
    def no_duplicates(pairs):
        found = {}
        for key, value in pairs:
            if key in found:
                raise Invalid(f"duplicate key {json.dumps(key, ensure_ascii=False)}")
            found[key] = value
        return found

    def no_constant(name):
        raise Invalid(f"malformed JSON: {name} is not a JSON value")

    text = decoded(path)
    if not text.strip():
        raise Invalid("is empty")
    try:
        data = json.loads(text, object_pairs_hook=no_duplicates, parse_constant=no_constant)
    except (ValueError, RecursionError) as error:
        raise Invalid(f"malformed JSON: {error}")
    if not isinstance(data, dict) or not data:
        raise Invalid("is not an object with rules")
    return data


def scope_form(path):
    problems = []

    def look(value, where):
        if value is None or (isinstance(value, str) and not value.strip()):
            problems.append(f"{where} is empty")
        elif isinstance(value, dict):
            for key, item in value.items():
                look(item, f"{where}.{key}" if where else key)
        elif isinstance(value, list):
            for index, item in enumerate(value):
                look(item, f"{where}[{index}]")

    look(read_scope(path), "")
    return problems


def without_notes(value):
    if isinstance(value, dict):
        return {key: without_notes(item) for key, item in value.items() if key not in NOTES}
    return [without_notes(item) for item in value] if isinstance(value, list) else value


def as_text(value):
    return value if isinstance(value, str) else json.dumps(value, ensure_ascii=False, sort_keys=True)


def minus(left, right):
    """The items of left that right lacks, each as often as it is missing, in left's order."""
    rest, out = Counter(right), []
    for item in left:
        if rest[item]:
            rest[item] -= 1
        else:
            out.append(item)
    return out


def heavy_entries(value, key=""):
    """Every entry of a `heavy_scripts` list, as text."""
    if isinstance(value, dict):
        return {entry for name, item in value.items() for entry in heavy_entries(item, name)}
    return {as_text(item) for item in value} if isinstance(value, list) and key == "heavy_scripts" else set()


def scope_weaker(old_path, new_path):
    old, new = without_notes(read_scope(old_path)), without_notes(read_scope(new_path))
    heavy = heavy_entries(new)

    def walk(where, key, a, b, direction):
        if key in LONGER_IS_WEAKER:
            direction = "longer is weaker"
        elif key in LONGER_IS_STRICTER:
            direction = "longer is stricter"
        # A side that is missing (None: the form has no null) counts as an empty object or list of the other side's kind.
        kinds = {type(side) for side in (a, b) if side is not None}
        if kinds == {dict}:
            a, b = a or {}, b or {}
            for name in [*a, *(name for name in b if name not in a)]:
                yield from walk(f"{where}.{name}" if where else name, name, a.get(name), b.get(name), direction)
        elif kinds == {list}:
            before, after = [as_text(item) for item in a or []], [as_text(item) for item in b or []]
            gone, added = minus(before, after), minus(after, before)
            if key == "gate_only_heavy_scripts":
                gone = [item for item in gone if item not in heavy]
            if direction == "longer is weaker":
                gone = []
            elif direction == "longer is stricter":
                added = []
            elif not gone and not added and before != after and any(isinstance(item, dict) for item in a):
                yield f"{where}, order of the rules", " ".join(before), " ".join(after)
            for index in range(max(len(gone), len(added))):
                yield where, gone[index] if index < len(gone) else NONE, added[index] if index < len(added) else NONE
        elif a != b and not (a is None and direction == "longer is stricter") \
                and not (b is None and direction == "longer is weaker"):
            yield where, NONE if a is None else as_text(a), NONE if b is None else as_text(b)

    yield from walk("", "", old, new, "")


# --- gate-steps.sh ----------------------------------------------------------------------------------------------------

STEP_CALLS = ("run_step", "pre_long_check", "gate_run_self_tests")
FUNCTION = re.compile(r"(?m)^[ \t]*(?:function[ \t]+)?([A-Za-z_][A-Za-z0-9_]*)[ \t]*\(\)")
STEP = re.compile(r"(?<![\w-])(?:" + "|".join(STEP_CALLS) + r")[ \t]+(?:\"([^\"]+)\"|'([^']+)')")


def read_steps(path):
    """(function names, Counter of step names) of the lines that are no comment."""
    code = "\n".join(line for line in decoded(path).split("\n") if not line.lstrip().startswith("#"))
    return list(dict.fromkeys(FUNCTION.findall(code))), Counter(a or b for a, b in STEP.findall(code))


def steps_form(path):
    functions, steps = read_steps(path)
    result = run(["bash", "-n", path])
    problems = []
    if result.returncode != 0:
        message = result.stderr.decode("utf-8", "replace").replace(str(path), "bash").strip().splitlines()
        problems.append(f"is not valid Bash: {message[0] if message else 'no message'}")
    if not functions:
        problems.append("has no function")
    if not steps:
        problems.append(f"has no step (a call of {', '.join(STEP_CALLS)} with the step's name in quotes)")
    return problems


def steps_weaker(old_path, new_path):
    (old_functions, old), (new_functions, new) = read_steps(old_path), read_steps(new_path)
    for name in old_functions:
        if name not in new_functions:
            yield "step function removed", name, NONE
    for name, count in old.items():
        if name not in new:
            yield "gate step removed", name, NONE
        elif new[name] < count:
            yield f"places that call the gate step '{name}'", count, new[name]


# --- neutral-files.txt ------------------------------------------------------------------------------------------------

def read_lines(path):
    return [line.strip() for line in decoded(path).split("\n") if line.strip() and not line.lstrip().startswith("#")]


def lines_form(path):
    return [] if read_lines(path) else ["has no line"]


def lines_weaker(old_path, new_path):
    now = read_lines(new_path)
    for line in read_lines(old_path):
        if line not in now:
            yield "line removed", line, NONE


# --- plan-checks.json -------------------------------------------------------------------------------------------------
# The same rules as plan_checks_problems in scripts/epic/start-check.py, its reader: fail closed on any other key or shape.

PLAN_CHECK_KEYS = ("path_rules", "owner_names", "comment")
PATH_RULE_KEYS = ("id", "reaches", "requires", "why")


def read_plan_checks(path):
    def no_duplicates(pairs):
        found = {}
        for key, value in pairs:
            if key in found:
                raise Invalid(f"duplicate key {json.dumps(key, ensure_ascii=False)}")
            found[key] = value
        return found

    def no_constant(name):
        raise Invalid(f"malformed JSON: {name} is not a JSON value")

    text = decoded(path)
    if not text.strip():
        raise Invalid("is empty")
    try:
        data = json.loads(text, object_pairs_hook=no_duplicates, parse_constant=no_constant)
    except (ValueError, RecursionError) as error:
        raise Invalid(f"malformed JSON: {error}")
    if not isinstance(data, dict):
        raise Invalid("is not an object")
    return data


def plan_checks_form(path):
    data = read_plan_checks(path)
    problems = [f"unknown key {key}" for key in data if key not in PLAN_CHECK_KEYS]
    if "comment" in data and not (isinstance(data["comment"], str) and data["comment"].strip()):
        problems.append("comment is not a text")
    names = data.get("owner_names", [])
    if not isinstance(names, list) or not all(isinstance(name, str) and name.strip() for name in names):
        problems.append("owner_names is not a list of names")
    rules = data.get("path_rules", [])
    if not isinstance(rules, list):
        return problems + ["path_rules is not a list"]
    seen = set()
    for index, rule in enumerate(rules):
        where = f"path_rules[{index}]"
        if not isinstance(rule, dict) or set(rule) != set(PATH_RULE_KEYS):
            problems.append(f"{where} needs exactly {', '.join(PATH_RULE_KEYS)}")
            continue
        if not isinstance(rule["id"], str) or not re.fullmatch(r"[a-z0-9][a-z0-9-]*", rule["id"]) or rule["id"] in seen:
            problems.append(f"{where}.id is not a new lowercase id")
        seen.add(rule["id"] if isinstance(rule["id"], str) else None)
        reaches = rule["reaches"]
        if not isinstance(reaches, list) or not reaches or not all(plan_folder(item) for item in reaches):
            problems.append(f"{where}.reaches is not a list of folders written `dir/`")
        if not isinstance(rule["requires"], str) or not plan_entry(rule["requires"]):
            problems.append(f"{where}.requires is not an allowed_paths entry")
        if not isinstance(rule["why"], str) or not rule["why"].strip():
            problems.append(f"{where}.why is empty")
    return problems


def plan_entry(entry):
    """A file path or a `dir/**`: no leading `/`, no other glob, no `..`, nothing under .git (start-check.py)."""
    if not entry or entry.startswith("/"):
        return False
    body = entry[:-3] if entry.endswith("/**") else entry
    parts = body.split("/")
    return not any(c in body for c in "*?[") and ".." not in parts and ".git" not in parts and "" not in parts


def plan_folder(folder):
    return isinstance(folder, str) and folder.endswith("/") and plan_entry(folder[:-1])


def plan_checks_weaker(old_path, new_path):
    old, new = read_plan_checks(old_path), read_plan_checks(new_path)
    now = {rule["id"]: rule for rule in new.get("path_rules", [])}
    for rule in old.get("path_rules", []):
        if rule["id"] not in now:
            yield "path rule removed", rule["id"], NONE
            continue
        for folder in rule["reaches"]:
            if folder not in now[rule["id"]]["reaches"]:
                yield f"path rule {rule['id']}: reaches", folder, NONE
        if now[rule["id"]]["requires"] != rule["requires"]:
            yield f"path rule {rule['id']}: requires", rule["requires"], now[rule["id"]]["requires"]
    for name in new.get("owner_names", []):
        if name not in old.get("owner_names", []):
            yield "owner_names", NONE, name


# --- the files --------------------------------------------------------------------------------------------------------

# name: (required in every project, the problems of its form, its weakenings)
FILES = {
    "project.json": (True, project_form, project_weaker),
    "scope.json": (False, scope_form, scope_weaker),
    "gate-steps.sh": (False, steps_form, steps_weaker),
    "neutral-files.txt": (False, lines_form, lines_weaker),
    "plan-checks.json": (False, plan_checks_form, plan_checks_weaker),
}


def project_root(where):
    result = run(["git", "-C", where, "rev-parse", "--show-toplevel"])
    if result.returncode != 0:
        raise CannotCompare(f"{where} is not in a git working tree")
    return Path(result.stdout.decode("utf-8", "surrogateescape").rstrip("\n"))


def tree_files(root):
    """The names under config/workflow/ in the working tree, git-ignored files aside."""
    listed = names(git(root, "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--", FOLDER))
    return sorted({name[len(FOLDER) + 1:] for name in listed if os.path.lexists(root / name)})


def form_problems(root, present):
    """One line per problem of a file's presence and form, each starting with the file's path."""
    problems = []
    for name, (required, form, _) in FILES.items():
        path = root / FOLDER / name
        if name not in present:
            if required:
                problems.append(f"{FOLDER}/{name}: is missing (or ignored by git)")
            continue
        try:
            if path.is_symlink() or not path.is_file():
                raise Invalid("is not a regular file")
            problems += [f"{FOLDER}/{name}: {problem}" for problem in form(path)]
        except Invalid as error:
            problems.append(f"{FOLDER}/{name}: {error}")
    problems += [f"{FOLDER}/{name}: is no settings file this check knows ({', '.join(FILES)})"
                 for name in present if name not in FILES]
    return problems


def report(problems):
    for problem in problems:
        print(f"check-workflow-config: {' '.join(problem.split())}", file=sys.stderr)
    return 1 if problems else 0


def validate(root):
    present = tree_files(root)
    problems = form_problems(root, present)
    settings = f"{FOLDER}/project.json"
    if not any(problem.startswith(f"{settings}:") for problem in problems):
        problems += [f"{settings}: {problem}" for problem in project_fit(root, root / settings)]
    if not problems:
        print(f"check-workflow-config: OK, {', '.join(present)} in {FOLDER}/")
    return report(problems)


def compare(root, ref):
    result = run(["git", "-C", root, "rev-parse", "--verify", "--quiet", "--end-of-options", f"{ref}^{{commit}}"])
    if result.returncode != 0:
        raise CannotCompare(f"'{ref}' is not a commit in {root}")
    sha = result.stdout.decode().strip()
    listed = names(git(root, "ls-tree", "-r", "-z", "--full-tree", "--name-only", sha, "--", f"{FOLDER}/"))
    based = [name[len(FOLDER) + 1:] for name in listed]
    present = tree_files(root)
    problems = form_problems(root, present)
    broken = {problem.split(":", 1)[0] for problem in problems}
    weaker = []
    with tempfile.TemporaryDirectory(prefix="workflow-config-") as tmp:
        for name in based:
            path = f"{FOLDER}/{name}"
            if name not in present:
                weaker.append((path, "settings file", "there", "gone"))
                if name in FILES and not FILES[name][0]:
                    problems.append(f"{path}: is missing, and the base {ref} has it")
                continue
            if name not in FILES or path in broken:
                continue
            old = Path(tmp) / name
            old.write_bytes(git(root, "cat-file", "blob", f"{sha}:{path}"))
            try:
                weaker += [(path, *line) for line in FILES[name][2](old, root / path)]
            except Invalid as error:
                raise CannotCompare(f"{path} at {ref}: {error}")
    for path, what, before, after in weaker:
        print(" ".join(f"WEAKER {path}: {what}: {before} -> {after}".split()))
    if not based:
        print(f"check-workflow-config: the base {ref} has no settings in {FOLDER}/, so there is nothing to compare",
              file=sys.stderr)
    elif not weaker and not problems:
        print(f"check-workflow-config: nothing is weaker than at {ref}", file=sys.stderr)
    return report(problems)


# --- self-test --------------------------------------------------------------------------------------------------------

FIXTURES = SCRIPTS / "check-workflow-config-fixtures"


def self_git(repo, *args):
    return subprocess.run(["git", "-C", str(repo), "-c", "user.name=self-test", "-c", "user.email=self-test@example.invalid",
                           "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null", "-c", "gc.auto=0",
                           "-c", "maintenance.auto=false", *args], check=True, capture_output=True, text=True).stdout.strip()


def make_project(repo):
    """The small project of the cases: fixtures/project/, two scripts and a skill folder."""
    for source, target in (("project.json", f"{FOLDER}/project.json"), ("ci.yml", CI_FILE),
                           ("ui-test-limits.properties", LIMITS_FILE)):
        (repo / target).parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(FIXTURES / "project" / source, repo / target)
    (repo / "scripts").mkdir()
    (repo / "scripts/web-ui.sh").write_text("#!/bin/bash\n", encoding="utf-8")
    (repo / "scripts/web-ui.sh").chmod(0o755)
    (repo / "scripts/not-executable.sh").write_text("#!/bin/bash\n", encoding="utf-8")
    (repo / "skills/open").mkdir(parents=True)
    (repo / "skills/open/SKILL.md").write_text("open\n", encoding="utf-8")


def edit(repo, text):
    r"""One edit of a case: `replace <file> <old> => <new>` (the first place; nothing after `=>` removes it), `write <file>
    <text>`, `delete <file>`, `link <file> <target>` or `restore` (project.json as in the fixture). `\n` is a line break."""
    verb, _, rest = text.partition(" ")
    name, _, value = rest.partition(" ")
    path, value = repo / name, value.replace("\\n", "\n")
    if verb == "replace":
        old, arrow, new = value.partition(" =>")
        content = path.read_text(encoding="utf-8")
        if not arrow or old not in content:
            raise ValueError(f"nothing to replace: {text}")
        path.write_text(content.replace(old, new[1:], 1), encoding="utf-8")
    elif verb == "write":
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(value + "\n", encoding="utf-8")
    elif verb == "delete":
        path.unlink()
    elif verb == "link":
        path.unlink()
        path.symlink_to(value)
    elif verb == "restore":
        (repo / FOLDER).mkdir(parents=True, exist_ok=True)
        shutil.copyfile(FIXTURES / "project/project.json", repo / FOLDER / "project.json")
    else:
        raise ValueError(f"unknown edit: {text}")


def read_cases():
    """The cases of fixtures/cases.txt, {name: {key: [values]}}; its first lines describe the format."""
    cases, case = {}, None
    for number, line in enumerate((FIXTURES / "cases.txt").read_text(encoding="utf-8").splitlines(), start=1):
        if not line.strip() or line.startswith("#"):
            continue
        key, colon, value = line.partition(": ")
        if key == "case" and value not in cases:
            case = cases[value] = {"args": [], "base": [], "head": [], "exit": [], "weaker": [], "stdout": [], "stderr": []}
        elif colon and case is not None and key in case:
            case[key].append(value)
        else:
            raise ValueError(f"cases.txt, line {number}: {line}")
    return cases


def run_case(case, entry):
    with tempfile.TemporaryDirectory(prefix="workflow-config-case-") as tmp:
        repo = Path(tmp).resolve()
        self_git(repo, "init", "-q")
        make_project(repo)
        for line in case["base"]:
            edit(repo, line)
        self_git(repo, "add", "-A")
        self_git(repo, "commit", "-q", "-m", "base")
        base = self_git(repo, "rev-parse", "HEAD")
        for line in case["head"]:
            edit(repo, line)
        args = [base if word == "BASE" else word for word in (case["args"] or ["--base BASE"])[0].split()]
        done = subprocess.run(["bash", str(entry), "--root", str(repo), *args], capture_output=True, cwd="/")
    out, err = done.stdout.decode("utf-8", "replace"), done.stderr.decode("utf-8", "replace")
    errors = []
    expected = (case["exit"] or ["0"])[0]
    if str(done.returncode) != expected:
        errors.append(f"exit {done.returncode}, expected {expected}")
    if out.splitlines() != case["stdout"] + [f"WEAKER {text}" for text in case["weaker"]]:
        errors.append("stdout is not exactly the expected lines")
    errors += [f"stderr lacks: {text}" for text in case["stderr"] if text not in err]
    return errors, out + err


def classifier_case(name, ci):
    """What makes a change of the settings and of their reader a full gate and a full CI run."""
    done = run(["bash", SCRIPTS / "classify-changes.sh", *(["--ci"] if ci else []), "--files", name])
    first = done.stdout.decode("utf-8", "replace").splitlines()[:1]
    return ([] if first == ["full"] else [f"the classifier says {first}, not full"]), ""


def own_case():
    done = run(["bash", SCRIPTS / "check-workflow-config.sh", "--root", SCRIPTS, "--validate"])
    return ([] if done.returncode == 0 else [f"exit {done.returncode}"]), (done.stdout + done.stderr).decode("utf-8", "replace")


def other_rules(folder):
    """A copy of the check in a folder that is no repository, with one rule more: another name is a weakening too."""
    (folder / "lib").mkdir(parents=True)
    for part in ("check-workflow-config.sh", "check-workflow-config.py", "lib/project-config.sh"):
        shutil.copy(SCRIPTS / part, folder / part)  # not the old dates: macOS cleans old temporary files
    rules = (folder / "check-workflow-config.py").read_text(encoding="utf-8")
    changed = rules.replace('for key in ("owner_login",', 'for key in ("name", "owner_login",', 1)
    if changed == rules:
        raise ValueError("the copy could not be changed")
    (folder / "check-workflow-config.py").write_text(changed, encoding="utf-8")
    return folder / "check-workflow-config.sh"


def self_test():
    os.environ.update(GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull)
    for name in ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE"):
        os.environ.pop(name, None)
    failed = 0
    with tempfile.TemporaryDirectory(prefix="workflow-config-copy-") as tmp:
        copy = other_rules(Path(tmp) / "scripts")
        checks = [(name, run_case, (case, SCRIPTS / "check-workflow-config.sh")) for name, case in read_cases().items()]
        rename = f"replace {FOLDER}/project.json \"name\": \"demo\" => \"name\": \"other\""
        renamed = {"args": [], "base": [], "head": [rename], "exit": [], "weaker": [], "stdout": [], "stderr": []}
        checks += [
            ("the name is no weakening for this version", run_case, (renamed, SCRIPTS / "check-workflow-config.sh")),
            ("a copy from another commit judges a newer tree by its own rules", run_case,
             (dict(renamed, weaker=[f"{FOLDER}/project.json: name: demo -> other"]), copy)),
            ("the settings of this repository are valid", own_case, ()),
        ]
        for name in (f"{FOLDER}/project.json", f"{FOLDER}/scope.json", f"{FOLDER}/gate-steps.sh", "scripts/lib/project-config.sh"):
            checks += [(f"a change of {name} is full in the gate", classifier_case, (name, False)),
                       (f"a change of {name} is full in CI", classifier_case, (name, True))]
        for name, check, args in checks:
            try:
                errors, output = check(*args)
            except (OSError, ValueError, subprocess.CalledProcessError) as error:
                errors, output = [f"could not run: {error}"], ""
            print(f"!! FAIL {name}: {'; '.join(errors)}" if errors else f"ok   {name}")
            if errors:
                failed += 1
                print("".join(f"!!     {line}\n" for line in output.splitlines()), end="")
    print(f"check-workflow-config self-test: {len(checks) - failed}/{len(checks)} cases passed")
    return 1 if failed else 0


def main(argv):
    if argv == ["--self-test"]:
        return self_test()
    where, mode, ref, args = Path.cwd(), None, None, list(argv)
    while args:
        option = args.pop(0)
        if option == "--root" and args and args[0]:
            where = Path(args.pop(0))
        elif option == "--validate" and mode is None:
            mode = "validate"
        elif option == "--base" and mode is None and args and args[0] and not args[0].startswith("-"):
            mode, ref = "base", args.pop(0)
        else:
            mode = None
            break
    if mode is None:
        print(f"{USAGE} (got {' '.join(argv) or 'no arguments'})", file=sys.stderr)
        return 2
    try:
        root = project_root(where)
        return validate(root) if mode == "validate" else compare(root, ref)
    except (CannotCompare, OSError) as error:
        print(f"check-workflow-config: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    for stream in (sys.stdout, sys.stderr):
        stream.reconfigure(encoding="utf-8", errors="backslashreplace")
    sys.exit(main(sys.argv[1:]))
