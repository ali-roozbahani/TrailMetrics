#!/usr/bin/env bash
# The only reader of the project's settings, config/workflow/project.json. Every script that needs one of them sources
# this file (Bash 3.2) or runs it (a Python caller); nothing else parses the settings.
#
#   scripts/lib/project-config.sh [--root <dir>] --get <key>    one string
#   scripts/lib/project-config.sh [--root <dir>] --list <key>   one item per line
#   scripts/lib/project-config.sh [--root <dir>] --dump         everything, in the form described at "The cache"
#   scripts/lib/project-config.sh --file <file> --dump          the same for a file that is not a project's own one:
#                                                               for scripts/check-workflow-config.py, which reads the base's
#   scripts/lib/project-config.sh --self-test
#
# Sourced:
#   project_config_load [<dir>]     reads and checks the settings once and keeps them in this process. Call it first, in the
#                                   main shell: a function called in $( ) reads them in its subshell, and the next call again.
#   project_config_get <key>        name, owner_login, bot_login, workspace, state_dir, reviewer_agent, worker_agent. A leading
#                                   `~/` of workspace and state_dir is replaced by the home folder.
#   project_config_list <key>       one item per line, its fields separated by tabs (no field is ever empty):
#       required_checks             <check name>
#       open_skill_folders          </folder/>
#       platforms                   <id> <label> <CI build job>
#       ui_suites                   <platform id> <label> <limit key> <log suffix> <command word>...
#       secret_files                <path> <worktree flag>
#       shared_daemons              <exact|prefix> <main class, or its prefix>
#       not_yet_tracked_patterns    <CODEOWNERS pattern that may match no tracked file yet>   (check-protected-paths.py)
#       classifier_checks           <repository path of a check that classify-changes.sh --github runs first>
#       worktree_leftover_dirs      <folder name>: an empty one alone in a removed worktree's path is cleared (subagent/worktree.sh)
#       kept_processes              <extended regex>: a worktree's process that matches one is kept (subagent/worktree.sh)
#       self_test_groups            <group of the self-test lists besides tooling> (checks/self-tests.sh)
#   project_config_platforms       the same as `project_config_list platforms`
#   project_config_suites <id>      the suites of one platform, without the platform id; an unknown id is an error
#
# Which project: the git repository of the current directory, or of the directory the caller names. Never this file's own
# place, because the method's scripts may lie in another folder than the project.
#
# Fail closed. Every function and every option returns non-zero, with one line on stderr and nothing on stdout, for: no
# repository, a missing tool, a missing, empty, unreadable or malformed file (or one that is a link), a duplicate key, an
# unknown or missing key, a wrong type, an empty string, a value of another form, an item listed twice, an empty
# `required_checks` or an empty command. An empty answer with exit 0 therefore means one thing: a list that is allowed to
# be empty (platforms, a platform's ui_suites, secret_files, shared_daemons, open_skill_folders and the five lists of strings
# not_yet_tracked_patterns, classifier_checks, worktree_leftover_dirs, kept_processes, self_test_groups; each of these keys is
# required all the same) is empty. After a failed
# project_config_load every other function fails too, so a caller that missed the failure never gets another project's value.
#
# Environment variables that some scripts accept today (QUEUE_FILE, LOCAL_REVIEWS_DIR, TM_GATE_LOG_DIR, ...) keep winning
# over the settings. That is each caller's business: this file does not know them.
#
# python3 and not jq: jq takes the last of two equal keys without a word, so a duplicate could not be refused.
#
# Exit: 0, 1 the settings cannot be used, 2 a usage error.

project_config_reset() {
    PROJECT_CONFIG_STATE=""    # empty: not read yet; ok; failed
    PROJECT_CONFIG_REASON=""
    PROJECT_CONFIG_CACHE=""
    PROJECT_CONFIG_ROOT=""
}
# At source time, so that nothing comes in from the environment.
project_config_reset

PROJECT_CONFIG_FILE="config/workflow/project.json"
PROJECT_CONFIG_TAB=$'\t'
PROJECT_CONFIG_NL=$'\n'

# The program that reads and checks one file. Arguments: the file, and the name to use in a message. No single quote in it:
# it is a single-quoted string, so it needs no temporary file.
# shellcheck disable=SC2016 # Python, not shell
PROJECT_CONFIG_PROGRAM='
import json, os, re, sys, unicodedata

class Bad(Exception):
    pass

problems = []

def bad(where, why):
    problems.append(where + " " + why)

def quoted(value):
    return json.dumps(value, ensure_ascii=False)

def text(value, where, form=None, what=""):
    if not isinstance(value, str):
        bad(where, "is not a string")
    elif value == "":
        bad(where, "is an empty string")
    elif value != value.strip() or any(unicodedata.category(c) in ("Cc", "Cs", "Zl", "Zp") for c in value):
        bad(where, "has a control character, or a blank at one end")
    elif form is not None and not form(value):
        bad(where, "is not " + what + ": " + quoted(value))
    else:
        return True
    return False

def matches(pattern):
    return lambda value: re.fullmatch(pattern, value) is not None

def plain(value):
    parts = value.split("/")
    return all(p not in ("", ".", "..", ".git") for p in parts) and not re.search(r"[*?\[\]\\]", value)

def folder_outside(value):
    return value.startswith(("~/", "/")) and plain(value.split("/", 1)[1])

def skill_folder(value):
    return len(value) > 2 and value[0] == "/" and value[-1] == "/" and plain(value[1:-1])

def main_class(value):
    return re.fullmatch(r"[A-Za-z_$][\w$]*(\.[A-Za-z_$][\w$]*)+", value) is not None

def record(value, where, keys):
    if not isinstance(value, dict):
        bad(where, "is not an object")
        return False
    prefix = "" if where == "the file" else where + "."
    for key in value:
        if key not in keys:
            bad(prefix + key, "is an unknown key")
    for key in keys:
        if key not in value:
            bad(prefix + key, "is missing")
    return True

def items(value, where, may_be_empty):
    if not isinstance(value, list):
        bad(where, "is not a list")
        return []
    if not value and not may_be_empty:
        bad(where, "is an empty list")
    return [(where + "[" + str(i) + "]", item) for i, item in enumerate(value)]

def once(seen, value, where):
    if value in seen:
        bad(where, "is listed twice: " + quoted(value if isinstance(value, str) else " ".join(value)))
    seen.add(value)

def no_duplicates(pairs):
    found = {}
    for key, value in pairs:
        if key in found:
            raise Bad("duplicate key " + quoted(key))
        found[key] = value
    return found

def no_constant(name):
    raise Bad("malformed JSON: " + name + " is not a JSON value")

LOGIN = matches(r"[A-Za-z0-9](-?[A-Za-z0-9])*(\[bot\])?")
AGENT = matches(r"[A-Za-z0-9][A-Za-z0-9_-]*")
ID = matches(r"[a-z][a-z0-9-]*")
STRINGS = (
    ("name", None, ""),
    ("owner_login", LOGIN, "a login"),
    ("bot_login", LOGIN, "a login"),
    ("workspace", folder_outside, "an absolute path or one that starts with ~/, without a / at the end"),
    ("state_dir", folder_outside, "an absolute path or one that starts with ~/, without a / at the end"),
    ("reviewer_agent", AGENT, "the name of an agent"),
    ("worker_agent", AGENT, "the name of an agent"),
)
STRING_LISTS = (
    ("not_yet_tracked_patterns", None, ""),
    ("classifier_checks", plain, "a path in the repository"),
    ("worktree_leftover_dirs", lambda value: "/" not in value and plain(value), "a folder name"),
    ("kept_processes", None, ""),
    ("self_test_groups", ID, "an id (a-z, 0-9, -)"),
)
LISTS = ("required_checks", "platforms", "secret_files", "shared_daemons", "open_skill_folders") \
    + tuple(key for key, _, _ in STRING_LISTS)

def check(data):
    """The output lines of valid settings; with a problem the answer is not used."""
    out = []
    lists = {"required_checks": [], "platforms": [], "ui_suites": [], "secret_files": [], "shared_daemons": [],
             "open_skill_folders": []}
    lists.update((key, []) for key, _, _ in STRING_LISTS)
    if not record(data, "the file", [s[0] for s in STRINGS] + list(LISTS)):
        return out
    for key, form, what in STRINGS:
        if key in data and text(data[key], key, form, what):
            value = data[key]
            if value.startswith("~/") and form is folder_outside:
                home = os.environ.get("HOME", "")
                if not home.startswith("/"):
                    raise Bad(key + " starts with ~/ and HOME is not set to an absolute path")
                value = home.rstrip("/") + value[1:]
            out.append(("S", key, value))
    seen = set()
    for where, item in items(data["required_checks"], "required_checks", False) if "required_checks" in data else []:
        if text(item, where):
            once(seen, item, where)
            lists["required_checks"].append((item,))

    ids, jobs, suffixes = set(), set(), set()
    for where, item in items(data["platforms"], "platforms", True) if "platforms" in data else []:
        if not record(item, where, ("id", "label", "ci_build_job", "ui_suites")):
            continue
        ok = True
        for key, form, what in (("id", ID, "an id (a-z, 0-9, -)"), ("label", None, ""), ("ci_build_job", None, "")):
            ok = key in item and text(item[key], where + "." + key, form, what) and ok
        if not ok:
            continue
        once(ids, item["id"], where + ".id")
        once(jobs, item["ci_build_job"], where + ".ci_build_job")
        lists["platforms"].append((item["id"], item["label"], item["ci_build_job"]))
        labels = set()
        for at, suite in items(item["ui_suites"], where + ".ui_suites", True) if "ui_suites" in item else []:
            if not record(suite, at, ("label", "command", "limit_key", "log_suffix")):
                continue
            words = []
            for here, word in items(suite["command"], at + ".command", False) if "command" in suite else []:
                first = not words
                if text(word, here, plain if first else None, "a path in the repository"):
                    words.append(word)
            ok = True
            for key, form, what in (("label", None, ""), ("limit_key", matches(r"[A-Z][A-Z0-9_]*"), "a limit key (A-Z, 0-9, _)"),
                                    ("log_suffix", ID, "a suffix (a-z, 0-9, -)")):
                ok = key in suite and text(suite[key], at + "." + key, form, what) and ok
            if not ok:
                continue
            once(labels, suite["label"], at + ".label")
            once(suffixes, suite["log_suffix"], at + ".log_suffix")
            lists["ui_suites"].append((item["id"], suite["label"], suite["limit_key"], suite["log_suffix"]) + tuple(words))

    seen = set()
    for where, item in items(data["secret_files"], "secret_files", True) if "secret_files" in data else []:
        if not record(item, where, ("path", "worktree_flag")):
            continue
        ok = "path" in item and text(item["path"], where + ".path", plain, "a path in the repository")
        ok = "worktree_flag" in item and text(item["worktree_flag"], where + ".worktree_flag", matches(r"--[a-z][a-z0-9-]*"), "an option (--name)") and ok
        if ok:
            once(seen, item["path"], where + ".path")
            lists["secret_files"].append((item["path"], item["worktree_flag"]))

    seen = set()
    for where, item in items(data["shared_daemons"], "shared_daemons", True) if "shared_daemons" in data else []:
        if not record(item, where, ("match", "main_class")):
            continue
        if not ("match" in item and text(item["match"], where + ".match", lambda v: v in ("exact", "prefix"), "exact or prefix")):
            continue
        prefix = item["match"] == "prefix"
        form = (lambda v: v.endswith(".") and main_class(v[:-1])) if prefix else main_class
        what = "a package of at least two names with a . at the end" if prefix else "a full class name"
        if "main_class" in item and text(item["main_class"], where + ".main_class", form, what):
            once(seen, (item["match"], item["main_class"]), where)
            lists["shared_daemons"].append((item["match"], item["main_class"]))

    seen = set()
    for where, item in items(data["open_skill_folders"], "open_skill_folders", True) if "open_skill_folders" in data else []:
        if text(item, where, skill_folder, "a folder of the repository in the form /folder/"):
            once(seen, item, where)
            lists["open_skill_folders"].append((item,))

    for key, form, what in STRING_LISTS:
        seen = set()
        for where, item in items(data[key], key, True) if key in data else []:
            if text(item, where, form, what):
                once(seen, item, where)
                lists[key].append((item,))

    for key, rows in lists.items():
        out.append(("N", key, str(len(rows))))
        out += [("L", key) + row for row in rows]
    return out

def main(path, shown):
    try:
        if not os.path.lexists(path):
            raise Bad("is missing")
        if os.path.islink(path) or not os.path.isfile(path):
            raise Bad("is not a regular file")
        with open(path, "rb") as handle:
            data = handle.read()
        if not data.strip():
            raise Bad("is empty")
        try:
            parsed = json.loads(data.decode("utf-8"), object_pairs_hook=no_duplicates, parse_constant=no_constant)
        except UnicodeDecodeError:
            raise Bad("malformed JSON: not UTF-8")
        except ValueError as error:
            raise Bad("malformed JSON: " + str(error))
        lines = check(parsed)
        if problems:
            raise Bad("; ".join(problems))
        output = "\n".join(["BEGIN"] + ["\t".join(line) for line in lines] + ["END"]) + "\n"
        sys.stdout.buffer.write(output.encode("utf-8"))
        sys.stdout.buffer.flush()
        return 0
    except Bad as error:
        why = str(error)
    except OSError as error:
        why = "cannot be read: " + str(error.strerror or error)
    except Exception as error:
        why = "cannot be read: " + type(error).__name__ + " " + str(error)
    line = "project-config: " + shown + ": " + " ".join(why.split()) + "\n"
    sys.stderr.buffer.write(line.encode("utf-8", "backslashreplace"))
    return 1

sys.exit(main(sys.argv[1], sys.argv[2]))
'

# project_config_fail <reason>: the one line on stderr. Returns 1.
project_config_fail() {
    printf 'project-config: %s\n' "$1" >&2
    return 1
}

# The cache. One line per value, between a line BEGIN and a line END: `S <key> <string>`, `N <key> <number of items>` and
# `L <key> <field>...`, separated by tabs.

# project_config_read <file> <name in messages>: fills the cache, or fails.
project_config_read() {
    local out reason
    PROJECT_CONFIG_STATE=failed
    PROJECT_CONFIG_CACHE=""
    if ! command -v python3 >/dev/null 2>&1; then
        PROJECT_CONFIG_REASON="python3 not found, so $2 cannot be read"
    elif out="$(python3 -I -c "$PROJECT_CONFIG_PROGRAM" "$1" "$2" 2>&1)"; then
        case "$out" in
            "BEGIN$PROJECT_CONFIG_NL"*"${PROJECT_CONFIG_NL}END")
                PROJECT_CONFIG_CACHE="$out$PROJECT_CONFIG_NL"
                PROJECT_CONFIG_REASON=""
                PROJECT_CONFIG_STATE=ok
                return 0 ;;
        esac
        PROJECT_CONFIG_REASON="$2: python3 gave no complete answer"
    else
        case "$out" in
            "project-config: "*) reason="${out#project-config: }" ;;
            *) reason="$2: python3 failed: ${out##*"$PROJECT_CONFIG_NL"}" ;;
        esac
        PROJECT_CONFIG_REASON="${reason%%"$PROJECT_CONFIG_NL"*}"
    fi
    project_config_fail "$PROJECT_CONFIG_REASON"
}

project_config_load() {
    local dir="${1:-.}" root
    if [ "$PROJECT_CONFIG_STATE" = ok ] && [ $# -eq 0 ]; then return 0; fi
    project_config_reset
    PROJECT_CONFIG_STATE=failed
    if ! command -v git >/dev/null 2>&1; then
        PROJECT_CONFIG_REASON="git not found, so the project cannot be found"
    elif ! root="$(unset GIT_DIR GIT_WORK_TREE; git -C "$dir" rev-parse --show-toplevel 2>/dev/null)" || [ -z "$root" ]; then
        PROJECT_CONFIG_REASON="$dir is not in a git working tree, so there is no project"
    else
        project_config_read "$root/$PROJECT_CONFIG_FILE" "$PROJECT_CONFIG_FILE" || return 1
        PROJECT_CONFIG_ROOT="$root"
        return 0
    fi
    project_config_fail "$PROJECT_CONFIG_REASON"
}

project_config_ready() {
    case "$PROJECT_CONFIG_STATE" in
        ok) return 0 ;;
        failed) project_config_fail "$PROJECT_CONFIG_REASON" ;;
        *) project_config_load ;;
    esac
}

project_config_get() {
    local start rest line
    project_config_ready || return 1
    start="S$PROJECT_CONFIG_TAB${1:-}$PROJECT_CONFIG_TAB"
    rest="$PROJECT_CONFIG_CACHE"
    while [ -n "$rest" ]; do
        line="${rest%%"$PROJECT_CONFIG_NL"*}"
        rest="${rest#*"$PROJECT_CONFIG_NL"}"
        case "$line" in "$start"?*) printf '%s\n' "${line#"$start"}"; return ;; esac
    done
    project_config_fail "'${1:-}' is not the name of a string in $PROJECT_CONFIG_FILE"
}

# project_config_rows <key> [<first field>]: the items, or only those with that first field, which is then left out.
project_config_rows() {
    local key="${1:-}" start count_start rest line out="" count="" found=0
    project_config_ready || return 1
    start="L$PROJECT_CONFIG_TAB$key$PROJECT_CONFIG_TAB"
    count_start="N$PROJECT_CONFIG_TAB$key$PROJECT_CONFIG_TAB"
    rest="$PROJECT_CONFIG_CACHE"
    while [ -n "$rest" ]; do
        line="${rest%%"$PROJECT_CONFIG_NL"*}"
        rest="${rest#*"$PROJECT_CONFIG_NL"}"
        case "$line" in
            "$count_start"?*) count="${line#"$count_start"}" ;;
            "$start"?*)
                found=$((found + 1))
                line="${line#"$start"}"
                if [ $# -ge 2 ]; then
                    case "$line" in "$2$PROJECT_CONFIG_TAB"*) line="${line#"$2$PROJECT_CONFIG_TAB"}" ;; *) continue ;; esac
                fi
                out="$out$line$PROJECT_CONFIG_NL" ;;
        esac
    done
    if [ -z "$count" ]; then
        project_config_fail "'$key' is not the name of a list in $PROJECT_CONFIG_FILE"
        return 1
    fi
    if [ "$count" != "$found" ]; then
        project_config_fail "the list '$key' was not read completely"
        return 1
    fi
    printf '%s' "$out"
}

project_config_list() { project_config_rows "${1:-}"; }
project_config_platforms() { project_config_rows platforms; }

project_config_suites() {
    local ids
    ids="$(project_config_rows platforms)" || return 1
    case "$PROJECT_CONFIG_NL$ids" in
        *"$PROJECT_CONFIG_NL${1:-}$PROJECT_CONFIG_TAB"*) project_config_rows ui_suites "$1" ;;
        *) project_config_fail "'${1:-}' is not the id of a platform in $PROJECT_CONFIG_FILE" ;;
    esac
}

# Sourced: only the functions.
if [ "${BASH_SOURCE[0]}" != "$0" ]; then return 0; fi
set -u

PROJECT_CONFIG_USAGE="usage: scripts/lib/project-config.sh [--root <dir>] (--get <key> | --list <key> | --dump) | --file <file> --dump | --self-test"

# The cases: one line per case in <fixtures>/reader-cases.tsv, `<name><TAB><text in project.json><TAB><its replacement><TAB><text
# of the reason>`, made from <fixtures>/project/project.json; a replacement of `-` means nothing in its place. The rest (no
# file, a link, no tools, the sourced functions) is below.
project_config_self_test() {
    local self fixtures tmp failed=0 total=0 name from to want out err rc repo file
    self="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
    fixtures="$(dirname "$self")/../check-workflow-config-fixtures"
    tmp="$(cd "$(mktemp -d)" && pwd -P)" || { echo "!! FAIL no temporary directory"; return 1; }
    # shellcheck disable=SC2064 # expanded now: tmp is local
    trap "rm -rf -- '$tmp'" EXIT
    unset GIT_DIR GIT_WORK_TREE
    export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null HOME="$tmp/home"
    repo="$tmp/repo"
    file="$repo/$PROJECT_CONFIG_FILE"
    mkdir -p "$(dirname "$file")" "$tmp/home" "$tmp/nowhere" "$repo/deep/er" && git init -q "$repo" || return 1
    good() { rm -rf -- "$file"; cp "$fixtures/project/project.json" "$file"; }
    result() { # result <name> <problem or empty>
        total=$((total + 1))
        if [ -z "$2" ]; then echo "ok   $1"; else echo "!! FAIL $1: $2"; failed=$((failed + 1)); fi
    }
    run() { out="$("$@" 2>"$tmp/err")"; rc=$?; err="$(cat "$tmp/err")"; }
    # refused <name> <text of the reason> <command...>: non-zero, nothing on stdout, one line on stderr with the text.
    refused() {
        local label="$1" text="$2" why=""
        shift 2
        run "$@"
        [ "$rc" != 0 ] || why="exit 0"
        [ -z "$out" ] || why="$why; stdout '$out'"
        [ "$(wc -l < "$tmp/err" | tr -d ' ')" = 1 ] || why="$why; not one line on stderr"
        case "$err" in *"$text"*) ;; *) why="$why; stderr '$err' lacks '$text'" ;; esac
        result "$label" "$why"
    }
    # gives <name> <stdout> <command...>: exit 0, exactly this, nothing on stderr.
    gives() {
        local label="$1" text="$2"
        shift 2
        run "$@"
        if [ "$rc" = 0 ] && [ "$out" = "$text" ] && [ -z "$err" ]; then result "$label" ""
        else result "$label" "exit $rc, stdout '$out', stderr '$err'"; fi
    }
    reader() { bash "$self" "$@"; }
    sourced() { # sourced <dir> <code>: the functions in a script of its own
        (cd "$1" && bash -c 'set -eu; . "$1"; eval "$2"' _ "$self" "$2")
    }

    # Every value of the good file, and where it is found.
    good
    gives "a string" "demo" reader --root "$repo" --get name
    gives "a leading ~/ is the home folder" "$tmp/home/work" reader --root "$repo" --get workspace
    gives "an absolute folder stays" "/srv/demo-state" reader --root "$repo" --get state_dir
    gives "a list, one item per line" "Policy — checks${PROJECT_CONFIG_NL}Second check" reader --root "$repo" --list required_checks
    gives "the platforms" "web	Web	Web build — all${PROJECT_CONFIG_NL}desk	Desk	Desk build" reader --root "$repo" --list platforms
    gives "the suites, a command of several words last" "web	Web UI tests	WEB_UI_LIMIT	web	scripts/web-ui.sh${PROJECT_CONFIG_NL}web	Web smoke test	WEB_UI_LIMIT	web-smoke	scripts/web-ui.sh	--only	smoke test" \
        reader --root "$repo" --list ui_suites
    gives "the secret files" "app/secret.conf	--web" reader --root "$repo" --list secret_files
    gives "the shared daemons say exact or prefix" "exact	org.example.build.Daemon${PROJECT_CONFIG_NL}prefix	org.example.cache." reader --root "$repo" --list shared_daemons
    gives "the open skill folders" "/skills/open/" reader --root "$repo" --list open_skill_folders
    gives "the patterns not yet tracked" "/later/${PROJECT_CONFIG_NL}*.draft" reader --root "$repo" --list not_yet_tracked_patterns
    gives "the classifier's checks" "scripts/demo-check.sh" reader --root "$repo" --list classifier_checks
    gives "the leftover folders of a worktree" ".cache${PROJECT_CONFIG_NL}.gradle" reader --root "$repo" --list worktree_leftover_dirs
    gives "the kept processes, each as it is written" "qemu-system${PROJECT_CONFIG_NL}(^|/)demo-sim( |\$)" reader --root "$repo" --list kept_processes
    gives "the self-test groups" "web${PROJECT_CONFIG_NL}desk" reader --root "$repo" --list self_test_groups
    mkdir -p "$tmp/method/lib" && cp "$self" "$tmp/method/lib/project-config.sh"
    gives "found from a folder below, by a reader outside the project" "demo" bash -c 'cd "$1" && bash "$2" --get name' _ "$repo/deep/er" "$tmp/method/lib/project-config.sh"
    refused "a folder that is no repository has no project, wherever the reader lies" "is not in a git working tree" bash -c 'cd "$1" && bash "$2" --get name' _ "$tmp/nowhere" "$self"
    refused "a folder that does not exist" "is not in a git working tree" reader --root "$tmp/no-such-folder" --get name
    refused "an unknown name" "'nme' is not the name of a string" reader --root "$repo" --get nme
    refused "a list is not a string" "'platforms' is not the name of a string" reader --root "$repo" --get platforms
    refused "a string is not a list" "'name' is not the name of a list" reader --root "$repo" --list name
    refused "a name with a pattern in it is no match" "is not the name of a string" reader --root "$repo" --get 'n*'

    # A list that may be empty: exit 0 and nothing.
    printf '%s\n' '{"name":"n","owner_login":"o","bot_login":"b","workspace":"/w","state_dir":"/s","reviewer_agent":"r","worker_agent":"w","required_checks":["c"],"platforms":[],"secret_files":[],"shared_daemons":[],"open_skill_folders":[],"not_yet_tracked_patterns":[],"classifier_checks":[],"worktree_leftover_dirs":[],"kept_processes":[],"self_test_groups":[]}' > "$file"
    for name in platforms ui_suites secret_files shared_daemons open_skill_folders; do
        gives "$name may be empty" "" reader --root "$repo" --list "$name"
    done

    # Every way one value can be missing, empty or malformed.
    while IFS="$PROJECT_CONFIG_TAB" read -r name from to want; do
        case "$name" in '' | '#'*) continue ;; esac
        good
        if ! python3 -I -c '
import sys
path, old, new = sys.argv[1:]
text = open(path, encoding="utf-8").read()
new = "" if new == "-" else new
if text.count(old) < 1: sys.exit("the good file has no " + old)
open(path, "w", encoding="utf-8").write(text.replace(old, new, 1))' "$file" "$from" "$to" 2>"$tmp/err"; then
            result "$name" "$(cat "$tmp/err")"
            continue
        fi
        refused "$name" "$want" reader --root "$repo" --get name
    done < "$fixtures/reader-cases.tsv"
    [ "$total" -gt 60 ] || result "the cases of reader-cases.tsv" "only $total cases ran"

    # The file as a whole.
    rm -f "$file"; refused "no file" "$PROJECT_CONFIG_FILE: is missing" reader --root "$repo" --get name
    : > "$file"; refused "an empty file" "is empty" reader --root "$repo" --get name
    printf ' \n' > "$file"; refused "a blank file" "is empty" reader --root "$repo" --get name
    printf '[]\n' > "$file"; refused "another JSON value" "the file is not an object" reader --root "$repo" --get name
    printf '{}\n' > "$file"; refused "no key at all" "name is missing; owner_login is missing" reader --root "$repo" --get name
    good; head -c 200 "$file" > "$tmp/half"; cp "$tmp/half" "$file"; refused "half a file" "malformed JSON" reader --root "$repo" --get name
    good; printf 'x\n' >> "$file"; refused "text after the object" "malformed JSON" reader --root "$repo" --get name
    printf '{"name": "\377"}\n' > "$file"; refused "not UTF-8" "malformed JSON: not UTF-8" reader --root "$repo" --get name
    rm -f "$file"; ln -s "$fixtures/project/project.json" "$file"; refused "a link" "is not a regular file" reader --root "$repo" --get name
    rm -f "$file"; mkdir "$file"; refused "a folder" "is not a regular file" reader --root "$repo" --get name
    good
    if [ "$(id -u)" != 0 ]; then chmod 000 "$file"; refused "a file that cannot be read" "cannot be read" reader --root "$repo" --get name; chmod 644 "$file"; fi

    # The tools and the home folder.
    local bash_path git_path
    bash_path="$(command -v bash)"; git_path="$(command -v git)"
    mkdir -p "$tmp/only-git" "$tmp/bad-python" "$tmp/quiet-python" "$tmp/none"
    printf '#!%s\nexec %s "$@"\n' "$bash_path" "$git_path" | tee "$tmp/only-git/git" "$tmp/bad-python/git" > "$tmp/quiet-python/git"
    printf '#!%s\necho "one line" >&2; echo "no python here" >&2; exit 72\n' "$bash_path" > "$tmp/bad-python/python3"
    printf '#!%s\nexit 0\n' "$bash_path" > "$tmp/quiet-python/python3"
    chmod +x "$tmp"/only-git/* "$tmp"/bad-python/* "$tmp"/quiet-python/*
    refused "no git" "git not found" env PATH="$tmp/none" "$bash_path" -c '. "$1"; project_config_load "$2"' _ "$self" "$repo"
    refused "no python3" "python3 not found" env PATH="$tmp/only-git" "$bash_path" -c '. "$1"; project_config_load "$2"' _ "$self" "$repo"
    refused "a python3 that does not work" "python3 failed: no python here" env PATH="$tmp/bad-python" "$bash_path" -c '. "$1"; project_config_load "$2"' _ "$self" "$repo"
    refused "a python3 that says nothing" "gave no complete answer" env PATH="$tmp/quiet-python" "$bash_path" -c '. "$1"; project_config_load "$2"' _ "$self" "$repo"
    refused "~/ without a home folder" "HOME is not set" env -u HOME bash "$self" --root "$repo" --get workspace

    # The sourced functions.
    gives "sourced: the functions, under set -eu" "demo|web	Web	Web build — all" sourced "$repo" 'project_config_load; n="$(project_config_get name)"; echo "$n|$(project_config_platforms | head -n 1)"'
    gives "sourced: the suites of one platform, without its id" "Web UI tests	WEB_UI_LIMIT	web	scripts/web-ui.sh" sourced "$repo" 'project_config_suites web | head -n 1'
    gives "sourced: a platform without suites" "" sourced "$repo" 'project_config_suites desk'
    refused "sourced: an unknown platform" "'we' is not the id of a platform" sourced "$repo" 'project_config_suites we'
    gives "sourced: no load is needed" "demo" sourced "$repo" 'project_config_get name'
    gives "sourced: another folder than the current one" "demo" sourced "$tmp/nowhere" "project_config_load '$repo'; project_config_get name"
    gives "sourced: read once, then kept" "demo demo" sourced "$repo" "project_config_load; a=\"\$(project_config_get name)\"; mv '$file' '$file.away'; project_config_load; echo \"\$a \$(project_config_get name)\"; mv '$file.away' '$file'"
    gives "sourced: nothing is taken from the environment" "demo" env PROJECT_CONFIG_STATE=ok PROJECT_CONFIG_CACHE="S	name	other" bash -c 'cd "$1" && . "$2" && project_config_get name' _ "$repo" "$self"
    run sourced "$repo" "project_config_load '$tmp/nowhere' || true; project_config_get name || true; project_config_list platforms || true"
    if [ -z "$out" ] && [ "$(wc -l < "$tmp/err" | tr -d ' ')" = 3 ]; then result "sourced: after a failed load every function fails" ""
    else result "sourced: after a failed load every function fails" "stdout '$out', stderr '$err'"; fi

    run reader --nonsense
    if [ "$rc" = 2 ] && [ -z "$out" ]; then result "an unknown option is a usage error" ""; else result "an unknown option is a usage error" "exit $rc, '$out'"; fi
    run reader --file "$file" --get name
    if [ "$rc" = 2 ] && [ -z "$out" ]; then result "--file goes with --dump only" ""; else result "--file goes with --dump only" "exit $rc, '$out'"; fi

    if [ "$failed" = 0 ]; then echo "project-config self-test: all $total passed"; return 0; fi
    echo "!! project-config self-test: $failed of $total FAILED"
    return 1
}

project_config_usage() { echo "$PROJECT_CONFIG_USAGE" >&2; exit 2; }

project_config_main() {
    local root="" file="" mode="" key=""
    while [ $# -gt 0 ]; do
        case "$1" in
            --self-test) [ $# = 1 ] && [ -z "$root$file$mode" ] || project_config_usage; project_config_self_test; exit $? ;;
            --root) [ $# -ge 2 ] && [ -n "$2" ] || project_config_usage; root="$2"; shift 2 ;;
            --file) [ $# -ge 2 ] && [ -n "$2" ] || project_config_usage; file="$2"; shift 2 ;;
            --get | --list) [ $# -ge 2 ] && [ -z "$mode" ] || project_config_usage; mode="$1"; key="$2"; shift 2 ;;
            --dump) [ -z "$mode" ] || project_config_usage; mode="$1"; shift ;;
            *) project_config_usage ;;
        esac
    done
    [ -n "$mode" ] || project_config_usage
    if [ -n "$file" ]; then
        [ "$mode" = --dump ] && [ -z "$root" ] || project_config_usage
        project_config_read "$file" "$PROJECT_CONFIG_FILE" || exit 1
    else
        project_config_load "${root:-.}" || exit 1
    fi
    case "$mode" in
        --get) project_config_get "$key" ;;
        --list) project_config_list "$key" ;;
        --dump) printf '%s' "$PROJECT_CONFIG_CACHE" ;;
    esac
}

project_config_main "$@"
