#!/usr/bin/env python3
"""Classifies a diff as protected or unprotected, using .github/CODEOWNERS.

Run through scripts/check-protected-paths.sh (the entry point). Standard library only, so it
runs on the stock python3 of macOS and ubuntu-latest without installing anything.

  check-protected-paths.sh [--base <ref>]   classify `git diff --no-renames <ref>...HEAD`
                                            (default ref: origin/main; committed changes only)
  check-protected-paths.sh --files <path>…  classify the given paths instead of reading git
  check-protected-paths.sh --validate       check .github/CODEOWNERS (exit 0 OK, 1 problems)
  check-protected-paths.sh --self-test      run the table-driven and end-to-end cases below
  --root <dir>                              judge this tree (default: the git working tree of the current directory)

Three settings of the project are used, from config/workflow/project.json of the tree it judges, read with
scripts/lib/project-config.sh: `owner_login`, the one owner a line may have, `open_skill_folders`, the only patterns
that may have none, and `not_yet_tracked_patterns` (below). Settings that cannot be read, or that lack one of them, are an
error (exit 2), never `unprotected`.

Classification output, parsed by other tools, so keep it stable: the first line is
`protected` or `unprotected`, then one line per protected file as `<file>  (<pattern>)`,
nothing else. Exit 0 in both cases, exit 2 with a message on stderr for errors (no
CODEOWNERS, unsupported syntax in it, unreadable settings, a git failure). The diff uses --no-renames so a file
renamed out of a protected path still shows its old, protected path.

Supported CODEOWNERS subset (what GitHub does for these is the same; anything else is
rejected rather than guessed):
  - `# ...` lines are comments; blank lines are ignored. Each other line is
    `<pattern> <owner>...`, or `<pattern>` alone (an ownerless line, see below).
  - A leading `/` anchors the pattern to the repo root. A pattern with a `/` anywhere but at
    the end is anchored too. A pattern with no `/` (or only a trailing one) matches a name at
    any depth.
  - A trailing `/` matches a directory and everything below it. Without it, a pattern that
    names a directory still matches everything below it.
  - `*` matches any characters except `/`; `?` matches one character except `/`.
  - `**` crosses directories. It must be a whole path segment: `**/x`, `a/**/x`, `a/**`.
  - Matching is case-sensitive.
  - Not supported: negation (`!`), escaped characters (`\\`), character classes (`[...]`).
Every owner must be @<owner_login>. As on GitHub, the last matching line decides: a file is
protected when its last matching line has an owner, and the line reported for it is that line's
pattern. A line with no owner makes the files it matches not owned, so they are unprotected
when it is their last matching line. Only the patterns in `open_skill_folders` (the folders of the reference
skills, which an agent may edit) may be ownerless, and only for Markdown: a file there whose name does not end in
`.md` is protected anyway and reported with the folder's pattern (the rule is in the script, not
in CODEOWNERS, which has no negation); any other ownerless line is an error in classification too (exit
2), so one stray line can't unprotect a directory. --validate also rejects an ownerless line
that a later line matches as well (the later line overrides it, so it has no effect), and a
pattern that matches no tracked file, unless it is in the settings' `not_yet_tracked_patterns` (patterns that
protect a file before it exists).

--validate also fails for a script of the gate that no line protects (owner decision of 2026-12-23: in #715 a new script that
the gate asks had no line, and only the reviewer saw it). A script of the gate is a tracked `scripts/<path>.sh` or `.py` that
the engine (scripts/pre-push-check.sh) or its steps (config/workflow/gate-steps.sh) name outside a comment line, as
`scripts/<path>` or as `$GATE_SCRIPTS_DIR/<path>`, and the `.py` of the same name beside such a `.sh`. A name in a message counts
too: the check cannot tell it from a call. Not followed: what those scripts start themselves, a path put together from other
variables, and the lists of self-tests, whose scripts run only their own cases. A tree without the engine has nothing to
check; an engine in which no script is found is a problem, never a pass.
"""

import errno
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

CODEOWNERS = Path(".github") / "CODEOWNERS"
SETTINGS = Path("config") / "workflow" / "project.json"
READER = Path(__file__).resolve().parent / "lib" / "project-config.sh"


class Settings:
    """`owner`: the one owner a line may have. `open_folders`: the only lines that may have none, the folders of the
    reference skills, which an agent may edit (docs/epics/protected-paths-review.md, Decisions 2 and 5; folders rather
    than SKILL.md files so a reference file added later is covered). Anchored, so a sibling skill folder stays protected
    by /.claude/. A CLAUDE.md or .gitignore inside one of them stays protected because its line comes later in
    CODEOWNERS. `not_yet_tracked`: the only patterns that may match no tracked file, because they protect a file
    before it exists (a tool or an agent session reads it once someone adds it; docs/epics/protected-paths-review-2.md,
    Decision 5). --validate reports every other pattern that matches nothing."""

    def __init__(self, owner, open_folders, not_yet_tracked):
        self.owner, self.open_folders, self.not_yet_tracked = owner, tuple(open_folders), tuple(not_yet_tracked)


# Only Markdown is open in an ownerless folder; the match is on the file name, case-sensitive.
MARKDOWN_SUFFIX = ".md"
DEFAULT_BASE = "origin/main"
GATE_ENGINE = "scripts/pre-push-check.sh"
GATE_SOURCES = (GATE_ENGINE, "config/workflow/gate-steps.sh")
GATE_SCRIPT = re.compile(r"(?:\$\{?GATE_SCRIPTS_DIR\}?\"?|(?<![A-Za-z0-9_.-])scripts)/([A-Za-z0-9_][A-Za-z0-9_./-]*\.(?:sh|py))(?![A-Za-z0-9_])")
USAGE = ("usage: check-protected-paths.sh [--base <ref> | --files <path>... | --validate | "
         "--self-test] [--root <dir>]")


class Rule:
    def __init__(self, pattern, owners, line, open_folders):
        self.pattern = pattern
        self.owners = owners
        self.line = line
        self.regex = None
        self.syntax_problem = syntax_problem(pattern)
        self.is_open = pattern in open_folders
        self.ownerless_problem = None
        if not owners and not self.is_open:
            self.ownerless_problem = ("no owner (only these patterns may have none: "
                                      + (", ".join(open_folders) or "none, open_skill_folders is empty") + ")")


def syntax_problem(pattern):
    """Returns why the pattern is outside the supported subset, or None."""
    if pattern.startswith("!"):
        return "negation ('!') is not supported"
    if "\\" in pattern:
        return "escaped characters ('\\') are not supported"
    if "[" in pattern or "]" in pattern:
        return "character classes ('[...]') are not supported"
    for segment in pattern.strip("/").split("/"):
        if "**" in segment and segment != "**":
            return "'**' must be a whole path segment ('**/x', 'a/**/x', 'a/**')"
    return None


def compile_pattern(pattern):
    """Translates a supported pattern into a regex that matches whole file paths."""
    dir_only = pattern.endswith("/")
    body = pattern.rstrip("/")
    anchored = body.startswith("/") or "/" in body
    body = body.lstrip("/")

    out = []
    i = 0
    while i < len(body):
        if body.startswith("**/", i):
            out.append("(?:.*/)?")  # zero or more directories
            i += 3
        elif body.startswith("**", i):
            out.append(".*")  # trailing `/**`: everything below
            i += 2
        elif body[i] == "*":
            out.append("[^/]*")
            i += 1
        elif body[i] == "?":
            out.append("[^/]")
            i += 1
        else:
            out.append(re.escape(body[i]))
            i += 1

    prefix = "" if anchored else "(?:.*/)?"
    # Files only are classified, so a directory pattern matches when something is below it.
    suffix = "/.*" if dir_only else "(?:/.*)?"
    return re.compile("^" + prefix + "".join(out) + suffix + "$")


def parse_codeowners(text, where, settings):
    """Returns (rules, problems); a problem is one readable line."""
    rules, problems, seen = [], [], {}
    for number, raw in enumerate(text.splitlines(), start=1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split()
        rule = Rule(parts[0], parts[1:], number, settings.open_folders)
        loc = f"{where}:{number}: '{rule.pattern}'"
        if rule.syntax_problem:
            problems.append(f"{loc}: {rule.syntax_problem}")
        else:
            rule.regex = compile_pattern(rule.pattern)
        if rule.ownerless_problem:
            problems.append(f"{loc}: {rule.ownerless_problem}")
        for owner in rule.owners:
            if owner != settings.owner:
                problems.append(f"{loc}: owner '{owner}' is not {settings.owner}")
        if rule.pattern in seen:
            problems.append(f"{loc}: duplicate pattern (also on line {seen[rule.pattern]})")
        else:
            seen[rule.pattern] = number
        rules.append(rule)
    return rules, problems


def matching_rule(rules, path):
    match = None
    for rule in rules:
        if rule.regex is not None and rule.regex.match(path):
            match = rule
    return match


def protecting_pattern(rules, path):
    """Returns the pattern that protects the path, or None. A file whose last matching line is an
    ownerless reference skill folder is unprotected only when it is Markdown: anything else there
    (a script, a binary, a settings file) is executable surface, so the folder's pattern is
    reported for it."""
    rule = matching_rule(rules, path)
    if rule is None:
        return None
    if rule.owners or (rule.is_open and not path.endswith(MARKDOWN_SUFFIX)):
        return rule.pattern
    return None


def classify(rules, files):
    """Returns the output lines for a list of repo-relative paths."""
    hits = []
    for path in files:
        pattern = protecting_pattern(rules, path)
        if pattern is not None:
            hits.append(f"{path}  ({pattern})")
    return ["protected" if hits else "unprotected"] + hits


def git_lines(root, args):
    result = subprocess.run(["git", "-C", str(root)] + args + ["-z"], capture_output=True)
    if result.returncode != 0:
        message = result.stderr.decode("utf-8", "replace").strip()
        raise RuntimeError(f"git {' '.join(args)} failed: {message}")
    return [p for p in result.stdout.decode("utf-8").split("\0") if p]


def load_settings(root):
    """The settings of the tree `root`, or a RuntimeError that names the file."""
    unusable = f"the project's settings ({SETTINGS}) cannot be used: "
    if not READER.is_file():
        raise RuntimeError(f"{unusable}{READER} is missing")
    try:
        result = subprocess.run(["bash", str(READER), "--file", str(root / SETTINGS), "--dump"], capture_output=True)
    except OSError as error:
        raise RuntimeError(f"{unusable}{error}")
    if result.returncode != 0:
        reason = result.stderr.decode("utf-8", "replace").strip().splitlines()
        raise RuntimeError(unusable + (reason[-1].replace(f"project-config: {SETTINGS}: ", "") if reason else "no reason given"))
    rows = [line.split("\t") for line in result.stdout.decode("utf-8").splitlines()]
    owners = [row[2] for row in rows if row[:2] == ["S", "owner_login"]]
    lists = {}
    for key in ("open_skill_folders", "not_yet_tracked_patterns"):
        counts = [row[2] for row in rows if row[:2] == ["N", key]]
        lists[key] = [row[2] for row in rows if row[:2] == ["L", key]]
        if counts != [str(len(lists[key]))]:
            raise RuntimeError(unusable + "the reader gave no complete answer")
    if len(owners) != 1:
        raise RuntimeError(unusable + "the reader gave no complete answer")
    return Settings("@" + owners[0], lists["open_skill_folders"], lists["not_yet_tracked_patterns"])


def load_rules(root):
    """(rules, problems, settings) of the tree `root`."""
    path = root / CODEOWNERS
    if not path.is_file():
        raise RuntimeError(f"{path} not found")
    settings = load_settings(root)
    return parse_codeowners(path.read_text(encoding="utf-8"), str(CODEOWNERS), settings) + (settings,)


def current_root():
    """The git working tree of the current directory."""
    result = subprocess.run(["git", "rev-parse", "--show-toplevel"], capture_output=True)
    if result.returncode != 0 or not result.stdout.strip():
        raise RuntimeError(f"{Path.cwd()} is not in a git working tree, so there is nothing to judge (--root names a tree)")
    return Path(os.fsdecode(result.stdout.rstrip(b"\n")))


def run_classify(root, base, files):
    try:
        rules, _, _ = load_rules(root)
        unsupported = [f"{CODEOWNERS}:{r.line}: '{r.pattern}': {problem}"
                       for r in rules for problem in (r.syntax_problem, r.ownerless_problem)
                       if problem]
        if unsupported:
            # Fail closed: a pattern this script can't read could hide a protected path, and an
            # ownerless line outside `open_skill_folders` could unprotect one.
            raise RuntimeError("unsupported CODEOWNERS syntax, run --validate:\n  "
                               + "\n  ".join(unsupported))
        if files is None:
            files = git_lines(root, ["diff", "--name-only", "--no-renames", f"{base}...HEAD"])
        else:
            files = [f[2:] if f.startswith("./") else f for f in files]
    except RuntimeError as error:
        print(f"check-protected-paths: {error}", file=sys.stderr)
        return 2
    print("\n".join(classify(rules, files)))
    return 0


def gate_script_problems(root, rules, tracked):
    """One problem per script of the gate (the header says which they are) that no line protects."""
    if GATE_ENGINE not in tracked:
        return []
    tracked, named = set(tracked), {}
    for source in GATE_SOURCES:
        if source not in tracked:
            continue
        for number, line in enumerate((root / source).read_text(encoding="utf-8", errors="replace").splitlines(), 1):
            if line.lstrip().startswith("#"):
                continue
            for name in GATE_SCRIPT.findall(line):
                for path in ("scripts/" + name, "scripts/" + re.sub(r"\.sh$", ".py", name)):
                    if path in tracked:
                        named.setdefault(path, f"{source}:{number}")
    if not named:
        return [f"{GATE_ENGINE}: no script of the gate was found in it or its steps, so this check has nothing to judge"]
    return [f"{path}: the gate uses it ({where}) and no line of {CODEOWNERS} protects it; add `/{path} <owner>`"
            for path, where in sorted(named.items()) if protecting_pattern(rules, path) is None]


def run_validate(root):
    try:
        rules, problems, settings = load_rules(root)
        tracked = git_lines(root, ["ls-files"])
    except RuntimeError as error:
        print(f"check-protected-paths: {error}", file=sys.stderr)
        return 2
    for rule in rules:
        if (rule.regex is not None and rule.pattern not in settings.not_yet_tracked
                and not any(rule.regex.match(p) for p in tracked)):
            problems.append(f"{CODEOWNERS}:{rule.line}: '{rule.pattern}': matches no tracked file")
    for index, rule in enumerate(rules):
        if rule.owners or rule.regex is None:
            continue
        paths = [p for p in tracked if rule.regex.match(p)] + [rule.pattern.lstrip("/")]
        later = [r for r in rules[index + 1:]
                 if r.regex is not None and any(r.regex.match(p) for p in paths)]
        if later:
            problems.append(f"{CODEOWNERS}:{rule.line}: '{rule.pattern}': ownerless line is "
                            f"overridden by line {later[0].line} ('{later[0].pattern}'), so it has "
                            f"no effect; put it after that line")
    problems.sort(key=lambda p: int(p.split(":")[1]))
    try:
        problems += gate_script_problems(root, rules, tracked)
    except OSError as error:
        print(f"check-protected-paths: the gate's files cannot be read: {error}", file=sys.stderr)
        return 2
    for problem in problems:
        print(problem)
    if problems:
        print(f"check-protected-paths: FAILED, {len(problems)} problem(s) in {CODEOWNERS}")
        return 1
    print(f"check-protected-paths: OK, {len(rules)} patterns in {CODEOWNERS}")
    return 0


# --- self-test ------------------------------------------------------------------------------

# (pattern, path, expected match), one group per syntax rule in the module docstring.
MATCH_CASES = [
    # A leading `/` anchors to the repo root; matching is case-sensitive.
    ("/CLAUDE.md", "CLAUDE.md", True),
    ("/CLAUDE.md", "docs/CLAUDE.md", False),
    ("/CLAUDE.md", "claude.md", False),
    ("/CLAUDE.md", "CLAUDE.md.bak", False),
    # A `/` in the middle anchors too.
    ("docs/epics/", "docs/epics/plan.md", True),
    ("docs/epics/", "app/docs/epics/plan.md", False),
    # No `/`: a name at any depth.
    ("build.gradle.kts", "build.gradle.kts", True),
    ("build.gradle.kts", "data/build.gradle.kts", True),
    ("build.gradle.kts", "androidApp/app/build.gradle.kts", True),
    ("build.gradle.kts", "settings.gradle.kts", False),
    ("build.gradle.kts", "build.gradle.kts.orig", False),
    ("build.gradle.kts", "buildXgradle.kts", False),  # `.` is literal
    # Only a trailing `/`: a directory name at any depth.
    ("schemas/", "data/schemas/v1.json", True),
    ("schemas/", "schemas/v1.json", True),
    ("schemas/", "data/schemas", False),  # a file named like the directory
    # A trailing `/` matches a directory and everything below it.
    ("/gradle/", "gradle/libs.versions.toml", True),
    ("/gradle/", "gradle/wrapper/gradle-wrapper.jar", True),
    ("/gradle/", "gradle.properties", False),
    ("/gradle/", "gradle", False),
    ("/gradle/", "data/gradle/x", False),
    # Without a trailing `/`, a directory still matches everything below it.
    ("/shared", "shared/build.gradle.kts", True),
    ("/shared", "shared", True),
    ("/shared", "sharedkit/x.kt", False),
    # `*` does not cross `/`.
    ("/scripts/*.sh", "scripts/check-board.sh", True),
    ("/scripts/*.sh", "scripts/claude-hooks/block-git-push.sh", False),
    ("/data/src/*Main/db/", "data/src/commonMain/db/A.kt", True),
    ("/data/src/*Main/db/", "data/src/iosMain/db/A.kt", True),
    ("/data/src/*Main/db/", "data/src/commonTest/db/A.kt", False),
    ("/data/src/*Main/db/", "data/src/x/commonMain/db/A.kt", False),
    # `?` is one character, not `/`.
    ("/a?.txt", "ab.txt", True),
    ("/a?.txt", "abc.txt", False),
    ("/a?.txt", "a/.txt", False),
    # `**` crosses directories.
    ("**/Package.swift", "Package.swift", True),
    ("**/Package.swift", "iosApp/Packages/Route/Package.swift", True),
    ("/docs/**/plan.md", "docs/plan.md", True),
    ("/docs/**/plan.md", "docs/a/b/plan.md", True),
    ("/docs/**/plan.md", "docs/a/b/other.md", False),
    ("/docs/**", "docs/a/b/c.md", True),
    ("/docs/**", "docsx/a.md", False),
]

SYNTAX_CASES = [
    ("!/docs/", "negation"),
    ("/a\\ b", "escaped characters"),
    ("/src/[ab].kt", "character classes"),
    ("/docs/a**", "whole path segment"),
]

GOOD_CODEOWNERS = """# test fixture
/.github/          @ali-roozbahani
/CLAUDE.md         @ali-roozbahani
build.gradle.kts   @ali-roozbahani
/docs/epics/       @ali-roozbahani
"""

# The settings of the scratch repositories: the owner and the five folders that the cases below are written for.
UNOWNED_PATTERNS = (
    "/.claude/skills/tm-ios/",
    "/.claude/skills/tm-android/",
    "/.claude/skills/tm-kmp-shared/",
    "/.claude/skills/tm-testing/",
    "/.claude/skills/tm-robustness/",
)


# The patterns that may match no tracked file in the scratch repositories: those of this project's settings, each with
# why it protects a file before it exists.
CASE_NOT_YET_TRACKED = (
    "CLAUDE.local.md",  # agent instructions, read by local sessions
    ".mcp.json",        # MCP servers a session starts
    "lint.xml",         # Android lint configuration of a module
    "*.gradle",         # Groovy build scripts, run by Gradle
    "/buildSrc/",       # built and put on the build classpath by Gradle
)


def settings_text(owner, folders, not_yet_tracked=()):
    return json.dumps({
        "name": "scratch", "owner_login": owner, "bot_login": "scratch-bot", "workspace": "/srv/scratch",
        "state_dir": "/srv/scratch-state", "reviewer_agent": "reviewer", "worker_agent": "worker",
        "required_checks": ["Checks"], "platforms": [], "secret_files": [], "shared_daemons": [],
        "open_skill_folders": list(folders), "not_yet_tracked_patterns": list(not_yet_tracked), "classifier_checks": [],
        "worktree_leftover_dirs": [], "kept_processes": [], "self_test_groups": []}, indent=2) + "\n"


CASE_SETTINGS = settings_text("ali-roozbahani", UNOWNED_PATTERNS, CASE_NOT_YET_TRACKED)

# GOOD_CODEOWNERS plus /.claude/ and, after it, the five ownerless reference skill folder lines.
REF_CODEOWNERS = (GOOD_CODEOWNERS + "/.claude/ @ali-roozbahani\n"
                  + "".join(f"{pattern}\n" for pattern in UNOWNED_PATTERNS))

REF_SKILLS = [pattern.lstrip("/") + "SKILL.md" for pattern in UNOWNED_PATTERNS]
# A reference file beside SKILL.md and one a level down, in each of the five folders.
REF_FILES = [pattern.lstrip("/") + name for pattern in UNOWNED_PATTERNS
             for name in ("reference.md", "references/deep.md")]
# A script one level down in two folders, a binary and a settings file in the others.
REF_NON_MARKDOWN = [pattern.lstrip("/") + name for pattern, name in
                    zip(UNOWNED_PATTERNS * 2, ("run.sh", "scripts/x.py", "icon.png", "settings.json",
                                               "hooks/pre.sh", "x.json", "a.kts", "b.yaml"))]
OTHER_CLAUDE = [".claude/skills/pr-review/SKILL.md", ".claude/skills/pr-workflow/SKILL.md",
                ".claude/skills/agent-loop/SKILL.md",
                ".claude/skills/epic-orchestration/SKILL.md", ".claude/settings.json",
                ".claude/agents/pr-reviewer.md", ".claude/skills/tm-ios-extra/SKILL.md",
                ".claude/skills/tm-testing-extra/x.md"]

TRACKED = [".github/CODEOWNERS", "CLAUDE.md", "build.gradle.kts", "data/build.gradle.kts",
           "docs/epics/plan.md", "README.md", "data/src/A.kt", "shared/A.kt"] \
          + REF_SKILLS + REF_FILES + OTHER_CLAUDE

# (name, CODEOWNERS text or None for GOOD_CODEOWNERS, args, exit code, exact stdout or None,
#  texts that must appear in stdout + stderr)
E2E_CASES = [
    ("files: protected only", None, ["--files", "CLAUDE.md", "data/build.gradle.kts"], 0,
     "protected\nCLAUDE.md  (/CLAUDE.md)\ndata/build.gradle.kts  (build.gradle.kts)\n", []),
    ("files: unprotected only", None, ["--files", "README.md", "./data/src/A.kt"], 0,
     "unprotected\n", []),
    ("files: mixed", None, ["--files", "README.md", "docs/epics/new.md", "data/src/A.kt"], 0,
     "protected\ndocs/epics/new.md  (/docs/epics/)\n", []),
    ("files: none", None, ["--files"], 0, "unprotected\n", []),
    ("diff: unprotected branch", None, ["--base", "main"], 0, "unprotected\n", []),
    ("diff: mixed branch", None, ["--base", "main", "--branch", "mixed"], 0,
     "protected\nCLAUDE.md  (/CLAUDE.md)\n", []),
    ("diff: renamed out of a protected path", None, ["--base", "main", "--branch", "rename"], 0,
     "protected\ndocs/epics/plan.md  (/docs/epics/)\n", []),
    ("diff: bad base ref", None, ["--base", "no-such-ref"], 2, "", ["git diff", "failed"]),
    ("classify: unsupported syntax is an error", "!/CLAUDE.md @ali-roozbahani\n",
     ["--files", "CLAUDE.md"], 2, "", ["unsupported CODEOWNERS syntax", "negation"]),
    ("validate: OK", None, ["--validate"], 0, None, ["OK, 4 patterns"]),
    ("validate: negation", GOOD_CODEOWNERS + "!/CLAUDE.md @ali-roozbahani\n", ["--validate"], 1,
     None, ["CODEOWNERS:6: '!/CLAUDE.md': negation ('!') is not supported"]),
    ("validate: escaped character", GOOD_CODEOWNERS + "/README\\.md @ali-roozbahani\n",
     ["--validate"], 1, None, ["CODEOWNERS:6: '/README\\.md': escaped characters"]),
    ("validate: character class", GOOD_CODEOWNERS + "/[R]EADME.md @ali-roozbahani\n",
     ["--validate"], 1, None, ["CODEOWNERS:6: '/[R]EADME.md': character classes"]),
    ("validate: '**' inside a segment", GOOD_CODEOWNERS + "/data/src** @ali-roozbahani\n",
     ["--validate"], 1, None, ["CODEOWNERS:6: '/data/src**': '**' must be a whole path segment"]),
    ("validate: other owner", GOOD_CODEOWNERS + "/README.md @someone-else\n", ["--validate"], 1,
     None, ["CODEOWNERS:6: '/README.md': owner '@someone-else' is not @ali-roozbahani"]),
    ("validate: no owner", GOOD_CODEOWNERS + "/README.md\n", ["--validate"], 1,
     None, ["CODEOWNERS:6: '/README.md': no owner"]),
    ("validate: duplicate pattern", GOOD_CODEOWNERS + "/CLAUDE.md @ali-roozbahani\n",
     ["--validate"], 1, None, ["CODEOWNERS:6: '/CLAUDE.md': duplicate pattern (also on line 3)"]),
    ("validate: matches no tracked file", GOOD_CODEOWNERS + "/missing/ @ali-roozbahani\n",
     ["--validate"], 1, None, ["CODEOWNERS:6: '/missing/': matches no tracked file",
                               "FAILED, 1 problem(s)"]),
    # Patterns that protect a file before it exists: only those in the settings' not_yet_tracked_patterns.
    ("validate: a listed pattern may match no tracked file",
     GOOD_CODEOWNERS + "".join(f"{p} @ali-roozbahani\n" for p in CASE_NOT_YET_TRACKED),
     ["--validate"], 0, None, [f"OK, {4 + len(CASE_NOT_YET_TRACKED)} patterns"]),
    ("validate: an unlisted pattern that matches no tracked file",
     GOOD_CODEOWNERS + "lint.xml @ali-roozbahani\ndetekt-baseline.xml @ali-roozbahani\n",
     ["--validate"], 1, None, ["CODEOWNERS:7: 'detekt-baseline.xml': matches no tracked file",
                               "FAILED, 1 problem(s)"]),
    ("validate: an anchored variant of a listed pattern is not listed",
     GOOD_CODEOWNERS + "/lint.xml @ali-roozbahani\n", ["--validate"], 1, None,
     ["CODEOWNERS:6: '/lint.xml': matches no tracked file", "FAILED, 1 problem(s)"]),
    ("missing CODEOWNERS", "", ["--files", "CLAUDE.md"], 2, "", ["CODEOWNERS not found"]),
    # Ownerless lines: the five reference skill files only, after the line they override.
    ("ownerless: reference skills are unprotected", REF_CODEOWNERS, ["--files"] + REF_SKILLS, 0,
     "unprotected\n", []),
    ("ownerless: every Markdown file in the five folders, one level down too, is unprotected",
     REF_CODEOWNERS, ["--files"] + REF_FILES, 0, "unprotected\n", []),
    ("ownerless: a file that is not Markdown in the five folders is protected",
     REF_CODEOWNERS, ["--files"] + REF_NON_MARKDOWN, 0,
     "protected\n" + "".join(f"{f}  ({pattern})\n"
                             for pattern, f in zip(UNOWNED_PATTERNS * 2, REF_NON_MARKDOWN)), []),
    ("ownerless: a Markdown file next to a script is unprotected, the script is not",
     REF_CODEOWNERS, ["--files", REF_FILES[0], REF_NON_MARKDOWN[0]], 0,
     f"protected\n{REF_NON_MARKDOWN[0]}  ({UNOWNED_PATTERNS[0]})\n", []),
    ("ownerless: .MD, .md.sh and a name without a suffix are not Markdown",
     REF_CODEOWNERS, ["--files", ".claude/skills/tm-ios/A.MD", ".claude/skills/tm-ios/a.md.sh",
                      ".claude/skills/tm-ios/README"], 0,
     "protected\n" + "".join(f".claude/skills/tm-ios/{n}  ({UNOWNED_PATTERNS[0]})\n"
                             for n in ("A.MD", "a.md.sh", "README")), []),
    ("ownerless: a CLAUDE.md or .gitignore inside a reference folder stays protected",
     REF_CODEOWNERS + "CLAUDE.md @ali-roozbahani\n.gitignore @ali-roozbahani\n",
     ["--files", ".claude/skills/tm-ios/CLAUDE.md", ".claude/skills/tm-testing/a/.gitignore"], 0,
     "protected\n.claude/skills/tm-ios/CLAUDE.md  (CLAUDE.md)\n"
     ".claude/skills/tm-testing/a/.gitignore  (.gitignore)\n", []),
    ("ownerless: a file under tm-robustness/ is unprotected", REF_CODEOWNERS,
     ["--files", ".claude/skills/tm-robustness/SKILL.md", ".claude/skills/tm-robustness/notes.md"],
     0, "unprotected\n", []),
    ("ownerless: tm-robustness/CLAUDE.md stays protected",
     REF_CODEOWNERS + "CLAUDE.md @ali-roozbahani\n",
     ["--files", ".claude/skills/tm-robustness/CLAUDE.md"], 0,
     "protected\n.claude/skills/tm-robustness/CLAUDE.md  (CLAUDE.md)\n", []),
    ("ownerless: a sibling folder of tm-robustness stays protected", REF_CODEOWNERS,
     ["--files", ".claude/skills/tm-robustness-extra/SKILL.md"], 0,
     "protected\n.claude/skills/tm-robustness-extra/SKILL.md  (/.claude/)\n", []),
    ("ownerless: a sixth ownerless skill folder is rejected by validate",
     REF_CODEOWNERS + "/.claude/skills/pr-workflow/\n", ["--validate"], 1, None,
     ["CODEOWNERS:12: '/.claude/skills/pr-workflow/': no owner (only these patterns may have none",
      "FAILED, 1 problem(s)"]),
    ("ownerless: a sixth ownerless skill folder is an error in classification",
     REF_CODEOWNERS + "/.claude/skills/pr-workflow/\n",
     ["--files", ".claude/skills/pr-workflow/SKILL.md"], 2, "",
     ["unsupported CODEOWNERS syntax", "'/.claude/skills/pr-workflow/': no owner"]),
    ("ownerless: the unanchored form of a folder is rejected too",
     REF_CODEOWNERS + "tm-ios/\n", ["--validate"], 1, None,
     ["CODEOWNERS:12: 'tm-ios/': no owner", "FAILED, 2 problem(s)"]),
    ("ownerless: the rest of .claude/ stays protected", REF_CODEOWNERS, ["--files"] + OTHER_CLAUDE,
     0, "protected\n" + "".join(f"{f}  (/.claude/)\n" for f in OTHER_CLAUDE), []),
    ("ownerless: reference skill plus CLAUDE.md", REF_CODEOWNERS,
     ["--files", REF_SKILLS[0], "CLAUDE.md"], 0, "protected\nCLAUDE.md  (/CLAUDE.md)\n", []),
    ("ownerless: diff of a reference skill only", REF_CODEOWNERS,
     ["--base", "main", "--branch", "skill"], 0, "unprotected\n", []),
    ("ownerless: validate OK", REF_CODEOWNERS, ["--validate"], 0, None, ["OK, 10 patterns"]),
    ("ownerless: /shared/ rejected by validate", REF_CODEOWNERS + "/shared/\n", ["--validate"], 1,
     None, ["CODEOWNERS:12: '/shared/': no owner (only these patterns may have none",
            "FAILED, 1 problem(s)"]),
    ("ownerless: /shared/ is an error in classification", REF_CODEOWNERS + "/shared/\n",
     ["--files", "shared/A.kt"], 2, "", ["unsupported CODEOWNERS syntax", "'/shared/': no owner"]),
    ("ownerless: line before /.claude/ flagged by validate",
     GOOD_CODEOWNERS + UNOWNED_PATTERNS[0] + "\n/.claude/ @ali-roozbahani\n", ["--validate"], 1,
     None, [f"CODEOWNERS:6: '{UNOWNED_PATTERNS[0]}': ownerless line is overridden by line 7 "
            "('/.claude/')", "FAILED, 1 problem(s)"]),
    ("ownerless: line before /.claude/ unprotects nothing",
     GOOD_CODEOWNERS + UNOWNED_PATTERNS[0] + "\n/.claude/ @ali-roozbahani\n",
     ["--files", REF_SKILLS[0]], 0, f"protected\n{REF_SKILLS[0]}  (/.claude/)\n", []),
    ("ownerless: a reference skill line with a foreign owner too",
     REF_CODEOWNERS.replace(UNOWNED_PATTERNS[1] + "\n",
                            UNOWNED_PATTERNS[1] + " @ali-roozbahani @someone-else\n"),
     ["--validate"], 1, None, [f"CODEOWNERS:8: '{UNOWNED_PATTERNS[1]}': owner '@someone-else' is "
                               "not @ali-roozbahani", "FAILED, 1 problem(s)"]),
]

# The same in projects with other settings: (name, settings text, or None for no settings file, CODEOWNERS text, args, exit
# code, exact stdout or None, texts that must appear in stdout + stderr).
OTHER_SETTINGS = settings_text("shop-owner", ["/.claude/skills/pr-workflow/"])
OTHER_CODEOWNERS = ("/CLAUDE.md @shop-owner\n/.claude/ @shop-owner\n/.claude/skills/pr-workflow/\n")
SETTINGS_CASES = [
    ("settings: their own open folder is unprotected, this project's are not", OTHER_SETTINGS, OTHER_CODEOWNERS,
     ["--files", ".claude/skills/pr-workflow/SKILL.md", REF_SKILLS[0]], 0,
     f"protected\n{REF_SKILLS[0]}  (/.claude/)\n", []),
    ("settings: an open folder is open for Markdown only", OTHER_SETTINGS, OTHER_CODEOWNERS,
     ["--files", ".claude/skills/pr-workflow/x.sh"], 0,
     "protected\n.claude/skills/pr-workflow/x.sh  (/.claude/skills/pr-workflow/)\n", []),
    ("settings: validate OK with their owner", OTHER_SETTINGS, OTHER_CODEOWNERS, ["--validate"], 0, None, ["OK, 3 patterns"]),
    ("settings: this project's owner is another one there", OTHER_SETTINGS, OTHER_CODEOWNERS + "/README.md @ali-roozbahani\n",
     ["--validate"], 1, None, ["CODEOWNERS:4: '/README.md': owner '@ali-roozbahani' is not @shop-owner"]),
    ("settings: a line of this project's folders may not be ownerless there", OTHER_SETTINGS,
     OTHER_CODEOWNERS + UNOWNED_PATTERNS[0] + "\n", ["--files", REF_SKILLS[0]], 2, "",
     ["unsupported CODEOWNERS syntax",
      f"'{UNOWNED_PATTERNS[0]}': no owner (only these patterns may have none: /.claude/skills/pr-workflow/)"]),
    ("settings: no open folder at all, so no ownerless line", settings_text("shop-owner", []), OTHER_CODEOWNERS,
     ["--files", "README.md"], 2, "", ["'/.claude/skills/pr-workflow/': no owner (only these patterns may have none: none"]),
    ("settings: their own pattern may match no tracked file, this project's may not",
     settings_text("shop-owner", ["/.claude/skills/pr-workflow/"], ["/later/"]),
     OTHER_CODEOWNERS + "/later/ @shop-owner\nlint.xml @shop-owner\n", ["--validate"], 1, None,
     ["CODEOWNERS:5: 'lint.xml': matches no tracked file", "FAILED, 1 problem(s)"]),
] + [
    (f"settings {kind}: {args[0]} is an error, never unprotected", text, REF_CODEOWNERS, args, 2, "",
     [f"the project's settings ({SETTINGS}) cannot be used: {reason}"])
    for kind, text, reason in (("missing", None, "is missing"), ("empty", "", "is empty"), ("malformed", "{", "malformed JSON"),
                               ("without the list", OTHER_SETTINGS.replace("open_skill_folders", "open_folders"),
                                "open_folders is an unknown key; open_skill_folders is missing"))
    for args in (["--files", "README.md"], ["--base", "main"], ["--validate"])
]


# Real paths classified against the committed .github/CODEOWNERS (the file of the repository this
# script lives in, not a fixture): (path, winning pattern, or None for unprotected). The rows are
# the decided status of each path group of docs/epics/protected-paths-review-2.md (Decisions 1
# and 5, "Path groups"). A CODEOWNERS edit that changes a row's status or winning pattern must
# change the row in the same PR. Paths need not exist: classification is by name.
PERSISTENCE = "data/src/commonMain/kotlin/dev/roozbahani/trailmetrics/data/local/"
REAL_PATH_CASES = [
    # Agent and repository configuration, docs that need the human's approval
    (".github/workflows/ci.yml", "/.github/"),
    (".github/CODEOWNERS", "/.github/"),
    (".claude/settings.json", "/.claude/"),
    (".claude/agents/pr-reviewer.md", "/.claude/"),
    (".claude/skills/pr-review/SKILL.md", "/.claude/"),
    (".claude/skills/tm-ios-extra/SKILL.md", "/.claude/"),  # a sibling folder by name prefix
    (".claude/skills/pr-workflow/SKILL.md", "/.claude/"),
    (".claude/skills/epic-orchestration/SKILL.md", "/.claude/"),
    (".claude/skills/tm-ios/CLAUDE.md", "CLAUDE.md"),  # an instruction file stays protected
    ("CLAUDE.md", "/CLAUDE.md"),
    ("docs/architecture/x.md", "/docs/architecture/"),
    ("docs/epics/protected-paths-review-2.md", "/docs/epics/"),
    # Agent instructions below the root or beside it, the root .gitignore (Decision 5)
    ("data/CLAUDE.md", "CLAUDE.md"),
    ("androidApp/feature-route/CLAUDE.md", "CLAUDE.md"),
    ("CLAUDE.local.md", "CLAUDE.local.md"),
    ("androidApp/app/CLAUDE.local.md", "CLAUDE.local.md"),
    (".mcp.json", ".mcp.json"),
    ("iosApp/.mcp.json", ".mcp.json"),
    ("androidApp/app/.claude/x", ".claude/"),
    ("androidApp/app/.claude/settings.json", ".claude/"),
    (".gitignore", "/.gitignore"),
    # The gate and its tooling
    ("scripts/pre-push-check.sh", "/scripts/pre-push-check.sh"),
    ("scripts/claude-hooks/block-git-push.sh", "/scripts/claude-hooks/"),
    ("scripts/check-protected-paths.py", "/scripts/check-protected-paths.py"),
    ("scripts/check-room-schema.sh", "/scripts/check-room-schema.sh"),
    ("scripts/check-room-schema.py", "/scripts/check-room-schema.py"),
    ("scripts/check-room-schema-fixtures/pass-main-today/expect",
     "/scripts/check-room-schema-fixtures/"),
    # Build and dependency files
    ("settings.gradle.kts", "/settings.gradle.kts"),
    ("build.gradle.kts", "build.gradle.kts"),
    ("data/build.gradle.kts", "build.gradle.kts"),
    ("gradle.properties", "/gradle.properties"),
    ("gradle/libs.versions.toml", "/gradle/"),
    ("gradlew", "/gradlew"),
    ("gradlew.bat", "/gradlew.bat"),
    ("iosApp/Packages/History/Package.swift", "Package.swift"),
    ("iosApp/Packages/History/Package.resolved", "Package.resolved"),
    ("iosApp/TrailMetrics.xcodeproj/project.pbxproj", "/iosApp/TrailMetrics.xcodeproj/"),
    # Other Gradle build scripts (Decision 5)
    ("settings.gradle", "*.gradle"),
    ("build.gradle", "*.gradle"),
    ("androidApp/app/build.gradle", "*.gradle"),
    ("buildSrc/src/main/kotlin/x.kt", "/buildSrc/"),
    ("buildSrc/build.gradle.kts", "/buildSrc/"),
    # Lint config, nested lint config (Decision 5)
    ("config/detekt/detekt.yml", "/config/detekt/"),
    ("iosApp/.swiftlint.yml", "/iosApp/.swiftlint.yml"),
    ("iosApp/Packages/History/.swiftlint.yml", ".swiftlint.yml"),
    ("lint.xml", "lint.xml"),
    ("androidApp/app/lint.xml", "lint.xml"),
    # shared/ and SharedKit, opened by S7a: their build files, nested lint config and instruction
    # files stay protected by their own lines (Decisions 2 and 3)
    ("shared/build.gradle.kts", "build.gradle.kts"),
    ("iosApp/Packages/SharedKit/Package.swift", "Package.swift"),
    ("shared/.swiftlint.yml", ".swiftlint.yml"),
    ("iosApp/Packages/SharedKit/.swiftlint.yml", ".swiftlint.yml"),
    ("shared/CLAUDE.md", "CLAUDE.md"),
    # .gitignore at any depth: a nested one can un-ignore what the root one ignores
    ("androidApp/feature-route/.gitignore", ".gitignore"),
    ("iosApp/.gitignore", ".gitignore"),
    ("shared/.gitignore", ".gitignore"),
    ("iosApp/Packages/SharedKit/.gitignore", ".gitignore"),
    # Unprotected: the reference skills, product code (shared/ and SharedKit sources since S7a, the
    # persistence paths since S7b), the ratchet-guarded floors, the board
    (".claude/skills/tm-ios/SKILL.md", None),
    (".claude/skills/tm-android/SKILL.md", None),
    (".claude/skills/tm-kmp-shared/SKILL.md", None),
    (".claude/skills/tm-testing/SKILL.md", None),
    (".claude/skills/tm-testing/compose-ui-tests.md", None),  # reference files
    (".claude/skills/tm-testing/references/deep.md", None),   # one level down
    (".claude/skills/tm-ios/extra.md", None),
    (".claude/skills/tm-android/extra.md", None),
    (".claude/skills/tm-kmp-shared/extra.md", None),
    # Anything that is not Markdown in these folders stays protected (executable surface)
    (".claude/skills/tm-ios/run.sh", "/.claude/skills/tm-ios/"),
    (".claude/skills/tm-android/scripts/x.py", "/.claude/skills/tm-android/"),
    (".claude/skills/tm-kmp-shared/icon.png", "/.claude/skills/tm-kmp-shared/"),
    (".claude/skills/tm-testing/settings.json", "/.claude/skills/tm-testing/"),
    ("androidApp/feature-route/src/main/kotlin/x.kt", None),
    ("domain/src/commonMain/kotlin/x.kt", None),
    (PERSISTENCE + "mapper/x.kt", None),
    (PERSISTENCE + "repository/x.kt", None),
    ("iosApp/Packages/History/Sources/History/x.swift", None),
    ("config/kover-floors.properties", None),
    ("BOARD.md", None),
    ("README.md", None),
    ("shared/src/commonMain/kotlin/dev/roozbahani/trailmetrics/shared/x.kt", None),
    ("shared/src/iosMain/kotlin/dev/roozbahani/trailmetrics/shared/x.kt", None),
    ("shared/src/iosMain/kotlin/dev/roozbahani/trailmetrics/shared/di/KoinHelper.kt", None),
    ("shared-uitest/src/iosMain/kotlin/dev/roozbahani/trailmetrics/uitest/testsupport/"
     "SwiftTestSupport.kt", None),
    ("shared-uitest/src/iosTest/kotlin/dev/roozbahani/trailmetrics/uitest/testsupport/"
     "SwiftTestSupportTest.kt", None),
    ("shared/README.md", None),
    ("iosApp/Packages/SharedKit/Sources/SharedKit/x.swift", None),
    ("iosApp/Packages/SharedKit/Sources/SharedKit/SharedKit.swift", None),
    ("data/src/androidMain/kotlin/dev/roozbahani/trailmetrics/data/local/database/x.kt", None),
    (PERSISTENCE + "dao/ActivityDao.kt", None),
    (PERSISTENCE + "dao/TrackingSessionPlanDao.kt", None),
    (PERSISTENCE + "entity/ActivityEntity.kt", None),
    (PERSISTENCE + "database/DatabaseBuilder.kt", None),
    (PERSISTENCE + "repository/TrackingSessionStoreImpl.kt", None),
    ("data/src/commonTest/kotlin/dev/roozbahani/trailmetrics/data/local/repository/"
     "TrackingSessionStoreImplTest.kt", None),
    ("data/src/commonTest/kotlin/dev/roozbahani/trailmetrics/data/local/database/"
     "FrozenDatabaseVersions.kt", None),
    ("data/src/commonTest/kotlin/dev/roozbahani/trailmetrics/data/local/database/ConvertersTest.kt", None),
    # The schema of the database (owner decision of 2026-11-16): the agent never merges a change of it,
    # so these are protected although the rest of the persistence code is open.
    (PERSISTENCE + "database/TrailMetricsDatabase.kt", "/" + PERSISTENCE + "database/TrailMetricsDatabase.kt"),
    (PERSISTENCE + "database/Migrations.kt", "/" + PERSISTENCE + "database/Migrations.kt"),
    # A converter's stored form exports no schema file and bumps no version (owner decision, after #313).
    (PERSISTENCE + "database/Converters.kt", "/" + PERSISTENCE + "database/Converters.kt"),
    ("data/schemas/dev.roozbahani.trailmetrics.data.local.database.TrailMetricsDatabase/1.json",
     "/data/schemas/"),
    ("data/schemas/dev.roozbahani.trailmetrics.data.local.database.TrailMetricsDatabase/5.json",
     "/data/schemas/"),
]


def real_path_problems(script_dir):
    """Returns (output lines, number of failed rows) for REAL_PATH_CASES."""
    path = script_dir.parent / CODEOWNERS
    if not path.is_file():
        return [f"    FAIL {path} not found"], len(REAL_PATH_CASES)
    try:
        rules, problems, _ = load_rules(script_dir.parent)
    except RuntimeError as error:
        return [f"    FAIL {error}"], len(REAL_PATH_CASES)
    lines = [f"    FAIL {problem}" for problem in problems]
    failed = 0
    for file, expected in REAL_PATH_CASES:
        actual = protecting_pattern(rules, file)
        ok = actual == expected and not problems
        failed += not ok
        want = f"protected ({expected})" if expected else "unprotected"
        got = f"protected ({actual})" if actual else "unprotected"
        lines.append(f"    {'ok  ' if ok else 'FAIL'} {file!r:60} expected {want}"
                     + ("" if actual == expected else f", got {got}"))
    return lines, failed


def git(repo, *args):
    subprocess.run(["git", "-C", str(repo), "-c", "user.name=self-test",
                    "-c", "user.email=self-test@example.invalid", "-c", "commit.gpgsign=false",
                    "-c", "gc.auto=0", "-c", "maintenance.auto=false"]
                   + list(args), check=True, capture_output=True)


def make_repo(repo, codeowners, settings):
    """main holds TRACKED and the settings; branch `unprotected` edits README.md, `mixed` edits README.md and
    CLAUDE.md, `skill` edits the first reference skill, `rename` moves docs/epics/plan.md to
    notes/plan.md."""
    git(repo, "init", "-q")
    git(repo, "checkout", "-q", "-b", "main")
    for name in TRACKED:
        (repo / name).parent.mkdir(parents=True, exist_ok=True)
        (repo / name).write_text(f"{name}\n", encoding="utf-8")
    if codeowners:
        (repo / CODEOWNERS).parent.mkdir(exist_ok=True)
        (repo / CODEOWNERS).write_text(codeowners, encoding="utf-8")
    else:
        (repo / CODEOWNERS).unlink()  # TRACKED created it as a placeholder
    if settings is not None:
        (repo / SETTINGS).parent.mkdir(parents=True)
        (repo / SETTINGS).write_text(settings, encoding="utf-8")
    git(repo, "add", "-A")
    git(repo, "commit", "-q", "-m", "base")
    for branch, edits in [("mixed", ["README.md", "CLAUDE.md"]), ("skill", REF_SKILLS[:1]),
                          ("unprotected", ["README.md"])]:
        git(repo, "checkout", "-q", "-b", branch, "main")
        for name in edits:
            (repo / name).write_text("changed\n", encoding="utf-8")
        git(repo, "commit", "-q", "-am", branch)
    git(repo, "checkout", "-q", "-b", "rename", "main")
    (repo / "notes").mkdir()
    git(repo, "mv", "docs/epics/plan.md", "notes/plan.md")
    git(repo, "commit", "-q", "-m", "rename")
    git(repo, "checkout", "-q", "unprotected")


def remove_scratch(path, rmtree=shutil.rmtree, sleep=time.sleep, attempts=5):
    """Removes a scratch directory, as scripts/check-skill-rule-changes.py does. Only `Directory not
    empty` (ENOTEMPTY) is retried, after 0.2 seconds: something may still be writing into it (one CI
    run of that script failed this way; the writer is unknown). Any other error is raised at once.
    When every attempt fails, the error names the path and what is left under it (at most 50
    relative paths), so a CI log shows it."""
    for attempt in range(attempts):
        if attempt:
            sleep(0.2)
        try:
            rmtree(path)
            return
        except OSError as error:
            if error.errno != errno.ENOTEMPTY:
                raise
            last = error
    left = []
    for root, dirs, files in os.walk(path):
        dirs.sort()
        left += [os.path.relpath(os.path.join(root, name), path) for name in dirs + sorted(files)]
        if len(left) > 50:
            break
    shown = ", ".join(left[:50]) + (", ..." if len(left) > 50 else "")
    raise OSError(errno.ENOTEMPTY, f"cannot remove {path} after {attempts} attempts ({last}); "
                                   f"still present: {shown or 'nothing'}") from last


def fake_rmtree(errors, always=False):
    """An rmtree that raises `errors` one per call, then succeeds, or with `always` keeps raising
    the last one. Returns it and the list of paths it was called with."""
    calls = []

    def rmtree(path):
        calls.append(path)
        if len(calls) <= len(errors) or always:
            raise errors[min(len(calls), len(errors)) - 1]
    return rmtree, calls


def enotempty():
    return OSError(errno.ENOTEMPTY, os.strerror(errno.ENOTEMPTY))


def check_retries_then_succeeds():
    rmtree, calls = fake_rmtree([enotempty(), enotempty()])
    sleeps = []
    try:
        remove_scratch("/scratch/x", rmtree=rmtree, sleep=sleeps.append)
    except OSError as error:
        return f"raised {error!r}"
    if len(calls) != 3 or len(sleeps) != 2:
        return f"{len(calls)} rmtree calls and {len(sleeps)} sleeps, expected 3 and 2"
    return ""


def check_gives_up_and_names_what_is_left():
    tmp = tempfile.mkdtemp(prefix="tm-protected-paths-left-")
    try:
        (Path(tmp) / ".git").mkdir()
        (Path(tmp) / ".git" / "gc.pid").write_text("1\n")
        rmtree, _ = fake_rmtree([enotempty()], always=True)
        try:
            remove_scratch(tmp, rmtree=rmtree, sleep=lambda _: None)
        except OSError as error:
            message = str(error)
            if error.errno != errno.ENOTEMPTY or tmp not in message \
                    or os.path.join(".git", "gc.pid") not in message:
                return f"error does not name the path and the file left: {message!r}"
            return ""
        return "returned, expected an OSError"
    finally:
        shutil.rmtree(tmp)


def check_other_error_raised_at_once():
    rmtree, calls = fake_rmtree([PermissionError(errno.EACCES, os.strerror(errno.EACCES))])
    sleeps = []
    try:
        remove_scratch("/scratch/x", rmtree=rmtree, sleep=sleeps.append)
    except PermissionError:
        if len(calls) != 1 or sleeps:
            return f"{len(calls)} rmtree calls and {len(sleeps)} sleeps, expected 1 and 0"
        return ""
    except OSError as error:
        return f"raised {error!r}, expected the PermissionError"
    return "returned, expected the PermissionError"


REMOVE_SCRATCH_CASES = [
    ("ENOTEMPTY twice, then removed: returns after 2 sleeps", check_retries_then_succeeds),
    ("ENOTEMPTY every time: raises, naming the path and what is left",
     check_gives_up_and_names_what_is_left),
    ("PermissionError: raised at once, no sleep", check_other_error_raised_at_once),
]


# (name, {file: text}, the files that the problems name). `/scripts/owned.sh`, `/scripts/pair.sh` and the engine have a line.
GATE_OWNERS = f"/{GATE_ENGINE} @o\n/scripts/owned.sh @o\n/scripts/pair.sh @o\n"
GATE_FILES = {"scripts/owned.sh": "", "scripts/open.sh": "", "scripts/lib/open.sh": "", "scripts/pair.sh": "", "scripts/pair.py": ""}
GATE_CASES = [
    ("no gate: nothing to check", {}, []),
    ("a protected script passes", {GATE_ENGINE: "scripts/owned.sh --check\n"}, []),
    ("an unprotected script of the engine", {GATE_ENGINE: "scripts/owned.sh\nscripts/open.sh\n"}, ["scripts/open.sh"]),
    ("an unprotected script of the steps file",
     {GATE_ENGINE: "scripts/owned.sh\n", GATE_SOURCES[1]: 'run_step "x" scripts/open.sh\n'}, ["scripts/open.sh"]),
    ("a script named through GATE_SCRIPTS_DIR, quoted or in braces",
     {GATE_ENGINE: '"$GATE_SCRIPTS_DIR/open.sh" x\n"${GATE_SCRIPTS_DIR}"/lib/open.sh\n'}, ["scripts/lib/open.sh", "scripts/open.sh"]),
    ("the .py beside a script counts with it", {GATE_ENGINE: "scripts/pair.sh\n"}, ["scripts/pair.py"]),
    ("a comment and a file that does not exist do not count",
     {GATE_ENGINE: "  # scripts/open.sh\nscripts/owned.sh\nscripts/not-there.sh\n"}, []),
    ("a longer path or name is not the script", {GATE_ENGINE: "scripts/owned.sh\nmy-scripts/open.sh\nscripts/open.sh_old\n"}, []),
    ("an engine that names no script is a problem", {GATE_ENGINE: "echo hello\n"}, [GATE_ENGINE]),
]


def gate_case_problem(files, expected):
    """What is wrong with one of GATE_CASES, or an empty text."""
    rules, problems = parse_codeowners(GATE_OWNERS, "owners", Settings("@o", [], []))
    with tempfile.TemporaryDirectory(prefix="tm-protected-paths-") as tmp:
        files = {**GATE_FILES, **files}
        for name, text in files.items():
            (Path(tmp) / name).parent.mkdir(parents=True, exist_ok=True)
            (Path(tmp) / name).write_text(text, encoding="utf-8")
        found = gate_script_problems(Path(tmp), rules, list(files))
    actual = [problem.split(":")[0] for problem in found]
    return "" if actual == expected and not problems else f"found {found}, expected {expected}"


def self_test(script_dir):
    failed = total = 0
    print("--- the gate's scripts")
    for name, files, expected in GATE_CASES:
        total += 1
        problem = gate_case_problem(files, expected)
        failed += bool(problem)
        print(f"    {'FAIL' if problem else 'ok  '} {name}" + (f": {problem}" if problem else ""))

    print("--- remove_scratch (injected rmtree and sleep)")
    for name, check in REMOVE_SCRATCH_CASES:
        total += 1
        problem = check()
        failed += bool(problem)
        print(f"    {'FAIL' if problem else 'ok  '} {name}" + (f": {problem}" if problem else ""))

    print("--- matcher")
    for pattern, path, expected in MATCH_CASES:
        total += 1
        actual = bool(compile_pattern(pattern).match(path))
        status = "ok  " if actual == expected else "FAIL"
        failed += actual != expected
        print(f"    {status} {pattern!r:24} {path!r:44} expected {expected}, got {actual}")
    for pattern, expected in SYNTAX_CASES:
        total += 1
        problem = syntax_problem(pattern) or ""
        ok = expected in problem
        failed += not ok
        print(f"    {'ok  ' if ok else 'FAIL'} {pattern!r:24} rejected: {problem or 'NOT REJECTED'}")

    print("--- end to end (scripts/check-protected-paths.sh in a temporary git repo)")
    entry = script_dir / "check-protected-paths.sh"
    cases = [(case[0], CASE_SETTINGS) + case[1:] for case in E2E_CASES]
    for name, settings, codeowners, args, exit_code, stdout, contains in cases + SETTINGS_CASES:
        total += 1
        args = list(args)
        branch = "unprotected"
        if "--branch" in args:
            index = args.index("--branch")
            branch = args[index + 1]
            del args[index:index + 2]
        tmp = tempfile.mkdtemp(prefix="tm-protected-paths-")
        try:
            repo = Path(tmp)
            make_repo(repo, GOOD_CODEOWNERS if codeowners is None else codeowners, settings)
            git(repo, "checkout", "-q", branch)
            env = dict(os.environ, LC_ALL="C")
            # The settings cases name no tree: it is the one of the current directory.
            where = [] if name.startswith("settings") else ["--root", str(repo)]
            result = subprocess.run(["bash", str(entry)] + where + args, cwd=None if where else str(repo),
                                    capture_output=True, text=True, env=env)
        finally:
            remove_scratch(tmp)
        output = result.stdout + result.stderr
        errors = []
        if result.returncode != exit_code:
            errors.append(f"exit {result.returncode}, expected {exit_code}")
        if stdout is not None and result.stdout != stdout:
            errors.append(f"stdout {result.stdout!r}, expected {stdout!r}")
        errors += [f"missing: {c}" for c in contains if c not in output]
        failed += bool(errors)
        print(f"    {'FAIL' if errors else 'ok  '} {name}: exit {result.returncode}")
        print("".join(f"         | {line}\n" for line in output.splitlines()), end="")
        print("".join(f"         SELF-TEST FAIL: {e}\n" for e in errors), end="")

    print(f"--- real paths (the committed {CODEOWNERS})")
    lines, real_failed = real_path_problems(script_dir)
    print("\n".join(lines))
    total += len(REAL_PATH_CASES)
    failed += real_failed

    print(f"check-protected-paths self-test: {total - failed}/{total} cases passed")
    return 1 if failed else 0


def main(argv):
    script_dir = Path(__file__).resolve().parent
    root = None
    mode, base, files = "classify", DEFAULT_BASE, None
    args = list(argv)
    while args:
        arg = args.pop(0)
        if arg == "--base" and args and mode == "classify" and files is None:
            base = args.pop(0)
        elif arg == "--files" and mode == "classify" and base == DEFAULT_BASE:
            files = []
            while args and not args[0].startswith("--"):
                files.append(args.pop(0))
        elif arg == "--validate" and mode == "classify":
            mode = "validate"
        elif arg == "--self-test" and mode == "classify":
            mode = "self-test"
        elif arg == "--root" and args:
            root = Path(args.pop(0)).resolve()
        else:
            print(f"{USAGE} (got '{arg}')", file=sys.stderr)
            return 2
    if mode != "classify" and (base != DEFAULT_BASE or files is not None):
        print(f"{USAGE} (--base and --files only classify)", file=sys.stderr)
        return 2
    if mode == "self-test":
        return self_test(script_dir)
    if root is None:
        try:
            root = current_root()
        except (RuntimeError, OSError) as error:
            print(f"check-protected-paths: {error}", file=sys.stderr)
            return 2
    if mode == "validate":
        return run_validate(root)
    return run_classify(root, base, files)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
