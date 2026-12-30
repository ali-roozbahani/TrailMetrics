#!/usr/bin/env bash
# Change classification: does a diff need the full CI and gate run, or only the checks that always run?
# A diff is `light` when none of its files can affect a build or its tests. This script is the one place that decides it.
# CI's plan job calls it with --github, the local gate with --base. It holds the mechanism only: which files are light,
# heavy, a test source or of one platform is in the project's rules, config/workflow/scope.json, each with its reason
# (see "The rules").
#
#   scripts/classify-changes.sh --base <ref>       files of `git diff --no-renames <ref> HEAD`
#   scripts/classify-changes.sh --files <path>...  classify the given paths instead
#   scripts/classify-changes.sh --github           CI: `pull_request` classifies the diff from PR_BASE_SHA to HEAD, and a
#                                                  `push` (to main) the diff from PUSH_BEFORE_SHA
#                                                  (`github.event.before`) to HEAD, each base fetched if missing by
#                                                  scripts/ci/pr-base.sh, with the same rules; a force push
#                                                  (PUSH_FORCED=true), a push without a usable before commit,
#                                                  workflow_dispatch and an epic PR (below) are always full. A full diff
#                                                  then gets its CI platform (below). Writes
#                                                  `decision=<light|a platform's id|full>` to $GITHUB_OUTPUT and the
#                                                  result to $GITHUB_STEP_SUMMARY.
#   scripts/classify-changes.sh --self-test        run the cases in scripts/classify-changes-fixtures/
#   --ci           (before --base or --files) classify as CI does: the gate-only scripts are light
#   --ui-scope     (before --base or --files) print which platform's UI tests the diff needs, instead of
#                  light or full (see "UI scope" below)
#   --ci-platform  (before --base or --files) print which platform's CI build job the diff needs, instead of
#                  light or full, as --github reads it (see "CI platform" below); implies --ci
#   --test-scope   (before --base or --files) print whether every changed file is a test source and which tests
#                  then run, instead of light or full (see "Test scope" below); not with --ui-scope or --github
#   --ui-select    (before --base or --files) print which UI-test classes a branch's diff maps to, instead
#                  of light or full (see "UI selection" below); not with --ui-scope, --test-scope or --github
#   --ui-basic     (before --base or --files) print whether the diff has only files that call for a few basic UI tests,
#                  and which, instead of light or full (see "Basic UI tests" below); with no other mode
#   --ui-classes   (alone) check that every UI-test class of HEAD is in a list of ui_selection (see "UI selection" below)
#   --root <dir>   (first) the repository to classify, instead of the one found as "Which project" says
#
# --base compares two trees (`<ref>` and HEAD), so <ref> is the merge-base (the gate) or the
# PR's base SHA (CI, where HEAD is the PR's merge commit). --no-renames lists both paths of a
# rename, so a source file renamed into a light folder still counts as source.
#
# Output (read by the callers, keep it stable): the first line is `light` or `full`. For
# `light`, one line per file as `<file>  (<allowlist entry>)`. For `full`, one line per file
# that made it full as `<file>  (not on the allowlist)`, `<file>  (heavy script: <entry>)` or
# `<file>  (heavy file: <entry>)`, or one line `(no file list: <reason>)`.
# Exit 0 for both; exit 2 for a usage error, for a --github run that could not write its output, and
# for a --github run in which a check of the settings' `classifier_checks` failed or is missing (stdout still starts with
# `full`, the decision written is `full`, and the CI step fails).
#
# Fail safe: `light` only when the rules and the file list were read without an error, the list is not empty, every
# file in it matches an allowlist entry and none matches a heavy-script or heavy-file entry. Anything else is
# `full`. Callers treat anything but exit 0 with a first line of exactly `light` as `full` too.
#
# Which project. The rules, the platforms and the diff come from the working tree of one project: the repository of
# --root <dir> when it is given (and never another one when that has no rules); else the repository of the current
# directory when it has the folder config/workflow/; else the repository this script is in. The platforms are those of
# config/workflow/project.json, read through scripts/lib/project-config.sh; a rule names a platform by its id.
#
# Rules that cannot be used. A missing, empty or malformed scope.json (or one that is a link), a duplicate, unknown or
# missing key, a wrong type, an empty text, an entry of no supported form, a platform the project does not have, settings
# that project-config.sh refuses, no python3: the answer is `full`, `ui-scope: both`, `ci-platform: both`, `full` for the
# test scope and the UI selection, each with the one line `(no file list: <reason>)` and exit 0, as for a file list that
# cannot be read. --github writes `decision=full`.
#
# The rules (config/workflow/scope.json). An object; `reason`, `why` and `comment` (a text or a list of texts) may be in
# every object and decide nothing. In every list the first entry that matches wins.
#   allowlist                 the files that cannot affect a build; without it everything is full
#   heavy_scripts             the files that stay full although the allowlist has them, for the gate and for CI: what a build
#                             or test step starts, or what decides this classification
#   gate_only_heavy_scripts   those that only the local gate runs: full for the gate, light for CI ("Gate or CI")
#   heavy_files               like heavy_scripts, for files that are no script
#   ui_scope, ci_platform     { "rules": [...] }, see "UI scope" and "CI platform"
#   test_scope                { "runners": [...], "rules": [...] }, see "Test scope"
#   ui_selection              see "UI selection"
#   ui_basic                  see "Basic UI tests"
# The three heavy lists have to be there (they may be empty): a lost one would make a heavy file light. Without one of the
# others the answer is the strict one, both or full. An entry of the first four lists is a text or { "path": <text> } in
# one of three forms, compared literally:
#   <dir>/**   every path that starts with `<dir>/`
#   *<suffix>  every path whose file name (after the last `/`) ends with <suffix>, at any depth
#   <path>     exactly that path
# The other rules have path patterns, compared folder by folder: `**` is any number of folders, none too, and at the end
# everything below; a `*` in a name is any text in it, so `*` alone is any one name; `{word}` is a name that the rule's
# `values` give: a list of names, or "*" for any name of A-Z, a-z, 0-9, `_` and `-`. Everything else is literal.
#
# Heavy wins. A heavy entry wins over the allowlist, so a folder of tooling scripts can be light while the ones a build step
# starts are not. A check of the project (`classifier_checks` of the settings) fails when something that those
# steps start is not on the list, so a script added later is not missed silently; `--github` runs first, in their order,
# the checks that `classifier_checks` of config/workflow/project.json names (repository paths, each run as
# `<root>/<path> --root <root>`), and none when the list is empty. Settings that cannot be read run none: the answer is then
# full anyway ("Rules that cannot be used").
#
# Gate or CI. A script can be one that only the local gate runs (gate_only_heavy_scripts):
# full for the gate (`--base`, `--files`: the default, the stricter reading) and light for CI (`--github`, or `--ci` with
# `--base`/`--files`), where no build job runs it. The reading is chosen by the caller,
# never by the diff, and an error or an unknown mode is the stricter one.
#
# The words of a scope. A diff's scope is the union of its files' scopes, in one word: `none`; the id of a platform, when it
# needs exactly that one and the project has others; else `both`, which means every platform of the project. So with one
# platform `both` and that platform mean the same, and the word is always `both`; with three or more, two of them are
# `both` too (more than needed, never less); with no platform a light file is `none` and any other file `both`.
#
# UI scope (`--ui-scope`, read by the gate). The first line is `ui-scope: <a platform's id|both|none>`, then one line per
# file as `<file>  (<scope>)`. A rule has `paths` (patterns) or `when` (`light`: on the allowlist and not heavy; `heavy`: a
# heavy script or file), and its `scope`: a platform's id, `both` or `none`. A file that no rule matches is `both`.
# A diff whose file list cannot be read exactly (the cases that make the classification `(no file list: ...)`)
# is `both`. Callers treat anything but a first line with exactly one of these words as `both`.
#
# CI platform (`--ci-platform`, and `--github` for a full diff). The
# first line is `ci-platform: <a platform's id|both|none>`, then one line per file as `<file>  (<scope>)`. It decides
# which of CI's build jobs a full push of main needs: `--github` writes `decision=<id>` (only that platform's job
# runs) or `decision=full` (all of them). The rules have the form of the UI scope's and are read as CI reads the
# classification (`--ci`).
# `--github` prints the first line of this answer after its own result lines (whose first line stays light or full).
# Fail safe as the other modes: a diff whose file list cannot be read exactly is `both`, and `--github` writes
# `full` for any answer but exactly `ci-platform: <id>`. workflow_dispatch, an epic PR, a
# force push, a push without a usable before commit and a failed heavy-scripts check stay `full` without a platform.
#
# Test scope (`--test-scope`, read by the gate when the decision is not light). The first line is `test-only` or `full`.
#   test-only: every changed file is a test source. Then one line per thing to run, `<runner>: <word>`, the runners in the
#     order of `runners`, each word once in the order of the diff, then one line per file as `<file>  (<label>)`. The gate
#     runs those tests and skips the builds and the UI suites.
#   full: one line per file as `<file>  (<label>)`, or one line `(no file list: <reason>)`.
# A rule has `paths`, `values` for the `{word}`s in them, `run` (runner: words, with `{word}` filled in) and the `label` of
# the output line. A rule without `run`, and a file that no rule matches, is `full`.
# A diff is test-only only when every file is; one file that is not makes it full (a mixed diff). Fail safe as the
# light/full decision: an error, an unreadable or empty list, or a bad entry is `full`. Callers treat anything but
# exit 0 with a first line of exactly `test-only` and at least one runner's line as `full`.
#
# UI selection (`--ui-select`, read by the gate when the UI suite of the selection's `platform` runs anyway; for an epic
# subtask, and since the owner decision of 2026-12-23 for an ordinary branch too). The first line is `select` or `full`.
#   select: every changed file maps to a feature, is a UI-test class of the lists, or cannot affect the platform's UI tests
#     (its UI scope is `none` or another platform), and at least one is of the first two kinds. Then one line per UI-test
#     class to run, `class: <target>/<Class>` (those of `always` first, in every selection, then the classes of the features
#     in the order of the rules, then the changed ones, each once), then one line `left-out: <target>/<Class>` per class
#     that the full suite would run and this selection does not, then one line per file as `<file>  (<label>)`.
#   full: one line per file as `<file>  (<label>)`, or one line `(no file list: <reason>)`, or, when every file maps but
#     the lists do not match HEAD's UI-test sources, a line `(no selection: <reason>)` before the file lines.
# The rules name the `platform`, the test `target`, its `folder`, the `file_suffix` of a class file, the classes that
# `always` run and those that `never` do (the full suite leaves them out too), and per feature its `name`, its `path`, its
# `classes` and its `label`. A class is written as its file below the folder, without the suffix; the class has the file's
# name. It is listed under every feature whose screen it uses, whatever its folder is. Two features select the union of
# their classes; a mapped and an unmapped path (a mixed diff) is `full`.
# Before it answers `select`, the classifier checks the lists against HEAD's tree: every listed class file is there and
# declares its class, and every UI-test class of the folder is in a list. A UI-test class is a file that matches `test_files`
# or, with a `base_class`, one that declares a class of it. A class added, renamed or removed without the lists is a `full`
# answer with its reason (fail safe), never a class left out; `--ui-classes` makes the same check alone, exit 1 with the
# reason, and is a part of the gate and of the self-test. Fail safe as the other modes: an error, an unreadable or empty
# list is `full`. Callers treat anything but exit 0 with a first line of exactly `select` and well formed `class:` lines
# (those of `always` among them) as `full`.
#
# Basic UI tests (`--ui-basic`, read by the gate for a branch whose UI scope is `both`; owner decision of 2026-12-23). The
# first line is `basic` or `full`.
#   basic: every changed file is an entry of the rules' `paths` (the gate's own scripts, tooling and settings) or has the UI
#     scope `none`, and at least one is such an entry. Then one line per UI test to run, `<platform id>: <test>`, for every
#     platform of the project, then one line per file as `<file>  (basic)` or `<file>  (none)`.
#   full: one line per file as `<file>  (<basic|none|full>)`, or one line `(no file list: <reason>)`.
# The rules have `paths` (entries in the form of the allowlist's) and `tests`: for every platform of the project a list of at
# least one test, as that platform's runner takes it. A file that is no entry and has another UI scope than `none`, a script
# that runs the UI tests among them, makes the answer `full`. Fail safe as the other modes: an error, an unreadable or empty
# list, or no `ui_basic` in the rules is `full`. Callers treat anything but exit 0 with a first line of exactly `basic` and at
# least one well formed test for every platform as `full`.
#
# Bash 3.2 (macOS /bin/bash) compatible; needs git and python3 (standard library only).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT=""    # the repository to classify (--root, or default_root)

SETTINGS_FOLDER="config/workflow"
RULES_FILE="$SETTINGS_FOLDER/scope.json"

# Who is classifying: `gate` (the default: the local gate, --files, --base) or `ci` (--github, or --ci).
CLASSIFY_FOR=gate

# What is printed instead of the light/full decision (see the section of that name in the header).
UI_SCOPE_MODE=0
CI_PLATFORM_MODE=0
TEST_SCOPE_MODE=0
UI_BASIC_MODE=0
UI_SELECT_MODE=0

# The program that reads and checks the rules and answers for one list of files. Arguments: the rules file, its name in a
# message, the repository, gate or ci, the ids of the platforms (separated by spaces), the file with the NUL-separated
# paths, the mode, and optionally a second mode and the file for its answer (so that --github reads the rules once).
# Exit 0 with the answer on stdout, or 3 with the reason. The mode `class-files` is the self-test's: it prints every class
# file of the UI selection and its class. No single quote in it: it is a single-quoted string, so it needs no temporary file.
# shellcheck disable=SC2016 # Python, not shell
ENGINE='
import json, os, re, sys

NOTES = ("reason", "why", "comment")
NAME = re.compile(r"[A-Za-z0-9_-]+")
WORD = re.compile(r"[A-Za-z0-9_.:-]+")
UI_TEST = re.compile(r"[A-Za-z0-9_][A-Za-z0-9_./-]*")
CLASS = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")
HOLE = re.compile(r"\{([a-z]+)\}")
EMPTY = "full\n(no file list: the list of changed files is empty)\n"


class Bad(Exception):
    pass


# --- the form of the rules

def quoted(value):
    return json.dumps(value, ensure_ascii=False)


def text(value, where, form=None, what=""):
    if not isinstance(value, str):
        raise Bad(where + " is not a string")
    if not value.strip():
        raise Bad(where + " is an empty string")
    if value != value.strip() or not value.isprintable():
        raise Bad(where + " has a control character, or a blank at one end")
    if form is not None and not form.fullmatch(value):
        raise Bad(where + " is not " + what + ": " + quoted(value))
    return value


def items(value, where, may_be_empty=True):
    if not isinstance(value, list):
        raise Bad(where + " is not a list")
    if not value and not may_be_empty:
        raise Bad(where + " is an empty list")
    return [(where + "[" + str(index) + "]", item) for index, item in enumerate(value)]


def fields(value, where, required, optional=()):
    """Checks the keys of an object and its notes."""
    if not isinstance(value, dict):
        raise Bad((where or "the file") + " is not an object")
    at = where + "." if where else ""
    for key, item in value.items():
        if key in NOTES:
            for place, note in items(item, at + key) if isinstance(item, list) else [(at + key, item)]:
                text(note, place)
        elif key not in required and key not in optional:
            raise Bad(at + key + " is an unknown key")
    for key in required:
        if key not in value:
            raise Bad(at + key + " is missing")


def entry(value, where, kind):
    """An entry of the allowlist or of a heavy list: (its text, how it matches, the text to compare)."""
    if isinstance(value, dict):
        fields(value, where, ("path",))
        where, value = where + ".path", value["path"]
    text(value, where)
    if value.endswith("/**"):
        how, part, bad = "below", value[:-2], value.startswith("/")
    elif value.startswith("*"):
        how, part, bad = "name", value[1:], len(value) == 1 or "/" in value
    else:
        how, part, bad = "is", value, value.startswith("/")
    if bad or any(c in part for c in "*?["):
        raise Bad(kind + " entry " + value + " has no supported form")
    return value, how, part


def entries(data, key, kind):
    return [entry(item, where, kind) for where, item in items(data.get(key, []), key)]


def pattern(value, where):
    """A path pattern as the list of its names."""
    parts = text(value, where).split("/")
    for part in parts:
        simple = part == "**" or HOLE.fullmatch(part) or (part.count("*") <= 1 and not re.search(r"[?\[\]{}\\]", part))
        if part in ("", ".", "..") or not simple:
            raise Bad(where + " has no supported form: " + quoted(value))
    return parts


def patterns(rule, where):
    return [pattern(item, place) for place, item in items(rule["paths"], where + ".paths", False)]


def scope_rules(data, key, platforms):
    if key not in data:
        return []
    fields(data[key], key, ("rules",))
    rules = []
    for where, rule in items(data[key]["rules"], key + ".rules"):
        fields(rule, where, ("scope",), ("paths", "when"))
        if ("paths" in rule) == ("when" in rule):
            raise Bad(where + " needs either paths or when")
        when = text(rule["when"], where + ".when", re.compile("light|heavy"), "light or heavy") if "when" in rule else None
        scope = text(rule["scope"], where + ".scope")
        if scope not in ("both", "none") and scope not in platforms:
            raise Bad(where + ".scope is not both, none or the id of a platform of the project: " + quoted(scope))
        rules.append((patterns(rule, where) if when is None else [], when, scope))
    return rules


def fill(value, found):
    return HOLE.sub(lambda hole: found[hole.group(1)], value)


def test_rules(data):
    """The runners in their order, and the rules."""
    if "test_scope" not in data:
        return [], []
    scope, rules = data["test_scope"], []
    fields(scope, "test_scope", ("runners", "rules"))
    runners = [text(item, where, NAME, "a name") for where, item in items(scope["runners"], "test_scope.runners")]
    for where, rule in items(scope["rules"], "test_scope.rules"):
        fields(rule, where, ("paths", "label"), ("values", "run"))
        paths, values, run = patterns(rule, where), {}, {}
        given = rule.get("values", {})
        fields(given, where + ".values", (), tuple(given) if isinstance(given, dict) else ())
        for key, names in given.items():
            place = where + ".values." + key
            values[key] = names if names == "*" else [text(n, at, NAME, "a name") for at, n in items(names, place, False)]
        for parts in paths:
            if {part[1:-1] for part in parts if HOLE.fullmatch(part)} != set(values):
                raise Bad(where + ": the words in {} of each of its paths are not the keys of its values")
        label = text(rule["label"], where + ".label")
        texts = [label]
        if "run" in rule:
            fields(rule["run"], where + ".run", (), runners)
            for runner in [key for key in rule["run"] if key not in NOTES]:
                run[runner] = [text(w, at) for at, w in items(rule["run"][runner], where + ".run." + runner, False)]
                texts += run[runner]
                for word in run[runner]:
                    if not WORD.fullmatch(HOLE.sub("x", word)):
                        raise Bad(where + ".run." + runner + " is not a list of plain words: " + quoted(word))
            if not run:
                raise Bad(where + ".run is empty")
        for item in texts:
            if not set(HOLE.findall(item)) <= set(values) or re.search(r"[{}]", HOLE.sub("", item)):
                raise Bad(where + " has a word in {} that its values do not have: " + quoted(item))
        rules.append((paths, values, run, label))
    return runners, rules


def class_list(value, where, may_be_empty):
    found = []
    for at, item in items(value, where, may_be_empty):
        parts = text(item, at).split("/")
        if not all(NAME.fullmatch(part) for part in parts) or not CLASS.fullmatch(parts[-1]):
            raise Bad(at + " is not a class file below the folder: " + quoted(item))
        found.append(item)
    return found


def selection_rules(data, platforms):
    if "ui_selection" not in data:
        return None
    rules, names = data["ui_selection"], set()
    fields(rules, "ui_selection", ("platform", "target", "folder", "file_suffix", "test_files", "always", "features"),
           ("base_class", "never"))
    if text(rules["platform"], "ui_selection.platform") not in platforms:
        raise Bad("ui_selection.platform is not the id of a platform of the project: " + quoted(rules["platform"]))
    text(rules["target"], "ui_selection.target", NAME, "a name")
    if any("*" in part or "{" in part for part in pattern(rules["folder"], "ui_selection.folder")):
        raise Bad("ui_selection.folder is not a folder: " + quoted(rules["folder"]))
    text(rules["file_suffix"], "ui_selection.file_suffix", re.compile(r"(\.[A-Za-z0-9]+)+"), "a file suffix")
    test_files = pattern(rules["test_files"], "ui_selection.test_files")
    if any("{" in part for part in test_files):
        raise Bad("ui_selection.test_files has a word in {}, which only a test scope has")
    if "base_class" in rules:
        text(rules["base_class"], "ui_selection.base_class", CLASS, "the name of a class")
    class_list(rules["always"], "ui_selection.always", True)
    never = class_list(rules.get("never", []), "ui_selection.never", True)
    features = []
    for where, rule in items(rules["features"], "ui_selection.features"):
        fields(rule, where, ("name", "path", "classes", "label"))
        name = text(rule["name"], where + ".name", NAME, "a name")
        if name in names:
            raise Bad(where + ".name is there twice: " + quoted(name))
        names.add(name)
        path = pattern(rule["path"], where + ".path")
        if any("{" in part for part in path):
            raise Bad(where + " has a word in {}, which only a test scope has")
        classes = class_list(rule["classes"], where + ".classes", False)
        for item in classes:
            if item in never:
                raise Bad(where + ".classes has a class of ui_selection.never: " + quoted(item))
        features.append((name, path, classes, text(rule["label"], where + ".label")))
    return dict(rules, features=features, never=never, test_files=test_files)


def basic_rules(data, platforms):
    """The entries, and the tests of each platform; without them no diff is basic."""
    if "ui_basic" not in data:
        return [], {}
    rules, tests = data["ui_basic"], {}
    fields(rules, "ui_basic", ("paths", "tests"))
    items(rules["paths"], "ui_basic.paths", False)
    fields(rules["tests"], "ui_basic.tests", platforms)
    for platform in platforms:
        where = "ui_basic.tests." + platform
        tests[platform] = [text(item, at, UI_TEST, "a UI test") for at, item in items(rules["tests"][platform], where, False)]
    return [entry(item, where, "basic") for where, item in items(rules["paths"], "ui_basic.paths")], tests


def no_duplicates(pairs):
    found = {}
    for key, value in pairs:
        if key in found:
            raise Bad("duplicate key " + quoted(key))
        found[key] = value
    return found


def no_constant(name):
    raise Bad("malformed JSON: " + name + " is not a JSON value")


class Rules:
    def __init__(self, path, platforms):
        if not os.path.lexists(path):
            raise Bad("is missing")
        if os.path.islink(path) or not os.path.isfile(path):
            raise Bad("is not a regular file")
        with open(path, "rb") as handle:
            raw = handle.read()
        if not raw.strip():
            raise Bad("is empty")
        try:
            data = json.loads(raw.decode("utf-8"), object_pairs_hook=no_duplicates, parse_constant=no_constant)
        except UnicodeDecodeError:
            raise Bad("malformed JSON: not UTF-8")
        except (ValueError, RecursionError) as error:
            raise Bad("malformed JSON: " + str(error))
        # A missing heavy list would make a heavy file light, so these have to be there.
        fields(data, "", ("heavy_scripts", "gate_only_heavy_scripts", "heavy_files"),
               ("allowlist", "ui_scope", "ci_platform", "test_scope", "ui_selection", "ui_basic"))
        for platform in platforms:
            if platform in ("both", "none", "light", "full"):
                raise Bad("cannot be used: a platform of the project has the id " + platform + ", a word of the answers")
        self.platforms = platforms
        self.heavy_scripts = entries(data, "heavy_scripts", "heavy-script")
        self.gate_only = entries(data, "gate_only_heavy_scripts", "heavy-script")
        self.heavy_files = entries(data, "heavy_files", "heavy-file")
        self.allowlist = entries(data, "allowlist", "allowlist")
        self.scopes = {"ui-scope": scope_rules(data, "ui_scope", platforms),
                       "ci-platform": scope_rules(data, "ci_platform", platforms)}
        self.runners, self.tests = test_rules(data)
        self.selection = selection_rules(data, platforms)
        self.basic, self.basic_tests = basic_rules(data, platforms)


# --- matching

def first_entry(found, path):
    """The text of the first entry that matches the path, or None."""
    for value, how, part in found:
        if how == "below":
            hit = len(path) > len(part) and path.startswith(part)
        elif how == "name":
            hit = path.rsplit("/", 1)[-1].endswith(part)
        else:
            hit = path == part
        if hit:
            return value
    return None


def match(parts, names, values):
    """The words that the names of a path give to the {word}s of a pattern, or None when it does not match."""
    if not parts:
        return None if names else {}
    part, rest = parts[0], parts[1:]
    if part == "**":
        if not rest:
            return {} if "/".join(names) else None
        for skipped in range(len(names)):
            found = match(rest, names[skipped:], values)
            if found is not None:
                return found
        return None
    if not names:
        return None
    name, word = names[0], {}
    if part[0] == "{":
        allowed = values[part[1:-1]]
        if not (NAME.fullmatch(name) if allowed == "*" else name in allowed):
            return None
        word = {part[1:-1]: name}
    elif "*" in part:
        start, end = part.split("*")
        if not name or len(name) < len(start) + len(end) or not (name.startswith(start) and name.endswith(end)):
            return None
    elif name != part:
        return None
    found = match(rest, names[1:], values)
    if found is None or any(found.get(key, value) != value for key, value in word.items()):
        return None
    return dict(found, **word)


def first_match(paths, path, values=None):
    names = path.split("/")
    for parts in paths:
        found = match(parts, names, values or {})
        if found is not None:
            return found
    return None


# --- the answers

def classified(rules, paths, reader):
    """(path, its heavy entry or None, the kind of that entry, its allowlist entry or None) per path."""
    for path in paths:
        kind, allowed = "heavy script", None
        heavy = first_entry(rules.heavy_scripts, path)
        if heavy is None and reader != "ci":
            heavy = first_entry(rules.gate_only, path)
        if heavy is None:
            heavy = first_entry(rules.heavy_files, path)
            if heavy is not None:
                kind = "heavy file"
        if heavy is None:
            allowed = first_entry(rules.allowlist, path)
        yield path, heavy, kind, allowed


def decision(files):
    light, full = [], []
    for path, heavy, kind, allowed in files:
        if heavy is not None:
            full.append(path + "  (" + kind + ": " + heavy + ")\n")
        elif allowed is not None:
            light.append(path + "  (" + allowed + ")\n")
        else:
            full.append(path + "  (not on the allowlist)\n")
    return "full\n" + "".join(full) if full else "light\n" + "".join(light)


def one_word(scopes, platforms):
    """The union of scopes in one word (the header, The words of a scope)."""
    needed = set(scopes) - {"none"}
    if not needed:
        return "none"
    return needed.pop() if len(needed) == 1 and len(platforms) > 1 else "both"


def file_scope(rules, mode, path, heavy, allowed):
    """The scope of one file, by the first rule that matches."""
    for paths, when, scope in rules.scopes[mode]:
        if when == "heavy":
            hit = heavy is not None
        elif when == "light":
            hit = heavy is None and allowed is not None
        else:
            hit = first_match(paths, path) is not None
        if hit:
            return scope
    return "both"


def scope_answer(rules, mode, files):
    lines, scopes = [], set()
    for path, heavy, _, allowed in files:
        scope = file_scope(rules, mode, path, heavy, allowed)
        scopes.add(scope)
        lines.append(path + "  (" + one_word([scope], rules.platforms) + ")\n")
    return mode + ": " + one_word(scopes, rules.platforms) + "\n" + "".join(lines)


def basic_answer(rules, files):
    lines, kinds = [], set()
    for path, heavy, _, allowed in files:
        if file_scope(rules, "ui-scope", path, heavy, allowed) == "none":
            kind = "none"
        else:
            kind = "full" if first_entry(rules.basic, path) is None else "basic"
        kinds.add(kind)
        lines.append(path + "  (" + kind + ")\n")
    if "full" in kinds or "basic" not in kinds or not rules.basic_tests:
        return "full\n" + "".join(lines)
    tests = [platform + ": " + test + "\n" for platform in rules.platforms for test in dict.fromkeys(rules.basic_tests[platform])]
    return "basic\n" + "".join(tests + lines)


def test_answer(rules, paths):
    lines, only_tests = [], True
    run = {runner: [] for runner in rules.runners}
    for path in paths:
        label, words = "in no test-only rule", {}
        for where, values, wanted, says in rules.tests:
            found = first_match(where, path, values)
            if found is not None:
                label = fill(says, found)
                words = {runner: [fill(word, found) for word in wanted[runner]] for runner in wanted}
                break
        lines.append(path + "  (" + label + ")\n")
        only_tests = only_tests and bool(words)
        for runner in words:
            run[runner] += [word for word in words[runner] if word not in run[runner]]
    if not only_tests:
        return "full\n" + "".join(lines)
    wanted = [runner + ": " + word + "\n" for runner in rules.runners for word in run[runner]]
    return "test-only\n" + "".join(wanted + lines)


def git(root, *args, **more):
    import subprocess
    source = {"input": more["data"]} if more else {"stdin": subprocess.DEVNULL}
    done = subprocess.run(["git", "-C", root] + list(args), stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, **source)
    return done.stdout if done.returncode == 0 else None


def file_contents(root, paths):
    """{path: its bytes in HEAD}, without those that cannot be read."""
    wanted = "".join("HEAD:" + path + "\n" for path in paths).encode("utf-8")
    out, found = git(root, "cat-file", "--batch", data=wanted) or b"", {}
    for path in paths:
        head, _, out = out.partition(b"\n")
        words = head.split(b" ")
        if len(words) == 3 and words[2].isdigit():
            size = int(words[2])
            if words[1] == b"blob" and len(out) > size:
                found[path] = out[:size]
            out = out[size + 1:]
    return found


def listed_classes(selection):
    """Every class of the lists, those that a selection can run first, each once."""
    found = selection["always"] + [item for feature in selection["features"] for item in feature[2]] + selection["never"]
    return list(dict.fromkeys(found))


def stale_selection(root, selection):
    """Why the lists do not match the UI-test classes in the tree of HEAD, or None."""
    folder, suffix = selection["folder"], selection["file_suffix"]
    listed = git(root, "ls-tree", "-r", "-z", "--name-only", "HEAD", "--", folder + "/")
    if listed is None:
        return "cannot list " + folder + "/ in HEAD"
    tree = [p for p in listed.decode("utf-8", "surrogateescape").split("\0") if p.endswith(suffix)]
    wanted = listed_classes(selection)
    # `git cat-file --batch` reads one name per line, so a file with a newline in its name cannot be read.
    contents = file_contents(root, [path for path in tree if "\n" not in path])
    for item in wanted:
        path, own = folder + "/" + item + suffix, item.rsplit("/", 1)[-1]
        if path not in tree:
            return path + " is not in HEAD"
        if path not in contents:
            return "cannot read " + path + " in HEAD"
        if not re.search(rb"(^|[^A-Za-z0-9_])class\s+" + own.encode("ascii") + rb"([^A-Za-z0-9_]|$)", contents[path]):
            return path + " does not declare class " + own
    base = selection.get("base_class")
    declared = re.compile(rb"(?:^|[^A-Za-z0-9_])class\s+([A-Za-z_][A-Za-z0-9_]*)\s*:[^{]*?(?<![A-Za-z0-9_])"
                          + base.encode("ascii") + rb"(?![A-Za-z0-9_])") if base else None
    for path in tree:
        item = path[len(folder) + 1:-len(suffix)]
        if path not in contents:
            return "cannot read " + path + " in HEAD"
        classes = [name.decode("ascii") for name in declared.findall(contents[path])] if declared else []
        if item not in wanted and (classes or first_match([selection["test_files"]], item) is not None):
            return "no list of ui_selection has the UI-test class " + item
        for name in classes:
            if name != item.rsplit("/", 1)[-1]:
                return path + " declares the UI-test class " + name + ", which needs a file of its own name"
    return None


def selection_answer(rules, files, root):
    selection, lines, chosen, changed, unmapped = rules.selection, [], [], [], False
    for path, heavy, _, allowed in files:
        label = None
        if selection:
            inside = path.startswith(selection["folder"] + "/") and path.endswith(selection["file_suffix"])
            item = path[len(selection["folder"]) + 1:-len(selection["file_suffix"])] if inside else None
            if file_scope(rules, "ui-scope", path, heavy, allowed) not in ("both", selection["platform"]):
                label = "no effect on the UI tests of " + selection["platform"]
            elif item in listed_classes(selection) and item not in selection["never"]:
                label = "a UI-test class: it runs"
                changed.append(item)
            else:
                for feature in selection["features"]:
                    if first_match([feature[1]], path) is not None:
                        label = feature[3]
                        chosen.append(feature[0])
                        break
        if label is None:
            label, unmapped = "no map entry: the full suite", True
        lines.append(path + "  (" + label + ")\n")
    if unmapped or not (chosen or changed):
        return "full\n" + "".join(lines)
    stale = stale_selection(root, selection)
    if stale is not None:
        return "full\n(no selection: " + stale + ")\n" + "".join(lines)
    classes = selection["always"] + [item for feature in selection["features"] if feature[0] in chosen for item in feature[2]]
    classes = list(dict.fromkeys(classes + changed))
    left_out = [item for item in listed_classes(selection) if item not in classes and item not in selection["never"]]
    told = [(word, item) for word, items_ in (("class", classes), ("left-out", left_out)) for item in items_]
    return "select\n" + "".join(word + ": " + selection["target"] + "/" + item.rsplit("/", 1)[-1] + "\n"
                                for word, item in told) + "".join(lines)


def class_files(selection):
    classes = listed_classes(selection) if selection else []
    base = selection.get("base_class", "") if selection else ""
    return "".join(selection["folder"] + "/" + c + selection["file_suffix"] + "\t" + c.rsplit("/", 1)[-1] + "\t" + base + "\n"
                   for c in classes)


def classes_answer(selection, root):
    """Are the lists of the selection those of the tree of HEAD?"""
    if not selection:
        return "ok (the rules have no UI selection)\n"
    stale = stale_selection(root, selection)
    return "ok " + str(len(listed_classes(selection))) + " UI-test classes, each in a list\n" if stale is None else "problem " + stale + "\n"


def answer(rules, mode, paths, reader, root):
    if mode == "class-files":
        return class_files(rules.selection)
    if mode == "ui-classes":
        return classes_answer(rules.selection, root)
    if not paths:
        return EMPTY
    if mode == "decision":
        return decision(classified(rules, paths, reader))
    if mode in rules.scopes:
        return scope_answer(rules, mode, classified(rules, paths, reader))
    if mode == "ui-basic":
        return basic_answer(rules, classified(rules, paths, reader))
    if mode == "test-scope":
        return test_answer(rules, paths)
    if mode == "ui-select":
        return selection_answer(rules, classified(rules, paths, reader), root)
    raise Bad("unknown mode " + mode)


def main(path, shown, root, reader, platforms, listed, mode, second="", second_file=""):
    try:
        try:
            rules = Rules(path, platforms.split())
        except Bad as error:
            raise Bad(shown + ": " + str(error))
        except OSError as error:
            raise Bad(shown + ": cannot be read: " + str(error.strerror or error))
        with open(listed, "rb") as handle:
            paths = [raw.decode("utf-8", "surrogateescape") for raw in handle.read().split(b"\0")[:-1]]
        output = answer(rules, mode, paths, reader, root).encode("utf-8", "surrogateescape")
        if second:
            with open(second_file, "wb") as handle:
                handle.write(answer(rules, second, paths, reader, root).encode("utf-8", "surrogateescape"))
        code = 0
    except Exception as error:
        why = str(error) if isinstance(error, Bad) else type(error).__name__ + ": " + str(error)
        output, code = " ".join(why.split()).encode("utf-8", "backslashreplace"), 3
    sys.stdout.buffer.write(output)
    sys.stdout.buffer.flush()
    return code


sys.exit(main(*sys.argv[1:]))
'

# The repository to classify when --root is not given (the header, "Which project").
default_root() {
    local top
    top="$(unset GIT_DIR GIT_WORK_TREE; git rev-parse --show-toplevel 2>/dev/null)"
    if [ -n "$top" ] && { [ -e "$top/$SETTINGS_FOLDER" ] || [ -L "$top/$SETTINGS_FOLDER" ]; }; then
        printf '%s\n' "$top"
    else
        (cd "$SCRIPT_DIR/.." && pwd)
    fi
}

# load_settings: finds the project of $ROOT and reads its platforms (PLATFORMS: one line `<id> <label> <build job>` each,
# separated by tabs; PLATFORM_IDS: the ids in one line) and its classifier checks (CLASSIFIER_CHECKS: one repository path
# per line), once per process. Returns 1 with SETTINGS_REASON set when the settings cannot be used; every answer is then
# the fail-safe one.
SETTINGS_STATE=""
SETTINGS_REASON=""
PLATFORMS=""
PLATFORM_IDS=""
CLASSIFIER_CHECKS=""
load_settings() {
    local reader="$SCRIPT_DIR/lib/project-config.sh" id rest
    case "$SETTINGS_STATE" in ok) return 0 ;; failed) return 1 ;; esac
    SETTINGS_STATE=failed
    if [ ! -f "$reader" ]; then
        SETTINGS_REASON="scripts/lib/project-config.sh is missing"
        return 1
    fi
    # shellcheck source=scripts/lib/project-config.sh
    if ! . "$reader" 2>/dev/null || ! declare -F project_config_load project_config_platforms >/dev/null; then
        SETTINGS_REASON="scripts/lib/project-config.sh cannot be used"
        return 1
    fi
    if ! project_config_load "$ROOT" 2>/dev/null || ! PLATFORMS="$(project_config_platforms 2>/dev/null)" \
        || ! CLASSIFIER_CHECKS="$(project_config_list classifier_checks 2>/dev/null)"; then
        SETTINGS_REASON="${PROJECT_CONFIG_REASON:-the settings of the project cannot be read}"
        return 1
    fi
    while IFS=$'\t' read -r id rest; do
        [ -z "$id" ] || PLATFORM_IDS="$PLATFORM_IDS${PLATFORM_IDS:+ }$id"
    done <<<"$PLATFORMS"
    SETTINGS_STATE=ok
}

# The mode that the options chose.
current_mode() {
    if [ "$UI_SCOPE_MODE" -eq 1 ]; then echo ui-scope
    elif [ "$CI_PLATFORM_MODE" -eq 1 ]; then echo ci-platform
    elif [ "$TEST_SCOPE_MODE" -eq 1 ]; then echo test-scope
    elif [ "$UI_SELECT_MODE" -eq 1 ]; then echo ui-select
    elif [ "$UI_BASIC_MODE" -eq 1 ]; then echo ui-basic
    else echo decision
    fi
}

# run_engine <list file> <mode> [<second mode> <file for its answer>]: prints the engine's answer. Returns 1 and prints the
# reason when there is none.
run_engine() {
    local list="$1" out rc
    shift
    if ! load_settings; then
        printf '%s\n' "$SETTINGS_REASON"
        return 1
    fi
    out="$(python3 -I -S -c "$ENGINE" "$PROJECT_CONFIG_ROOT/$RULES_FILE" "$RULES_FILE" "$ROOT" "$CLASSIFY_FOR" "$PLATFORM_IDS" \
        "$list" "$@" 2>/dev/null)"
    rc=$?
    if [ "$rc" -eq 0 ] && [ -n "$out" ]; then
        printf '%s\n' "$out"
        return 0
    fi
    if [ "$rc" -eq 3 ] && [ -n "$out" ]; then
        printf '%s\n' "$out"
    else
        printf '%s: python3 gave no answer (exit %s)\n' "$RULES_FILE" "$rc"
    fi
    return 1
}

# Classifies the NUL-separated paths in file $1 and prints the result (format in the header). $2 and $3 (optional): a
# second mode and the file its answer goes to; the file stays away when there is no answer.
classify_list() {
    local list="$1" out
    shift
    if out="$(run_engine "$list" "$(current_mode)" "$@")"; then
        printf '%s\n' "$out"
    else
        printf 'full\n(no file list: %s)\n' "$out"
    fi
}

# Classifies `git diff --no-renames <base> HEAD` in $ROOT and prints the result. $2 and $3 as for classify_list.
classify_git() {
    local base="$1" tmp
    shift
    tmp="$(mktemp -d 2>/dev/null)" || { printf 'full\n(no file list: mktemp failed)\n'; return 0; }
    if ! git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1; then
        printf 'full\n(no file list: %s is not a git repository)\n' "$ROOT"
    elif ! git -C "$ROOT" rev-parse --verify --quiet --end-of-options "HEAD^{commit}" >/dev/null 2>&1; then
        printf 'full\n(no file list: HEAD is not a commit)\n'
    elif ! git -C "$ROOT" rev-parse --verify --quiet --end-of-options "$base^{commit}" >/dev/null 2>&1; then
        printf 'full\n(no file list: base %s is not a commit here (missing, or shallow history))\n' "$base"
    elif ! git -C "$ROOT" diff --no-ext-diff --no-renames --name-only -z --end-of-options "$base" HEAD \
            >"$tmp/list" 2>"$tmp/err"; then
        printf 'full\n(no file list: git diff failed: %s)\n' "$(head -n 1 "$tmp/err")"
    else
        classify_list "$tmp/list" "$@"
    fi
    rm -rf "$tmp"
}

# Classifies the paths given as arguments and prints the result.
classify_files() {
    local tmp
    if [ $# -eq 0 ]; then
        printf 'full\n(no file list: no files given)\n'
        return 0
    fi
    tmp="$(mktemp 2>/dev/null)" || { printf 'full\n(no file list: mktemp failed)\n'; return 0; }
    printf '%s\0' "$@" >"$tmp"
    classify_list "$tmp"
    rm -f "$tmp"
}

# An epic PR: a pull request whose head branch starts with feature/epic/ and is a
# branch of this repository (PR_HEAD_REPO equal to PR_BASE_REPO, both set), so a fork's branch of that name is not
# one. Its decision is always full, whatever the diff: CI confirms the exact head of an epic PR as it does a push of
# main.
is_epic_pr() {
    local ref="${PR_HEAD_REF:-}" head_repo="${PR_HEAD_REPO:-}" base_repo="${PR_BASE_REPO:-}"
    case "$ref" in
        feature/epic/?*) ;;
        *) return 1 ;;
    esac
    [ -n "$head_repo" ] && [ "$head_repo" = "$base_repo" ]
}

# The labels of the project's platforms, `A or B`; without the platform of id $1 when it is given.
platform_labels() {
    local id label rest out=""
    while IFS=$'\t' read -r id label rest; do
        [ -n "$id" ] && [ "$id" != "${1:-}" ] || continue
        out="$out${out:+ or }$label"
    done <<<"$PLATFORMS"
    printf '%s' "$out"
}

# The label of the platform of id $1.
platform_label() {
    local id label rest
    while IFS=$'\t' read -r id label rest; do
        [ "$id" != "$1" ] || printf '%s' "$label"
    done <<<"$PLATFORMS"
}

# CI mode (see the header). EVENT_NAME, PR_BASE_SHA, PUSH_BEFORE_SHA, PUSH_FORCED, PR_HEAD_REF, PR_HEAD_REPO and
# PR_BASE_REPO come from the workflow's env, never from interpolated event text. scripts/ci/pr-base.sh validates and
# fetches the base (a pull request's base, or a push's before commit), as it does for CI's other base-comparing steps;
# this function only words its answer.
# A push to main is classified like a pull request. Anything unsure stays
# full: a force push (the before commit need not be an ancestor), a before that is missing or all zeros, one that is not
# a commit here after the fetch, and any error. A light push run verifies nothing beyond "nothing broke".
# A full diff read from git then gets its CI platform (see "CI platform"): a platform's id when only
# that platform's build job is needed, `full` otherwise. Only a diff classified from its base gets one;
# every "always full" answer above stays `full`.
github_mode() {
    local result decision=full event="${EVENT_NAME:-}" base rc heavy_report="" heavy_failed=0 check check_out
    local platform_base="" platform_result="" platform_first tmp="" id labels
    local -a second=()
    CLASSIFY_FOR=ci
    load_settings || true    # here and not only in a subshell: the platforms and the checks are needed below
    # The project's classifier checks (in this project the completeness of the list of heavy scripts) must pass before any
    # decision is trusted (see the header). Settings that cannot be read name none, and the answer is full without them.
    while IFS= read -r check; do
        [ -n "$check" ] || continue
        if [ -f "$ROOT/$check" ] && [ -x "$ROOT/$check" ]; then
            check_out="$("$ROOT/$check" --root "$ROOT" 2>&1 </dev/null)" || heavy_failed=1
        else
            check_out="$check is missing or not executable"
            heavy_failed=1
        fi
        heavy_report="$heavy_report${heavy_report:+$'\n'}$check_out"
    done <<<"$CLASSIFIER_CHECKS"
    local base_name=PR_BASE_SHA
    [ "$event" = push ] && base_name=PUSH_BEFORE_SHA
    base="$("$SCRIPT_DIR/ci/pr-base.sh" --root "$ROOT" 2>/dev/null)"
    rc=$?
    if [ "$event" = push ] && [ "${PUSH_FORCED:-}" != false ]; then
        # Only a push GitHub reports as not forced is classified; true, empty or anything else is unsure.
        result=$'full\n(push event: a force push, or PUSH_FORCED is not false: always full)'
    else
        case "$rc" in
            0)
                # Both answers from one reading of the rules.
                tmp="$(mktemp -d 2>/dev/null)" && second=("$(CI_PLATFORM_MODE=1; current_mode)" "$tmp/platform")
                result="$(classify_git "$base" ${second[@]+"${second[@]}"})"
                platform_base="$base"
                ;;
            # Not a commit here even after the fetch: classify_git names the base it cannot read (and is full).
            1) result="$(classify_git "${!base_name:-}")" ;;
            4) result="full"$'\n'"(no file list: $base_name is not a commit SHA)" ;;
            3)
                if [ "$event" = push ]; then
                    result=$'full\n(push event without a usable before commit (missing or all zeros): always full)'
                else
                    result="full"$'\n'"(event '$event': always full)"
                fi
                ;;
            *) result="full"$'\n'"(no file list: scripts/ci/pr-base.sh exited $rc)" ;;
        esac
    fi
    [ "${result%%$'\n'*}" = "light" ] && decision=light
    if [ "$decision" = full ] && [ -n "$platform_base" ]; then
        # Without an answer of its own (no file list, no rules) the platform is as unknown as the decision.
        platform_result="$result"
        [ -z "$tmp" ] || [ ! -s "$tmp/platform" ] || platform_result="$(cat "$tmp/platform")"
        platform_first="${platform_result%%$'\n'*}"
        for id in $PLATFORM_IDS; do
            [ "$platform_first" != "ci-platform: $id" ] || decision="$id"
        done
    fi
    [ -z "$tmp" ] || rm -rf "$tmp"
    if [ "$event" = pull_request ] && is_epic_pr; then
        result="full"$'\n'"(epic pull request, head ${PR_HEAD_REF}: always full; the diff alone would be ${decision})"
        decision=full
        platform_result=""
    fi
    if [ "$heavy_failed" = 1 ]; then
        decision=full
        result="full"$'\n'"(heavy-scripts check failed: every change is full until it passes)"
        platform_result=""
    fi
    printf '%s\n' "$result"
    [ -z "$platform_result" ] || printf '%s\n' "${platform_result%%$'\n'*}"
    if [ -z "${GITHUB_OUTPUT:-}" ] || ! printf 'decision=%s\n' "$decision" >>"$GITHUB_OUTPUT"; then
        echo "classify-changes: could not write to GITHUB_OUTPUT" >&2
        return 2
    fi
    if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
        {
            printf '### Change classification: %s\n\n' "$decision"
            if [ "$decision" = light ]; then
                labels="$(platform_labels)"
                printf 'No changed file can affect the %sbuild or tests, so the heavy steps are skipped.\n\n' "$labels${labels:+ }"
            elif [ "$decision" = full ]; then
                printf 'All steps run.\n\n'
            else
                printf 'Only the %s build job runs: no changed file can affect the %s build or tests.\n\n' \
                    "$(platform_label "$decision")" "$(platform_labels "$decision")"
            fi
            printf '%s\n' "$result" | sed 's/^/    /'
            if [ -n "$platform_result" ]; then
                printf '\nCI platform:\n\n%s\n' "$platform_result" | sed 's/^/    /'
            fi
            if [ "$heavy_failed" = 1 ]; then
                printf '\nThe heavy-scripts check failed:\n\n%s\n' "$heavy_report" | sed 's/^/    /'
            fi
        } >>"$GITHUB_STEP_SUMMARY" || true
    fi
    if [ "$heavy_failed" = 1 ]; then
        # Fail the CI step (the decision above is already full and written): the list of heavy scripts
        # is incomplete, which is a defect of the repository, not of the pull request's size.
        printf '%s\n' "classify-changes: heavy-scripts check failed:" "$heavy_report" >&2
        return 2
    fi
    return 0
}

# --- Self-test -------------------------------------------------------------------------------
# Each directory in scripts/classify-changes-fixtures/ is one case:
#   changes  (optional) one change per line, fields separated by a tab: `A <path>`, `M <path>`,
#            `D <path>` or `R <old path> <new path>`. A `files/` directory next to it is copied into
#            the repository as it is before the base commit. The case runs in a temporary git
#            repository with a base commit (holding every path that is modified, deleted or
#            renamed) and a head commit (the changes applied). No changes: head is empty.
#   expect   `args: ...` (default `--base {BASE}`), `env: NAME=VALUE`, `setup: shallow` (run in
#            a depth-1 clone that lacks the base), `setup: no-repo` (run outside any git
#            repository) or `setup: ui-test-classes` (the base commit holds a stub file, declaring its
#            class, for every class of the lists of ui_selection;
#            a `files/` directory is copied after them, so it can change one), `exit: N` (default 0), `decision: light|full` (the first line of
#            stdout), `contains: text`, `absent: text`, `output: line` (a line of
#            $GITHUB_OUTPUT). `{BASE}` in args and env is the base commit's SHA.
# The base commit holds the settings of the project this script is in (config/workflow/), so these cases are about its
# rules. rules/ is about the mechanism, with small projects of its own: see "The cases of rules/".

fixture_git() {
    git -C "$1" -c user.name=classify-self-test -c user.email=self-test@example.invalid \
        -c commit.gpgsign=false -c core.hooksPath=/dev/null -c gc.auto=0 -c maintenance.auto=false "${@:2}"
}

# remove_scratch <dir>: removes a scratch directory. Only
# "Directory not empty" is retried, up to 5 attempts 0.2 s apart: something may still be writing into it (one CI run of
# another self-test failed this way; the writer is unknown). Any other error fails at once. When every attempt fails, it names
# the directory and what is left under it (at most 50 relative paths) on stderr, so a CI log shows it. SCRATCH_RM and
# SCRATCH_SLEEP stand in for rm and sleep in remove_scratch_cases.
remove_scratch() {
    local dir="$1" attempt err left
    for attempt in 1 2 3 4 5; do
        [ "$attempt" -eq 1 ] || ${SCRATCH_SLEEP:-sleep} 0.2
        if err="$(${SCRATCH_RM:-rm} -rf -- "$dir" 2>&1)"; then
            return 0
        fi
        case "$err" in
            *"irectory not empty"*) ;;
            *) printf 'cannot remove %s: %s\n' "$dir" "$err" >&2; return 1 ;;
        esac
    done
    left="$(cd "$dir" 2>/dev/null && find . -mindepth 1 | sed 's|^\./||' | LC_ALL=C sort \
        | awk 'NR <= 50 { printf "%s%s", (NR > 1 ? ", " : ""), $0 } NR == 51 { printf ", ..."; exit }')"
    printf 'cannot remove %s after 5 attempts (%s); still present: %s\n' "$dir" "$err" "${left:-nothing}" >&2
    return 1
}

# put_settings <repo> <folder>: the settings files of the folder, project.json and scope.json, become the repository's.
put_settings() {
    mkdir -p "$1/$SETTINGS_FOLDER" && cp "$2/project.json" "$2/scope.json" "$1/$SETTINGS_FOLDER/"
}

# put_class_files <repo>: a stub for every class file of the repository's UI selection, declaring
# its class (with the base class of the rules, when they name one). A line is `<path><TAB><class><TAB><base class>`.
put_class_files() {
    local repo="$1" list="$1/.git/class-files" path name base
    (ROOT="$repo" && run_engine /dev/null class-files) >"$list" || return 1
    while IFS=$'\t' read -r path name base; do
        mkdir -p "$repo/$(dirname "$path")" && printf 'final class %s%s {}\n' "$name" "${base:+: $base}" >"$repo/$path" || return 1
    done <"$list"
}

# put_classifier_checks <repo>: for each check of the repository's classifier_checks, a script at its path that runs this
# project's copy of it (which finds its own files next to it), so that --github runs the same checks as in this project.
put_classifier_checks() {
    local repo="$1" checks check
    checks="$(bash "$SCRIPT_DIR/lib/project-config.sh" --root "$repo" --list classifier_checks)" || return 1
    while IFS= read -r check; do
        [ -n "$check" ] || continue
        mkdir -p "$repo/$(dirname "$check")" \
            && printf '#!/usr/bin/env bash\nexec bash %q "$@"\n' "$SCRIPT_DIR/../$check" >"$repo/$check" \
            && chmod +x "$repo/$check" || return 1
    done <<<"$checks"
}

make_fixture_repo() {
    local repo="$1" changes="$2" setup="${3:-}" op a b
    git init -q "$repo" || return 1
    echo seed >"$repo/seed.txt"
    put_settings "$repo" "$SCRIPT_DIR/../$SETTINGS_FOLDER" || return 1
    put_classifier_checks "$repo" || return 1
    if [ "$setup" = ui-test-classes ]; then
        put_class_files "$repo" || return 1
    fi
    # files/ (optional, next to `changes`): files that exist in the base commit as they are.
    if [ -d "$(dirname "$changes")/files" ]; then
        cp -R "$(dirname "$changes")/files/." "$repo/" || return 1
    fi
    if [ -f "$changes" ]; then
        while IFS=$'\t' read -r op a b || [ -n "$op" ]; do
            case "$op" in
                # A file that `setup` or files/ already made stays as it is.
                M | D | R) mkdir -p "$repo/$(dirname "$a")" && { [ -e "$repo/$a" ] || echo "base $a" >"$repo/$a"; } || return 1 ;;
            esac
        done <"$changes"
    fi
    fixture_git "$repo" add -A && fixture_git "$repo" commit -q -m base || return 1
    if [ -f "$changes" ]; then
        while IFS=$'\t' read -r op a b || [ -n "$op" ]; do
            case "$op" in
                A) mkdir -p "$repo/$(dirname "$a")" && echo "added $a" >"$repo/$a" ;;
                M) echo "changed" >>"$repo/$a" ;;
                D) fixture_git "$repo" rm -q -- "$a" ;;
                R) mkdir -p "$repo/$(dirname "$b")" && fixture_git "$repo" mv -- "$a" "$b" ;;
                '') ;;
                *) echo "unknown change '$op'" >&2; false ;;
            esac || return 1
        done <"$changes"
    fi
    fixture_git "$repo" add -A && fixture_git "$repo" commit -q --allow-empty -m head
}

# fixture_output_has <text> <file>...: whether any of the files holds the text (fixed string). grep reads the files
# itself, with no pipe: `cat <files> | grep -q` under this script's pipefail is false when grep has its match and exits
# before cat has written everything (cat dies of SIGPIPE, exit 141). That race made a `contains:` check of a passing
# fixture fail (github-heavy-scripts-check-fails, whose stdout and stderr are both non-empty) in about 1 of 9 tries
# when 8 self-tests ran at once, and never seen when they ran one after another.
# self_test checks it on an output far larger than a pipe's buffer.
fixture_output_has() {
    local text="$1"
    shift
    grep -Fq -- "$text" "$@"
}

run_fixture() {
    local dir="$1" entry="$2" name tmp repo root base line key value
    local args="--base {BASE}" setup="" want_exit=0 want_decision="" got_exit got_decision item
    local -a envs=() contains=() absent=() outputs=() errors=() argv=() envv=()
    name="$(basename "$dir")"
    while IFS= read -r line || [ -n "$line" ]; do
        key="${line%%: *}"
        value="${line#*: }"
        case "$key" in
            args) args="$value" ;;
            env) envs+=("$value") ;;
            setup) setup="$value" ;;
            exit) want_exit="$value" ;;
            decision) want_decision="$value" ;;
            contains) contains+=("$value") ;;
            absent) absent+=("$value") ;;
            output) outputs+=("$value") ;;
        esac
    done <"$dir/expect"

    tmp="$(mktemp -d)" || return 1
    repo="$tmp/repo"
    if ! make_fixture_repo "$repo" "$dir/changes" "$setup" >"$tmp/setup.log" 2>&1; then
        echo "--- $name: SELF-TEST FAIL: could not build the fixture repository"
        sed 's/^/    /' "$tmp/setup.log"
        remove_scratch "$tmp"
        return 1
    fi
    base="$(git -C "$repo" rev-parse HEAD~1)"
    root="$repo"
    case "$setup" in
        shallow)
            root="$tmp/shallow"
            git clone -q --depth 1 "file://$repo" "$root" 2>"$tmp/setup.log" || errors+=("could not clone")
            ;;
        no-repo)
            root="$tmp/no-repo"
            mkdir "$root"
            ;;
    esac

    read -r -a argv <<<"${args//\{BASE\}/$base}"
    for item in ${envs[@]+"${envs[@]}"}; do
        envv+=("${item//\{BASE\}/$base}")
    done
    : >"$tmp/github_output"
    (cd "$tmp" && env -u EVENT_NAME -u PR_BASE_SHA -u PR_HEAD_REF -u PR_HEAD_REPO -u PR_BASE_REPO \
        GITHUB_OUTPUT="$tmp/github_output" GITHUB_STEP_SUMMARY="$tmp/summary" \
        GIT_CEILING_DIRECTORIES="$tmp" ${envv[@]+"${envv[@]}"} \
        bash "$entry" --root "$root" ${argv[@]+"${argv[@]}"}) >"$tmp/stdout" 2>"$tmp/stderr"
    got_exit=$?
    got_decision="$(head -n 1 "$tmp/stdout")"

    [ "$got_exit" = "$want_exit" ] || errors+=("exit $got_exit, expected $want_exit")
    [ -z "$want_decision" ] || [ "$got_decision" = "$want_decision" ] \
        || errors+=("decision '$got_decision', expected '$want_decision'")
    for item in ${contains[@]+"${contains[@]}"}; do
        fixture_output_has "$item" "$tmp/stdout" "$tmp/stderr" || errors+=("missing: $item")
    done
    for item in ${absent[@]+"${absent[@]}"}; do
        fixture_output_has "$item" "$tmp/stdout" "$tmp/stderr" && errors+=("unexpected: $item")
    done
    for item in ${outputs[@]+"${outputs[@]}"}; do
        grep -Fxq -- "$item" "$tmp/github_output" || errors+=("GITHUB_OUTPUT lacks: $item")
    done

    echo "--- $name (classify-changes.sh ${args}${setup:+, setup $setup}): exit $got_exit"
    cat "$tmp/stdout" "$tmp/stderr" | sed 's/^/    /'
    remove_scratch "$tmp" || errors+=("could not remove the scratch directory $tmp")
    if [ ${#errors[@]} -gt 0 ]; then
        for item in "${errors[@]}"; do echo "    SELF-TEST FAIL: $item"; done
        return 1
    fi
    return 0
}

# run_fixtures <entry> <fixture>...: every fixture, FIXTURE_JOBS at once: a case mostly waits for the processes it starts, and
# each has a repository of its own. The split is fixed (worker w runs positions w, w+jobs, ...). Prints the output of
# each case in the order of the list and returns the number of failed cases; a case that left no result is a failed one.
FIXTURE_JOBS=6
run_fixtures() {
    local entry="$1" state i w failed=0
    local -a dirs=() pids=()
    shift
    dirs=("$@")
    state="$(mktemp -d)" || { echo "    SELF-TEST FAIL: no temp directory for the fixtures"; return 1; }
    for ((w = 0; w < FIXTURE_JOBS; w++)); do
        (
            for ((i = w; i < ${#dirs[@]}; i += FIXTURE_JOBS)); do
                run_fixture "${dirs[$i]}" "$entry" >"$state/$i.out" 2>&1
                echo $? >"$state/$i.status"
            done
        ) &
        pids+=("$!")
    done
    wait "${pids[@]}"
    for ((i = 0; i < ${#dirs[@]}; i++)); do
        cat "$state/$i.out" 2>/dev/null
        case "$(cat "$state/$i.status" 2>/dev/null)" in
            0) ;;
            '') echo "    SELF-TEST FAIL: ${dirs[$i]##*/} left no result"; failed=$((failed + 1)) ;;
            *) failed=$((failed + 1)) ;;
        esac
    done
    remove_scratch "$state" || failed=$((failed + 1))
    # A function returns at most 255.
    [ "$failed" -le 255 ] || failed=255
    return "$failed"
}

# The output check of the fixtures (fixture_output_has) on a stdout whose first line holds the text and that goes on far
# past a pipe's buffer (about 1.5 MB): the old `cat stdout stderr | grep -Fq` was false here every time, because grep
# exits at line 1 and cat then dies of SIGPIPE. Also a text in the second file only, and an absent text.
output_check_case() {
    local tmp item errors=()
    tmp="$(mktemp -d)" || { echo "--- output check: SELF-TEST FAIL: mktemp failed"; return 1; }
    awk 'BEGIN { print "first-line marker"; for (i = 0; i < 40000; i++) print "padding past the pipe buffer, line " i }' \
        >"$tmp/stdout"
    printf 'second-file marker\n' >"$tmp/stderr"
    fixture_output_has "first-line marker" "$tmp/stdout" "$tmp/stderr" \
        || errors+=("a text on line 1 of a 1.5 MB output was not found")
    fixture_output_has "second-file marker" "$tmp/stdout" "$tmp/stderr" \
        || errors+=("a text in the second file was not found")
    fixture_output_has "no such marker" "$tmp/stdout" "$tmp/stderr" \
        && errors+=("an absent text was found")
    remove_scratch "$tmp" || errors+=("could not remove the scratch directory $tmp")
    echo "--- output check (contains/absent on a 1.5 MB output, no pipe)"
    if [ ${#errors[@]} -gt 0 ]; then
        for item in "${errors[@]}"; do echo "    SELF-TEST FAIL: $item"; done
        return 1
    fi
    return 0
}

# remove_scratch with a stand-in rm and sleep (SCRATCH_RM, SCRATCH_SLEEP):
# "Directory not empty" twice, then removed (3 rm calls, 2 sleeps); every time (fails, naming the
# directory and the file left); "Permission denied" (fails at once: 1 rm call, no sleep). Prints one line per case and
# returns the number of failed cases.
fake_rm() {
    local calls
    calls=$(($(cat "$FAKE_DIR/rm") + 1))
    echo "$calls" >"$FAKE_DIR/rm"
    if [ "$FAKE_RM_ERROR" = permission ]; then
        echo "rm: $3: Permission denied" >&2
        return 1
    fi
    if [ "$FAKE_RM_FAILS" = always ] || [ "$calls" -le "$FAKE_RM_FAILS" ]; then
        echo "rm: $3: Directory not empty" >&2
        return 1
    fi
}

fake_sleep() {
    echo $(($(cat "$FAKE_DIR/sleep") + 1)) >"$FAKE_DIR/sleep"
}

remove_scratch_case() {
    local name="$1" fails="$2" error="$3" want_status="$4" want_rm="$5" want_sleep="$6" target="$7" err status problem=""
    echo 0 >"$FAKE_DIR/rm"
    echo 0 >"$FAKE_DIR/sleep"
    err="$(FAKE_RM_FAILS="$fails" FAKE_RM_ERROR="$error" SCRATCH_RM=fake_rm SCRATCH_SLEEP=fake_sleep \
        remove_scratch "$target" 2>&1)"
    status=$?
    [ "$status" -eq "$want_status" ] || problem="status $status, expected $want_status"
    [ -n "$want_rm" ] && [ "$(cat "$FAKE_DIR/rm")" != "$want_rm" ] \
        && problem="${problem:+$problem; }$(cat "$FAKE_DIR/rm") rm calls, expected $want_rm"
    [ -n "$want_sleep" ] && [ "$(cat "$FAKE_DIR/sleep")" != "$want_sleep" ] \
        && problem="${problem:+$problem; }$(cat "$FAKE_DIR/sleep") sleeps, expected $want_sleep"
    if [ "$fails" = always ]; then
        case "$err" in
            *"$target"*".git/gc.pid"*) ;;
            *) problem="${problem:+$problem; }error does not name the directory and the file left: $err" ;;
        esac
    fi
    if [ -n "$problem" ]; then
        echo "    FAIL $name: $problem"
        return 1
    fi
    echo "    ok   $name"
}

remove_scratch_cases() {
    local failed=0 left
    FAKE_DIR="$(mktemp -d)" || { echo "    FAIL remove_scratch: mktemp failed"; return 3; }
    left="$FAKE_DIR/left"
    mkdir -p "$left/.git" && echo 1 >"$left/.git/gc.pid"
    echo "--- remove_scratch (stand-in rm and sleep)"
    remove_scratch_case 'ENOTEMPTY twice, then removed: returns after 2 sleeps' 2 '' 0 3 2 /scratch/x \
        || failed=$((failed + 1))
    remove_scratch_case 'ENOTEMPTY every time: fails, naming the directory and what is left' always '' 1 5 4 "$left" \
        || failed=$((failed + 1))
    remove_scratch_case 'Permission denied: fails at once, no sleep' 0 permission 1 1 0 /scratch/x \
        || failed=$((failed + 1))
    rm -rf "$FAKE_DIR"
    return "$failed"
}

# --- The cases of rules/: the mechanism, with projects of other platforms and with rules that cannot be used.
# Each folder of rules/ is a small project: its project.json and scope.json, and cases.tsv, one case per line:
#   <arguments><TAB><first line of the answer><TAB><text in the answer>
# `--github <path>...` is a push to main that adds these files; its text may also be in $GITHUB_OUTPUT or the summary.
# broken.tsv has one line per thing that can be wrong in the rules of one-platform (its first line says the form).

# rules_result <name> <problem or empty>: prints one case and counts it.
rules_result() {
    RULES_TOTAL=$((RULES_TOTAL + 1))
    if [ -z "$2" ]; then echo "    ok   $1"; return; fi
    RULES_FAILED=$((RULES_FAILED + 1))
    echo "    SELF-TEST FAIL: $1: $2"
}

# rules_repo <repo> <folder of rules/>: a repository with these settings; commit_rules_repo commits it as `base`.
rules_repo() {
    git init -q "$1" && put_settings "$1" "$2" && { ! grep -q '"ui_selection"' "$2/scope.json" || put_class_files "$1"; }
}

commit_rules_repo() {
    fixture_git "$1" add -A && fixture_git "$1" commit -q -m base && git -C "$1" tag base
}

# rules_answer <repo> <command...>: one run from a folder outside any repository, with the environment of a push whose
# before commit is the tag `base`. Sets RULES_OUT and RULES_RC; $GITHUB_OUTPUT and the summary are <repo>.out and
# <repo>.summary.
rules_answer() {
    local repo="$1"
    shift
    : >"$repo.out"
    : >"$repo.summary"
    RULES_OUT="$(cd "$RULES_TMP" && env -u PR_BASE_SHA -u PR_HEAD_REF -u PR_HEAD_REPO -u PR_BASE_REPO EVENT_NAME=push \
        PUSH_FORCED=false PUSH_BEFORE_SHA="$(git -C "$repo" rev-parse --verify --quiet base)" GITHUB_OUTPUT="$repo.out" \
        GITHUB_STEP_SUMMARY="$repo.summary" GIT_CEILING_DIRECTORIES="$RULES_TMP" "$@" 2>"$repo.err" </dev/null)"
    RULES_RC=$?
}

# rules_check <name> <repo> <first line> <text> [unread]: judges the last run. `unread`: the answer is that line and the one
# line `(no file list: ...)` with the text (and the platform's line, for --github), never more.
rules_check() {
    local repo="$2" rest="${RULES_OUT#*$'\n'}" problem=""
    [ "$RULES_RC" = 0 ] || problem="; exit $RULES_RC"
    [ "${RULES_OUT%%$'\n'*}" = "$3" ] || problem="$problem; first line '${RULES_OUT%%$'\n'*}', expected '$3'"
    printf '%s\n' "$RULES_OUT" >"$repo.stdout"
    fixture_output_has "$4" "$repo.stdout" "$repo.out" "$repo.summary" || problem="$problem; missing: $4"
    if [ "${5:-}" = unread ]; then
        rest="${rest%$'\nfull'}"
        case "$rest" in
            *$'\n'*) problem="$problem; more than the reason: $rest" ;;
            '(no file list: '*"$4"*')') ;;
            *) problem="$problem; no reason with the text: $rest" ;;
        esac
    fi
    [ ! -s "$repo.err" ] || problem="$problem; stderr: $(cat "$repo.err")"
    rules_result "$1" "${problem#; }"
}

# rules_run <repo> <arguments>: the classifier on the repository; for `--github <path>...` these files are added first.
rules_run() {
    local repo="$1" path
    local -a argv=()
    read -r -a argv <<<"$2"
    if [ "${argv[0]}" = --github ]; then
        fixture_git "$repo" checkout -q --detach base
        for path in "${argv[@]:1}"; do
            mkdir -p "$repo/$(dirname "$path")" && echo added >"$repo/$path"
        done
        fixture_git "$repo" add -A && fixture_git "$repo" commit -q -m head
        argv=(--github)
    fi
    rules_answer "$repo" bash "$RULES_ENTRY" --root "$repo" "${argv[@]}"
}

# rules_unread <name> <repo> <text of the reason>: every mode gives its fail-safe answer with this reason. The arguments are
# ones that get another answer when the rules can be read (one-platform/cases.tsv), the second and the last pair aside.
rules_unread() {
    local args first
    while IFS=$'\t' read -r args first; do
        rules_run "$2" "$args"
        rules_check "$1: $args" "$2" "$first" "$3" unread
        case "$args" in
            --github*) [ "$(cat "$2.out")" = decision=full ] || rules_result "$1: $args" "wrote '$(cat "$2.out")'" ;;
        esac
    done <<'EOT'
--files docs/a.md	full
--ci --files tools/gate.sh	full
--ui-scope --files docs/a.md	ui-scope: both
--ci-platform --files docs/a.md	ci-platform: both
--test-scope --files app/cart/a.test.ts	full
--ui-select --files app/cart/a.ts	full
--ui-basic --files tools/gate.sh	full
--github docs/a.md	full
EOT
}

# rules_ask <folder> [<option>...]: the UI scope of a file that is light in one-platform only, asked from that folder, so the
# answer says whose rules were read.
rules_ask() {
    rules_answer "$RULES_TMP/bare" bash -c 'cd "$1" && shift && exec bash "$@"' _ "$1" "$RULES_ENTRY" "${@:2}" \
        --ui-scope --files tools/a.txt
}

# Which project the rules come from, without and with --root.
rules_lookup_cases() {
    local good="$1" bare="$RULES_TMP/bare" empty="$RULES_TMP/no-rules" read="tools/a.txt  (none)" own="tools/a.txt  (both)"
    git init -q "$bare" && git init -q "$empty" && mkdir -p "$empty/$SETTINGS_FOLDER" "$good/app/deep" \
        && cp "$good/$SETTINGS_FOLDER/project.json" "$empty/$SETTINGS_FOLDER/" || rules_result "lookup" "no repositories"
    rules_ask "$good/app/deep"
    rules_check "without --root: the project of the current directory" "$bare" "ui-scope: none" "$read"
    rules_ask "$empty"
    rules_check "without --root: a project with the folder but no rules does not get another's" "$bare" "ui-scope: both" \
        "scope.json: is missing" unread
    rules_ask "$bare"
    rules_check "without --root: a repository without the folder gets this script's project" "$bare" "ui-scope: both" "$own"
    rules_ask "$RULES_TMP"
    rules_check "without --root: outside any repository it is this script's project" "$bare" "ui-scope: both" "$own"
    rules_ask "$good" --root "$bare"
    rules_check "--root: never another project's rules" "$bare" "ui-scope: both" "project.json: is missing" unread
}

# A python3 or a reader of the settings that is missing or does not work.
rules_tool_cases() {
    local repo="$1" tool name alone="$RULES_TMP/alone/scripts"
    for name in no-python bad-engine; do
        mkdir -p "$RULES_TMP/$name"
        # The system's own tools: one on the caller's PATH can be a wrapper that looks for the real tool further on PATH
        # (a Claude Code session puts one of rm first), and this folder is the whole PATH of the case.
        for tool in git mktemp dirname rm head cat; do
            ln -s "$(PATH="/usr/bin:/bin" command -v "$tool")" "$RULES_TMP/$name/$tool"
        done
    done
    printf '#!%s\ncase "$*" in *scope.json*) exit 72 ;; esac\nexec %s "$@"\n' "$BASH" "$(command -v python3)" \
        >"$RULES_TMP/bad-engine/python3"
    chmod +x "$RULES_TMP/bad-engine/python3"
    rules_answer "$repo" env PATH="$RULES_TMP/no-python" "$BASH" "$RULES_ENTRY" --root "$repo" --files docs/a.md
    rules_check "no python3" "$repo" full "python3 not found" unread
    rules_answer "$repo" env PATH="$RULES_TMP/bad-engine" "$BASH" "$RULES_ENTRY" --root "$repo" --ui-scope --files docs/a.md
    rules_check "a python3 that fails on the rules" "$repo" "ui-scope: both" "python3 gave no answer (exit 72)" unread
    mkdir -p "$alone" && cp "$RULES_ENTRY" "$alone/classify-changes.sh"
    rules_answer "$repo" bash "$alone/classify-changes.sh" --root "$repo" --files docs/a.md
    rules_check "no reader of the settings" "$repo" full "project-config.sh is missing" unread
    mkdir -p "$alone/lib" && echo 'if (' >"$alone/lib/project-config.sh"
    rules_answer "$repo" bash "$alone/classify-changes.sh" --root "$repo" --files docs/a.md
    rules_check "a reader of the settings that does not work" "$repo" full "project-config.sh cannot be used" unread
}

# rules_replace <from> <to> <text> <its replacement, - for nothing>: copies a file with the first place of the text changed.
rules_replace() {
    python3 -I -c '
import sys
source, target, old, new = sys.argv[1:]
text = open(source, encoding="utf-8").read()
if old not in text:
    sys.exit("the good rules have no " + old)
open(target, "w", encoding="utf-8").write(text.replace(old, "" if new == "-" else new, 1))' "$@"
}

# ui_classes_case <name> <exit code> <text> <repo>: one run of --ui-classes.
ui_classes_case() {
    local out rc why=""
    out="$(env -u GIT_DIR -u GIT_WORK_TREE bash "$RULES_ENTRY" --root "$4" --ui-classes 2>&1)"
    rc=$?
    { [ "$rc" = "$2" ] && [[ "$out" == *"$3"* ]]; } || why="exit $rc, wanted $2 and '$3': $out"
    rules_result "--ui-classes: $1" "$why"
}

# rule_cases <rules folder> <the classifier>: prints one line per case; sets RULES_TOTAL and RULES_FAILED.
rule_cases() {
    local rules="$1" project repo file args first text name from to one="$1/one-platform"
    RULES_TOTAL=0
    RULES_FAILED=0
    RULES_ENTRY="$2"
    echo "--- rules/ (small projects, and rules that cannot be used)"
    RULES_TMP="$(mktemp -d)" && RULES_TMP="$(cd "$RULES_TMP" && pwd -P)" || { rules_result "rules/" "mktemp failed"; return; }
    for project in "$rules"/*/; do
        name="$(basename "$project")"
        repo="$RULES_TMP/$name"
        if ! { rules_repo "$repo" "$project" && commit_rules_repo "$repo"; } >"$RULES_TMP/log" 2>&1; then
            rules_result "$name" "could not build the repository: $(cat "$RULES_TMP/log")"
            continue
        fi
        while IFS=$'\t' read -r args first text; do
            case "$args" in '' | '#'*) continue ;; esac
            rules_run "$repo" "$args"
            rules_check "$name: $args" "$repo" "$first" "$text"
        done <"$project/cases.tsv"
    done
    [ "$RULES_TOTAL" -gt 30 ] || rules_result "the cases of rules/" "only $RULES_TOTAL ran"

    # --ui-classes: the lists against the UI-test classes in HEAD, in the small projects, with a class in no list, with rules
    # that cannot be used, and in this project itself (exit 1 stops the gate and CI's self-test).
    ui_classes_case "a project without a selection" 0 "ok (the rules have no UI selection)" "$RULES_TMP/no-platform"
    repo="$RULES_TMP/ui-classes"
    { rules_repo "$repo" "$one" && commit_rules_repo "$repo"; } >/dev/null 2>&1 || rules_result "--ui-classes" "could not build the repository"
    ui_classes_case "every class in a list" 0 "ok 4 UI-test classes, each in a list" "$repo"
    echo 'final class NewFlow {}' >"$repo/e2e/tests/NewFlow.spec.ts"
    fixture_git "$repo" add -A && fixture_git "$repo" commit -q -m "a class in no list"
    ui_classes_case "a class in no list" 1 "no list of ui_selection has the UI-test class NewFlow" "$repo"
    fixture_git "$repo" rm -q e2e/tests/NewFlow.spec.ts e2e/tests/SearchPage.spec.ts && fixture_git "$repo" commit -q -m "a listed class gone"
    ui_classes_case "a listed class that is gone" 1 "e2e/tests/SearchPage.spec.ts is not in HEAD" "$repo"
    echo '{' >"$repo/$SETTINGS_FOLDER/scope.json"
    ui_classes_case "rules that cannot be read" 1 "malformed JSON" "$repo"
    ui_classes_case "this project" 0 "UI-test classes: ok" "$SCRIPT_DIR/.."

    # The files as a whole, in every mode.
    for name in missing empty malformed settings; do
        repo="$RULES_TMP/$name"
        file="$repo/$SETTINGS_FOLDER/scope.json"
        rules_repo "$repo" "$one" || rules_result "$name" "could not build the repository"
        case "$name" in
            missing) rm -f "$file"; text="$RULES_FILE: is missing" ;;
            empty) : >"$file"; text="$RULES_FILE: is empty" ;;
            malformed) head -c 300 "$one/scope.json" >"$file"; text="$RULES_FILE: malformed JSON" ;;
            settings) echo '{}' >"$repo/$SETTINGS_FOLDER/project.json"; text="$SETTINGS_FOLDER/project.json: name is missing" ;;
        esac
        commit_rules_repo "$repo"
        rules_unread "$name" "$repo" "$text"
    done

    # One thing wrong in rules that are otherwise good.
    repo="$RULES_TMP/broken"
    file="$repo/$SETTINGS_FOLDER/scope.json"
    rules_repo "$repo" "$one" || rules_result "broken.tsv" "could not build the repository"
    while IFS=$'\t' read -r name from to text; do
        case "$name" in '' | '#'*) continue ;; esac
        if ! rules_replace "$one/scope.json" "$file" "$from" "$to" 2>"$RULES_TMP/log"; then
            rules_result "$name" "$(cat "$RULES_TMP/log")"
            continue
        fi
        rules_run "$repo" "--files docs/a.md"
        rules_check "$name" "$repo" full "$text" unread
    done <"$rules/broken.tsv"
    { cat "$one/scope.json"; echo x; } >"$file"
    rules_run "$repo" "--files docs/a.md"
    rules_check "text after the object" "$repo" full "malformed JSON" unread
    printf '{"allowlist": "\377"}\n' >"$file"
    rules_run "$repo" "--files docs/a.md"
    rules_check "not UTF-8" "$repo" full "malformed JSON: not UTF-8" unread
    rm -f "$file" && ln -s "$one/scope.json" "$file"
    rules_run "$repo" "--files docs/a.md"
    rules_check "a link" "$repo" full "is not a regular file" unread
    rm -f "$file" && mkdir "$file"
    rules_run "$repo" "--files docs/a.md"
    rules_check "a folder" "$repo" full "is not a regular file" unread
    rmdir "$file"
    echo '{"heavy_scripts": [], "gate_only_heavy_scripts": [], "heavy_files": []}' >"$file"
    rules_run "$repo" "--files docs/a.md"
    rules_check "no allowlist: everything is full" "$repo" full "docs/a.md  (not on the allowlist)"
    put_settings "$repo" "$one"
    rules_replace "$one/project.json" "$repo/$SETTINGS_FOLDER/project.json" '"id": "web"' '"id": "full"'
    rules_run "$repo" "--files docs/a.md"
    rules_check "a platform whose id is a word of the answers" "$repo" full "has the id full" unread

    # Another project's classifier checks (one-platform names none): --github runs them first, in their order; a failing
    # one and a missing one each fail the run, which is full.
    repo="$RULES_TMP/checks"
    if ! { rules_repo "$repo" "$one" \
        && rules_replace "$one/project.json" "$repo/$SETTINGS_FOLDER/project.json" '"classifier_checks": []' \
            '"classifier_checks": ["tools/check.sh", "tools/none.sh"]' \
        && mkdir -p "$repo/tools" && printf '#!/bin/sh\necho "the planted check failed"\nexit 1\n' >"$repo/tools/check.sh" \
        && chmod +x "$repo/tools/check.sh" && commit_rules_repo "$repo"; }; then
        rules_result "classifier checks" "could not build the repository"
    fi
    rules_run "$repo" "--github docs/a.md"
    text=""
    [ "$RULES_RC" = 2 ] || text="exit $RULES_RC, expected 2"
    [ "${RULES_OUT%%$'\n'*}" = full ] || text="$text; first line '${RULES_OUT%%$'\n'*}'"
    [ "$(cat "$repo.out")" = decision=full ] || text="$text; wrote '$(cat "$repo.out")'"
    grep -qF 'the planted check failed' "$repo.err" && grep -qF 'tools/none.sh is missing or not executable' "$repo.err" \
        || text="$text; stderr: $(cat "$repo.err")"
    rules_result "the settings' classifier checks run first, and a failing or missing one fails --github" "${text#; }"

    rules_lookup_cases "$RULES_TMP/one-platform"
    rules_tool_cases "$RULES_TMP/one-platform"
    remove_scratch "$RULES_TMP" || rules_result "rules/" "could not remove the scratch directory $RULES_TMP"
}

self_test() {
    local fixtures="$SCRIPT_DIR/classify-changes-fixtures" entry="$SCRIPT_DIR/classify-changes.sh"
    local dir total=0 failed=0
    local -a dirs=()
    # The cases build their own repositories; nothing from the caller's git setup applies.
    unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
    export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
    remove_scratch_cases
    failed=$((failed + $?))
    total=$((total + 3))
    output_check_case || failed=$((failed + 1))
    total=$((total + 1))
    rule_cases "$fixtures/rules" "$entry"
    failed=$((failed + RULES_FAILED))
    total=$((total + RULES_TOTAL))
    for dir in "$fixtures"/*/; do
        [ -f "$dir/expect" ] || continue
        dirs+=("${dir%/}")
    done
    total=$((total + ${#dirs[@]}))
    run_fixtures "$entry" ${dirs[@]+"${dirs[@]}"}
    failed=$((failed + $?))
    echo "classify-changes self-test: $((total - failed))/$total fixtures passed"
    [ "$total" -gt 0 ] && [ "$failed" -eq 0 ]
}

# --- Entry point -----------------------------------------------------------------------------

usage_error() {
    printf 'full\n(no file list: usage error: %s)\n' "$1"
    echo "usage: classify-changes.sh [--root <dir>] [--ci] [--ui-scope | --ci-platform | --test-scope | --ui-select | --ui-basic] (--base <ref> | --files <path>... | --github | --ui-classes | --self-test)" >&2
    exit 2
}

# Runs a classification function. Without --ui-scope its output is the decision. With it, a result that is not
# a `ui-scope:` line (the function answered `full` with `(no file list: ...)`: an unreadable list, an empty diff,
# rules that cannot be used) is `both`, the fail-safe, and the reason line is kept.
# With --test-scope, a result whose first line is neither `test-only` nor `full` is `full` (never reached today: every
# answer of classify_list starts with one of them; kept so that a later change fails safe). The same for the decision.
ui_scope_wrap() {
    local out
    # With --ci-platform: a result that is not a `ci-platform:` line is `both`, the fail-safe, as for --ui-scope.
    if [ "$CI_PLATFORM_MODE" -eq 1 ]; then
        out="$("$@")"
        case "$out" in
            'ci-platform: '*) printf '%s\n' "$out" ;;
            *) printf 'ci-platform: both\n%s\n' "${out#*$'\n'}" ;;
        esac
        return
    fi
    # With --ui-select the same: a first line that is neither `select` nor `full` is `full`.
    if [ "$UI_SELECT_MODE" -eq 1 ]; then
        out="$("$@")"
        case "${out%%$'\n'*}" in
            select | full) printf '%s\n' "$out" ;;
            *) printf 'full\n(no file list: unexpected answer: %s)\n' "${out%%$'\n'*}" ;;
        esac
        return
    fi
    # With --ui-basic the same: a first line that is neither `basic` nor `full` is `full`.
    if [ "$UI_BASIC_MODE" -eq 1 ]; then
        out="$("$@")"
        case "${out%%$'\n'*}" in
            basic | full) printf '%s\n' "$out" ;;
            *) printf 'full\n(no file list: unexpected answer: %s)\n' "${out%%$'\n'*}" ;;
        esac
        return
    fi
    if [ "$TEST_SCOPE_MODE" -eq 1 ]; then
        out="$("$@")"
        case "${out%%$'\n'*}" in
            test-only | full) printf '%s\n' "$out" ;;
            *) printf 'full\n(no file list: unexpected answer: %s)\n' "${out%%$'\n'*}" ;;
        esac
        return
    fi
    if [ "$UI_SCOPE_MODE" -ne 1 ]; then
        out="$("$@")"
        case "${out%%$'\n'*}" in
            light | full) printf '%s\n' "$out" ;;
            *) printf 'full\n(no file list: unexpected answer: %s)\n' "${out%%$'\n'*}" ;;
        esac
        return
    fi
    out="$("$@")"
    case "$out" in
        'ui-scope: '*) printf '%s\n' "$out" ;;
        *) printf 'ui-scope: both\n%s\n' "${out#*$'\n'}" ;;
    esac
}

# ui_classes: is every UI-test class of HEAD in a list of ui_selection, and every listed class in HEAD? Prints the answer.
ui_classes() {
    local out
    out="$(run_engine /dev/null ui-classes)" && case "$out" in ok*) echo "UI-test classes: $out"; return 0 ;; esac
    echo "UI-test classes: ${out#problem } (ui_selection of $RULES_FILE: a class is listed under every feature whose screen it uses)"
    return 1
}

main() {
    local mode="" base="" root_given=0
    local -a files=()
    while [ $# -gt 0 ]; do
        case "$1" in
            --root)
                [ $# -ge 2 ] || usage_error "--root needs a directory"
                ROOT="$2"
                root_given=1
                shift 2
                ;;
            --ci)
                CLASSIFY_FOR=ci
                shift
                ;;
            --ui-scope)
                UI_SCOPE_MODE=1
                shift
                ;;
            --ci-platform)
                CI_PLATFORM_MODE=1
                CLASSIFY_FOR=ci
                shift
                ;;
            --test-scope)
                TEST_SCOPE_MODE=1
                shift
                ;;
            --ui-select)
                UI_SELECT_MODE=1
                shift
                ;;
            --ui-basic)
                UI_BASIC_MODE=1
                shift
                ;;
            --base)
                [ $# -ge 2 ] && [ -n "$2" ] || usage_error "--base needs a ref"
                mode=base
                base="$2"
                shift 2
                ;;
            --files)
                mode=files
                shift
                [ $# -eq 0 ] || files=("$@")
                set --
                ;;
            --github | --self-test | --ui-classes)
                mode="${1#--}"
                shift
                ;;
            *)
                usage_error "unknown argument '$1'"
                ;;
        esac
    done
    if [ "$TEST_SCOPE_MODE" -eq 1 ]; then
        [ "$UI_SCOPE_MODE" -eq 0 ] || usage_error "--test-scope and --ui-scope together"
        case "$mode" in github | self-test) usage_error "--test-scope with --$mode" ;; esac
    fi
    if [ "$UI_SELECT_MODE" -eq 1 ]; then
        [ "$UI_SCOPE_MODE" -eq 0 ] || usage_error "--ui-select and --ui-scope together"
        [ "$TEST_SCOPE_MODE" -eq 0 ] || usage_error "--ui-select and --test-scope together"
        case "$mode" in github | self-test) usage_error "--ui-select with --$mode" ;; esac
    fi
    if [ "$CI_PLATFORM_MODE" -eq 1 ]; then
        [ "$UI_SCOPE_MODE$TEST_SCOPE_MODE$UI_SELECT_MODE" = 000 ] \
            || usage_error "--ci-platform with --ui-scope, --test-scope or --ui-select"
        case "$mode" in github | self-test) usage_error "--ci-platform with --$mode" ;; esac
    fi
    if [ "$UI_BASIC_MODE" -eq 1 ]; then
        [ "$UI_SCOPE_MODE$TEST_SCOPE_MODE$UI_SELECT_MODE$CI_PLATFORM_MODE" = 0000 ] \
            || usage_error "--ui-basic with --ui-scope, --test-scope, --ui-select or --ci-platform"
        case "$mode" in github | self-test) usage_error "--ui-basic with --$mode" ;; esac
    fi
    [ "$mode" != ui-classes ] || [ "$UI_SCOPE_MODE$TEST_SCOPE_MODE$UI_SELECT_MODE$CI_PLATFORM_MODE$UI_BASIC_MODE" = 00000 ] \
        || usage_error "--ui-classes with another answer's option"
    [ "$root_given" -eq 1 ] || ROOT="$(default_root)"
    case "$mode" in
        ui-classes) ui_classes ;;
        base) ui_scope_wrap classify_git "$base" ;;
        files) ui_scope_wrap classify_files ${files[@]+"${files[@]}"} ;;
        github) github_mode ;;
        self-test) self_test ;;
        *) usage_error "no mode given" ;;
    esac
}

main "$@"
