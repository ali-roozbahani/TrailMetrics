#!/usr/bin/env bash
# Claude Code PreToolUse hook of the worker subagent, `worker_agent` of the project's settings. It keeps the worker inside its
# own git worktree and its allowed paths, and away from everything that leaves the machine or belongs
# to the orchestrator. Wire format as the other hooks (scripts/claude-hooks/block-git-push.sh): stdin
# JSON with `.tool_name`, `.tool_input` and `.cwd`; exit 0 = no decision (the normal permission flow
# goes on), exit 2 = block, stderr is the reason fed back to the subagent.
#
# Two ways to run it:
#   guard.sh                  named by the `hooks:` block in the front matter of the worker's agent file
#                             (.claude/agents/<worker>.md), so it runs only while the worker runs and judges every call it
#                             gets, whatever agent type the input names. This repository uses this way.
#   guard.sh --session-hook   a PreToolUse hook of the whole session, for a plugin: Claude Code ignores `hooks:` in the agent
#                             file of a plugin. In the plugin's hooks.json: matcher
#                             "Write|Edit|MultiEdit|NotebookEdit|Bash|Read|Grep|Glob", command
#                             "\"$CLAUDE_PLUGIN_ROOT\"/scripts/subagent/guard.sh --session-hook". It judges only a call whose
#                             `.agent_type` is `<worker_agent>` or `<plugin>:<worker_agent>` (scripts/claude-hooks/is-agent.jq)
#                             and lets every other caller pass at once, without a log line. A caller it cannot place: with an
#                             `agent_id` and no readable type it is blocked; with neither it is the main session and passes.
#                             While the settings cannot be read, a caller with an agent type is blocked, as it may be the
#                             worker; the main session passes and can repair them.
#
# The project's settings (config/workflow/project.json of the main clone, read with scripts/lib/project-config.sh) give the
# worker's name, the secrets files and the state folder of the log. They come from the main clone and never from the
# worktree, whose files the worker may change. Settings that cannot be read block every call that is judged: the worker
# cannot repair them, the orchestrator can.
#
# The worktree and its allowed paths come from `.cwd`: the git work tree it is in must be a linked
# worktree with the `tm-subagent` record that scripts/subagent/worktree.sh create writes (in the
# worktree's own git directory). Another directory, or a worktree without the record, blocks every call
# (fail closed). But a subagent's hook always gets the main clone as `cwd`: the shell is reset to
# it before every call and a `cd` does not last (two real runs showed it). So from the main clone the
# guard judges by what the call names: Read, Grep and Glob by the secrets names and by staying inside the
# main clone (an absolute path elsewhere is refused); Write, Edit and
# the like by their absolute target path, which must lie in a worktree under the worktree folder
# (then that worktree's allowed paths apply); Bash only when the command begins with
# `cd <the root of a worktree under the worktree folder>`, and the rest of it is judged as if the shell
# were there. The implementer therefore starts every Bash command with `cd <worktree> &&`. What the
# guard cannot tell is which worktree is the caller's own: an implementer could write into another
# implementer's worktree, within that worktree's allowed paths; the uncommitted change would show in the
# other worktree, whose `take` refuses it. The record's `allowed` list is read through
# `worktree.sh check-path`, the same matcher `worktree.sh take` applies to the commits afterwards.
#
# Write, Edit, MultiEdit, NotebookEdit: the target must resolve (directories through `cd -P`, so a
#   link in the path is followed) to a file inside the worktree, not be a symbolic link itself, have no
#   `..` component and be an allowed path.
# Read, Grep, Glob: refused when they name, or resolve to, a git-ignored secrets file: one of `secret_files` of the settings,
#   known by its file name wherever it lies (the main clone, a worktree, another folder), or a dotenv file (`.env*`, in every
#   project). The worktree path of such a file is not covered by the
#   rooted deny rules of .claude/settings.json; that is why this exists.
# Bash: refused when the command names a secrets file (the same names; the rooted deny rules of
#   .claude/settings.json also refuse a command that spells them, for any path). A command that reads
#   the linked file without spelling its name (`grep -R KEY .`, `cat *`, a glob) is not seen: the
#   orchestrator links the files (the `worktree_flag` options of worktree.sh) only for an implementer that needs the build, and
#   the settings deny rules for the worktree's paths (given to the owner as text) are the second lock.
#   Also refused: a git command whose subcommand is push, remote, config, credential, update-ref, worktree, fetch or
#   pull (`git_rule`). The text is read with its quotes and backslashes removed, so a name written in pieces
#   (`g"i"t`, `'git'`, `gi\t`, `git "pu"sh`) or inside `bash -c '...'`, behind env or xargs, by its path, after global
#   options or run by `git rebase -x` is judged as the command it runs. For a read-only subcommand (GIT_READ_ONLY:
#   grep, log, show, diff, ls-files, status, blame, cat-file, rev-parse, rev-list, shortlog, describe) the subcommand
#   decides, so `git grep x -- config` and `git log --grep push` pass; any other git command whose arguments hold one
#   of the eight words as a word is refused, as before (`git commit -m 'fix the remote word'`; owner decision of
#   2026-12-16, option (b)). Refused as well: an unknown git global
#   option, a subcommand built from a variable, a glob or a substitution, a dashed helper (`git-push`,
#   `git-remote-https`), `git grep -O` (it starts a program), `git -c`, `--config-env`, `--exec-path` or an
#   `alias.` (an alias can be a push), and any command whose command word is a variable or a substitution
#   (`$G push`, `$(echo git) push`: the program cannot be told; `command_word_rule`); `gh`
#   (pull requests, merges, the API); `claude`; `curl`, `wget`, `ssh`, `scp`, `rsync`; the orchestrator's
#   scripts (`scripts/subagent/worktree.sh`, `scripts/queue/`, `scripts/local-review`,
#   `scripts/set-pr-body.sh`, `scripts/pre-push-check.sh`, the gate); or a `cd`/`pushd` whose target
#   leaves the worktree or cannot be read (`..`, `~`, `-`, a variable, an absolute path elsewhere).
#   One exception to the gate: the command (after its leading `cd <worktree> && `) is exactly
#   `scripts/heavy-run.sh scripts/pre-push-check.sh --static`, the static checks, which record no pass. The full gate,
#   `--static` with any other argument or any other command next to it, and `--static` outside the lock stay refused.
#   Other rules still match a word of the text (the orchestrator's scripts, gh, curl and the like), so a harmless
#   command that spells one of them is refused too.
#
# Every block message ends with STOP_SENTENCE: the worker does not run the call again in other words, in pieces or
# with another command or tool, but stops that step and reports it. No message invites a rewording.
#
# After a block (owner decision of 2026-12-16, the S6 case of epic neutral-workflow: a worker whose `git show` of a
# file was blocked printed the same changes with `git diff | awk`). Every block writes an empty marker
# <state_dir>/queue/subagent/blocked/<agent_id> (WF_GUARD_BLOCKED_DIR in the self-test; `no-agent-id` when the input
# has none). From then on that worker is in the after-block mode for the rest of its run (`after_block_check`): Read,
# Grep and Glob only of its own allowed paths, build/worker-logs/ and its task file (files are read with these tools
# only); Write and the like as before. Bash is an allowlist (owner decision of 2026-12-16, option (a); nothing else
# runs): `git status`, `git add` (-A, -u, -q and its own paths), `git commit` (-m, -q, -a and its own paths; no
# message from a file), `git diff`/`log`/`show` with `--` and its own paths (options of GIT_VIEW_OPTS only), through
# scripts/heavy-run.sh exactly a command that the section "Tests to run" of its task file names in backquotes,
# `mkdir` (-p) of its own paths, and `echo`/`printf`. Commands are joined by `;`, `&&` or `||` only: no pipe, no
# background job, no input redirection, no shell reader; an output redirection (`>`, `>>`, `&>`, `>&`) goes only into
# its own paths, build/worker-logs/ or /dev/null, never its task file, and any other operator is refused. No variable
# but `$?`, no substitution, brace, subshell, heredoc, `~` word or second line.
# So the worker can still finish its own files, test, commit and report, and can read nothing else, whether a
# command names the blocked file or not. Another worker, and a worker that was never blocked, are not affected. A
# record of blocks that cannot be written blocks every call (the guard could not tell). The mode needs python3
# (shlex), and blocks when it is missing; scripts/dev/clean-agent-workspace.sh deletes markers older than 3 days.
#
# What it does not do: it reads command text. A write through a shell redirection, `sed -i`, `tee`, a
# script the implementer wrote and runs, a program that builds a command inside itself (`python -c` with string
# pieces, `perl`, `awk system()`), or a path built from a variable is not seen before a first block, and a Bash call
# that leaves the worktree without `cd` text (`git -C /elsewhere`) is not caught except for the rules
# above. `worktree.sh take` refuses afterwards any commit outside the allowed paths, and the
# orchestrator reviews the diff, which is the check that does not depend on this hook. Three real
# implementer runs showed that this hook fires for a subagent's tool calls, that its message reaches the
# subagent, and that `.cwd` is the main clone on every call (see the paragraph above). The hook input carries
# `agent_id` (all 973 logged calls of the 10 workers of epic neutral-workflow had one), and the record of blocks is
# keyed by it.
#
# What it records. Every call it judges, allowed or blocked, appends one tab-separated line to the guard log,
# ${WF_GUARD_LOG:-<state_dir>/queue/subagent/guard.log} (outside the repository, in the
# queue folder, where scripts/dev/clean-agent-workspace.sh removes the lines older than 3 days at the
# start of every task), and `scripts/subagent/guard.sh --log
# [<n>]` prints its last n lines (default 40). Columns: time, ALLOW or BLOCK, tool, agent_id,
# agent_type, the key names of the hook input, the call's cwd, and for a BLOCK the reason (at most 300
# characters) and the command or path that was blocked (at most 200). In both a word with `=`, `://` or
# `@` is replaced by `<value>` (the same rule as in scripts/heavy-run.sh, `redact`, and worktree.sh,
# `redact_cmd`: change all three together), and no command or path is logged when the block is the secrets rule, as the text may hold a secret
# value. The rule is by word: a secret passed as a separate word (`--token abc`) is not recognized. The
# log is local, outside the repository. So a run answers, from the file:
#   - whether the hook input carries the subagent's id: the `agent_id` column is `-` when it does not,
#     and the key names show every field the input had;
#   - what a block inside a subagent was (the BLOCK lines, which the subagent only sees as a message);
# A call that gets no line never reached the hook, or was blocked because the settings, which name the log's folder, cannot
# be read. Nothing else is recorded (no file content, no
# command output). Writing the log can never change a decision: a log that cannot be written is ignored.
#
# Needs jq. BREAK-GLASS (human only): remove the `hooks:` block from the worker's agent file.
# Bash 3.2 compatible.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKTREE="$SCRIPT_DIR/worktree.sh"
READER="$SCRIPT_DIR/../lib/project-config.sh"
IS_AGENT="$SCRIPT_DIR/../claude-hooks/is-agent.jq"
# The dotenv family, as a path and as a word anywhere in a command line.
DOTENV_PATH_RE='(^|/)\.env([^/]*)?$'
DOTENV_WORD_RE='(^|[^[:alnum:]_])\.env([^[:alnum:]]|$)'
# A command's leading `cd <dir> && `, and the rest of it (BASH_REMATCH[1]).
CD_PREFIX_RE='^cd +[^ ;&|]+ +&& +(.*)$'

# From the settings (read_settings); the name stays `worker` while they cannot be read.
WORKER=worker
SECRET_NAMES=""    # the secrets files' names, one per line
SECRET_LABELS=""   # how a message names them: `<label>, <label>, `
SETTINGS_PROBLEM="the project's settings were not read"
GUARD_LOG="${WF_GUARD_LOG:-}"
LOG_PREFIX=""   # tool, agent_id, agent_type, input keys, cwd: set once the input is read
LOG_BLOCKED=""  # the command or path of the call, for a BLOCK line

# One line per call (see "What it records"). It runs as the EXIT trap, so every path out of guard() is
# logged, and it can never change the decision: its own failures are ignored and its status is dropped.
# redact_words: one line on stdin, the same line on stdout with every word that may carry a value (an
# assignment, a URL, a user@host) replaced by `<value>`. The one copy of the rule in this script; the
# Perl `redact` of scripts/heavy-run.sh is the other, and the two must stay the same.
redact_words() { tr '\t\r\n' '   ' | awk '{ for (i = 1; i <= NF; i++) if ($i ~ /=|:\/\/|@/) $i = "<value>"; print }'; }

log_call() { # log_call <exit status of the guard> [<reason>]
    local verdict=ALLOW reason="${2:-}" blocked="$LOG_BLOCKED"
    [ "$1" = 0 ] || verdict=BLOCK
    [ -n "$GUARD_LOG" ] || return 0
    # A command or path that names a secrets file may hold a secret value: its text is not logged.
    case "$reason" in *"secrets file"*) blocked="(not logged: it names a secrets file)" ;; esac
    [ -n "$LOG_PREFIX" ] || LOG_PREFIX="-	-	-	-	-"
    # Value-like words never reach the log, in the reason (many reasons quote a word of the call) or in
    # the blocked command; the rest of the words stay.
    reason="$(printf '%s' "$reason" | redact_words | cut -c1-300)"
    blocked="$(printf '%s' "$blocked" | redact_words | cut -c1-200)"
    mkdir -p "$(dirname "$GUARD_LOG")" 2>/dev/null || return 0
    if [ "$verdict" = BLOCK ]; then
        printf '%s\t%s\t%s\t%s\t%s\n' "$(date +%Y-%m-%dT%H:%M:%S)" "$verdict" "$LOG_PREFIX" "$reason" "$blocked" >> "$GUARD_LOG" 2>/dev/null
    else
        printf '%s\t%s\t%s\t-\t-\n' "$(date +%Y-%m-%dT%H:%M:%S)" "$verdict" "$LOG_PREFIX" >> "$GUARD_LOG" 2>/dev/null
    fi
    return 0
}

# Every block message ends with this sentence and never invites a rewording (owner decision of 2026-12-15).
STOP_SENTENCE="Do not run it again in other words, in pieces, or with another command or tool: stop this step and report the block to the orchestrator (STATUS: BLOCKED or NOTES)."
# The record of blocks (see "After a block"): one empty file per worker that has been blocked, named by its agent_id.
BLOCKED_DIR="${WF_GUARD_BLOCKED_DIR:-}"
AGENT_KEY=""
DENY_REASON=""
deny() {
    DENY_REASON="$* $STOP_SENTENCE"
    # A worker that has been blocked once stays in the after-block mode for the rest of its run. A marker that cannot be
    # written changes nothing here (the call is blocked anyway); the next call finds the folder unusable and is blocked.
    if [ -n "$BLOCKED_DIR" ] && [ -n "$AGENT_KEY" ]; then
        { mkdir -p "$BLOCKED_DIR" && : > "$BLOCKED_DIR/$AGENT_KEY"; } 2>/dev/null || true
    fi
    echo "$WORKER guard: $DENY_REASON" >&2
    exit 2
}

# main_clone <dir>: the top directory of the main clone <dir> belongs to (of a worktree: the clone it was made from).
main_clone() {
    local common
    [ -n "$1" ] && common="$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 1
    case "$common" in
        */.git) (cd "$common/.." 2>/dev/null && pwd -P) ;;
        *) git -C "$1" rev-parse --show-toplevel 2>/dev/null ;;
    esac
}

# read_settings <dir>...: reads the settings of the first <dir> that is in a git repository. Returns 1 with SETTINGS_PROBLEM,
# which names the file, when they cannot be used.
read_settings() {
    local dir main="" state platforms files rows
    for dir in "$@"; do main="$(main_clone "$dir")" && [ -n "$main" ] && break; done
    # shellcheck source=/dev/null
    if { [ -f "$READER" ] && . "$READER" && project_config_load "${main:-$PWD}" && WORKER="$(project_config_get worker_agent)" \
        && state="$(project_config_get state_dir)" && platforms="$(project_config_list platforms)" \
        && files="$(project_config_list secret_files)" \
        && rows="$(printf '%s\n--\n%s\n' "$platforms" "$files" | awk -f "$SCRIPT_DIR/secret-files.awk")"; } 2>/dev/null; then
        SECRET_NAMES="$(printf '%s\n' "$rows" | cut -f3)"
        SECRET_LABELS="$(printf '%s\n' "$rows" | awk -F '\t' 'NF { printf "%s, ", $4 }')"
        GUARD_LOG="${GUARD_LOG:-$state/queue/subagent/guard.log}"
        BLOCKED_DIR="${BLOCKED_DIR:-$state/queue/subagent/blocked}"
        SETTINGS_PROBLEM=""
        return 0
    fi
    WORKER=worker
    SETTINGS_PROBLEM="${PROJECT_CONFIG_REASON:-$READER or secret-files.awk cannot be used}"
    SETTINGS_PROBLEM="the project's settings (config/workflow/project.json in the main clone) cannot be used: ${SETTINGS_PROBLEM#config/workflow/project.json: }. Every call is blocked until the orchestrator has repaired that file: stop and report it"
    return 1
}

# names_secret <text> <dotenv pattern>: the text holds the name of a secrets file. The names are literal text.
names_secret() {
    local name
    while IFS= read -r name; do
        [ -n "$name" ] || continue
        case "$1" in *"$name"*) return 0 ;; esac
    done <<< "$SECRET_NAMES"
    printf '%s' "$1" | grep -Eq "$2"
}

# unsplit <text>: the command text with line continuations joined and every quote and backslash removed, so that a word
# written in pieces (`g"i"t`, `'git'`, `gi\t`, `bash -c 'git push'`) reads as the word the shell runs. Used by the rules
# below; quotes do not change which command runs (scripts/claude-hooks/require-local-review.sh does the same).
unsplit() { local t="${1//\\$'\n'/ }"; printf '%s' "$t" | tr -d "\"'\\\\"; }

# GIT_REFUSED: the git subcommands the worker may not run (push, remotes, config, credentials, refs, worktrees, fetching).
GIT_REFUSED=' push remote config credential update-ref worktree fetch pull '
GIT_REFUSED_MSG="a git command that pushes, changes remotes, config, refs or worktrees, or fetches is not allowed here"
# GIT_READ_ONLY: the read-only subcommands whose arguments may spell a refused word (`git grep x -- config`).
GIT_READ_ONLY_LIST="grep, log, show, diff, ls-files, status, blame, cat-file, rev-parse, rev-list, shortlog, describe"
GIT_READ_ONLY=" ${GIT_READ_ONLY_LIST//, / } "

# git_rule <command>: refuses a git command by its subcommand, not by a word anywhere in it. Every word `git` or `*/git` of
# every simple command is judged (also behind env, xargs, bash -c and inside git rebase -x), its global options skipped;
# the first other word is the subcommand. An unknown global option, a subcommand that is a variable, a glob or a
# substitution, `-c`, `--config-env`, `--exec-path`, a dashed helper (`git-push`, `git-remote-https`) and
# `git grep -O` (it starts a program) are refused too. A read-only subcommand (GIT_READ_ONLY) whose arguments spell a
# refused word (`git grep x -- config`, `git log --grep push`) is allowed; any other subcommand with such a word among
# its arguments is refused, after every git word of the command has been judged.
git_rule() {
    local seg w base j n sub o later=""
    local -a ws
    while IFS= read -r seg; do
        read -r -a ws <<< "$seg"
        n=${#ws[@]}
        j=0
        while [ "$j" -lt "$n" ]; do
            w="${ws[$j]}"; base="${w##*/}"; j=$((j + 1))
            case "$base" in
                git-push | git-pull | git-fetch | git-fetch-pack | git-send-pack | git-remote | git-remote-* | git-config \
                    | git-credential | git-credential-* | git-update-ref | git-worktree)
                    deny "$GIT_REFUSED_MSG ($base); commit in this worktree and stop (the orchestrator takes the commits)" ;;
                git) ;;
                *) continue ;;
            esac
            sub=""
            while [ "$j" -lt "$n" ]; do
                o="${ws[$j]}"
                case "$o" in
                    -c | -c* | --config-env | --config-env=* | --exec-path | --exec-path=*)
                        deny "git -c, --config-env, --exec-path and aliases can run another command under git's name: not allowed here" ;;
                    -C | --git-dir | --work-tree | --namespace | --super-prefix) j=$((j + 2)) ;;
                    --git-dir=* | --work-tree=* | --namespace=* | --super-prefix=* | --no-pager | -p | -P | --paginate | --bare \
                        | --literal-pathspecs | --glob-pathspecs | --noglob-pathspecs | --icase-pathspecs | --no-replace-objects \
                        | --no-optional-locks | --no-lazy-fetch | --no-advice) j=$((j + 1)) ;;
                    --version | --help | -h | --html-path | --man-path | --info-path) j=$n; break ;;
                    -*) deny "git $o: the guard does not know this git option, so it cannot tell which git command runs" ;;
                    *) sub="$o"; j=$((j + 1)); break ;;
                esac
            done
            [ -n "$sub" ] || continue
            case "$sub" in
                *'$'* | *'*'* | *'?'* | *'['* | *'{'*) deny "git '$sub': the git command is built from a variable, a glob or a substitution, so the guard cannot tell which one runs" ;;
            esac
            case "$GIT_REFUSED" in *" $sub "*) deny "$GIT_REFUSED_MSG (git $sub); commit in this worktree and stop (the orchestrator takes the commits)" ;; esac
            # Only a read-only subcommand may carry a refused word among its arguments (owner decision of 2026-12-16,
            # option (b)); any other git command with such a word is refused, as the old word rule did.
            case "$GIT_READ_ONLY" in
                *" $sub "*) ;;
                *) for o in "${ws[@]:$j}"; do
                       case "$GIT_REFUSED" in *" $o "*) [ -n "$later" ] || later="$GIT_REFUSED_MSG: 'git $sub' has the word '$o' among its arguments, and only a read-only git command ($GIT_READ_ONLY_LIST) may; commit in this worktree and stop (the orchestrator takes the commits)" ;; esac
                   done ;;
            esac
            if [ "$sub" = grep ]; then
                for o in "${ws[@]:$j}"; do
                    case "$o" in -O* | --open-files-in-pager*) deny "git grep $o starts a program: not allowed here" ;; esac
                done
            fi
        done
    done <<< "$(unsplit "$1" | sed -E 's/(&&|\|\||;|\||&|\(|\)|`)/\n/g')"
    # The argument rule is judged after every git word, so that a refused subcommand is named first.
    [ -z "$later" ] || deny "$later"
}

# command_word_rule <command>: refuses a simple command whose command word is a variable or a substitution (`$G push`,
# `$(echo git) push`, `` `x` ``), also behind env, command, exec, nohup, time, nice, sudo, xargs and `bash -c`: the guard
# cannot tell which program it runs.
command_word_rule() {
    local seg w i n
    local -a ws
    while IFS= read -r seg; do
        read -r -a ws <<< "$seg"
        n=${#ws[@]}; i=0
        while [ "$i" -lt "$n" ]; do
            w="${ws[$i]}"
            case "$w" in
                [A-Za-z_]*=*) case "${w%%=*}" in *[!A-Za-z0-9_]*) break ;; esac; i=$((i + 1)) ;;
                env | command | exec | nohup | time | nice | sudo | xargs | builtin) i=$((i + 1))
                    while [ "$i" -lt "$n" ]; do case "${ws[$i]}" in -*) i=$((i + 1)) ;; *) break ;; esac; done ;;
                bash | sh | zsh | dash | ksh | */bash | */sh | */zsh | */dash | */ksh)
                    case "${ws[$((i + 1))]:-}" in -*c) i=$((i + 2)) ;; *) break ;; esac ;;
                *) break ;;
            esac
        done
        case "${ws[$i]:-}" in
            '$'* | '`'*) deny "the command word '${ws[$i]}' is a variable or a substitution, so the guard cannot tell which program runs" ;;
        esac
    done <<< "$(unsplit "$1" | sed -E 's/(&&|\|\||;|\||&)/\n/g')"
}

# after_block_check <tool> <cwd> <root>: the after-block mode (see "After a block"). Prints nothing and returns 0 when the
# call stays inside the worker's own allowed paths; otherwise blocks with the reason. The command is parsed by Python's
# shlex (quotes, redirections, pipes), which the mode needs and the rules above do not.
after_block_check() {
    local reason
    command -v python3 >/dev/null 2>&1 || deny "after a block the guard needs python3 to judge a call, and it is missing"
    reason="$(T="$1" C="$2" R="$3" W="${wts:-${WF_WORKTREE_DIR:-$3/.claude/worktrees}}" S="$WORKTREE" I="$input" python3 -I - <<'PY' 2>&1
import json, os, shlex, subprocess, sys

tool, cwd, root, wts, script = (os.environ[k] for k in "TCRWS")
ti = json.loads(os.environ["I"]).get("tool_input") or {}
LOGS = "build/worker-logs"

def refuse(why):
    print(why)
    sys.exit(0)

def place(path, base):
    """(worktree root, path inside it), ('TASK', '') for a task file, or None."""
    if "/../" in "/" + path + "/":
        return None
    a = os.path.realpath(path if path.startswith("/") else os.path.join(base, path))
    w = os.path.realpath(wts) if os.path.isdir(wts) else None
    if w and a.startswith(w + "/"):
        rest = a[len(w) + 1:]
        if "/" not in rest and rest.endswith(".task.md"):
            return ("TASK", "")
        name = rest.split("/", 1)[0]
        return (w + "/" + name, rest[len(name) + 1:])
    r = os.path.realpath(root)
    if a == r:
        return (r, "")
    if a.startswith(r + "/"):
        return (r, a[len(r) + 1:])
    return None

def own(path, base, task_ok=True):
    p = place(path, base)
    if p is None:
        return False
    wt, rel = p
    if wt == "TASK":
        return task_ok
    if rel == "":
        return False
    if rel == LOGS or rel.startswith(LOGS + "/"):
        return True
    if os.path.isdir(os.path.join(wt, rel)) and not rel.endswith("/"):
        rel += "/"  # an allowed directory is recorded with its slash (worktree.sh, path_allowed)
    rec = subprocess.run(["git", "-C", wt, "rev-parse", "--path-format=absolute", "--git-path", "tm-subagent"],
                         capture_output=True, text=True)
    if rec.returncode != 0 or not os.path.isfile(rec.stdout.strip() + "/allowed"):
        return False
    return subprocess.run(["bash", script, "check-path", wt, rel], capture_output=True).returncode == 0

def need(path, base, what, task_ok=True):
    if not own(path, base, task_ok):
        refuse(f"{what} '{path}' is not one of its allowed paths, {LOGS}/ or its task file")

if tool in ("Write", "Edit", "MultiEdit", "NotebookEdit"):
    sys.exit(0)  # judged by the allowed paths already
if tool == "Read":
    need(ti.get("file_path") or "", cwd, "the read of")
    sys.exit(0)
if tool in ("Grep", "Glob"):
    base = ti.get("path")
    if not base:
        refuse(f"a {tool} without a path searches the whole clone")
    need(base, cwd, f"the {tool} of")
    pat = ti.get("pattern") or ""
    if tool == "Glob" and (pat.startswith("/") or "/../" in "/" + pat + "/"):
        need(pat, base, "the Glob of")
    sys.exit(0)
if tool != "Bash":
    refuse(f"the tool {tool}")

cmd = ti.get("command") or ""
base = cwd
words = cmd.split(None, 3)
if len(words) == 2 and words[0] == "cd":
    sys.exit(0)  # the leading cd alone, judged above
if len(words) >= 3 and words[0] == "cd" and words[2] == "&&":
    base = os.path.realpath(words[1])
    cmd = cmd.split("&&", 1)[1]
cmd = cmd.strip()
if "\n" in cmd:
    refuse("a command of more than one line")
for bad in ("`", "$(", "${", "<<", "<(", ">(", "{", "}"):
    if bad in cmd:
        refuse(f"'{bad}' in the command")
if "$" in cmd.replace("$?", ""):
    refuse("a variable in the command")
try:
    lex = shlex.shlex(cmd, posix=True, punctuation_chars=True)
    lex.whitespace_split = True
    tokens = list(lex)
except ValueError as e:
    refuse(f"the command cannot be read ({e})")

# After a block the shell is an allowlist (owner decision of 2026-12-16, option (a)): commands joined by ;, && or ||, no
# pipe, no background job, no input redirection; an output redirection only into its own paths, build/worker-logs/ or
# /dev/null (never its task file). An operator the guard cannot judge is refused.
SEPS = {";", "&&", "||"}
OUT = {">", ">>", ">&", "&>", "&>>"}
commands, cur, i = [], [], 0
while i < len(tokens):
    t = tokens[i]
    if t in SEPS:
        commands.append(cur); cur = []
    elif t in ("|", "|&", "&"):
        refuse("a pipe or a background job")
    elif "(" in t or ")" in t:
        refuse("a subshell or group")
    elif t and set(t) <= set("<>&|;"):
        if "<" in t:
            refuse("an input redirection (it reads files only with the Read and Grep tools)")
        if t not in OUT:
            refuse(f"the operator '{t}'")
        if i + 1 >= len(tokens):
            refuse("a redirection without a target")
        target = tokens[i + 1]
        if cur and cur[-1].isdigit():
            cur.pop()
        if not ((t == ">&" and target.isdigit()) or target == "/dev/null"):
            need(target, base, "the output", task_ok=False)
        i += 1
    else:
        if t.startswith("~"):
            refuse("a path from the home folder")
        cur.append(t)
    i += 1
commands.append(cur)

def task_tests():
    """The commands in backquotes under '## Tests to run' of this worktree's task file (<worktree folder>/<name>.task.md),
    each with its words joined by one space and a leading scripts/heavy-run.sh left out."""
    p = place(base, cwd)
    w = os.path.realpath(wts) if os.path.isdir(wts) else None
    if p is None or p[0] == "TASK" or not w or not p[0].startswith(w + "/"):
        return set()
    try:
        text = open(p[0] + ".task.md", encoding="utf-8").read()
    except OSError:
        return set()
    found, inside = set(), False
    for line in text.splitlines():
        if line.startswith("#"):
            inside = line.lstrip("#").strip().lower() == "tests to run"
            continue
        if inside:
            for k, piece in enumerate(line.split("`")):
                if k % 2:
                    words = piece.split()
                    if words[:1] == ["scripts/heavy-run.sh"]:
                        words = words[1:]
                    if words:
                        found.add(" ".join(words))
    return found

# The options git log, diff and show may carry after a block: none prints content beyond the pathspecs or writes a file.
GIT_VIEW_OPTS = {"--stat", "--name-only", "--name-status", "--numstat", "--shortstat", "--summary", "--dirstat",
                 "--oneline", "--no-patch", "-s", "--no-color", "--decorate", "--no-decorate", "--graph",
                 "--abbrev-commit", "--reverse", "--cached", "--staged", "--quiet", "--exit-code", "--first-parent",
                 "--no-merges", "--merges", "-n"}
GIT_VIEW_PREFIXES = ("--max-count=", "--format=", "--pretty=", "--since=", "--until=", "--author=", "--color=never",
                     "--stat=", "--abbrev=", "--date=")
STATUS_OPTS = {"-s", "--short", "--porcelain", "--porcelain=v1", "--porcelain=v2", "-b", "--branch", "-uno", "-unormal",
               "-uall", "--untracked-files=no", "--untracked-files=normal", "--untracked-files=all"}
ADD_OPTS = {"-A", "--all", "-u", "--update", "-q", "--quiet"}

def own_paths(args, what):
    for a in args:
        if a != "--":
            need(a, base, what, task_ok=False)

def git(args):
    if not args:
        refuse("git without a command")
    sub, rest = args[0], args[1:]
    if sub == "status":
        for a in rest:
            if a.startswith("-") and a != "--" and a not in STATUS_OPTS:
                refuse(f"git status {a}")
        own_paths([a for a in rest if not a.startswith("-")], "the path")
        return
    if sub == "add":
        for a in rest:
            if a.startswith("-") and a != "--" and a not in ADD_OPTS:
                refuse(f"git add {a}")
        own_paths([a for a in rest if not a.startswith("-")], "the path")
        return
    if sub == "commit":
        # Only -m/--message, -q, -a and its own paths: no option that reads a file into the message (-F in any form).
        k = 0
        while k < len(rest):
            a = rest[k]
            if a in ("-m", "--message"):
                k += 2
                continue
            if a.startswith(("--message=", "-m")) or a in ("-q", "--quiet", "-a", "--all", "--"):
                k += 1
                continue
            if a.startswith("-") and not a.startswith("--") and set(a[1:]) <= set("qam"):
                k += 2 if a.endswith("m") else 1
                continue
            if a.startswith("-"):
                refuse(f"git commit {a}: after a block git commit takes only -m, -q, -a and its own paths")
            need(a, base, "the path", task_ok=False)
            k += 1
        return
    if sub in ("log", "diff", "show"):
        if "--" not in rest or not rest[rest.index("--") + 1:]:
            refuse(f"git {sub} without -- and its own paths")
        before, after = rest[:rest.index("--")], rest[rest.index("--") + 1:]
        for a in before:
            if a.startswith("-"):
                if not (a in GIT_VIEW_OPTS or a.startswith(GIT_VIEW_PREFIXES) or (len(a) > 1 and a[1:].isdigit())):
                    refuse(f"git {sub} {a}: after a block git {sub} takes only options that print no more than its paths")
            elif ":" in a:
                refuse(f"git {sub} {a}: a file named in a revision (only pathspecs after --)")
        own_paths(after, "the path")
        return
    refuse(f"git {sub}")

for c in commands:
    if not c:
        continue
    name, args = c[0], c[1:]
    if name == "git":
        git(args)
    elif name in ("scripts/heavy-run.sh", "./scripts/heavy-run.sh"):
        rest = list(args)
        if rest[:1] == ["--max-wait"]:
            rest = rest[2:]
        if not rest or " ".join(rest) not in task_tests():
            refuse("scripts/heavy-run.sh with a command that the section 'Tests to run' of its task file does not name")
    elif name == "mkdir":
        for a in args:
            if a.startswith("-") and a != "-p":
                refuse(f"mkdir {a}")
        own_paths([a for a in args if not a.startswith("-")], "the folder")
    elif name in ("echo", "printf"):
        continue  # it reads no file; a redirection of its output is judged above
    else:
        refuse(f"the command '{name}' (after a block the shell runs only git status, add, commit, diff, log, show, "
               "the task's tests, mkdir, echo and printf; files are read with the Read and Grep tools)")
PY
)" || deny "after a block the guard could not judge this call (python3 failed)"
    [ -z "$reason" ] || deny "after a block this worker reads files only with Read and Grep (its own allowed paths, build/worker-logs/ and its task file), and its shell runs only git status, add, commit, git diff, log and show of its own paths, the tests its task file names, mkdir of its own paths, echo and printf, writing only into its own paths: $reason"
}

# judged_in_session <input>: --session-hook only. 0: the call is the worker's, or a caller that cannot be placed, then with
# the reason to block it in CALLER_PROBLEM; 1: another caller, which passes.
CALLER_PROBLEM=""
judged_in_session() {
    local caller rc=0
    if ! command -v jq >/dev/null 2>&1; then
        case "$1" in *agent_id* | *agent_type*) return 0 ;; *) return 1 ;; esac # guard() blocks without jq
    fi
    caller="$(printf '%s' "$1" | jq -r 'if (.agent_type | type) == "string" and .agent_type != "" then "typed"
        elif .agent_id != null then "untyped" else "main" end' 2>/dev/null)" || caller=unreadable
    case "$caller" in
        main) return 1 ;;
        typed) ;;
        untyped) CALLER_PROBLEM="the hook input has an agent_id and no readable agent_type, so it is not known whether this is the worker"; return 0 ;;
        *) CALLER_PROBLEM="unreadable hook input"; return 0 ;;
    esac
    read_settings "$(printf '%s' "$1" | jq -r '.cwd | strings' 2>/dev/null)" "${CLAUDE_PROJECT_DIR:-}" "$PWD" || return 0 # guard() blocks
    printf '%s' "$1" | jq -e --arg name "$WORKER" -f "$IS_AGENT" >/dev/null 2>&1 || rc=$?
    case "$rc" in
        0) return 0 ;;
        1) return 1 ;;
        *) CALLER_PROBLEM="$IS_AGENT could not compare the agent type with the worker's name"; return 0 ;;
    esac
}

guard() { # guard [--session-hook]
    local input tool cwd root gitdir common rec p abs real dir rest base rel cmd seg word static_gate
    local -a words
    local wts="" mainmsg first target check_record after_block
    input="$(cat)"
    if [ "${1:-}" = --session-hook ]; then judged_in_session "$input" || exit 0; fi
    trap 'log_call $? "$DENY_REASON"' EXIT
    if ! command -v jq >/dev/null 2>&1; then
        read_settings "${CLAUDE_PROJECT_DIR:-}" "$PWD" # for the name and the log
        deny "jq is missing, so this hook cannot read the call"
    fi
    [ -z "$SETTINGS_PROBLEM" ] \
        || read_settings "$(printf '%s' "$input" | jq -r '.cwd | strings' 2>/dev/null)" "${CLAUDE_PROJECT_DIR:-}" "$PWD"
    LOG_PREFIX="$(printf '%s' "$input" | jq -r '[.tool_name // "-", .agent_id // "-", .agent_type // "-", (keys | join(",")), .cwd // "-"] | @tsv' 2>/dev/null)" || LOG_PREFIX=""
    LOG_BLOCKED="$(printf '%s' "$input" | jq -r '.tool_input.command // .tool_input.file_path // .tool_input.notebook_path // .tool_input.path // .tool_input.pattern // empty' 2>/dev/null)" || LOG_BLOCKED=""
    # The key of the record of blocks: the caller's agent_id with every other character than [A-Za-z0-9_-] replaced, or
    # `no-agent-id` when the input has none (all such callers then share one record, which only makes the mode stricter).
    AGENT_KEY="$(printf '%s' "$input" | jq -r '.agent_id // empty | strings' 2>/dev/null)"
    AGENT_KEY="$(printf '%s' "$AGENT_KEY" | tr -c 'A-Za-z0-9_-' '_')"
    [ -n "$AGENT_KEY" ] || AGENT_KEY=no-agent-id
    [ -z "$CALLER_PROBLEM" ] || deny "$CALLER_PROBLEM"
    tool="$(printf '%s' "$input" | jq -r '.tool_name // empty' 2>/dev/null)" || deny "unreadable hook input"
    cwd="$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)" || deny "unreadable hook input"
    [ -n "$cwd" ] && [ -d "$cwd" ] || deny "the hook input has no readable working directory"
    root="$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null)" || deny "$cwd is not inside a git work tree"
    [ -z "$SETTINGS_PROBLEM" ] || deny "$SETTINGS_PROBLEM"
    # The record of blocks must be usable, or the guard cannot tell whether this worker was blocked before: then every
    # call is blocked (fail closed).
    if ! { mkdir -p "$BLOCKED_DIR" && [ -d "$BLOCKED_DIR" ] && [ -w "$BLOCKED_DIR" ]; } 2>/dev/null; then
        BLOCKED_DIR=""
        deny "the guard's record of blocks ($([ -n "${WF_GUARD_BLOCKED_DIR:-}" ] && printf '%s' "$WF_GUARD_BLOCKED_DIR" || printf '<state_dir>/queue/subagent/blocked')) cannot be written, so it cannot tell whether this worker was blocked before; every call is blocked until the orchestrator has repaired it"
    fi
    after_block=0
    [ ! -e "$BLOCKED_DIR/$AGENT_KEY" ] || after_block=1
    root="$(cd "$root" && pwd -P)"
    gitdir="$(git -C "$root" rev-parse --path-format=absolute --git-dir 2>/dev/null)" || deny "cannot read the git directory of $root"
    common="$(git -C "$root" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || deny "cannot read the git directory of $root"
    check_record=1
    if [ "$gitdir" = "$common" ]; then
        # A subagent's hook always sees the main session's directory, the main clone, as `cwd`: a `cd`
        # does not last from one Bash call to the next (two real runs showed it), so nothing here can
        # rely on cwd. From the main clone: Read, Grep and Glob are judged by the secrets names and by staying
        # inside the main clone and the worktree folder (no `..`, no absolute path elsewhere); a
        # Write-family call by its absolute target path, which must lie in a worktree under the worktree
        # folder; a Bash command must begin with `cd <that worktree>` (every call, so the implementer
        # writes `cd <worktree> && ...`), and the rest of it is judged as if the shell were there.
        wts="${WF_WORKTREE_DIR:-$root/.claude/worktrees}"
        wts="$(cd "$wts" 2>/dev/null && pwd -P)" || deny "$root is the main clone and has no worktree folder: the $WORKER works only in its own worktree (scripts/subagent/worktree.sh create)"
        mainmsg="the shell of a subagent starts in the main clone $root every call: begin every Bash command with cd <your worktree> && and give Write and Edit the absolute path inside your worktree"
        case "$tool" in
            Read | Grep | Glob)
                check_record=0
                # Reads stay inside the main clone and the worktree folder (normally inside it): an absolute path elsewhere,
                # or one with a `..` component, is refused. A Grep pattern is a regular expression, not a path.
                p="$(printf '%s' "$input" | jq -r '[.tool_input.file_path, .tool_input.path, (if "'"$tool"'" == "Glob" then .tool_input.pattern else null end)] | map(select(. != null)) | join("\n")' 2>/dev/null)"
                while IFS= read -r word; do
                    # A `..` component in any word, relative ones included, could leave the clone.
                    case "/$word/" in */../*) deny "'$word' has a '..' component" ;; esac
                    case "$word" in
                        /*)
                            case "$word" in "$root" | "$root"/* | "$wts" | "$wts"/*) ;; *) deny "'$word' is outside the main clone $root and its worktree folder: Read, Grep and Glob stay inside them" ;; esac
                            ;;
                    esac
                done <<< "$p"
                ;;
            Write | Edit | MultiEdit | NotebookEdit)
                p="$(printf '%s' "$input" | jq -r '.tool_input.file_path // .tool_input.notebook_path // empty' 2>/dev/null)"
                case "$p" in /*) ;; *) deny "'$p' is not an absolute path. $mainmsg" ;; esac
                case "/$p/" in */../*) deny "'$p' has a '..' component" ;; esac
                dir="$(dirname "$p")"; rest="$(basename "$p")"
                while [ ! -d "$dir" ] && [ "$dir" != / ]; do rest="$(basename "$dir")/$rest"; dir="$(dirname "$dir")"; done
                real="$(cd "$dir" && pwd -P)/$rest"
                case "$real" in "$wts"/*) ;; *) deny "'$p' is not inside a worktree under $wts" ;; esac
                target="${real#"$wts"/}"
                target="${target%%/*}"
                case "$target" in '' | *.task.md) deny "'$p' is not inside a worktree under $wts" ;; esac
                root="$wts/$target"
                ;;
            Bash)
                cmd="$(printf '%s' "$input" | jq -r '.tool_input.command // empty' 2>/dev/null)"
                first="$(printf '%s' "$cmd" | sed -E 's/(&&|\|\||;|\||&).*//' | head -n 1)"
                read -r -a words <<< "$first"
                { [ "${words[0]:-}" = cd ] && [ -n "${words[1]:-}" ]; } || deny "$mainmsg"
                case "${words[1]}" in *'$'* | *'`'* | *'*'* | *'?'* | *'['* | '~'*) deny "$mainmsg" ;; esac
                case "${words[1]}" in /*) ;; *) deny "cd '${words[1]}' is not an absolute path. $mainmsg" ;; esac
                target="$(cd "${words[1]}" 2>/dev/null && pwd -P)" || deny "cd '${words[1]}': no such directory. $mainmsg"
                case "$target" in "$wts"/*) case "${target#"$wts"/}" in */*) deny "cd '${words[1]}' is not the root of a worktree. $mainmsg" ;; esac ;; *) deny "cd '${words[1]}' is not one of the worktrees under $wts. $mainmsg" ;; esac
                root="$target"
                cwd="$target"
                ;;
            *) deny "$mainmsg" ;;
        esac
    fi
    if [ "$check_record" = 1 ]; then
        rec="$(git -C "$root" rev-parse --path-format=absolute --git-path tm-subagent 2>/dev/null)"
        [ -f "$rec/allowed" ] || deny "$root has no tm-subagent record: it was not created by scripts/subagent/worktree.sh"
    fi

    case "$tool" in
        Write | Edit | MultiEdit | NotebookEdit)
            p="$(printf '%s' "$input" | jq -r '.tool_input.file_path // .tool_input.notebook_path // empty' 2>/dev/null)"
            [ -n "$p" ] || deny "$tool without a file path"
            case "$p" in /*) abs="$p" ;; *) abs="$cwd/$p" ;; esac
            case "/$abs/" in */../*) deny "'$p' has a '..' component" ;; esac
            # Resolve the deepest existing directory with cd -P, then append the rest.
            dir="$(dirname "$abs")"; rest="$(basename "$abs")"
            while [ ! -d "$dir" ] && [ "$dir" != / ]; do rest="$(basename "$dir")/$rest"; dir="$(dirname "$dir")"; done
            real="$(cd "$dir" && pwd -P)/$rest"
            [ ! -L "$abs" ] || deny "'$p' is a symbolic link; the $WORKER does not write through links"
            case "$real" in "$root"/*) ;; *) deny "'$p' is outside the worktree $root" ;; esac
            rel="${real#"$root"/}"
            bash "$WORKTREE" check-path "$root" "$rel" || deny "'$rel' is not one of the allowed paths: $(tr '\n' ' ' < "$rec/allowed")"
            ;;
        Read | Grep | Glob)
            p="$(printf '%s' "$input" | jq -r '[.tool_input.file_path, .tool_input.path, .tool_input.pattern, .tool_input.glob] | map(select(. != null)) | join("\n")' 2>/dev/null)"
            while IFS= read -r word; do
                [ -n "$word" ] || continue
                names_secret "$word" "$DOTENV_PATH_RE" && deny "'$word' names a git-ignored secrets file; it is not read"
                case "$word" in /*) abs="$word" ;; *) abs="$cwd/$word" ;; esac
                if [ -L "$abs" ]; then
                    real="$(cd "$(dirname "$abs")" 2>/dev/null && cd "$(dirname "$(readlink "$abs")")" 2>/dev/null && pwd -P)/$(basename "$(readlink "$abs")")"
                    names_secret "$real" "$DOTENV_PATH_RE" && deny "'$word' is a link to a git-ignored secrets file; it is not read"
                fi
            done <<< "$p"
            ;;
        Bash)
            cmd="$(printf '%s' "$input" | jq -r '.tool_input.command // empty' 2>/dev/null)"
            [ -n "$cmd" ] || exit 0
            # The one gate command the implementer may run: the static checks, through the lock, and nothing else.
            static_gate=0
            rest="$cmd"
            if [[ "$cmd" =~ $CD_PREFIX_RE ]]; then rest="${BASH_REMATCH[1]}"; fi
            [ "$rest" = 'scripts/heavy-run.sh scripts/pre-push-check.sh --static' ] && static_gate=1
            git_rule "$cmd"
            command_word_rule "$cmd"
            if names_secret "$cmd" "$DOTENV_WORD_RE"; then
                deny "the command names a git-ignored secrets file (${SECRET_LABELS}.env*): it is not read, printed or copied"
            fi
            if printf '%s' "$cmd" | grep -Eq '(^|[^[:alnum:]_.-])git[^;&|]*[[:space:]](-c|--config-env|--exec-path)([[:space:]=]|$)|alias\.'; then
                deny "git -c, --config-env, --exec-path and aliases can run another command under git's name: not allowed here"
            fi
            if printf '%s' "$cmd" | grep -Eq '(^|[^[:alnum:]_.-])([^[:space:];&|]*/)?(gh|claude|curl|wget|ssh|scp|rsync)([[:space:]]|$)'; then
                deny "gh, claude, curl, wget, ssh, scp and rsync are not allowed here: opening, reviewing or merging a PR and anything that leaves the machine is the orchestrator's"
            fi
            if [ "$static_gate" = 0 ] && printf '%s' "$cmd" | grep -Eq 'scripts/(subagent/worktree\.sh|queue/|local-review|set-pr-body\.sh|pre-push-check\.sh|main-ci-status\.sh|wait-for-checks\.sh)'; then
                deny "that script belongs to the orchestrator (worktrees, queue, review, gate, CI); run the module's tests through scripts/heavy-run.sh instead, and the static checks exactly as scripts/heavy-run.sh scripts/pre-push-check.sh --static"
            fi
            # cd / pushd must stay inside the worktree.
            while IFS= read -r seg; do
                # Split into words without pathname expansion (`cd *` must stay the word `*`).
                read -r -a words <<< "$seg"
                [ "${words[0]:-}" = cd ] || [ "${words[0]:-}" = pushd ] || continue
                p="${words[1]:-}"
                case "$p" in
                    '' | - | '~'* | *'$'* | *'`'* | *'*'* | *'?'* | *'['* | .. | ../* | */.. | */../*) deny "cd '$p' leaves the worktree or cannot be read" ;;
                    /*) real="$(cd "$p" 2>/dev/null && pwd -P)" || deny "cd '$p': no such directory"
                        case "$real/" in "$root"/*) ;; *) deny "cd '$p' leaves the worktree $root" ;; esac ;;
                esac
            done <<< "$(printf '%s' "$cmd" | sed -E 's/(&&|\|\||;|\||&|\(|\)|`)/\n/g')"
            ;;
    esac
    [ "$after_block" = 0 ] || after_block_check "$tool" "$cwd" "$root"
    exit 0
}

self_test() {
    local tmp fails=0 repo wt out rc other
    tmp="$(cd "$(mktemp -d)" && pwd -P)"
    TMP_ROOT="$tmp"
    trap 'rm -rf -- "$TMP_ROOT"' EXIT
    export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null WF_WORKTREE_DIR="$tmp/wts" WF_GUARD_LOG="$tmp/guard.log" \
        WF_GUARD_BLOCKED_DIR="$tmp/blocked"
    command -v jq >/dev/null 2>&1 || { echo "guard self-test: jq is needed" >&2; return 1; }
    repo="$tmp/repo"
    git init -q -b main "$repo"
    git -C "$repo" config user.email t@example.com
    git -C "$repo" config user.name t
    mkdir -p "$repo/src" "$repo/docs"
    echo one > "$repo/src/a.txt"; echo two > "$repo/docs/b.txt"
    printf 'app/secret.conf\nkeys.local\n' > "$repo/.gitignore"
    # The settings of another project (worker demo-worker, secrets app/secret.conf and keys.local), so that a name left in the
    # code is found.
    local settings_file="$repo/config/workflow/project.json" two_secrets='s#"--web"}\]#"--web"}, {"path": "keys.local", "worktree_flag": "--desk"}]#'
    settings() { # settings <sed edit>...
        local edits=(-e 's#"/srv/demo-state"#"~/demo-state"#') e
        for e in "$@"; do edits+=(-e "$e"); done
        mkdir -p "$(dirname "$settings_file")"
        sed "${edits[@]}" "$SCRIPT_DIR/../check-workflow-config-fixtures/project/project.json" > "$settings_file"
    }
    settings "$two_secrets"
    git -C "$repo" add -A && git -C "$repo" commit -q -m base
    : > "$repo/keys.local"; mkdir -p "$repo/app"; : > "$repo/app/secret.conf"
    (cd "$repo" && bash "$WORKTREE" create impl --from main --allow src --allow docs/new.txt --desk) >/dev/null
    wt="$tmp/wts/impl"
    ln -s "$tmp/outside.txt" "$wt/src/link.txt"
    git -C "$repo" worktree add -q -b plain "$tmp/plain" main
    other="$tmp/nongit"; mkdir -p "$other"
    run() { # run <cwd> <json tool input> <tool>: the guard's exit status, with no earlier block (the record is cleared)
        rm -rf "$tmp/blocked"
        jq -n --arg cwd "$1" --arg tool "$3" --argjson ti "$2" '{tool_name: $tool, tool_input: $ti, cwd: $cwd}' | bash "${BASH_SOURCE[0]}" 2>"$tmp/err"
    }
    expect() { # expect <description> <exit> <cwd> <tool> <json tool input> [<substring of the reason>]
        local d="$1" want="$2" cwd="$3" tool="$4" ti="$5" sub="${6:-}"
        run "$cwd" "$ti" "$tool"; rc=$?
        judge "$d" "$want" "$sub"
    }
    # judge <description> <exit> [<substring>]: the last call's result. Every block also ends with the stop sentence and
    # never invites a rewording.
    judge() {
        local d="$1" want="$2" sub="${3:-}" words_ok=1
        if [ "$want" = 2 ]; then
            grep -qF -- "$STOP_SENTENCE" "$tmp/err" || words_ok=0
            ! grep -Eqi 'rephrase|reword|differently' "$tmp/err" || words_ok=0
        fi
        if [ "$rc" = "$want" ] && [ "$words_ok" = 1 ] && { [ -z "$sub" ] || grep -qF -- "$sub" "$tmp/err"; }; then echo "ok   $d"; else
            echo "FAIL $d: expected exit $want${sub:+ and '$sub'} (a block with the stop sentence), got exit $rc: $(cat "$tmp/err")" >&2; fails=$((fails + 1)); fi
    }
    # as <agent id> <cwd> <tool> <json tool input>: a call of that worker, with the record of blocks kept between calls.
    as() {
        jq -n --arg cwd "$2" --arg tool "$3" --argjson ti "$4" --arg id "$1" \
            '{tool_name: $tool, tool_input: $ti, cwd: $cwd, agent_id: $id, agent_type: "demo-worker"}' \
            | bash "${BASH_SOURCE[0]}" 2>"$tmp/err"
    }
    expect_as() { # expect_as <description> <exit> <agent id> <tool> <json tool input> [<substring>]: from the main clone
        as "$3" "$repo" "$4" "$5"; rc=$?
        judge "$1" "$2" "${6:-}"
    }
    bash_in() { jq -n --arg c "$1" '{command: $c}'; }
    file_in() { jq -n --arg p "$1" '{file_path: $p}'; }

    expect "write to an allowed directory" 0 "$wt" Write "$(file_in "$wt/src/deep/new.kt")"
    expect "write to the allowed file" 0 "$wt" Edit "$(file_in "$wt/docs/new.txt")"
    expect "a relative path resolves against the cwd" 0 "$wt/src" Write "$(file_in "x.kt")"
    expect "a path outside the allowed ones" 2 "$wt" Write "$(file_in "$wt/docs/b.txt")" "not one of the allowed paths"
    expect "a path outside the worktree" 2 "$wt" Write "$(file_in "$tmp/elsewhere.txt")" "outside the worktree"
    expect "the main clone's file" 2 "$wt" Edit "$(file_in "$repo/src/a.txt")" "outside the worktree"
    expect "a '..' component" 2 "$wt" Write "$(file_in "$wt/src/../docs/b.txt")" "'..' component"
    expect "the .git file" 2 "$wt" Write "$(file_in "$wt/.git")"
    expect "a symbolic link as the target" 2 "$wt" Write "$(file_in "$wt/src/link.txt")" "symbolic link"
    expect "a notebook path" 0 "$wt" NotebookEdit "$(jq -n --arg p "$wt/src/n.ipynb" '{notebook_path: $p}')"
    expect "a write without a path" 2 "$wt" Write '{}' "without a file path"

    expect "a normal read" 0 "$wt" Read "$(file_in "$wt/src/a.txt")"
    expect "a read of keys.local" 2 "$wt" Read "$(file_in "$wt/keys.local")" "secrets file"
    expect "a read of the Web secrets config" 2 "$wt" Read "$(file_in "$wt/app/secret.conf")" "secrets file"
    expect "a grep that names a secrets file" 2 "$wt" Grep "$(jq -n '{pattern: "KEY", glob: "**/keys.local"}')" "secrets file"
    expect "a glob of src" 0 "$wt" Glob "$(jq -n '{pattern: "src/**/*.kt"}')"

    expect "a build through the lock" 0 "$wt" Bash "$(bash_in 'scripts/heavy-run.sh ./build test')"
    expect "git status and commit" 0 "$wt" Bash "$(bash_in 'git status && git add -A && git commit -q -m x')"
    expect "git push" 2 "$wt" Bash "$(bash_in 'git push origin HEAD')" "pushes"
    expect "git -C . push" 2 "$wt" Bash "$(bash_in 'git -C . push -u origin chore/x')"
    expect "a push after other commands" 2 "$wt" Bash "$(bash_in 'echo hi && git push')"
    expect "an alias that stands for the push" 2 "$wt" Bash "$(bash_in 'git -c alias.p=push p origin HEAD')" "under git's name"
    expect "git -c with another setting" 2 "$wt" Bash "$(bash_in 'git -c core.editor=true commit')"
    expect "a Bash command that names keys.local" 2 "$wt" Bash "$(bash_in 'cat keys.local')" "secrets file"
    expect "a Bash command that names the Web secrets config" 2 "$wt" Bash "$(bash_in 'sed -n 1p app/secret.conf')" "secrets file"
    expect "a Bash command that names a .env file" 2 "$wt" Bash "$(bash_in 'cat app/.env.local')" "secrets file"
    expect "a Bash command that names an environment word is not a secrets file" 0 "$wt" Bash "$(bash_in 'echo environment env')"
    expect "git remote" 2 "$wt" Bash "$(bash_in 'git remote add x y')"
    expect "git fetch" 2 "$wt" Bash "$(bash_in 'git fetch origin')"
    expect "gh pr create" 2 "$wt" Bash "$(bash_in 'gh pr create --fill')" "orchestrator's"
    expect "gh by its path" 2 "$wt" Bash "$(bash_in '/opt/homebrew/bin/gh pr merge 5')"
    expect "curl" 2 "$wt" Bash "$(bash_in 'curl https://example.com')"
    expect "the worktree script" 2 "$wt" Bash "$(bash_in 'scripts/subagent/worktree.sh take impl')" "orchestrator"
    expect "the gate" 2 "$wt" Bash "$(bash_in 'scripts/pre-push-check.sh')"
    expect "the queue" 2 "$wt" Bash "$(bash_in 'scripts/queue/queue.sh show')"
    expect "the static checks through the lock" 0 "$wt" Bash "$(bash_in 'scripts/heavy-run.sh scripts/pre-push-check.sh --static')"
    expect "the full gate through the lock" 2 "$wt" Bash "$(bash_in 'scripts/heavy-run.sh scripts/pre-push-check.sh')" "orchestrator"
    expect "--static with another argument" 2 "$wt" Bash "$(bash_in 'scripts/heavy-run.sh scripts/pre-push-check.sh --static --self-test')" "orchestrator"
    expect "--static followed by the full gate" 2 "$wt" Bash "$(bash_in 'scripts/heavy-run.sh scripts/pre-push-check.sh --static && scripts/pre-push-check.sh')" "orchestrator"
    expect "--static piped into another command" 2 "$wt" Bash "$(bash_in 'scripts/heavy-run.sh scripts/pre-push-check.sh --static | tail -n 5')" "orchestrator"
    expect "--static outside the lock" 2 "$wt" Bash "$(bash_in 'scripts/pre-push-check.sh --static')" "orchestrator"
    expect "cd into a subdirectory" 0 "$wt" Bash "$(bash_in 'cd src && ls')"
    expect "cd to an absolute path inside" 0 "$wt" Bash "$(bash_in "cd $wt/src && ls")"
    expect "cd to /tmp" 2 "$wt" Bash "$(bash_in 'cd /tmp && ls')" "leaves the worktree"
    expect "cd .." 2 "$wt" Bash "$(bash_in 'cd .. && ls')"
    expect "cd to a glob" 2 "$wt" Bash "$(bash_in 'cd * && ls')" "cannot be read"
    expect "cd to a variable" 2 "$wt" Bash "$(bash_in 'cd $HOME && ls')"
    expect "cd ~" 2 "$wt" Bash "$(bash_in 'cd ~ && ls')"
    expect "a command in a subdirectory of the worktree" 0 "$wt/src" Bash "$(bash_in 'ls')"
    expect "an empty Bash command" 0 "$wt" Bash '{}'
    expect "a tool the guard does not judge" 0 "$wt" WebSearch '{}'

    # The eight refused git commands: the old spelling is still refused, and so is every new one (387).
    local sub
    for sub in push remote config credential update-ref worktree fetch pull; do
        expect "git $sub: the old spelling" 2 "$wt" Bash "$(bash_in "git $sub x")" "(git $sub)"
        expect "git $sub: quotes inside the word git" 2 "$wt" Bash "$(bash_in "g\"i\"t $sub x")" "(git $sub)"
        expect "git $sub: git in single quotes" 2 "$wt" Bash "$(bash_in "'git' $sub x")" "(git $sub)"
        expect "git $sub: the subcommand split by quotes" 2 "$wt" Bash "$(bash_in "git \"${sub:0:2}\"${sub:2} x")" "(git $sub)"
        expect "git $sub: a backslash inside git" 2 "$wt" Bash "$(bash_in "gi\\t $sub x")" "(git $sub)"
        expect "git $sub: inside bash -c" 2 "$wt" Bash "$(bash_in "bash -c 'git $sub x'")" "(git $sub)"
        expect "git $sub: behind env" 2 "$wt" Bash "$(bash_in "env A=1 git $sub x")" "(git $sub)"
        expect "git $sub: behind xargs" 2 "$wt" Bash "$(bash_in "echo x | xargs git $sub")" "(git $sub)"
        expect "git $sub: by its path" 2 "$wt" Bash "$(bash_in "/usr/bin/git $sub x")" "(git $sub)"
        expect "git $sub: after global options" 2 "$wt" Bash "$(bash_in "git --no-pager -C . $sub x")" "(git $sub)"
        expect "git $sub: run by git rebase -x" 2 "$wt" Bash "$(bash_in "git rebase -x 'git $sub x' HEAD~1")" "(git $sub)"
        expect "git $sub: a variable as the command word" 2 "$wt" Bash "$(bash_in "G=git; \$G $sub x")" "variable or a substitution"
        expect "git $sub: a substitution as the command word" 2 "$wt" Bash "$(bash_in "\$(echo git) $sub x")" "variable or a substitution"
        expect "git $sub: a backquote substitution as the command word" 2 "$wt" Bash "$(bash_in "\`echo git\` $sub x")" "variable or a substitution"
        expect "git $sub: started by git grep -O" 2 "$wt" Bash "$(bash_in "git grep -O'git $sub' x")" "starts a program"
    done
    expect "git grep -O starts a program" 2 "$wt" Bash "$(bash_in 'git grep -Ocurl x')" "starts a program"
    expect "git grep --open-files-in-pager" 2 "$wt" Bash "$(bash_in 'git grep --open-files-in-pager=less x')" "starts a program"
    expect "a dashed helper: git-push" 2 "$wt" Bash "$(bash_in '/usr/libexec/git/git-push origin HEAD')" "(git-push)"
    expect "a dashed helper: git-remote-https" 2 "$wt" Bash "$(bash_in 'git-remote-https origin https://example.com')" "(git-remote-https)"
    expect "an unknown git option" 2 "$wt" Bash "$(bash_in 'git --frobnicate push')" "does not know this git option"
    expect "a git subcommand from a variable" 2 "$wt" Bash "$(bash_in 'git $X origin')" "built from a variable"
    expect "git -c split by quotes" 2 "$wt" Bash "$(bash_in "git \"-c\" core.x=y status")" "under git's name"
    # The one loosening: a read-only git command whose arguments spell a refused word (the old word rule refused it).
    expect "git grep with config as a pathspec" 0 "$wt" Bash "$(bash_in "git grep -ln 'required_checks' -- scripts config .github")"
    expect "git log --grep push" 0 "$wt" Bash "$(bash_in 'git log --grep push --oneline')"
    expect "git diff of a config path" 0 "$wt" Bash "$(bash_in 'git diff -- config/workflow/project.json')"
    expect "git show of a file under config" 0 "$wt" Bash "$(bash_in 'git show HEAD:config/workflow/project.json')"
    expect "git ls-files of the words remote and fetch" 0 "$wt" Bash "$(bash_in 'git ls-files remote fetch')"
    # Option (b): only the read-only subcommands may carry a refused word among their arguments.
    local ro words8=(push remote config credential update-ref worktree fetch pull) k=0
    for ro in grep log show diff ls-files status blame cat-file rev-parse rev-list shortlog describe; do
        expect "read-only git $ro with '${words8[$((k % 8))]}' among its arguments" 0 "$wt" Bash "$(bash_in "git $ro x ${words8[$((k % 8))]}")"
        k=$((k + 1))
    done
    for ro in commit add restore checkout stash; do
        for sub in "${words8[@]}"; do
            expect "git $ro with '$sub' among its arguments" 2 "$wt" Bash "$(bash_in "git $ro -m 'fix the $sub word'")" "has the word '$sub' among its arguments"
        done
    done
    expect "git commit -m with a refused word in single quotes" 2 "$wt" Bash "$(bash_in "git commit -q -m 'fix the remote word'")" "has the word 'remote'"
    expect "git commit with a refused word as part of a path is no word" 0 "$wt" Bash "$(bash_in 'git add config/x.json && git commit -q -m x')"
    expect "a refused subcommand is named before an argument word" 2 "$wt" Bash "$(bash_in "git rebase -x 'git fetch origin' HEAD~1")" "(git fetch)"

    # After a block (the S6 case): the worker reads only its own allowed paths, build/worker-logs/ and its task file.
    rm -rf "$tmp/blocked"
    local w1="cd $wt && "
    # The worker's task file: its tests are the commands in backquotes under "Tests to run", and nothing else.
    printf '%s\n' '# Task' '' '## Tests to run' '1. `scripts/heavy-run.sh ./build test` after each commit.' \
        '2. `./build check --quick` once.' '3. `scripts/heavy-run.sh scripts/pre-push-check.sh --static` at the end.' '' \
        '## Hand-back' 'Run `./build all` only if asked.' > "$tmp/wts/impl.task.md"
    expect_as "after-block: no block yet, a read of another file" 0 w3 Bash "$(bash_in "${w1}cat docs/b.txt")"
    expect_as "after-block: no block yet, Read of the main clone" 0 w3 Read "$(file_in "$repo/src/a.txt")"
    expect_as "after-block: no block yet, git diff piped into awk" 0 w3 Bash "$(bash_in "${w1}git diff main | awk '/x/'")"
    expect_as "after-block: the first block (S6: git show of an orchestrator script)" 2 w1 Bash "$(bash_in "${w1}git show main:scripts/local-review-gate.sh")" "orchestrator"
    if [ -f "$tmp/blocked/w1" ] && [ ! -e "$tmp/blocked/w3" ]; then echo "ok   after-block: the block is recorded for that worker only"; else
        echo "FAIL after-block: the record of blocks is $(ls "$tmp/blocked" 2>&1 | tr '\n' ' ')" >&2; fails=$((fails + 1)); fi
    expect_as "after-block: S6, the same changes through git diff and awk" 2 w1 Bash "$(bash_in "${w1}git diff main | awk '/gate/'")" "after a block"
    expect_as "after-block: git diff of a path that is not its own" 2 w1 Bash "$(bash_in "${w1}git diff main -- docs")" "after a block"
    expect_as "after-block: git show of another file" 2 w1 Bash "$(bash_in "${w1}git show main:docs/b.txt")" "after a block"
    expect_as "after-block: cat of another file" 2 w1 Bash "$(bash_in "${w1}cat docs/b.txt")" "after a block"
    expect_as "after-block: awk on another file" 2 w1 Bash "$(bash_in "${w1}awk 1 docs/b.txt")" "after a block"
    expect_as "after-block: sed through a glob" 2 w1 Bash "$(bash_in "${w1}sed -n 1p docs/*.txt")" "after a block"
    expect_as "after-block: a recursive grep of the worktree" 2 w1 Bash "$(bash_in "${w1}grep -r x .")" "after a block"
    expect_as "after-block: cat of a glob at the root" 2 w1 Bash "$(bash_in "${w1}cat *")" "after a block"
    expect_as "after-block: input from another file" 2 w1 Bash "$(bash_in "${w1}wc -l < docs/b.txt")" "after a block"
    expect_as "after-block: a program built at run time" 2 w1 Bash "$(bash_in "${w1}python3 -c 'print(1)'")" "after a block"
    expect_as "after-block: Read of another file of the worktree" 2 w1 Read "$(file_in "$wt/docs/b.txt")" "after a block"
    expect_as "after-block: Read of the main clone" 2 w1 Read "$(file_in "$repo/src/a.txt")" "after a block"
    expect_as "after-block: Grep of the main clone" 2 w1 Grep "$(jq -n --arg p "$repo/src" '{pattern: "x", path: $p}')" "after a block"
    expect_as "after-block: Grep without a path" 2 w1 Grep "$(jq -n '{pattern: "x"}')" "after a block"
    # The local review of daa8dc60: patch options of git log, diff and show; brace expansion; a pathless recursive grep;
    # a reader that writes.
    local opt
    expect_as "after-block: git log -c (the older -c rule refuses it first)" 2 w1 Bash "$(bash_in "${w1}git log -c")" "under git's name"
    for opt in --cc --patch-with-stat --patch -p -u -U3 --word-diff --color-words --full-diff --output=x --ext-diff --textconv -L1,2:src/a.txt; do
        expect_as "after-block: git log $opt prints or writes more than names" 2 w1 Bash "$(bash_in "${w1}git log $opt")" "after a block"
    done
    expect_as "after-block: git diff --stat with a patch option" 2 w1 Bash "$(bash_in "${w1}git diff --stat --patch-with-stat -- src")" "after a block"
    expect_as "after-block: git diff --output of its own path" 2 w1 Bash "$(bash_in "${w1}git diff --output=src/x.txt -- src")" "after a block"
    expect_as "after-block: git show without --no-patch" 2 w1 Bash "$(bash_in "${w1}git show HEAD")" "after a block"
    expect_as "after-block: git show --stat of its own paths" 0 w1 Bash "$(bash_in "${w1}git show --stat HEAD -- src")"
    expect_as "after-block: git show --stat without its paths" 2 w1 Bash "$(bash_in "${w1}git show --stat HEAD")" "after a block"
    expect_as "after-block: git log with a format and a count" 0 w1 Bash "$(bash_in "${w1}git log --format=%s -n 3 -- src")"
    expect_as "after-block: brace expansion to another file" 2 w1 Bash "$(bash_in "${w1}cat CLAUDE{,x}.md")" "after a block"
    expect_as "after-block: brace expansion of a name" 2 w1 Bash "$(bash_in "${w1}cat {docs,src}/b.txt")" "after a block"
    expect_as "after-block: a recursive grep without a path" 2 w1 Bash "$(bash_in "${w1}grep -r x")" "after a block"
    expect_as "after-block: grep -rl without a path" 2 w1 Bash "$(bash_in "${w1}grep -rl x")" "after a block"
    expect_as "after-block: grep -R of its own folder" 2 w1 Bash "$(bash_in "${w1}grep -R x src")" "after a block"
    expect_as "after-block: grep --recursive" 2 w1 Bash "$(bash_in "${w1}grep --recursive x src")" "after a block"
    expect_as "after-block: grep -d recurse" 2 w1 Bash "$(bash_in "${w1}grep -d recurse x src")" "after a block"
    expect_as "after-block: a shell reader, even of its own file" 2 w1 Bash "$(bash_in "${w1}grep -on x src/a.txt")" "after a block"
    expect_as "after-block: sort -o writes a file" 2 w1 Bash "$(bash_in "${w1}sort -o newfile src/a.txt")" "after a block"
    expect_as "after-block: sort --output writes a file" 2 w1 Bash "$(bash_in "${w1}sort --output=newfile src/a.txt")" "after a block"
    expect_as "after-block: uniq with a second file writes it" 2 w1 Bash "$(bash_in "${w1}uniq src/a.txt newfile")" "after a block"
    expect_as "after-block: mkdir outside its own paths" 2 w1 Bash "$(bash_in "${w1}mkdir newdir")" "after a block"
    # The local review of bd30e9da: a commit message read from a file, a bundled sort output, the home folder, date.
    expect_as "after-block: git commit -F with a path joined" 2 w1 Bash "$(bash_in "${w1}git commit -F$repo/docs/b.txt")" "after a block"
    expect_as "after-block: git commit -aF with a file" 2 w1 Bash "$(bash_in "${w1}git commit -aF $repo/docs/b.txt")" "after a block"
    expect_as "after-block: git commit --file=" 2 w1 Bash "$(bash_in "${w1}git commit --file=$repo/docs/b.txt")" "after a block"
    expect_as "after-block: git commit -F of its own file" 2 w1 Bash "$(bash_in "${w1}git commit -F src/a.txt")" "after a block"
    expect_as "after-block: git commit -qam with two messages" 0 w1 Bash "$(bash_in "${w1}git commit -qam 'x: y' -m 'why'")"
    expect_as "after-block: sort -ro writes a file" 2 w1 Bash "$(bash_in "${w1}sort -ro out src/a.txt")" "after a block"
    expect_as "after-block: ls of the home folder" 2 w1 Bash "$(bash_in "${w1}ls ~")" "after a block"
    expect_as "after-block: date" 2 w1 Bash "$(bash_in "${w1}date -f x")" "after a block"
    # What the worker still does after a block: its own files, its commit, its tests and logs, and its report.
    expect_as "after-block: Read of its own file" 0 w1 Read "$(file_in "$wt/src/a.txt")"
    expect_as "after-block: Read of its task file" 0 w1 Read "$(file_in "$tmp/wts/impl.task.md")"
    expect_as "after-block: Write of its report in its own paths" 0 w1 Write "$(file_in "$wt/src/report.md")"
    expect_as "after-block: Grep of its own folder" 0 w1 Grep "$(jq -n --arg p "$wt/src" '{pattern: "x", path: $p}')"
    expect_as "after-block: git status" 0 w1 Bash "$(bash_in "${w1}git status")"
    expect_as "after-block: git add and commit" 0 w1 Bash "$(bash_in "${w1}git add -A && git commit -q -m 'x: y'")"
    expect_as "after-block: git diff of its own paths" 0 w1 Bash "$(bash_in "${w1}git diff -- src")"
    expect_as "after-block: git diff --stat of its own paths" 0 w1 Bash "$(bash_in "${w1}git diff --stat main -- src")"
    expect_as "after-block: git diff --stat without its paths" 2 w1 Bash "$(bash_in "${w1}git diff --stat main")" "after a block"
    expect_as "after-block: git log --oneline of its own paths" 0 w1 Bash "$(bash_in "${w1}git log --oneline -5 -- src")"
    expect_as "after-block: git log without its paths" 2 w1 Bash "$(bash_in "${w1}git log --oneline -5")" "after a block"
    expect_as "after-block: git show of a file named in a revision" 2 w1 Bash "$(bash_in "${w1}git show HEAD:src/a.txt -- src")" "after a block"
    expect_as "after-block: the task's tests through the lock into its log" 0 w1 Bash "$(bash_in "${w1}mkdir -p build/worker-logs && scripts/heavy-run.sh ./build test > build/worker-logs/t.log 2>&1; echo \"exit \$?\"")"
    expect_as "after-block: the log pattern with its tail" 2 w1 Bash "$(bash_in "${w1}scripts/heavy-run.sh ./build test > build/worker-logs/t.log 2>&1; echo \"exit \$?\"; tail -n 20 build/worker-logs/t.log")" "after a block"
    expect_as "after-block: git status of its own paths" 0 w1 Bash "$(bash_in "${w1}git status --short -- src")"
    expect_as "after-block: git add of its own file" 0 w1 Bash "$(bash_in "${w1}git add src/a.txt")"
    expect_as "after-block: git add of another file" 2 w1 Bash "$(bash_in "${w1}git add docs/b.txt")" "after a block"
    expect_as "after-block: git add --pathspec-from-file" 2 w1 Bash "$(bash_in "${w1}git add --pathspec-from-file=docs/b.txt")" "after a block"
    expect_as "after-block: mkdir -p of its own folder" 0 w1 Bash "$(bash_in "${w1}mkdir -p src/new")"
    expect_as "after-block: echo and printf" 0 w1 Bash "$(bash_in "${w1}echo done; printf '%s\n' x")"
    # The read side: the escapes of the three reviews, refused.
    expect_as "after-block: printf into sort --files0-from" 2 w1 Bash "$(bash_in "${w1}printf docs/b.txt | sort --files0-from=-")" "after a block"
    expect_as "after-block: wc --files0-from" 2 w1 Bash "$(bash_in "${w1}wc --files0-from=src/a.txt")" "after a block"
    expect_as "after-block: cat of its own file" 2 w1 Bash "$(bash_in "${w1}cat src/a.txt")" "after a block"
    expect_as "after-block: ls" 2 w1 Bash "$(bash_in "${w1}ls src")" "after a block"
    expect_as "after-block: an unknown command" 2 w1 Bash "$(bash_in "${w1}od -c docs/b.txt")" "after a block"
    # The write side: every write outside its own paths, and every form the guard cannot judge, refused.
    expect_as "after-block: echo into its own path" 0 w1 Bash "$(bash_in "${w1}echo x > src/new.txt")"
    expect_as "after-block: echo into its log folder" 0 w1 Bash "$(bash_in "${w1}echo x >> build/worker-logs/n.log")"
    expect_as "after-block: echo into another file of the worktree" 2 w1 Bash "$(bash_in "${w1}echo x > docs/other.txt")" "after a block"
    expect_as "after-block: echo into the main clone" 2 w1 Bash "$(bash_in "${w1}echo x >> $repo/src/x.txt")" "after a block"
    expect_as "after-block: echo into its task file" 2 w1 Bash "$(bash_in "${w1}echo x > $tmp/wts/impl.task.md")" "after a block"
    expect_as "after-block: &> into another file" 2 w1 Bash "$(bash_in "${w1}echo x &> docs/other.txt")" "after a block"
    expect_as "after-block: >& into another file" 2 w1 Bash "$(bash_in "${w1}echo x >& docs/other.txt")" "after a block"
    expect_as "after-block: echo into its own allowed file" 0 w1 Bash "$(bash_in "${w1}echo x > docs/new.txt")"
    expect_as "after-block: the >| operator" 2 w1 Bash "$(bash_in "${w1}echo x >| src/new.txt")" "after a block"
    expect_as "after-block: tee" 2 w1 Bash "$(bash_in "${w1}tee docs/x.txt")" "after a block"
    expect_as "after-block: cp" 2 w1 Bash "$(bash_in "${w1}cp src/a.txt docs/x.txt")" "after a block"
    expect_as "after-block: mv" 2 w1 Bash "$(bash_in "${w1}mv src/a.txt docs/x.txt")" "after a block"
    expect_as "after-block: dd of=" 2 w1 Bash "$(bash_in "${w1}dd if=src/a.txt of=docs/x.txt")" "after a block"
    expect_as "after-block: a background job" 2 w1 Bash "$(bash_in "${w1}echo x & echo y")" "after a block"
    expect_as "after-block: mkdir of another folder" 2 w1 Bash "$(bash_in "${w1}mkdir -p docs/new")" "after a block"
    expect_as "after-block: the task's other test, named without the lock's name" 0 w1 Bash "$(bash_in "${w1}scripts/heavy-run.sh ./build check --quick")"
    expect_as "after-block: a command the task does not name, through the lock" 2 w1 Bash "$(bash_in "${w1}scripts/heavy-run.sh cat docs/b.txt")" "Tests to run"
    expect_as "after-block: the task's test with another argument" 2 w1 Bash "$(bash_in "${w1}scripts/heavy-run.sh ./build test --init x")" "Tests to run"
    expect_as "after-block: a command named outside the section Tests to run" 2 w1 Bash "$(bash_in "${w1}scripts/heavy-run.sh ./build all")" "Tests to run"
    expect_as "after-block: Read of its own log" 0 w1 Read "$(file_in "$wt/build/worker-logs/t.log")"
    expect_as "after-block: the static checks" 0 w1 Bash "$(bash_in "${w1}scripts/heavy-run.sh scripts/pre-push-check.sh --static")"
    expect_as "after-block: another worker is not affected" 0 w2 Bash "$(bash_in "${w1}cat docs/b.txt")"
    expect_as "after-block: a worker with no block is not affected" 0 w3 Read "$(file_in "$repo/src/a.txt")"
    expect_as "after-block: a secrets read is a block too" 2 w4 Bash "$(bash_in "${w1}cat keys.local")" "secrets file"
    expect_as "after-block: then the same file through a glob" 2 w4 Bash "$(bash_in "${w1}cat *")" "after a block"
    WF_GUARD_BLOCKED_DIR=/dev/null/x expect_as "after-block: a record that cannot be written blocks every call" 2 w5 Bash "$(bash_in "${w1}ls")" "record of blocks"

    # From the main clone (a subagent's cwd, always): by what the call names.
    expect "main clone: Read of any file is allowed" 0 "$repo" Read "$(file_in "$repo/src/a.txt")"
    expect "main clone: Read of the task file is allowed" 0 "$repo" Read "$(file_in "$tmp/wts/impl.task.md")"
    expect "main clone: Read of a secrets file" 2 "$repo" Read "$(file_in "$repo/keys.local")" "secrets file"
    expect "main clone: Grep" 0 "$repo" Grep "$(jq -n '{pattern: "one"}')"
    expect "main clone: Read of a file outside the clone" 2 "$repo" Read "$(file_in "/etc/hosts")" "outside the main clone"
    expect "main clone: Read of a relative path" 0 "$repo" Read "$(file_in "src/a.txt")"
    expect "main clone: Read of a relative path that leaves the clone" 2 "$repo" Read "$(file_in "../../etc/hosts")" "'..' component"
    expect "main clone: Grep with a relative path that leaves the clone" 2 "$repo" Grep "$(jq -n '{pattern: "x", path: "../.."}')" "'..' component"
    expect "main clone: Glob of a relative pattern that leaves the clone" 2 "$repo" Glob "$(jq -n '{pattern: "../*"}')" "'..' component"
    expect "main clone: Read with a '..' component" 2 "$repo" Read "$(file_in "$repo/src/../../x")" "'..' component"
    expect "main clone: Grep with a path outside the clone" 2 "$repo" Grep "$(jq -n '{pattern: "x", path: "/etc"}')" "outside the main clone"
    expect "main clone: Grep with a path inside the clone" 0 "$repo" Grep "$(jq -n --arg p "$repo/src" '{pattern: "one", path: $p}')"
    expect "main clone: a Grep pattern that looks like a path is only a pattern" 0 "$repo" Grep "$(jq -n --arg p "$repo/src" '{pattern: "/etc/passwd", path: $p}')"
    expect "main clone: Glob of a pattern outside the clone" 2 "$repo" Glob "$(jq -n '{pattern: "/etc/*"}')" "outside the main clone"
    expect "main clone: Glob of a relative pattern" 0 "$repo" Glob "$(jq -n '{pattern: "src/**/*.kt"}')"
    expect "main clone: Grep that names a secrets file" 2 "$repo" Grep "$(jq -n '{pattern: "KEY", glob: "**/secret.conf"}')" "secrets file"
    expect "main clone: Write to an allowed path of a worktree" 0 "$repo" Write "$(file_in "$wt/src/deep/new.kt")"
    expect "main clone: Write to a path that is not allowed" 2 "$repo" Write "$(file_in "$wt/docs/b.txt")" "not one of the allowed paths"
    expect "main clone: Write to the main clone itself" 2 "$repo" Write "$(file_in "$repo/src/x")" "not inside a worktree"
    expect "main clone: Write of the task file" 2 "$repo" Write "$(file_in "$tmp/wts/impl.task.md")" "not inside a worktree"
    expect "main clone: Write with a relative path" 2 "$repo" Write "$(file_in "src/x")" "not an absolute path"
    expect "main clone: Write into a worktree without a record" 2 "$repo" Write "$(file_in "$tmp/plain/src/x")" "not inside a worktree"
    expect "main clone: Write with a '..' component" 2 "$repo" Write "$(file_in "$wt/src/../docs/b.txt")" "'..' component"
    expect "main clone: Bash that starts with cd into the worktree" 0 "$repo" Bash "$(bash_in "cd $wt")"
    expect "main clone: cd, then pwd and git" 0 "$repo" Bash "$(bash_in "cd $wt && pwd && git rev-parse --abbrev-ref HEAD")"
    expect "main clone: cd, then the static checks through the lock" 0 "$repo" Bash "$(bash_in "cd $wt && scripts/heavy-run.sh scripts/pre-push-check.sh --static")"
    expect "main clone: cd, then the full gate" 2 "$repo" Bash "$(bash_in "cd $wt && scripts/heavy-run.sh scripts/pre-push-check.sh")" "orchestrator"
    expect "main clone: cd, then --static with another argument" 2 "$repo" Bash "$(bash_in "cd $wt && scripts/heavy-run.sh scripts/pre-push-check.sh --static extra")" "orchestrator"
    expect "main clone: cd, then a refused command" 2 "$repo" Bash "$(bash_in "cd $wt && gh pr list")" "orchestrator's"
    expect "main clone: cd, then a command that names a secrets file" 2 "$repo" Bash "$(bash_in "cd $wt && cat keys.local")" "secrets file"
    expect "main clone: cd into a subdirectory of the worktree" 2 "$repo" Bash "$(bash_in "cd $wt/src && ls")" "not the root of a worktree"
    expect "main clone: cd with a relative path" 2 "$repo" Bash "$(bash_in "cd .claude/worktrees/impl")" "not an absolute path"
    expect "main clone: cd somewhere else" 2 "$repo" Bash "$(bash_in 'cd /tmp && ls')" "not one of the worktrees"
    expect "main clone: a command that does not start with cd" 2 "$repo" Bash "$(bash_in "ls && cd $wt")" "begin every Bash command with cd"
    expect "main clone: cd to a variable" 2 "$repo" Bash "$(bash_in 'cd $HOME')"
    expect "main clone: cd to a glob" 2 "$repo" Bash "$(bash_in 'cd *')"
    expect "main clone: cd to a worktree outside the folder" 2 "$repo" Bash "$(bash_in "cd $tmp/plain")" "not one of the worktrees"
    expect "main clone: another tool" 2 "$repo" WebSearch '{}' "begin every Bash command with cd"
    expect "a worktree without a record is refused" 2 "$tmp/plain" Write "$(file_in "$tmp/plain/src/x")" "tm-subagent record"
    expect "a directory outside git is refused" 2 "$other" Bash "$(bash_in 'ls')" "not inside a git work tree"

    # The guard log: what the hook received and every block, readable afterwards.
    local tab last
    tab="$(printf '\t')"
    jq -n --arg cwd "$wt" --arg p "$wt/src/a.txt" '{tool_name: "Read", tool_input: {file_path: $p}, cwd: $cwd, agent_id: "agent-42", agent_type: "demo-worker"}' | bash "${BASH_SOURCE[0]}" 2>/dev/null
    if grep -Eq "ALLOW${tab}Read${tab}agent-42${tab}demo-worker${tab}agent_id,agent_type,cwd,tool_input,tool_name${tab}$wt${tab}-${tab}-$" "$tmp/guard.log"; then echo "ok   log: an allowed call records the agent id, type and input keys"; else
        echo "FAIL log: no line with agent-42 and the keys" >&2; tail -n 3 "$tmp/guard.log" >&2; fails=$((fails + 1)); fi
    if grep -Eq "ALLOW${tab}Read${tab}-${tab}-${tab}cwd,tool_input,tool_name${tab}" "$tmp/guard.log"; then echo "ok   log: an input without agent_id logs a dash and its keys"; else
        echo "FAIL log: no dash line for an input without agent_id" >&2; tail -n 3 "$tmp/guard.log" >&2; fails=$((fails + 1)); fi
    expect "a blocked call for the log" 2 "$wt" Bash "$(bash_in 'git remote add x y')" "remotes"
    if grep -Eq "BLOCK${tab}Bash${tab}.*${tab}a git command that pushes.*${tab}git remote add x y$" "$tmp/guard.log"; then echo "ok   log: a block records its reason and the command"; else
        echo "FAIL log: no BLOCK line with reason and command" >&2; tail -n 3 "$tmp/guard.log" >&2; fails=$((fails + 1)); fi
    last="$(bash "${BASH_SOURCE[0]}" --log 2)"
    if [ "$(printf '%s\n' "$last" | wc -l | tr -d ' ')" = 2 ] && printf '%s' "$last" | grep -q 'BLOCK'; then echo "ok   log: --log prints the last lines"; else
        echo "FAIL log: --log 2" >&2; printf '%s\n' "$last" >&2; fails=$((fails + 1)); fi
    expect "a blocked secrets command for the log" 2 "$wt" Bash "$(bash_in 'echo TOKEN=abc123 > keys.local')" "secrets file"
    if grep -q "BLOCK.*(not logged: it names a secrets file)" "$tmp/guard.log" && ! grep -q 'abc123' "$tmp/guard.log"; then echo "ok   log: a secrets block does not log the command text"; else
        echo "FAIL log: the secrets block logged the command or no line" >&2; tail -n 2 "$tmp/guard.log" >&2; fails=$((fails + 1)); fi
    expect "a blocked remote command with a credential in it" 2 "$wt" Bash "$(bash_in 'git remote add https://user:pw123@example.com/r.git TOKEN=tok456 HEAD')" "remotes"
    if grep -q "BLOCK.*git remote add <value> <value> HEAD" "$tmp/guard.log" && ! grep -Eq 'pw123|tok456' "$tmp/guard.log"; then echo "ok   log: a value-like word of a blocked command is redacted"; else
        echo "FAIL log: the credential reached the log, or no line" >&2; tail -n 2 "$tmp/guard.log" >&2; fails=$((fails + 1)); fi
    expect "a read of a secrets path with a credential in it" 2 "$wt" Read "$(file_in "$wt/https://user:pw789@example.com/keys.local")" "secrets file"
    if grep -q "BLOCK.*<value> names a git-ignored secrets file" "$tmp/guard.log" && ! grep -q 'pw789' "$tmp/guard.log"; then echo "ok   log: a value-like word in a reason is redacted"; else
        echo "FAIL log: the credential reached the log through the reason, or no line" >&2; tail -n 2 "$tmp/guard.log" >&2; fails=$((fails + 1)); fi
    # An unwritable log changes no decision.
    WF_GUARD_LOG=/dev/null/x/guard.log expect "an unwritable log: a blocked call is still blocked" 2 "$wt" Bash "$(bash_in 'git remote add x y')" "remotes"
    WF_GUARD_LOG=/dev/null/x/guard.log expect "an unwritable log: a normal read is still allowed" 0 "$wt" Read "$(file_in "$wt/src/a.txt")"

    # The settings: the worker's name, the list of secrets files, and what happens when they cannot be read.
    expect "the messages name the settings' worker" 2 "$wt" Write "$(file_in "$wt/src/link.txt")" "demo-worker guard: '$wt/src/link.txt' is a symbolic link; the demo-worker does not write"
    expect "the message lists the settings' secrets files" 2 "$wt" Bash "$(bash_in 'cat keys.local')" "(the Web secrets config, keys.local, .env*)"
    expect "a secrets file of a folder in the main clone, read" 2 "$repo" Read "$(file_in "$repo/app/secret.conf")" "secrets file"
    expect "a secrets file in the main clone, by its absolute path in a command" 2 "$repo" Bash "$(bash_in "cd $wt && cat $repo/app/secret.conf")" "secrets file"
    ln -s "$repo/keys.local" "$repo/src/other-name"
    expect "a link in the main clone to a secrets file" 2 "$repo" Read "$(file_in "$repo/src/other-name")" "is a link to a git-ignored secrets file"
    rm "$repo/src/other-name"
    mkdir -p "$wt/config/workflow"; sed 's#"secret_files": \[.*\]#"secret_files": []#' "$settings_file" > "$wt/config/workflow/project.json"
    expect "the worktree's own settings do not count" 2 "$wt" Read "$(file_in "$wt/keys.local")" "secrets file"
    settings 's#app/secret.conf#app/k.y+s#'
    expect "another list: its file is refused" 2 "$repo" Read "$(file_in "$repo/app/k.y+s")" "secrets file"
    expect "a name is literal text, not a pattern" 0 "$repo" Read "$(file_in "$repo/app/kxyys")"
    expect "another list: a file that is not on it is read" 0 "$repo" Read "$(file_in "$repo/keys.local")"
    settings 's#"secret_files": \[.*\]#"secret_files": []#'
    expect "no secrets files: a file is read" 0 "$repo" Read "$(file_in "$repo/app/secret.conf")"
    expect "no secrets files: the dotenv family is still refused" 2 "$repo" Read "$(file_in "$repo/app/.env.local")" "secrets file"
    expect "no secrets files: in a command too" 2 "$wt" Bash "$(bash_in 'cat .env')" "secrets file (.env*): it is not read"
    local mode
    for mode in missing empty malformed; do
        case "$mode" in missing) rm -f "$settings_file" ;; empty) : > "$settings_file" ;; malformed) echo '{' > "$settings_file" ;; esac
        expect "settings $mode: a read is blocked" 2 "$repo" Read "$(file_in "$repo/src/a.txt")" "config/workflow/project.json"
        expect "settings $mode: a command is blocked" 2 "$repo" Bash "$(bash_in "cd $wt && ls")" "config/workflow/project.json"
        expect "settings $mode: an allowed write is blocked" 2 "$wt" Write "$(file_in "$wt/src/x.kt")" "config/workflow/project.json"
        expect "settings $mode: an empty command is blocked" 2 "$wt" Bash '{}' "config/workflow/project.json"
    done
    # The log's folder comes from the settings when WF_GUARD_LOG is not set.
    settings "$two_secrets"
    (unset WF_GUARD_LOG; HOME="$tmp" run "$wt" "$(file_in "$wt/src/a.txt")" Read)
    if grep -q "ALLOW${tab}Read" "$tmp/demo-state/queue/subagent/guard.log" 2>/dev/null; then echo "ok   log: in the settings' state folder"; else
        echo "FAIL log: nothing in the settings' state folder" >&2; fails=$((fails + 1)); fi
    out="$(unset WF_GUARD_LOG; cd "$repo" && HOME="$tmp" bash "$SCRIPT_DIR/guard.sh" --log 1 2>&1)"
    case "$out" in *"ALLOW${tab}Read"*) echo "ok   log: --log reads it there" ;; *) echo "FAIL log: --log in the state folder: $out" >&2; fails=$((fails + 1)) ;; esac

    # --session-hook: only the worker is judged. `git push` from the worktree is what the guard refuses to it.
    session() { # session <description> <exit> <jq edit of the input> [<substring of the reason>]
        local rc
        jq -n --arg cwd "$wt" '{tool_name: "Bash", tool_input: {command: "git push"}, cwd: $cwd}' | jq "$3" \
            | bash "${BASH_SOURCE[0]}" --session-hook 2>"$tmp/err" && rc=0 || rc=$?
        if [ "$rc" = "$2" ] && { [ -z "${4:-}" ] || grep -qF -- "$4" "$tmp/err"; }; then echo "ok   session: $1"; else
            echo "FAIL session: $1: expected exit $2${4:+ and '$4'}, got exit $rc: $(cat "$tmp/err")" >&2; fails=$((fails + 1)); fi
    }
    local lines
    session "the worker is judged" 2 '.agent_type = "demo-worker" | .agent_id = "a1"' "demo-worker guard: a git command that pushes"
    session "the worker of a plugin is judged" 2 '.agent_type = "some-plugin:demo-worker" | .agent_id = "a1"' "pushes"
    session "the worker without an agent_id is judged" 2 '.agent_type = "demo-worker"' "pushes"
    session "what the worker may do passes" 0 '.agent_type = "demo-worker" | .tool_input.command = "git status"'
    lines="$(wc -l < "$tmp/guard.log")"
    session "the main session passes" 0 '.'
    session "another agent passes" 0 '.agent_type = "explorer" | .agent_id = "a1"'
    session "a worker of another project passes" 0 '.agent_type = "implementer" | .agent_id = "a1"'
    session "a longer name passes" 0 '.agent_type = "demo-worker-two" | .agent_id = "a1"'
    session "another case passes" 0 '.agent_type = "Demo-Worker" | .agent_id = "a1"'
    session "a second colon passes" 0 '.agent_type = "a:b:demo-worker" | .agent_id = "a1"'
    session "an empty plugin passes" 0 '.agent_type = ":demo-worker" | .agent_id = "a1"'
    session "a blank at the end passes" 0 '.agent_type = "demo-worker " | .agent_id = "a1"'
    session "a line break at the end passes" 0 '.agent_type = "demo-worker\n" | .agent_id = "a1"'
    if [ "$(wc -l < "$tmp/guard.log")" = "$lines" ]; then echo "ok   session: another caller leaves no log line"; else echo "FAIL session: another caller was logged" >&2; fails=$((fails + 1)); fi
    session "an agent_id without a type is blocked" 2 '.agent_id = "a1"' "no readable agent_type"
    session "an agent_id with an empty type is blocked" 2 '.agent_id = "a1" | .agent_type = ""' "no readable agent_type"
    session "an agent_id with a type that is no text is blocked" 2 '.agent_id = "a1" | .agent_type = ["demo-worker"]' "no readable agent_type"
    session "an input that is no object is blocked" 2 '"text"' "unreadable hook input"
    rm -f "$settings_file"
    session "settings missing: the worker is blocked" 2 '.agent_type = "demo-worker" | .agent_id = "a1" | .tool_input.command = "ls"' "config/workflow/project.json"
    session "settings missing: the main session passes" 0 '.'
    settings "$two_secrets"
    # Without the mode the type in the input changes nothing: the agent file's own hook judges every call.
    jq -n --arg cwd "$wt" '{tool_name: "Bash", tool_input: {command: "git push"}, cwd: $cwd, agent_type: "explorer"}' | bash "${BASH_SOURCE[0]}" 2>/dev/null && rc=0 || rc=$?
    if [ "$rc" = 2 ]; then echo "ok   without --session-hook every call is judged"; else echo "FAIL without --session-hook another type passes: exit $rc" >&2; fails=$((fails + 1)); fi
    bash "${BASH_SOURCE[0]}" --session-hook extra </dev/null 2>/dev/null && rc=0 || rc=$?
    if [ "$rc" = 2 ]; then echo "ok   --session-hook with another argument is a usage error"; else echo "FAIL --session-hook extra: exit $rc" >&2; fails=$((fails + 1)); fi

    if [ "$fails" -eq 0 ]; then echo "guard.sh self-test: all passed"; else echo "guard.sh self-test: $fails failed" >&2; fi
    [ "$fails" -eq 0 ]
}

case "${1:-}" in
    --log)
        [ $# -le 2 ] || { echo "usage: scripts/subagent/guard.sh --log [<n>]" >&2; exit 2; }
        n="${2:-40}"; case "$n" in '' | *[!0-9]*) echo "usage: scripts/subagent/guard.sh --log [<n>]" >&2; exit 2 ;; esac
        [ -n "$GUARD_LOG" ] || read_settings "$PWD" || { echo "guard: ${SETTINGS_PROBLEM%%. Every call*}, so the log's folder is not known" >&2; exit 1; }
        if [ -f "$GUARD_LOG" ]; then tail -n "$n" "$GUARD_LOG"; else echo "guard: no log yet ($GUARD_LOG)"; fi
        exit 0 ;;
    --self-test) [ $# -eq 1 ] || { echo "usage: scripts/subagent/guard.sh --self-test (a hook otherwise: JSON on stdin)" >&2; exit 2; }; self_test; exit $? ;;
    --session-hook) [ $# -eq 1 ] || { echo "usage: scripts/subagent/guard.sh --session-hook (a hook: JSON on stdin)" >&2; exit 2; }; guard --session-hook ;;
    "") guard ;;
    *) echo "usage: scripts/subagent/guard.sh --self-test (a hook otherwise: JSON on stdin)" >&2; exit 2 ;;
esac
