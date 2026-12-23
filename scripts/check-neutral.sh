#!/usr/bin/env bash
# Keeps the method neutral (docs/epics/neutral-workflow.md, V9): no term of this project in a method file, and no method
# script that config/workflow/neutral-files.txt does not know.
#
#   scripts/check-neutral.sh               checks the project of the current directory (its git work tree)
#   scripts/check-neutral.sh --self-test   a scratch project with one planted term of each kind (a few seconds)
#
# The method files are the entries of config/workflow/neutral-files.txt (its comment has the forms: a path, a folder with
# its `/`, `project`, `term`, `term-i`, `excuse`). It fails (exit 1, one line per problem) on:
#   - a term of this project in a method file. The terms are data, read where they are kept: the settings
#     (config/workflow/project.json, through scripts/lib/project-config.sh: the name, the owner's and the bot's accounts,
#     each platform's id, label and CI build job, each UI suite's label, limit key and command, each secrets file and its
#     file name, the required checks, the shared daemons, the open skill folders), the rule paths of config/workflow/scope.json
#     (the literal parts of every path outside `allowlist`, the UI selection's target, folders and classes; a path of a
#     method file or folder, of `.github/` and of the design folder, whose format is the method's, is no term), and the
#     `term` and `term-i` lines of neutral-files.txt (build tools, languages, modules). A term is matched as a whole word,
#     never inside another one (letters, digits and `_` make a word); the name, the accounts, the platform ids and the
#     `term-i` lines in any case, the rest with their case.
#   - a method script that the list lacks: a script (`.sh`, `.py`, `.jq`, `.awk`, outside a `*-fixtures/` folder) in a
#     method folder, or one that a method script names (and so may start), that is neither a method file nor a `project`
#     line of the list.
#   - a listed file or folder that does not exist, a `project` line that is also a method file, a line of no known form, and
#     an excuse that no longer matches anything.
# Not a problem, by one rule each: the name of a plan, `docs/epics/<name>.md`, which a rule quotes as its reason (its words
# are a file name); a term inside the history of a rule: a sentence that names its source (a PR as `#<n>`, a `docs/epics/`
# plan), or a `Why:` up to the end of its paragraph, since the reason of a rule tells what happened in this project; and a
# file in a `*-fixtures/` folder, which is a self-test's data, not text of the method. Every other exception is an
# `excuse` line, with the terms it lets stand in that file (one or more, separated by commas) and its reason; each of those
# terms must still be found there.
#
# Fail closed: settings that cannot be read, a scope.json or list that cannot be read, or no git work tree, exit 1 with the
# reason. Needs python3 and git, no build tool; under 5 s.
#
# Exit: 0 clean, 1 a problem, 2 usage.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SELF="$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")"
READER="$SCRIPT_DIR/lib/project-config.sh"

# check <dir>: the check of the project <dir> is in.
check() {
    local root dump
    if ! root="$(git -C "$1" rev-parse --show-toplevel 2>/dev/null)" || [ -z "$root" ]; then
        echo "check-neutral: $1 is not in a git work tree"
        return 1
    fi
    if [ ! -f "$READER" ]; then
        echo "check-neutral: the settings reader $READER is missing"
        return 1
    fi
    if ! dump="$(bash "$READER" --root "$root" --dump 2>&1)"; then
        echo "check-neutral: the settings cannot be read: $dump"
        return 1
    fi
    CHECK_NEUTRAL_DUMP="$dump" python3 -I - "$root" <<'PY'
import bisect
import json
import os
import re
import subprocess
import sys

root = sys.argv[1]
LIST = "config/workflow/neutral-files.txt"
SCOPE = "config/workflow/scope.json"
SCRIPT_EXT = (".sh", ".py", ".jq", ".awk")
problems = []


def fail(message):
    print("check-neutral: " + message)
    sys.exit(1)


def git_files():
    out = subprocess.run(["git", "-C", root, "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
                         capture_output=True)
    if out.returncode != 0:
        fail("git ls-files failed: " + out.stderr.decode("utf-8", "replace").strip())
    names = [n for n in out.stdout.decode("utf-8", "surrogateescape").split("\0") if n]
    return sorted({n for n in names if os.path.isfile(os.path.join(root, n))})


files = git_files()
file_set = set(files)


def under(folder):
    return [f for f in files if f.startswith(folder)]


def is_fixture(path):
    return any(part.endswith("-fixtures") for part in path.split("/")[:-1])


def is_script(path):
    return path.endswith(SCRIPT_EXT) and not is_fixture(path)


# --- the list ----------------------------------------------------------------------------------------------------------
try:
    with open(os.path.join(root, LIST), encoding="utf-8") as handle:
        list_lines = handle.read().split("\n")
except (OSError, UnicodeError) as error:
    fail(f"{LIST} cannot be read: {error}")

method = []          # method files, in list order
method_set = set()
method_folders = set()   # folders whose scripts must all be known (not recursive)
method_trees = []        # folders written with their `/` (recursive)
project_paths = set()
project_trees = []
terms = []           # (kind, text, any case)
excuses = []         # [path, term, reason, line number, used]


def add_method(path):
    if path not in method_set:
        method_set.add(path)
        method.append(path)


for number, raw in enumerate(list_lines, 1):
    line = raw.strip()
    if not line or line.startswith("#"):
        continue
    where = f"{LIST}:{number}"
    word, _, rest = line.partition(" ")
    rest = rest.strip()
    if word in ("term", "term-i"):
        if not rest:
            problems.append(f"{where}: a {word} line without a term")
        else:
            terms.append(("build tool, language or module (" + LIST + ")", rest, word == "term-i"))
    elif word == "excuse":
        parts = [part.strip() for part in rest.split("|")]
        if len(parts) != 3 or not all(parts):
            problems.append(f"{where}: an excuse is `excuse <path> | <term> | <reason>`")
        else:
            excuses.append([parts[0], parts[1], parts[2], number, False])
    elif word == "project":
        if rest.endswith("/"):
            if not under(rest):
                problems.append(f"{where}: the project folder {rest} has no file")
            project_trees.append(rest)
        elif rest not in file_set:
            problems.append(f"{where}: the project file {rest} does not exist")
        else:
            project_paths.add(rest)
    elif rest:
        problems.append(f"{where}: a line of no known form: {line}")
    elif line.endswith("/"):
        found = under(line)
        if not found:
            problems.append(f"{where}: the method folder {line} has no file")
        method_trees.append(line)
        for path in found:
            add_method(path)
    elif line not in file_set:
        problems.append(f"{where}: the method file {line} does not exist")
    else:
        add_method(line)
        method_folders.add(os.path.dirname(line))


def is_project(path):
    return path in project_paths or any(path.startswith(tree) for tree in project_trees)


for path in method:
    if is_project(path):
        problems.append(f"{LIST}: {path} is a method file and a project line")

# --- the terms of the settings -----------------------------------------------------------------------------------------
strings, lists = {}, {}
for row in os.environ.get("CHECK_NEUTRAL_DUMP", "").split("\n"):
    fields = row.split("\t")
    if fields[0] == "S" and len(fields) == 3:
        strings[fields[1]] = fields[2]
    elif fields[0] == "L" and len(fields) >= 3:
        lists.setdefault(fields[1], []).append(fields[2:])
if "name" not in strings:
    fail("the settings reader gave no name")

terms.append(("app name", strings["name"], True))
for key in ("owner_login", "bot_login"):
    terms.append(("account", strings[key], True))
for item in lists.get("platforms", []):
    terms += [("platform", item[0], True), ("platform", item[1], False), ("build job", item[2], False)]
for item in lists.get("ui_suites", []):
    terms += [("UI suite", item[1], False), ("UI suite", item[2], False), ("UI suite", item[4], False)]
for item in lists.get("secret_files", []):
    terms += [("secret file", item[0], False), ("secret file", item[0].rsplit("/", 1)[-1], False)]
for item in lists.get("required_checks", []):
    terms.append(("required check", item[0], False))
for item in lists.get("shared_daemons", []):
    terms.append(("shared daemon", item[1].rstrip("."), False))
for item in lists.get("open_skill_folders", []):
    terms.append(("skill folder", item[0].strip("/").rsplit("/", 1)[-1], False))

# --- the terms of scope.json -------------------------------------------------------------------------------------------
try:
    with open(os.path.join(root, SCOPE), encoding="utf-8") as handle:
        scope = json.load(handle)
except FileNotFoundError:
    scope = {}
except (OSError, UnicodeError, ValueError) as error:
    fail(f"{SCOPE} cannot be read: {error}")


def expand(path, values):
    """The path with each {name} replaced by each of its values ("*" stays a wildcard)."""
    out = [path]
    for name, value in (values or {}).items():
        choices = value if isinstance(value, list) else [value]
        out = [p.replace("{" + name + "}", c) for p in out for c in choices]
    return out


def literal_parts(path):
    """The literal parts of a path pattern that name something: the first one, and every later one that is a path of its
    own (it holds a `/`). A lone later part (`Tests`, `.yml`) is too common a word to be a term."""
    for index, piece in enumerate(re.split(r"[*?\[\]{}]+", path)):
        piece = piece.strip("/")
        if len(piece) >= 3 and re.search(r"[A-Za-z]", piece) and (index == 0 or "/" in piece):
            yield piece


def is_method_path(piece):
    return piece in method_set or any(m.startswith(piece + "/") for m in method_set) \
        or any(tree.rstrip("/") == piece or tree.startswith(piece + "/") for tree in method_trees)


def scope_paths(node, in_allowlist=False):
    if isinstance(node, dict):
        values = node.get("values")
        for key, value in node.items():
            if key in ("reason", "comment", "label", "why", "values"):
                continue
            if key in ("path", "paths", "folder", "target", "class_files", "classes", "always", "never"):
                for item in (value if isinstance(value, list) else [value]):
                    if isinstance(item, str) and not in_allowlist:
                        for path in expand(item, values):
                            yield path
            else:
                yield from scope_paths(value, in_allowlist or key == "allowlist")
    elif isinstance(node, list):
        for item in node:
            yield from scope_paths(item, in_allowlist)


seen_scope = set()
for path in scope_paths(scope):
    if path.startswith((".github/", "design/")):
        continue
    for piece in literal_parts(path):
        if piece in seen_scope or is_method_path(piece):
            continue
        seen_scope.add(piece)
        terms.append(("scope path (" + SCOPE + ")", piece, False))

# --- matching ----------------------------------------------------------------------------------------------------------
WORD = "A-Za-z0-9_"
by_key = {}
for kind, text, any_case in terms:
    key = (text.lower() if any_case else text, any_case)
    by_key.setdefault(key, (kind, text, any_case))


def pattern(any_case):
    chosen = sorted((t for t in by_key.values() if t[2] == any_case), key=lambda t: -len(t[1]))
    parts = []
    for _, text, _ in chosen:
        part = re.escape(text)
        if text[0].isalnum() or text[0] == "_":
            part = f"(?<![{WORD}])" + part
        if text[-1].isalnum() or text[-1] == "_":
            part = part + f"(?![{WORD}])"
        parts.append(part)
    if not parts:
        return None
    return re.compile("|".join(parts), re.IGNORECASE if any_case else 0)


patterns = [(p, case) for p, case in ((pattern(False), False), (pattern(True), True)) if p is not None]
PLAN = re.compile(r"docs/epics/[A-Za-z0-9._/-]+")
# The history of a rule: a sentence that names its source (a PR, a plan), or a `Why:` up to the end of its paragraph.
SOURCE = re.compile(r"(?:^|(?<=[\s(]))(PR )?#[0-9]{2,}(?![0-9A-Za-z_])|docs/epics/|(?<![0-9])20[0-9]{2}-[01][0-9]-[0-3][0-9](?![0-9])",
                    re.MULTILINE)
WHY = re.compile(r"(?<![A-Za-z])Why:")
# Owner decision D14 (docs/epics/neutral-workflow.md): a history sentence is excused only when it records a source or a date (SOURCE),
# never when it carries an instruction (these words).
INSTRUCTION = re.compile(r"(?<![A-Za-z])(must|never|always|should|shall|do not|don't|has to|have to|is required|are required)(?![A-Za-z])",
                         re.IGNORECASE)
PARAGRAPH_END = re.compile(r"\n[ \t#]*\n|\n[ \t]*(?:#[ \t]*)?(?:[-*|]|[0-9]+\.)[ \t]")
SENTENCE_END = re.compile(r"[.;](?=\s+[A-Z(`*])|\n[ \t#]*\n|\n[ \t]*(?:#[ \t]*)?(?:[-*|]|[0-9]+\.)[ \t]")
COMMENT_LINE = re.compile(r"[ \t]*#")


def lookup(found, any_case):
    return by_key[(found.lower(), True)] if any_case else by_key[(found, False)]


def code_breaks(text):
    """In a script only a comment is prose: the start and the end of every line that is not a comment line."""
    breaks, offset = [], 0
    for line in text.split("\n"):
        if not COMMENT_LINE.match(line):
            breaks += [offset, offset + len(line)]
        offset += len(line) + 1
    return breaks


def history_spans(text, prose):
    """The spans of a file's text that are the history of a rule (one rule, see the header)."""
    ends = sorted({m.end() for m in SENTENCE_END.finditer(text)} | (set() if prose else set(code_breaks(text))) | {len(text)})
    spans, start = [], 0
    for end in ends:
        if end <= start:
            continue
        if SOURCE.search(text, start, end) and not INSTRUCTION.search(text, start, end):
            spans.append((start, end))
        start = end
    for match in WHY.finditer(text):
        stop = PARAGRAPH_END.search(text, match.end())
        end = stop.start() if stop else len(text)
        if not prose:
            end = min([end] + [b for b in code_breaks(text) if b > match.end()])
        if SOURCE.search(text, match.start(), end) and not INSTRUCTION.search(text, match.start(), end):
            spans.append((match.start(), end))
    return spans


hits = {}   # (path, term text) -> [(line number, kind, text, line)]
for path in method:
    if is_fixture(path):
        continue
    try:
        with open(os.path.join(root, path), encoding="utf-8") as handle:
            text = handle.read()
    except UnicodeError:
        continue
    except OSError as error:
        problems.append(f"{path}: cannot be read: {error}")
        continue
    spans = history_spans(text, path.endswith(".md"))
    lines = text.split("\n")
    masked = PLAN.sub(lambda m: " " * len(m.group(0)), text)
    starts, offset = [], 0
    for line in lines:
        starts.append(offset)
        offset += len(line) + 1
    for compiled, any_case in patterns:
        for match in compiled.finditer(masked):
            if any(a <= match.start() < b for a, b in spans):
                continue
            number = bisect.bisect_right(starts, match.start())
            kind, term, _ = lookup(match.group(0), any_case)
            hits.setdefault((path, term), []).append((number, kind, term, lines[number - 1]))

for excuse in excuses:
    path = excuse[0]
    if path not in method_set:
        problems.append(f"{LIST}:{excuse[3]}: the excuse names {path}, which is no method file")
        continue
    for term in (t.strip() for t in excuse[1].split(",")):
        keys = [k for k in hits if k == (path, term)]
        if keys:
            for key in keys:
                del hits[key]
        else:
            problems.append(f"{LIST}:{excuse[3]}: the excuse of '{term}' in {path} matches nothing: remove it")

for (path, _), found in sorted(hits.items()):
    for number, kind, term, line in sorted(set(found)):
        shown = line.strip()
        if len(shown) > 110:
            shown = shown[:107] + "..."
        problems.append(f"{path}:{number}: {kind} '{term}': {shown}")

# --- the scripts the list lacks ----------------------------------------------------------------------------------------
scripts = [f for f in files if f.startswith("scripts/") and is_script(f)]
script_set = set(scripts)
known = lambda p: p in method_set or is_project(p)
missing = {}
for path in scripts:
    if known(path):
        continue
    folder = os.path.dirname(path)
    if folder in method_folders or any(path.startswith(tree) for tree in method_trees):
        missing.setdefault(path, f"it is in the method folder {folder}/")

REF = re.compile(r"(?<![A-Za-z0-9_.-])((?:\.\.?/)*(?:[A-Za-z0-9_.-]+/)*[A-Za-z0-9_-][A-Za-z0-9_.-]*\.(?:sh|py|jq|awk))(?![A-Za-z0-9_])")
for path in method:
    if not path.endswith(SCRIPT_EXT):
        continue
    try:
        with open(os.path.join(root, path), encoding="utf-8") as handle:
            text = handle.read()
    except (OSError, UnicodeError):
        continue
    for match in REF.finditer(text):
        name = match.group(1)
        if name.startswith("scripts/"):
            candidates = [name]
        else:
            candidates = [os.path.normpath(os.path.join(os.path.dirname(path), name))]
        for candidate in candidates:
            if candidate in script_set and candidate != path and not known(candidate):
                missing.setdefault(candidate, f"{path} names it")

for path, why in sorted(missing.items()):
    problems.append(f"{path}: a script that {LIST} lacks ({why}): list it as a method file or as `project`")

if problems:
    for problem in problems:
        print("check-neutral: " + problem)
    print(f"check-neutral: {len(problems)} problem(s) in {len(method)} method files")
    sys.exit(1)
print(f"check-neutral: OK, {len(method)} method files, {len(by_key)} terms, {len(excuses)} excuses")
PY
}

# The self-test: a scratch project with the settings of another project (scripts/check-workflow-config-fixtures/project:
# name demo, accounts demo-owner and demo-bot, platforms web and desk, secrets file app/secret.conf), its own scope.json and
# list, a method folder and a method skill. It is clean; then one term of each kind, and each other problem, is planted alone.
self_test() {
    local tmp repo fails=0 out rc
    tmp="$(mktemp -d)" || { echo "check-neutral self-test: no temp dir"; return 1; }
    # shellcheck disable=SC2064 # expanded now
    trap "rm -rf '$tmp'" EXIT
    export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
    repo="$tmp/repo"
    st_git() { git -C "$repo" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
    git init -q "$repo" || return 1
    mkdir -p "$repo/config/workflow" "$repo/scripts/tools/tool-fixtures" "$repo/scripts/other" "$repo/skills/method" "$repo/skills/open"
    cp "$SCRIPT_DIR/check-workflow-config-fixtures/project/project.json" "$repo/config/workflow/project.json" || return 1
    printf '%s\n' '{"allowlist": [{"path": "docs/**", "reason": "r"}],' \
        ' "heavy_scripts": [{"path": "scripts/build-web.sh", "reason": "r"}, {"path": "scripts/tools/**", "reason": "a method folder"}],' \
        ' "ui_scope": {"rules": [{"paths": ["webapp/**"], "scope": "web", "reason": "r"}]}}' > "$repo/config/workflow/scope.json"
    printf '%s\n' '# the method' 'scripts/tools/' 'scripts/lone.sh' 'skills/method/' 'project scripts/build-web.sh' 'term-i webpack' \
        > "$repo/config/workflow/neutral-files.txt"
    printf '%s\n' '#!/bin/bash' 'echo lone' > "$repo/scripts/lone.sh"
    # shellcheck disable=SC2016 # text of the scratch files
    printf '%s\n' '#!/bin/bash' '# Runs the build of the project through its helper; a website or a webpackage is another word.' \
        'exec "$(dirname "$0")/helper.sh" "$@"' > "$repo/scripts/tools/run.sh"
    printf '%s\n' '#!/bin/bash' 'echo helper' > "$repo/scripts/tools/helper.sh"
    printf '%s\n' 'the demo data of a self-test: web, demo-owner' > "$repo/scripts/tools/tool-fixtures/case.txt"
    printf '%s\n' '#!/bin/bash' 'webpack --mode demo' > "$repo/scripts/build-web.sh"
    printf '%s\n' '#!/bin/bash' 'echo started' > "$repo/scripts/other/started.sh"
    printf '%s\n' '# Method' '' 'The plan docs/epics/demo-web.md says so.' '' \
        '- A rule for every project. Why: in the first run, on 2026-11-02, the Web build of demo broke,' '  so it was written down.' \
        '- Another rule; the web build broke in #12, which is why it exists.' '' 'Read the project profile.' \
        > "$repo/skills/method/SKILL.md"
    st_git add -A && st_git commit -q -m base || return 1

    # expect <why> <exit> <text that must be in the output, or -> <shell edit of the scratch project>
    expect() {
        local why="$1" want="$2" text="$3"
        (cd "$repo" && eval "$4")
        out="$(check "$repo" 2>&1)"; rc=$?
        if [ "$rc" = "$want" ] && { [ "$text" = - ] || grep -qF -- "$text" <<< "$out"; }; then echo "ok   $why"
        else echo "FAIL $why: expected exit $want${text:+ and '$text'}, got $rc: $(head -n 4 <<< "$out" | tr '\n' '/')"; fails=$((fails + 1)); fi
        st_git checkout -q -- . && st_git clean -qfd
    }
    local m=skills/method/SKILL.md
    expect "a clean project passes: words that hold a term, a plan's name, a rule's history, fixtures and project scripts" 0 "check-neutral: OK, 5 method files" :
    expect "a planted account is found" 1 "account 'demo-owner'" "echo 'Ask demo-owner first.' >> $m"
    expect "a planted app name is found, in any case" 1 "app name 'demo'" "echo 'The DEMO app.' >> $m"
    expect "a planted path of the scope rules is found" 1 "scope path (config/workflow/scope.json) 'webapp'" "echo 'Edit webapp/src/a.js.' >> $m"
    expect "a planted platform is found, in any case" 1 "platform 'web'" "echo 'Test it on WEB first.' >> $m"
    expect "a planted build tool of the list is found" 1 "build tool, language or module (config/workflow/neutral-files.txt) 'webpack'" "echo 'Build it with Webpack.' >> $m"
    expect "a planted secrets file is found, by its path" 1 "secret file 'app/secret.conf'" "echo 'Never read app/secret.conf.' >> $m"
    expect "a planted secrets file is found, by its file name" 1 "secret file 'secret.conf'" "echo 'Never read secret.conf.' >> $m"
    expect "a planted build job is found" 1 "build job 'Web build — all'" "echo 'Wait for Web build — all.' >> $m"
    expect "a planted UI suite is found" 1 "UI suite 'WEB_UI_LIMIT'" "echo 'Raise WEB_UI_LIMIT.' >> scripts/tools/run.sh"
    expect "a term in a method script is found, with its line" 1 "scripts/tools/run.sh:4: account 'demo-bot'" "echo '# pushed as demo-bot' >> scripts/tools/run.sh"
    expect "a term is never found inside another word" 0 - "echo 'Websites, demos, desktops, webpacks and mywebapp/ are other words.' >> $m"
    # D14 (docs/epics/neutral-workflow.md): a rule's history is excused only when it records a source or a date, and never when it carries
    # an instruction.
    expect "D14: a dated history sentence lets its term stand" 0 - "echo 'On 2026-11-03 the web build broke once.' >> $m"
    expect "D14: a Why: without a source or a date does not" 1 "platform 'web'" "printf '%s\\n' '' '- A third rule. Why: the web build broke.' >> $m"
    expect "D14: a sourced history sentence that carries an instruction does not" 1 "platform 'web'" "echo 'The web build broke in #13, so it must always run first.' >> $m"
    expect "a planted script that the list lacks, in a method folder, is found" 1 "scripts/new.sh: a script that config/workflow/neutral-files.txt lacks (it is in the method folder scripts/)" "echo 'echo new' > scripts/new.sh"
    expect "a planted script that a method script starts and the list lacks is found" 1 "scripts/other/started.sh: a script that config/workflow/neutral-files.txt lacks (scripts/tools/run.sh names it)" "echo 'scripts/other/started.sh' >> scripts/tools/run.sh"
    expect "a started script that is the project's passes" 0 - "echo 'scripts/other/started.sh' >> scripts/tools/run.sh; echo 'project scripts/other/started.sh' >> config/workflow/neutral-files.txt"
    expect "an excuse with its reason lets the term stand" 0 - "echo 'Run it on web.' >> $m; echo 'excuse $m | web | the demo needs it' >> config/workflow/neutral-files.txt"
    expect "an excuse that matches nothing fails" 1 "the excuse of 'web' in $m matches nothing" "echo 'excuse $m | web | the demo needs it' >> config/workflow/neutral-files.txt"
    expect "a listed file that does not exist fails" 1 "the method file scripts/gone.sh does not exist" "echo 'scripts/gone.sh' >> config/workflow/neutral-files.txt"
    expect "a line of no known form fails" 1 "a line of no known form" "echo 'include scripts/x' >> config/workflow/neutral-files.txt"
    expect "settings that cannot be read fail" 1 "the settings cannot be read" "echo x >> config/workflow/project.json"
    expect "a list that cannot be read fails" 1 "config/workflow/neutral-files.txt cannot be read" "rm config/workflow/neutral-files.txt"
    if [ "$fails" = 0 ]; then echo "check-neutral self-test: all passed"; else echo "check-neutral self-test: $fails failed"; fi
    [ "$fails" = 0 ]
}

case "$#:${1:-}" in
    0:) check "$PWD"; exit $? ;;
    1:--self-test) self_test; exit $? ;;
    *) echo "usage: scripts/check-neutral.sh [--self-test]" >&2; exit 2 ;;
esac
