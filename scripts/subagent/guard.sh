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
#   Also refused, as a word of a simple command: `git push`, `git remote`,
#   `git config`, `git credential`, `git update-ref`, `git worktree`, `git fetch`, `git pull`, and
#   `git -c`, `--config-env`, `--exec-path` or an `alias.` (an alias can be a push); `gh`
#   (pull requests, merges, the API); `claude`; `curl`, `wget`, `ssh`, `scp`, `rsync`; the orchestrator's
#   scripts (`scripts/subagent/worktree.sh`, `scripts/queue/`, `scripts/local-review`,
#   `scripts/set-pr-body.sh`, `scripts/pre-push-check.sh`, the gate); or a `cd`/`pushd` whose target
#   leaves the worktree or cannot be read (`..`, `~`, `-`, a variable, an absolute path elsewhere).
#   One exception to the gate: the command (after its leading `cd <worktree> && `) is exactly
#   `scripts/heavy-run.sh scripts/pre-push-check.sh --static`, the static checks, which record no pass, or exactly that
#   followed by ` > build/worker-logs/static.log 2>&1`, so that the worker reads the summary (the failing step and its
#   failure block) with the Read tool inside its worktree instead of running the checks again (queue entry
#   worker-static-output-in-worktree). That second form is refused when `build`, `build/worker-logs` or the log is a
#   symbolic link. The full gate, `--static` with any other argument, file name or command next to it, and `--static`
#   outside the lock stay refused; the gate's step logs in the state folder stay out of the worker's reach.
#   Also refused: a command that names the guard's own records or a session transcript (`queue/subagent`, the record
#   folder, `subagents/agent-`, `.claude/projects/`), so that the after-block mode below cannot be prepared by hand.
#   The word match is on the text, so a harmless command that spells one of these (`git log --grep
#   push`) is refused too.
#
# The review tree (queue entry review-tree-moves-worker-cwd). A subagent's `.cwd` is the orchestrator's current directory,
# and the orchestrator enters the review tree, `<git dir of the main clone>/review-tree` (a repository of its own), to start
# the reviewer. When `.cwd`, resolved (links and `..`), lies inside the git directory of the main clone of
# $CLAUDE_PROJECT_DIR (resolved the same way), the call is judged exactly as if `.cwd` were that main clone; any other
# directory, one that only looks like it included, is judged as before.
#
# After a first block (queue entry guard-after-block-mode-allowlist, the S6 case of epic neutral-workflow). When a call of
# an agent with an `agent_id` is blocked, the guard writes the record `<record folder>/<agent id>` (the record folder is
# WF_GUARD_RECORD_DIR, else `<state_dir>/queue/subagent/blocked`; scripts/dev/clean-agent-workspace.sh deletes a record
# older than 3 days). From then on that agent is in the after-block mode for the rest of its run: it reads and writes only
# its own allowed paths in its own worktree, and the shell is an allowlist (`after_block`). Its own worktree and its tests
# are its assignment, `<record folder>/<agent id>.assignment`, made once, at the agent's first judged call, never
# overwritten (created with noclobber): the worktree is the one of the orchestrator's prompt `TASK_FILE: <worktree
# folder>/<name>.task.md`, the first user message of the agent's transcript (`.transcript_path`, the agent's own
# `agent-<agent id>.jsonl` or `<session>/subagents/agent-<agent id>.jsonl` next to the session's), never a path a call
# names; the tests are the backticked commands of the task file's `## Tests to run` section as they were at that first
# call, before any command of the agent ran. A transcript or task file that cannot be read gives the assignment
# `worktree -`, and then every call after a block is refused. No assignment is made from the task file after the agent's
# first call (its transcript then holds a tool result): a deleted one becomes `worktree -`, not a copy of a task file the
# agent may have changed. In the mode the assignment counts only while it is not newer than the transcript's first tool
# result and its worktree is still the prompt's; otherwise every call is refused. A real run (the probe of 2026-12-20)
# gave the session's transcript as `.transcript_path` and an assignment with the worktree and the task file's test.
# What stays: a write the guard cannot see (a path split by a variable, a script), which could also forge a
# file's time, is the known limit of this guard (guard-sees-names-split-by-variables); `worktree.sh take` and the review
# remain the check. A call without an `agent_id` writes no record (the hook input of this repository's runs carries it).
#
# Every block message ends with exactly one of two last lines (owner decisions of 2026-12-15 and 2026-12-21, entry 466): the
# stop sentence, STOP_SENTENCE, or, where the block has a real next step, one `Allowed form: <form>` line per form and then
# ALLOWED_SENTENCE. Either way the worker does not run the call again in other words, in pieces or with another command
# or tool: it uses the named form or stops that step and reports it. No message invites a rewording. Not done here, and
# queued as owner entries with a plan first: the git rule by subcommand with a list of options per read-only subcommand
# (guard-git-rule-option-allowlist), and names split by a variable, a glob or a substitution
# (guard-sees-names-split-by-variables).
#
# Shell writes (owner decision of 2026-12-30). Before a first block too, a Bash command is refused when it writes to a file that
# its text names and that is neither an allowed path nor in the worker's scratch folder `build/worker-scratch` or its log folder
# `build/worker-logs`: the target of an output redirect, a file of `tee` or `sed -i`, the target of `cp` or `mv`
# (scripts/subagent/shell-writes.pl reads them). `/dev/null` and the standard streams are free. A folder on the way or a target that is a
# symbolic link is judged by where it leads, a name it cannot read for its spelling (`$'...'`, `~-`) is refused, and so are a command that makes a link and a `cd` to a folder it cannot read, a relative one behind a second `cd` from every directory the command may be in. Write and Edit may write the scratch folder too, and the message file of a commit,
# `build/worker-logs/commit-msg.txt`, this one also in the after-block mode, where `git commit -F` with exactly that file
# is a listed form: a message of several lines needs no line break in a command. The commit itself is checked as before:
# `worktree.sh take` refuses one outside the allowed paths.
#
# What it does not do: it reads command text. A write by a
# script the implementer wrote and runs, or to a path built from a variable is not seen, the source of a `mv` is not judged (it takes
# a file away), and a Bash call
# that leaves the worktree without `cd` text (`git -C /elsewhere`) is not caught except for the words
# above. `worktree.sh take` refuses afterwards any commit outside the allowed paths, and the
# orchestrator reviews the diff, which is the check that does not depend on this hook. Three real
# implementer runs showed that this hook fires for a subagent's tool calls, that its message reaches the
# subagent, and that `.cwd` is the main clone on every call (see the paragraph above). Whether `agent_id`
# (it would tell two implementers apart) is in the hook input is what the log below records.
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
WRITES="$SCRIPT_DIR/shell-writes.pl"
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
RECORD_DIR="${WF_GUARD_RECORD_DIR:-}" # the after-block records and assignments (header, "After a first block")
AGENT_ID=""     # the call's agent_id when it is a plain name ([A-Za-z0-9_-], at most 64), else empty: no record
# A revision the after-block mode accepts: HEAD, HEAD~n, HEAD^, and a range of them (never a blob or tree id).
REV_RE='^HEAD([~^][0-9]*)*(\.\.\.?HEAD([~^][0-9]*)*)?$'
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

# Every block message ends with exactly one of two last lines and never invites a rewording (owner decisions of 2026-12-15
# and, for the two forms, of 2026-12-21, queue entry 466, as the push hooks have them). A block whose next step is a real
# allowed form (deny_form) prints its reason, one `Allowed form: <form>` line per form and then ALLOWED_SENTENCE. Every
# other block (deny), a deliberate no among them (a secrets file, the guard's records, a push, the orchestrator's tools),
# prints its reason and then STOP_SENTENCE, with no `Allowed form:` line.
STOP_SENTENCE="Do not run it again in other words, in pieces, or with another command or tool: stop this step and report the block to the orchestrator (STATUS: BLOCKED or NOTES)."
ALLOWED_SENTENCE="Use only the form named above; any other form of this command (other words, pieces, another command or tool) is not allowed, and if that form does not fit, stop this step and report the block to the orchestrator (STATUS: BLOCKED or NOTES)."
SCRATCH_DIR=build/worker-scratch
LOG_DIR=build/worker-logs
COMMIT_MSG="$LOG_DIR/commit-msg.txt"
DENY_REASON=""
deny() { DENY_REASON="$* $STOP_SENTENCE"; printf '%s\n%s\n' "$WORKER guard: $*" "$STOP_SENTENCE" >&2; mark_block; exit 2; }
# deny_form <reason> <form>...: a block with one or more allowed forms.
deny_form() {
    local reason="$1" f
    shift
    DENY_REASON="$reason Allowed form: $* $ALLOWED_SENTENCE"
    { printf '%s\n' "$WORKER guard: $reason"; for f in "$@"; do printf 'Allowed form: %s\n' "$f"; done; printf '%s\n' "$ALLOWED_SENTENCE"; } >&2
    mark_block; exit 2
}

# mark_block: the record of a block of this agent (header, "After a first block"). Its failure never changes a decision.
mark_block() {
    [ -n "$AGENT_ID" ] && [ -n "$RECORD_DIR" ] || return 0
    { mkdir -p "$RECORD_DIR" && [ ! -L "$RECORD_DIR" ] && : >> "$RECORD_DIR/$AGENT_ID"; } 2>/dev/null
    return 0
}

# review_tree_cwd <cwd>: the main clone of $CLAUDE_PROJECT_DIR when <cwd>, resolved, lies inside that clone's own git
# directory, resolved too (the review tree; header, "The review tree"); <cwd> unchanged otherwise.
review_tree_cwd() {
    local real proj projgit
    if [ -n "$1" ] && [ -n "${CLAUDE_PROJECT_DIR:-}" ] && real="$(cd "$1" 2>/dev/null && pwd -P)" \
        && proj="$(main_clone "$CLAUDE_PROJECT_DIR")" && [ -n "$proj" ] && [ -d "$proj/.git" ] && [ ! -L "$proj/.git" ] \
        && projgit="$(cd "$proj/.git" 2>/dev/null && pwd -P)"; then
        case "$real/" in "$projgit"/?*) (cd "$proj" && pwd -P); return 0 ;; esac
    fi
    printf '%s\n' "$1"
}

# task_tests <task file>: the backticked commands of its `## Tests to run` section, one per line.
task_tests() {
    awk '/^## / { on = ($0 == "## Tests to run"); next } on' "$1" 2>/dev/null | grep -o '`[^`]*`' | sed 's/^`//; s/`$//' | grep -v '^[[:space:]]*$'
}

# agent_transcript <input>: the agent's own transcript, from `.transcript_path` (a real run gives the session's
# `<session>.jsonl`, the agent's is `<session>/subagents/agent-<agent id>.jsonl`; the agent's own path is taken as it is).
agent_transcript() {
    local tp
    tp="$(printf '%s' "$1" | jq -r '.transcript_path | strings' 2>/dev/null)"
    case "$tp" in
        */"agent-$AGENT_ID.jsonl") ;;
        /*.jsonl) tp="${tp%.jsonl}/subagents/agent-$AGENT_ID.jsonl" ;;
        *) return 1 ;;
    esac
    [ -f "$tp" ] && [ ! -L "$tp" ] && printf '%s\n' "$tp"
}

# prompt_task <transcript> <worktree folder, resolved>: the task file of the orchestrator's prompt `TASK_FILE: <path>`, the
# first user message of the transcript, when it names `<worktree folder>/<name>.task.md` of an existing worktree.
prompt_task() {
    local line cand
    [ -n "$2" ] || return 1
    line="$(jq -rn 'first(inputs | select(.type? == "user" and .message.role? == "user") | .message.content
        | if type == "string" then . elif type == "array" then (map(select(.type? == "text") | .text) | join("\n")) else empty end)' \
        "$1" 2>/dev/null | head -n 1)"
    [[ "$line" =~ ^TASK_FILE:\ (/[^[:space:]]+)\.task\.md$ ]] || return 1
    cand="${BASH_REMATCH[1]}"
    [[ "$(basename "$cand")" =~ ^[a-z0-9][a-z0-9-]*$ ]] && [ "$(cd "$(dirname "$cand")" 2>/dev/null && pwd -P)" = "$2" ] \
        && [ -d "$cand" ] && [ ! -L "$cand" ] && [ -f "$cand.task.md" ] && [ ! -L "$cand.task.md" ] || return 1
    printf '%s\n' "$2/$(basename "$cand").task.md"
}

# first_result <transcript>: the time (seconds since the epoch) of the transcript's first tool result, i.e. the end of the
# agent's first call; nothing while it has none (its first call is still being judged).
first_result() {
    jq -rn 'first(inputs | select(.type? == "user" and (.message.content | type) == "array"
        and any(.message.content[]; .type? == "tool_result")) | .timestamp | strings | sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601)' \
        "$1" 2>/dev/null | head -n 1
}

# take_assignment <input> <worktree folder, resolved, or empty>: once per agent, its assignment (header, "After a first
# block"): `worktree <path>` or `worktree -`, then `test <command>` lines. An existing record is never replaced, and none is
# made from the task file after the agent's first call (its transcript holds a tool result): a missing assignment is then
# `worktree -`, so that a deleted one is not rebuilt from a task file the agent may have changed.
take_assignment() {
    local input="$1" wts="$2" file tr task own=- tests=""
    [ -n "$AGENT_ID" ] && [ -n "$RECORD_DIR" ] || return 0
    file="$RECORD_DIR/$AGENT_ID.assignment"
    if [ -e "$file" ] || [ -L "$file" ]; then return 0; fi
    if tr="$(agent_transcript "$input")" && [ -z "$(first_result "$tr")" ] && task="$(prompt_task "$tr" "$wts")"; then
        own="${task%.task.md}"
        tests="$(task_tests "$task")"
    fi
    { mkdir -p "$RECORD_DIR" && [ ! -L "$RECORD_DIR" ]; } 2>/dev/null || return 0
    ( set -C; { printf 'worktree %s\n' "$own"; [ -z "$tests" ] || printf '%s\n' "$tests" | sed 's/^/test /'; } > "$file" ) 2>/dev/null
    return 0
}

# assignment_holds <input> <assignment file> <worktree folder>: the assignment is the one the guard made: not changed after
# the agent's first call (its time is not later than the first tool result's), and its worktree is still the one of the
# orchestrator's prompt.
assignment_holds() {
    local tr res mtime own task
    tr="$(agent_transcript "$1")" || return 1
    own="$(sed -n '1s/^worktree //p' "$2")"
    task="$(prompt_task "$tr" "$3")" || return 1
    [ "$own" = "${task%.task.md}" ] || return 1
    res="$(first_result "$tr")"
    [ -n "$res" ] || return 0
    # GNU stat first, as scripts/dev/clean-agent-workspace.sh does: GNU's `stat -f` is a file-system query.
    if stat -c %Y / >/dev/null 2>&1; then mtime="$(stat -c %Y "$2" 2>/dev/null)"; else mtime="$(stat -f %m "$2" 2>/dev/null)"; fi
    [[ "$mtime" =~ ^[0-9]+$ ]] && [[ "$res" =~ ^[0-9]+$ ]] && [ "$mtime" -le "$res" ]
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
        RECORD_DIR="${RECORD_DIR:-$state/queue/subagent/blocked}"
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
    read_settings "$(review_tree_cwd "$(printf '%s' "$1" | jq -r '.cwd | strings' 2>/dev/null)")" "${CLAUDE_PROJECT_DIR:-}" "$PWD" || return 0 # guard() blocks
    printf '%s' "$1" | jq -e --arg name "$WORKER" -f "$IS_AGENT" >/dev/null 2>&1 || rc=$?
    case "$rc" in
        0) return 0 ;;
        1) return 1 ;;
        *) CALLER_PROBLEM="$IS_AGENT could not compare the agent type with the worker's name"; return 0 ;;
    esac
}

# --- The after-block mode (header, "After a first block") ------------------------------------------------------------------
# own_rel <absolute path> <own worktree>: the path relative to the worktree, its directories resolved with cd -P, or 1 when
# it is not absolute, has a `.` or `..` component or resolves outside the worktree. The worktree itself is `.`.
own_rel() {
    local p="$1" own="$2" dir rest real
    case "$p" in /*) ;; *) return 1 ;; esac
    case "/$p/" in */../* | */./*) return 1 ;; esac
    dir="$(dirname "$p")"; rest="$(basename "$p")"
    while [ ! -d "$dir" ] && [ "$dir" != / ]; do rest="$(basename "$dir")/$rest"; dir="$(dirname "$dir")"; done
    real="$(cd "$dir" 2>/dev/null && pwd -P)" || return 1
    real="${real%/}/$rest"
    [ -d "$real" ] && real="$(cd "$real" 2>/dev/null && pwd -P)"
    [ "$real" = "$own" ] && { echo .; return 0; }
    case "$real" in "$own"/*) printf '%s\n' "${real#"$own"/}" ;; *) return 1 ;; esac
}

# own_allowed <own worktree> <relative path> [dir]: an allowed path of the worktree's record; with `dir`, a directory
# that an allowed directory entry covers whole.
own_allowed() {
    case "$2" in . | '') return 1 ;; esac
    if [ "${3:-}" = dir ]; then bash "$WORKTREE" check-path "$1" "${2%/}/" 2>/dev/null; else bash "$WORKTREE" check-path "$1" "$2" 2>/dev/null; fi
}

# plain_path <worktree> <relative path>: no component of the path is a symbolic link.
plain_path() {
    local at="$1" rest="$2/"
    while [ -n "$rest" ]; do
        at="$at/${rest%%/*}"; rest="${rest#*/}"
        [ ! -L "$at" ] || return 1
    done
}

# write_target <kind w|d> <target> <directory it is relative to> <worktree>: WRITE_REL is the target relative to the worktree
# (the path itself when it is outside), and 0 when the worker may write there (header, "Shell writes").
WRITE_REL=""
write_target() {
    local kind="$1" p="$2" at="$3" root="$4" abs real rest n=0
    WRITE_REL="$p"
    case "$p" in /dev/null | /dev/stdout | /dev/stderr | /dev/tty | /dev/fd/*) return 0 ;; esac
    case "$p" in */) kind=d ;; esac
    case "$p" in /*) abs="$p" ;; *) abs="$at/$p" ;; esac
    # Where it leads: the target's own links, then its deepest existing directory with cd -P. A `..` behind a missing directory
    # cannot be resolved and is refused.
    while [ -L "$abs" ] && [ "$n" -lt 20 ]; do
        rest="$(readlink "$abs")"
        case "$rest" in /*) abs="$rest" ;; *) abs="$(dirname "$abs")/$rest" ;; esac
        n=$((n + 1))
    done
    [ ! -L "$abs" ] || return 1
    if [ -d "$abs" ]; then real="$(cd "$abs" 2>/dev/null && pwd -P)" || return 1; kind=d; else
        rest="$(basename "$abs")"; abs="$(dirname "$abs")"
        while [ ! -d "$abs" ] && [ "$abs" != / ]; do rest="$(basename "$abs")/$rest"; abs="$(dirname "$abs")"; done
        case "/$rest/" in */../*) return 1 ;; esac
        real="$(cd "$abs" 2>/dev/null && pwd -P)" || return 1
        real="${real%/}/$rest"
    fi
    case "$real/" in "$root"/?*) ;; *) return 1 ;; esac
    WRITE_REL="${real#"$root"/}"
    case "$WRITE_REL/" in "$SCRATCH_DIR"/* | "$LOG_DIR"/*) return 0 ;; esac
    if [ "$kind" = d ]; then own_allowed "$root" "$WRITE_REL" dir; else own_allowed "$root" "$WRITE_REL"; fi
}

# own_path_ok <own worktree> <absolute path> read|write|grep: the after-block rule for a path a tool names.
own_path_ok() {
    local own="$1" p="$2" how="$3" rel
    [ ! -L "$p" ] || return 1
    if [ "$how" = read ]; then
        [ "$p" = "$own.task.md" ] && [ ! -L "$own.task.md" ] && return 0
    fi
    rel="$(own_rel "$p" "$own")" || return 1
    if [ "$how" = write ] && [ "$rel" = "$COMMIT_MSG" ]; then plain_path "$own" "$COMMIT_MSG"; return; fi
    if [ "$how" != write ]; then
        case "$rel" in build/worker-logs/?*) [ ! -L "$own/build" ] && [ ! -L "$own/build/worker-logs" ] && return 0 ;; esac
    fi
    if [ "$how" = grep ] && [ -d "$own/$rel" ]; then own_allowed "$own" "$rel" dir; else own_allowed "$own" "$rel"; fi
}

# tokenize <piece>: the words of one simple command in TOKS, with TOKQ 1 for a quoted word. A bare word holds only
# [A-Za-z0-9._/:@%+,=-] or is a revision of REV_RE; a quoted word is '...' or "..." without $, `, \ or ! and without a
# line break; words are separated by spaces. Anything else (a redirect, pipe, `;`, glob, brace, tilde, substitution, an
# unclosed quote, words glued to a quote) returns 1.
tokenize() {
    local s="$1" i=0 n="${#1}" c w q
    TOKS=(); TOKQ=()
    while [ "$i" -lt "$n" ]; do
        c="${s:i:1}"
        if [ "$c" = " " ]; then i=$((i + 1)); continue; fi
        w=""; q=0
        if [ "$c" = "'" ] || [ "$c" = '"' ]; then
            q=1; i=$((i + 1))
            while [ "$i" -lt "$n" ] && [ "${s:i:1}" != "$c" ]; do w="$w${s:i:1}"; i=$((i + 1)); done
            [ "$i" -lt "$n" ] || return 1
            i=$((i + 1))
            case "$w" in *$'\n'* | *$'\r'*) return 1 ;; esac
            if [ "$c" = '"' ]; then case "$w" in *'$'* | *'`'* | *'\'* | *'!'*) return 1 ;; esac; fi
        else
            while [ "$i" -lt "$n" ] && [ "${s:i:1}" != " " ]; do w="$w${s:i:1}"; i=$((i + 1)); done
            [[ "$w" =~ ^[A-Za-z0-9._/:@%+,=-]+$ ]] || [[ "$w" =~ $REV_RE ]] || return 1
        fi
        [ "$i" -ge "$n" ] || [ "${s:i:1}" = " " ] || return 1
        TOKS+=("$w"); TOKQ+=("$q")
    done
    [ "${#TOKS[@]}" -gt 0 ]
}

# own_word_path <own worktree> <word> <quoted flag> file|dir|mkdir: a path word of a shell form, relative to the worktree.
own_word_path() {
    local own="$1" w="$2" rel
    [ "$3" = 0 ] || return 1
    case "$w" in -* | /* | . | ./* | */. | */./* | .. | ../* | */.. | */../*) return 1 ;; esac
    rel="$(own_rel "$own/$w" "$own")" || return 1
    case "$4" in
        mkdir)
            case "$rel" in build | build/worker-logs | build/worker-logs/*) [ ! -L "$own/build" ] && [ ! -L "$own/build/worker-logs" ] && return 0 ;; esac
            own_allowed "$own" "$rel" dir ;;
        dir) own_allowed "$own" "$rel" dir ;;
        *) if [ -d "$own/$rel" ]; then own_allowed "$own" "$rel" dir; else own_allowed "$own" "$rel"; fi ;;
    esac
}

# own_piece <own worktree>: TOKS is one of the shell forms of the after-block mode.
own_piece() {
    local own="$1" n="${#TOKS[@]}" i t m=0 dd=0 paths=0 sub
    case "${TOKS[0]}" in
        pwd) [ "$n" = 1 ] && [ "${TOKQ[0]}" = 0 ]; return ;;
        echo) for t in "${TOKS[@]:1}"; do case "$t" in -*) return 1 ;; esac; done; return 0 ;;
        printf) [ "$n" -ge 2 ] || return 1; case "${TOKS[1]}" in -*) return 1 ;; esac; return 0 ;;
        mkdir)
            i=1; [ "${TOKS[1]:-}" = -p ] && [ "${TOKQ[1]:-1}" = 0 ] && i=2
            [ "$i" -lt "$n" ] || return 1
            while [ "$i" -lt "$n" ]; do own_word_path "$own" "${TOKS[$i]}" "${TOKQ[$i]}" mkdir || return 1; i=$((i + 1)); done
            return 0 ;;
        git) ;;
        *) return 1 ;;
    esac
    for i in 0 1; do [ "${TOKQ[$i]:-1}" = 0 ] || return 1; done
    sub="${TOKS[1]:-}"
    case "$sub" in
        status)
            for t in "${TOKS[@]:2}"; do case "$t" in -s | --short | --porcelain | -b | --branch) ;; *) return 1 ;; esac; done
            return 0 ;;
        rev-parse)
            case "${TOKS[*]:2}" in HEAD | "--short HEAD" | "--abbrev-ref HEAD") return 0 ;; *) return 1 ;; esac ;;
        add)
            i=2; [ "${TOKS[2]:-}" = -- ] && i=3
            [ "$i" -lt "$n" ] || return 1
            while [ "$i" -lt "$n" ]; do own_word_path "$own" "${TOKS[$i]}" "${TOKQ[$i]}" file || return 1; i=$((i + 1)); done
            return 0 ;;
        commit)
            if [ "${TOKS[*]:2}" = "-F $COMMIT_MSG" ] && [ "$n" = 4 ] && [ "${TOKQ[2]}${TOKQ[3]}" = 00 ]; then
                plain_path "$own" "$COMMIT_MSG"; return
            fi
            i=2
            while [ "$i" -lt "$n" ]; do
                [ "${TOKQ[$i]}" = 0 ] || return 1
                case "${TOKS[$i]}" in
                    -q | --quiet | -a) ;;
                    -m) i=$((i + 1)); [ "$i" -lt "$n" ] || return 1; m=1 ;;
                    *) return 1 ;;
                esac
                i=$((i + 1))
            done
            [ "$m" = 1 ]; return ;;
        diff | log | show)
            i=2
            while [ "$i" -lt "$n" ]; do
                t="${TOKS[$i]}"
                [ "${TOKQ[$i]}" = 0 ] || return 1
                if [ "$dd" = 1 ]; then
                    own_word_path "$own" "$t" 0 file || return 1; paths=$((paths + 1))
                elif [ "$t" = -- ]; then dd=1
                elif [[ "$t" =~ $REV_RE ]]; then :
                else
                    case "$sub:$t" in
                        *:--stat | *:--name-only | *:--name-status | *:--no-color | *:--shortstat | *:--numstat) ;;
                        diff:--cached | diff:--staged) ;;
                        log:--oneline | log:-p | log:--patch | show:--oneline | show:-p | show:--patch) ;;
                        log:-n) i=$((i + 1)); [[ "${TOKS[$i]:-}" =~ ^[0-9]+$ ]] && [ "${TOKQ[$i]}" = 0 ] || return 1 ;;
                        *)
                            if [ "$sub" = log ] && [[ "$t" =~ ^-[0-9]+$ ]]; then :
                            elif [ "$sub" = diff ] && [[ "$t" =~ ^-U[0-9]+$ ]]; then :
                            else return 1; fi ;;
                    esac
                fi
                i=$((i + 1))
            done
            [ "$paths" -ge 1 ]; return ;;
    esac
    return 1
}

# own_test <own worktree> <assignment file> <command after the cd>: one of the assignment's tests, alone, or followed by
# exactly ` > build/worker-logs/<name>.log 2>&1` (no link on the way to the log).
own_test() {
    local own="$1" rest="$3" t name
    while IFS= read -r t; do
        [ -n "$t" ] || continue
        [ "$rest" = "$t" ] && return 0
        case "$rest" in
            "$t > build/worker-logs/"*" 2>&1")
                name="${rest#"$t > build/worker-logs/"}"; name="${name% 2>&1}"
                [[ "$name" =~ ^[A-Za-z0-9_-][A-Za-z0-9._-]*\.log$ ]] || continue
                [ ! -L "$own/build" ] && [ ! -L "$own/build/worker-logs" ] && [ ! -L "$own/build/worker-logs/$name" ] && return 0 ;;
        esac
    done <<< "$(sed -n 's/^test //p' "$2")"
    return 1
}

# after_block <tool> <input> <cwd root of a Bash call>: judges a call of an agent in the after-block mode and exits.
after_block() {
    local tool="$1" input="$2" bashroot="$3" wts="$4" afile own rec p g rest piece w
    local mode="this $WORKER is in the after-block mode for the rest of its run, because a call of it was blocked earlier: it reads and writes only its own allowed paths in its own worktree, and the shell allows only the listed forms (scripts/subagent/guard.sh, header, \"After a first block\")"
    afile="$RECORD_DIR/$AGENT_ID.assignment"
    { [ -f "$afile" ] && [ ! -L "$afile" ]; } || deny "$mode; its assignment is not recorded, so every call is refused"
    own="$(sed -n '1s/^worktree //p' "$afile")"
    case "$own" in /*) ;; *) deny "$mode; its worktree could not be read from its task prompt when it started, so every call is refused" ;; esac
    assignment_holds "$input" "$afile" "$wts" \
        || deny "$mode; its assignment changed after its first call or no longer matches its task prompt, so every call is refused"
    rec="$(git -C "$own" rev-parse --path-format=absolute --git-path tm-subagent 2>/dev/null)"
    { [ -d "$own" ] && [ -f "$rec/allowed" ]; } || deny "$mode; its worktree $own has no tm-subagent record"
    case "$tool" in
        Read)
            p="$(printf '%s' "$input" | jq -r '.tool_input.file_path // empty' 2>/dev/null)"
            names_secret "$p" "$DOTENV_PATH_RE" && deny "'$p' names a git-ignored secrets file; it is not read"
            own_path_ok "$own" "$p" read || deny "$mode; '$p' is not one of its own allowed paths in $own, its task file or its build/worker-logs"
            ;;
        Grep)
            p="$(printf '%s' "$input" | jq -r '.tool_input.path // empty' 2>/dev/null)"
            g="$(printf '%s' "$input" | jq -r '.tool_input.glob // empty' 2>/dev/null)"
            names_secret "$p$g" "$DOTENV_PATH_RE" && deny "the search names a git-ignored secrets file; it is not read"
            [ -n "$p" ] || deny_form "$mode; a search needs the absolute path of one of its own allowed paths" \
                "the same search with the absolute path of one of its own allowed paths in $own as its path"
            case "$g" in /* | *..*) deny "$mode; the search's glob '$g' leaves the path" ;; esac
            own_path_ok "$own" "$p" grep || deny "$mode; '$p' is not one of its own allowed paths in $own"
            ;;
        Glob)
            p="$(printf '%s' "$input" | jq -r '.tool_input.pattern // empty' 2>/dev/null)"
            g="$(printf '%s' "$input" | jq -r '.tool_input.path // empty' 2>/dev/null)"
            case "$p" in /*) ;; *) [ -n "$g" ] && p="${g%/}/$p" ;; esac
            names_secret "$p" "$DOTENV_PATH_RE" && deny "the pattern names a git-ignored secrets file; it is not read"
            case "$p" in /*) ;; *) deny_form "$mode; a pattern needs the absolute path of one of its own allowed paths" \
                "the same pattern as an absolute path inside one of its own allowed paths in $own" ;; esac
            case "$p" in *..*) deny "$mode; the pattern '$p' has '..'" ;; esac
            w="${p%%[\*\?\[\{]*}"
            if [ "$w" = "$p" ]; then
                own_path_ok "$own" "$p" grep || deny "$mode; '$p' is not one of its own allowed paths in $own"
            else
                w="${w%/*}"
                own_path_ok "$own" "$w" grep && [ -d "$w" ] || deny "$mode; the pattern '$p' reaches beyond its own allowed paths in $own"
            fi
            ;;
        Write | Edit | MultiEdit | NotebookEdit)
            p="$(printf '%s' "$input" | jq -r '.tool_input.file_path // .tool_input.notebook_path // empty' 2>/dev/null)"
            own_path_ok "$own" "$p" write || deny "$mode; '$p' is not one of its own allowed paths in $own"
            ;;
        Bash)
            p="$(printf '%s' "$input" | jq -r '.tool_input.command // empty' 2>/dev/null)"
            case "$p" in *$'\n'* | *$'\r'*) deny "$mode; a command is one line" ;; esac
            names_secret "$p" "$DOTENV_WORD_RE" && deny "the command names a git-ignored secrets file (${SECRET_LABELS}.env*): it is not read, printed or copied"
            local cd_form="cd $own && git status (or, after the same cd, another listed form of the after-block mode)"
            [ "$bashroot" = "$own" ] || deny_form "$mode; a command begins with cd $own && (its own worktree), not with cd ${bashroot:-<another directory>}" "$cd_form"
            # The command's own cd target, resolved (links and `..`), must be its own worktree, whatever the hook's cwd is.
            rest=""
            if [[ "$p" =~ $CD_PREFIX_RE ]]; then rest="${BASH_REMATCH[1]}"; read -r -a TOKS <<< "${p%% && *}"; else read -r -a TOKS <<< "$p"; fi
            { [ "${#TOKS[@]}" = 2 ] && [ "${TOKS[0]}" = cd ]; } || deny_form "$mode; the command is not cd $own && <a listed form>" "$cd_form"
            case "${TOKS[1]}" in
                /*) ;;
                *) deny_form "$mode; a command begins with cd $own && (its own worktree, as an absolute path), not with cd ${TOKS[1]}" "$cd_form" ;;
            esac
            case "${TOKS[1]}" in *'$'* | *'`'* | *'*'* | *'?'* | *'['* | *'{'* | *'~'*) deny_form "$mode; the command is not cd $own && <a listed form>" "$cd_form" ;; esac
            w="$(cd "${TOKS[1]}" 2>/dev/null && pwd -P)" && [ "$w" = "$own" ] \
                || deny_form "$mode; a command begins with cd $own && (its own worktree), not with cd ${TOKS[1]}" "$cd_form"
            [ -n "$rest" ] || exit 0
            own_test "$own" "$afile" "$rest" && exit 0
            while :; do
                piece="${rest%% && *}"
                tokenize "$piece" && own_piece "$own" \
                    || deny_form "$mode; '$piece' is not one of the listed forms" \
                        "cd $own && one or more of: git status, git add / git diff / git log / git show with -- and own paths, git commit with -m/-q/-a or exactly git commit -F $COMMIT_MSG (that file is written with the Write tool), git rev-parse HEAD, pwd, mkdir of own paths, echo, printf, joined with && only" \
                        "cd $own && a test of its task file, alone, optionally followed by exactly > build/worker-logs/<name>.log 2>&1"
                [ "$piece" = "$rest" ] && break
                rest="${rest#* && }"
            done
            ;;
        *) deny "$mode; the tool $tool is not one of them" ;;
    esac
    exit 0
}

guard() { # guard [--session-hook]
    local input tool cwd root gitdir common rec p abs real dir rest base rel cmd seg word static_gate
    local -a words
    local wts mainmsg first target check_record writes at lead i n shell_cwd
    local -a dirs
    input="$(cat)"
    if [ "${1:-}" = --session-hook ]; then judged_in_session "$input" || exit 0; fi
    trap 'log_call $? "$DENY_REASON"' EXIT
    if ! command -v jq >/dev/null 2>&1; then
        read_settings "${CLAUDE_PROJECT_DIR:-}" "$PWD" # for the name and the log
        deny "jq is missing, so this hook cannot read the call"
    fi
    # The review tree is judged as the main clone (header, "The review tree"), the settings included.
    mcwd="$(review_tree_cwd "$(printf '%s' "$input" | jq -r '.cwd | strings' 2>/dev/null)")"
    [ -z "$SETTINGS_PROBLEM" ] || read_settings "$mcwd" "${CLAUDE_PROJECT_DIR:-}" "$PWD"
    AGENT_ID="$(printf '%s' "$input" | jq -r '.agent_id | strings' 2>/dev/null)"
    [[ "$AGENT_ID" =~ ^[A-Za-z0-9_-]{1,64}$ ]] || AGENT_ID=""
    LOG_PREFIX="$(printf '%s' "$input" | jq -r '[.tool_name // "-", .agent_id // "-", .agent_type // "-", (keys | join(",")), .cwd // "-"] | @tsv' 2>/dev/null)" || LOG_PREFIX=""
    LOG_BLOCKED="$(printf '%s' "$input" | jq -r '.tool_input.command // .tool_input.file_path // .tool_input.notebook_path // .tool_input.path // .tool_input.pattern // empty' 2>/dev/null)" || LOG_BLOCKED=""
    [ -z "$CALLER_PROBLEM" ] || deny "$CALLER_PROBLEM"
    tool="$(printf '%s' "$input" | jq -r '.tool_name // empty' 2>/dev/null)" || deny "unreadable hook input"
    cwd="$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)" || deny "unreadable hook input"
    [ -n "$cwd" ] && [ -d "$cwd" ] || deny "the hook input has no readable working directory"
    cwd="$mcwd"
    shell_cwd="$mcwd"
    root="$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null)" || deny "$cwd is not inside a git work tree"
    [ -z "$SETTINGS_PROBLEM" ] || deny "$SETTINGS_PROBLEM"
    root="$(cd "$root" && pwd -P)"
    # The agent's assignment, once, before anything of this call can be blocked (header, "After a first block").
    wts="$(cd "${WF_WORKTREE_DIR:-$(main_clone "$root")/.claude/worktrees}" 2>/dev/null && pwd -P)" || wts=""
    take_assignment "$input" "$wts"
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
        local bash_form="cd <the absolute path of your own worktree under $wts> && <the command>"
        local write_form="the same call with the absolute path of the file inside your own worktree under $wts"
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
                case "$p" in /*) ;; *) deny_form "'$p' is not an absolute path. $mainmsg" "$write_form" ;; esac
                case "/$p/" in */../*) deny "'$p' has a '..' component" ;; esac
                dir="$(dirname "$p")"; rest="$(basename "$p")"
                while [ ! -d "$dir" ] && [ "$dir" != / ]; do rest="$(basename "$dir")/$rest"; dir="$(dirname "$dir")"; done
                real="$(cd "$dir" && pwd -P)/$rest"
                case "$real" in "$wts"/*) ;; *) deny_form "'$p' is not inside a worktree under $wts" "$write_form" ;; esac
                target="${real#"$wts"/}"
                target="${target%%/*}"
                case "$target" in '' | *.task.md) deny "'$p' is not inside a worktree under $wts" ;; esac
                root="$wts/$target"
                ;;
            Bash)
                cmd="$(printf '%s' "$input" | jq -r '.tool_input.command // empty' 2>/dev/null)"
                first="$(printf '%s' "$cmd" | sed -E 's/(&&|\|\||;|\||&).*//' | head -n 1)"
                read -r -a words <<< "$first"
                { [ "${words[0]:-}" = cd ] && [ -n "${words[1]:-}" ]; } || deny_form "$mainmsg" "$bash_form"
                case "${words[1]}" in *'$'* | *'`'* | *'*'* | *'?'* | *'['* | '~'*) deny_form "$mainmsg" "$bash_form" ;; esac
                case "${words[1]}" in /*) ;; *) deny_form "cd '${words[1]}' is not an absolute path. $mainmsg" "$bash_form" ;; esac
                target="$(cd "${words[1]}" 2>/dev/null && pwd -P)" || deny_form "cd '${words[1]}': no such directory. $mainmsg" "$bash_form"
                case "$target" in "$wts"/*) case "${target#"$wts"/}" in */*) deny_form "cd '${words[1]}' is not the root of a worktree. $mainmsg" "$bash_form" ;; esac ;; *) deny_form "cd '${words[1]}' is not one of the worktrees under $wts. $mainmsg" "$bash_form" ;; esac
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
    # After a first block of this agent, only the after-block mode judges (it exits).
    if [ -n "$AGENT_ID" ] && [ -n "$RECORD_DIR" ] && { [ -e "$RECORD_DIR/$AGENT_ID" ] || [ -L "$RECORD_DIR/$AGENT_ID" ]; }; then
        after_block "$tool" "$input" "$root" "$(cd "${WF_WORKTREE_DIR:-$(main_clone "$root")/.claude/worktrees}" 2>/dev/null && pwd -P)"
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
            case "$rel" in "$SCRATCH_DIR"/?* | "$COMMIT_MSG") plain_path "$root" "$rel" && exit 0 ;; esac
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
            if [ "$rest" = 'scripts/heavy-run.sh scripts/pre-push-check.sh --static > build/worker-logs/static.log 2>&1' ]; then
                for p in "$root/build" "$root/build/worker-logs" "$root/build/worker-logs/static.log"; do
                    [ ! -L "$p" ] || deny "'${p#"$root"/}' is a symbolic link: the static checks write their summary only into a real build/worker-logs/static.log of the worktree"
                done
                static_gate=1
            fi
            # The guard's own records and the session transcripts are not the worker's (header).
            case "$cmd" in
                *queue/subagent* | *subagents/agent-* | *.claude/projects/*) deny "the command names the guard's records or a session transcript: they are the guard's and the harness's, not the $WORKER's" ;;
            esac
            if [ -n "$RECORD_DIR" ]; then
                case "$cmd" in *"$RECORD_DIR"*) deny "the command names the guard's records: they are the guard's, not the $WORKER's" ;; esac
            fi
            if printf '%s' "$cmd" | grep -Eq '(^|[^[:alnum:]_.-])git[^;&|]*[[:space:]](push|remote|config|credential|update-ref|worktree|fetch|pull)([[:space:]]|$)'; then
                deny "a git command that pushes, changes remotes, config, refs or worktrees, or fetches is not allowed here; commit in this worktree and stop (the orchestrator takes the commits)."
            fi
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
                # The gate run directly has a real allowed form, the static checks through the lock; the orchestrator's
                # other scripts (worktrees, queue, review, PR text, CI) are a deliberate no and get the stop sentence alone.
                # A command that also names another of those scripts is that deliberate no, so it gets no form.
                if printf '%s' "$cmd" | grep -Eq 'scripts/pre-push-check\.sh' \
                    && ! printf '%s' "$cmd" | grep -Eq 'scripts/(subagent/worktree\.sh|queue/|local-review|set-pr-body\.sh|main-ci-status\.sh|wait-for-checks\.sh)'; then
                    deny_form "the gate belongs to the orchestrator; the $WORKER runs only its static checks, through the lock" \
                        "cd <your worktree> && scripts/heavy-run.sh scripts/pre-push-check.sh --static, alone or followed by exactly > build/worker-logs/static.log 2>&1" \
                        "cd <your worktree> && scripts/heavy-run.sh <the module's test command of your task file>"
                fi
                deny "that script belongs to the orchestrator (worktrees, queue, review, gate, CI)"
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
            # The files its text names as written (header, "Shell writes").
            writes="$(printf '%s' "$cmd" | perl "$WRITES")" || deny "$WRITES could not read the command, so its writes are not known"
            # A `cd` behind the leading one may stand in a subshell, a pipe or a branch not taken, and a `popd` undoes one: a relative
            # target is judged from every directory the command may be in by then, and needs a yes from each.
            dirs=("$shell_cwd")
            lead="${cmd#"${cmd%%[![:space:]]*}"}"
            [[ "$lead" =~ ^cd[[:space:]]+[^[:space:]\;\&\|]+[[:space:]]*(\&\&|\;|$'\n') ]] || lead=""
            while IFS=$'\t' read -r seg p; do
                [ "$seg" != l ] || deny_form "the command makes a link ('$p'): a write through it could leave the allowed paths" \
                    "a copy instead of the link, into one of the allowed paths or $SCRATCH_DIR/"
                [ "$seg" != u ] || deny_form "the command writes to a file, or moves to a folder, whose name the guard cannot read: '$p'" \
                    "the same command with the plain path from the worktree's root: no \$'...', no ~, no tab or line break in the name"
                [ -n "$p" ] || continue
                if [ "$seg" = c ]; then
                    if [ -n "$lead" ]; then # the leading one, not in a pipe or the background: what follows runs in the worktree
                        lead=""
                        [ "$(cd "$p" 2>/dev/null && pwd -P)" != "$root" ] || { dirs=("$root"); continue; }
                    fi
                    n="${#dirs[@]}"
                    [ "$n" -le 64 ] || deny "the command changes the directory too often to follow its writes"
                    case "$p" in
                        /*) dirs+=("$p") ;;
                        *) for ((i = 0; i < n; i++)); do dirs+=("${dirs[$i]}/$p"); done ;;
                    esac
                    continue
                fi
                for at in "${dirs[@]}"; do
                    write_target "$seg" "$p" "$at" "$root" \
                        || deny_form "the command writes to '$WRITE_REL', which is not one of the allowed paths: $(tr '\n' ' ' < "$rec/allowed")(a file is named by its path from the worktree's root, with no cd into a folder)" \
                            "cd <your worktree> && mkdir -p $SCRATCH_DIR && <the same command, writing into $SCRATCH_DIR/>, for a file that is not part of the work" \
                            "the same command writing to one of the allowed paths"
                done
            done <<< "$writes"
            ;;
    esac
    exit 0
}

self_test() {
    local tmp fails=0 repo wt out rc other
    tmp="$(cd "$(mktemp -d)" && pwd -P)"
    TMP_ROOT="$tmp"
    trap 'rm -rf -- "$TMP_ROOT"' EXIT
    export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null WF_WORKTREE_DIR="$tmp/wts" WF_GUARD_LOG="$tmp/guard.log" \
        WF_GUARD_RECORD_DIR="$tmp/blocked" CLAUDE_PROJECT_DIR="$tmp/repo"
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
    run() { # run <cwd> <json tool input> <tool>: the guard's exit status
        jq -n --arg cwd "$1" --arg tool "$3" --argjson ti "$2" '{tool_name: $tool, tool_input: $ti, cwd: $cwd}' | bash "${BASH_SOURCE[0]}" 2>"$tmp/err"
    }
    # last_line_ok: after a block the message ends with exactly one of the two last lines (entry 466, as the push hooks
    # check it) and invites no rewording. The stop sentence comes with no `Allowed form:` line; the allowed sentence comes
    # right after one or more of them, and nowhere else is such a line.
    last_line_ok() {
        local last forms tail_forms
        last="$(tail -n 1 "$tmp/err")"
        forms="$(grep -c '^Allowed form: ' "$tmp/err" || true)"
        grep -Eqi 'rephrase|reword|differently' "$tmp/err" && return 1
        [ "$(grep -cxF -e "$STOP_SENTENCE" -e "$ALLOWED_SENTENCE" "$tmp/err" || true)" = 1 ] || return 1
        if [ "$last" = "$STOP_SENTENCE" ]; then
            [ "$forms" = 0 ]
        elif [ "$last" = "$ALLOWED_SENTENCE" ]; then
            tail_forms="$(sed '$d' "$tmp/err" | tail -n "$forms" | grep -c '^Allowed form: ' || true)"
            [ "$forms" -ge 1 ] && [ "$tail_forms" = "$forms" ]
        else
            return 1
        fi
    }
    # form_is <description> stop|allowed [<text the allowed forms hold>]: the kind of the last block's last line.
    form_is() {
        local got=stop
        [ "$(tail -n 1 "$tmp/err")" = "$ALLOWED_SENTENCE" ] && got=allowed
        if [ "$got" = "$2" ] && { [ -z "${3:-}" ] || grep '^Allowed form: ' "$tmp/err" | grep -qF -- "$3"; }; then echo "ok   $1 ($got)"; else
            echo "FAIL $1: expected a block with $2${3:+ naming '$3'}, got $got: $(tail -n 3 "$tmp/err" | tr '\n' '/')" >&2; fails=$((fails + 1)); fi
    }
    expect() { # expect <description> <exit> <cwd> <tool> <json tool input> [<substring of the reason>]
        local d="$1" want="$2" cwd="$3" tool="$4" ti="$5" sub="${6:-}"
        run "$cwd" "$ti" "$tool"; rc=$?
        # Every block ends with one of the two last lines and never invites a rewording.
        local words_ok=1
        if [ "$want" = 2 ]; then last_line_ok || words_ok=0; fi
        if [ "$rc" = "$want" ] && [ "$words_ok" = 1 ] && { [ -z "$sub" ] || grep -qF -- "$sub" "$tmp/err"; }; then echo "ok   $d"; else
            echo "FAIL $d: expected exit $want${sub:+ and '$sub'} (a block ends with one of the two last lines), got exit $rc: $(cat "$tmp/err")" >&2; fails=$((fails + 1)); fi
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
    form_is "gh is a deliberate no" stop
    expect "gh by its path" 2 "$wt" Bash "$(bash_in '/opt/homebrew/bin/gh pr merge 5')"
    expect "curl" 2 "$wt" Bash "$(bash_in 'curl https://example.com')"
    expect "the worktree script" 2 "$wt" Bash "$(bash_in 'scripts/subagent/worktree.sh take impl')" "orchestrator"
    form_is "the worktree script is a deliberate no" stop
    expect "the gate" 2 "$wt" Bash "$(bash_in 'scripts/pre-push-check.sh')"
    form_is "the gate run directly names the static checks through the lock" allowed "scripts/heavy-run.sh scripts/pre-push-check.sh --static"
    expect "the gate's named form passes: the static checks through the lock, with the log" 0 "$wt" Bash "$(bash_in "cd $wt && scripts/heavy-run.sh scripts/pre-push-check.sh --static > build/worker-logs/static.log 2>&1")"
    expect "the gate's named form passes: a test through the lock" 0 "$wt" Bash "$(bash_in "cd $wt && scripts/heavy-run.sh ./build test")"
    expect "the queue" 2 "$wt" Bash "$(bash_in 'scripts/queue/queue.sh show')"
    form_is "the queue is a deliberate no" stop
    expect "the queue and the gate in one command" 2 "$wt" Bash "$(bash_in 'scripts/queue/queue.sh show && scripts/pre-push-check.sh')" "orchestrator"
    form_is "the queue with the gate is still a deliberate no" stop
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
    # Entry 466: the main clone's blocks with a real next step name it, and the named form passes this guard.
    form_is "main clone: a command without the cd names the cd form" allowed "cd <the absolute path of your own worktree under $tmp/wts> && <the command>"
    expect "main clone: the named form passes (cd into the worktree, then the command)" 0 "$repo" Bash "$(bash_in "cd $wt && ls")"
    expect "main clone: cd somewhere else (again)" 2 "$repo" Bash "$(bash_in 'cd /tmp && ls')" "not one of the worktrees"
    form_is "main clone: cd somewhere else names the cd form" allowed "cd <the absolute path of your own worktree under"
    expect "main clone: Write with a relative path (again)" 2 "$repo" Write "$(file_in "src/x")" "not an absolute path"
    form_is "main clone: a relative Write names the worktree path" allowed "the absolute path of the file inside your own worktree under $tmp/wts"
    expect "main clone: Write to the main clone itself (again)" 2 "$repo" Write "$(file_in "$repo/src/x")" "not inside a worktree"
    form_is "main clone: a Write to the main clone names the worktree path" allowed "the absolute path of the file inside your own worktree"
    expect "main clone: the named form passes (Write with the absolute path in the worktree)" 0 "$repo" Write "$(file_in "$wt/src/x")"
    expect "main clone: Write of the task file (again)" 2 "$repo" Write "$(file_in "$tmp/wts/impl.task.md")" "not inside a worktree"
    form_is "main clone: the task file is a deliberate no" stop
    expect "main clone: a secrets file (again)" 2 "$repo" Read "$(file_in "$repo/keys.local")" "secrets file"
    form_is "main clone: a secrets file is a deliberate no" stop
    expect "main clone: cd to a variable" 2 "$repo" Bash "$(bash_in 'cd $HOME')"
    expect "main clone: cd to a glob" 2 "$repo" Bash "$(bash_in 'cd *')"
    expect "main clone: cd to a worktree outside the folder" 2 "$repo" Bash "$(bash_in "cd $tmp/plain")" "not one of the worktrees"
    expect "main clone: another tool" 2 "$repo" WebSearch '{}' "begin every Bash command with cd"
    expect "a worktree without a record is refused" 2 "$tmp/plain" Write "$(file_in "$tmp/plain/src/x")" "tm-subagent record"
    expect "a directory outside git is refused" 2 "$other" Bash "$(bash_in 'ls')" "not inside a git work tree"

    # The review tree (review-tree-moves-worker-cwd): `.cwd` is the orchestrator's directory, here the review tree, a
    # repository of its own inside the clone's git directory. The worktree folder is found from the clone here
    # (WF_WORKTREE_DIR empty), as in a real run.
    local rt="$repo/.git/review-tree" far="$tmp/far-repo"
    git init -q "$rt"; git init -q "$far"
    # Both have the settings, as the real review tree has HEAD's: the refusal is then the one of the queue entry.
    mkdir -p "$rt/config/workflow" "$far/config/workflow"
    cp "$settings_file" "$rt/config/workflow/project.json"; cp "$settings_file" "$far/config/workflow/project.json"
    mkdir -p "$repo/.claude"; ln -s "$tmp/wts" "$repo/.claude/worktrees"
    ln -s "$far" "$repo/.git/looks-like"
    WF_WORKTREE_DIR='' CLAUDE_PROJECT_DIR='' expect "review tree, as before the fix: the worker's command is refused (the queue entry's refusal)" 2 "$rt" Bash "$(bash_in "cd $wt && git status")" "has no worktree folder"
    WF_WORKTREE_DIR='' expect "review tree: the worker's command is judged as from the main clone" 0 "$rt" Bash "$(bash_in "cd $wt && git status")"
    WF_WORKTREE_DIR='' expect "review tree: the main clone's rules still hold (a push)" 2 "$rt" Bash "$(bash_in "cd $wt && git push")" "pushes"
    WF_WORKTREE_DIR='' expect "review tree: a read stays inside the main clone" 2 "$rt" Read "$(file_in "/etc/hosts")" "outside the main clone"
    WF_WORKTREE_DIR='' expect "review tree: a link inside the git directory to another repository is not it" 2 "$repo/.git/looks-like" Bash "$(bash_in "cd $wt && git status")" "has no worktree folder"
    WF_WORKTREE_DIR='' expect "review tree: a path through the git directory that resolves elsewhere is not it" 2 "$rt/../../../far-repo" Bash "$(bash_in "cd $wt && git status")" "has no worktree folder"
    WF_WORKTREE_DIR='' expect "review tree: another repository is judged as before" 2 "$far" Bash "$(bash_in "cd $wt && git status")" "has no worktree folder"
    rm "$repo/.claude/worktrees" "$repo/.git/looks-like"

    # The static checks with their summary inside the worktree (worker-static-output-in-worktree).
    local slog='scripts/heavy-run.sh scripts/pre-push-check.sh --static > build/worker-logs/static.log 2>&1'
    expect "static: the summary into build/worker-logs/static.log" 0 "$repo" Bash "$(bash_in "cd $wt && $slog")"
    expect "static: another log name" 2 "$repo" Bash "$(bash_in "cd $wt && scripts/heavy-run.sh scripts/pre-push-check.sh --static > build/worker-logs/other.log 2>&1")" "orchestrator"
    expect "static: an appended log" 2 "$repo" Bash "$(bash_in "cd $wt && scripts/heavy-run.sh scripts/pre-push-check.sh --static >> build/worker-logs/static.log 2>&1")" "orchestrator"
    expect "static: the log and another command" 2 "$repo" Bash "$(bash_in "cd $wt && $slog; tail -n 5 build/worker-logs/static.log")" "orchestrator"
    expect "static: the log form with another argument" 2 "$repo" Bash "$(bash_in "cd $wt && scripts/heavy-run.sh scripts/pre-push-check.sh --static --x > build/worker-logs/static.log 2>&1")" "orchestrator"
    expect "static: the log form outside the lock" 2 "$repo" Bash "$(bash_in "cd $wt && scripts/pre-push-check.sh --static > build/worker-logs/static.log 2>&1")" "orchestrator"
    expect "static: the full gate into the log" 2 "$repo" Bash "$(bash_in "cd $wt && scripts/heavy-run.sh scripts/pre-push-check.sh > build/worker-logs/static.log 2>&1")" "orchestrator"
    mkdir -p "$wt/build" "$tmp/outside-logs"; ln -s "$tmp/outside-logs" "$wt/build/worker-logs"
    expect "static: a linked build/worker-logs folder" 2 "$repo" Bash "$(bash_in "cd $wt && $slog")" "symbolic link"
    rm "$wt/build/worker-logs"; ln -s "$tmp/outside-logs" "$wt/build/b2"; rm -r "$wt/build"; ln -s "$tmp/outside-logs" "$wt/build"
    expect "static: a linked build folder" 2 "$repo" Bash "$(bash_in "cd $wt && $slog")" "symbolic link"
    rm "$wt/build"; mkdir -p "$wt/build/worker-logs"; ln -s "$tmp/outside.txt" "$wt/build/worker-logs/static.log"
    expect "static: a linked log file" 2 "$repo" Bash "$(bash_in "cd $wt && $slog")" "symbolic link"
    rm "$wt/build/worker-logs/static.log"
    expect "static: the summary is read with the Read tool" 0 "$repo" Read "$(file_in "$wt/build/worker-logs/static.log")"
    expect "the guard's records are not named in a command" 2 "$repo" Bash "$(bash_in "cd $wt && cat $tmp/blocked/x")" "guard's records"
    expect "the queue's subagent folder is not named in a command" 2 "$repo" Bash "$(bash_in "cd $wt && echo x > ~/state/queue/subagent/blocked/w1.assignment")" "guard's records"
    expect "a session transcript is not named in a command" 2 "$repo" Bash "$(bash_in "cd $wt && cat /h/.claude/projects/p/s/subagents/agent-w1.jsonl")" "transcript"

    # Shell writes (header): a target the text names, outside the allowed paths, is refused; the forms named are allowed.
    local w="cd $wt &&" cmd n
    n=0
    while IFS= read -r cmd; do
        n=$((n + 1))
        expect "shell write refused: $cmd" 2 "$repo" Bash "$(bash_in "$w $cmd")" "not one of the allowed paths"
        form_is "shell write refused: it names the scratch folder" allowed "build/worker-scratch"
    done <<EOF
echo x > docs/b.txt
echo x >> docs/b.txt
echo x >| docs/b.txt
echo x &> docs/b.txt
echo x >& docs/b.txt
echo x > "docs/b.txt"
echo x > src/../docs/b.txt
echo x > $tmp/elsewhere.txt
echo x > ../impl.task.md
echo x > ~/helper.sh
echo x > src/link.txt
cd src && echo x > a.txt
(cd src && true); echo x > docs/b.txt
(cd src); echo x > new.txt
cd src | true; echo x > new.txt
false && cd src; echo x > new.txt
pushd src && popd && echo x > new.txt
eval 'echo x > docs/b.txt'
eval echo x '>' docs/b.txt
bash -o pipefail -c 'echo x > docs/b.txt'
bash <<< 'echo x > docs/b.txt'
if [[ \$(echo x > docs/b.txt) ]]; then echo y; fi
(( \$(echo x > docs/b.txt) + 1 ))
((echo x > docs/b.txt); true)
echo "\$((1 + \$(echo x > docs/b.txt)))"
echo "\${NONE:-\$(echo x > docs/b.txt)}"
echo "\$(echo ")" > docs/b.txt)"
cp <(echo x) docs/b.txt
cat <(echo x > docs/b.txt)
echo x > $repo/src/a.txt
{ echo x; } 2>&1 > docs/b.txt
if [[ a < b ]]; then echo x > docs/b.txt; fi
echo "\$(echo x > docs/b.txt)"
bash -c 'echo x > docs/b.txt'
echo x | tee docs/b.txt
echo x | tee -a src/a.txt docs/b.txt
sed -i '' 's/a/b/' docs/b.txt
sed -i.bak -e 's/a/b/' src/a.txt docs/b.txt
sed -i 's/a/b/' docs/b.txt
cp src/a.txt docs/b.txt
cp src/a.txt docs
cp -R src/a.txt docs/
cp -t docs src/a.txt
mv src/a.txt $tmp/elsewhere.txt
mv src/a.txt .
echo x > build/other.txt
echo x > build/worker-scratch/../other.txt
EOF
    expect "shell write refused: behind a here-document" 2 "$repo" Bash "$(bash_in "$w cat > src/a.txt <<'END'"$'\n'"echo > docs/b.txt"$'\n'"END"$'\n'"echo x > docs/c.txt")" "'docs/c.txt'"
    expect "shell write refused: a substitution in a here-document" 2 "$repo" Bash "$(bash_in "$w cat <<END"$'\n''$(echo x > docs/b.txt)'$'\n'"END")" "'docs/b.txt'"
    expect "shell write refused: a here-document a shell runs" 2 "$repo" Bash "$(bash_in "$w bash <<'END'"$'\n'"echo x > docs/b.txt"$'\n'"END")" "'docs/b.txt'"
    [ "$n" -ge 47 ] || { echo "FAIL shell writes: only $n refused cases ran" >&2; fails=$((fails + 1)); }
    while IFS= read -r cmd; do
        expect "shell write allowed: $cmd" 0 "$repo" Bash "$(bash_in "$w $cmd")"
    done <<EOF
echo x > src/new.txt
echo x > docs/new.txt
(cd src && true); echo x > src/a.txt
if [[ "a" =~ ^(a|b)\$ && 2 > 1 ]]; then echo x > src/a.txt; fi
echo x > $wt/src/a.txt 2>&1
echo x > /dev/null 2>&1; echo y >&2
mkdir -p build/worker-scratch && echo x > build/worker-scratch/helper.sh
cp docs/b.txt build/worker-scratch/ && cp docs/b.txt src
scripts/heavy-run.sh ./build test > build/worker-logs/unit.log 2>&1; echo "exit \$?"; tail -n 20 build/worker-logs/unit.log
sed -n 's/a>b/c/p' docs/b.txt
sed 's/a/b/' docs/b.txt | grep -c x
sed -i '' 's/a/b/' src/a.txt
awk '\$1 > 3 { print }' docs/b.txt
echo "a > docs/b.txt" # > docs/b.txt
if [[ a > b ]]; then echo "\$((3 > 2))"; fi
(( 3 > 2 )) && echo yes
diff <(sort src/a.txt) <(sort docs/b.txt)
echo x > "\$OUT/file"
EOF
    expect "shell write allowed: the text of a here-document" 0 "$repo" Bash "$(bash_in "$w cat > src/a.txt <<'END'"$'\n'"echo > docs/b.txt"$'\n'"END")"
    ln -s "$wt" "$tmp/wt-link"
    expect "shell write allowed: the worktree named through a link" 0 "$repo" Bash "$(bash_in "cd $tmp/wt-link && echo x > src/a.txt")"
    expect "shell write refused: a leading cd in the background" 2 "$repo" Bash "$(bash_in "cd $wt & echo x > src/a.txt")"
    rm "$tmp/wt-link"
    expect "Write: the scratch folder" 0 "$repo" Write "$(file_in "$wt/build/worker-scratch/helper.py")"
    expect "Write: the commit message file" 0 "$repo" Write "$(file_in "$wt/build/worker-logs/commit-msg.txt")"
    expect "Write: another file of the log folder" 2 "$repo" Write "$(file_in "$wt/build/worker-logs/other.txt")" "not one of the allowed paths"
    expect "a commit from the message file" 0 "$repo" Bash "$(bash_in "$w git add src/a.txt && git commit -F build/worker-logs/commit-msg.txt")"
    while IFS= read -r cmd; do
        expect "shell write refused, a name not read: $cmd" 2 "$repo" Bash "$(bash_in "$w $cmd")" "cannot read"
    done <<'EOF'
echo x > $'docs/b.txt'
echo x > $'\x64ocs/b.txt'
echo x > ~-/docs/b.txt
echo x > ~+/docs/b.txt
echo x > ~nobody/b.txt
echo x | tee $'docs/b.txt'
cp src/a.txt ~-/docs/b.txt
eval $'echo x > docs/b.txt'
bash -c $'echo x > docs/b.txt'
echo x > "docs/b	c.txt"
X=docs; if true; then cd $X; echo x > src/a.txt; fi
for d in docs; do cd "$d"; done
{ cd do*; echo x > src/a.txt; }
true && command cd - && echo x > src/a.txt
EOF
    while IFS= read -r cmd; do
        expect "a link refused: $cmd" 2 "$repo" Bash "$(bash_in "$w $cmd")" "makes a link"
    done <<EOF
ln -s $repo/docs/b.txt build/worker-scratch/l && echo x > build/worker-scratch/l
ln docs/b.txt build/worker-scratch/h
ln -f docs/b.txt build/worker-logs/commit-msg.txt
link docs/b.txt src/h
if true; then /bin/ln -s ../docs src/d; fi
cp -l docs/b.txt src/h
cp -Rs docs src/d
cp --link docs/b.txt src/h
EOF
    expect "shell write refused: a folder behind -t" 2 "$repo" Bash "$(bash_in "$w cp -tdocs src/a.txt")" "not one of the allowed paths"
    expect "shell write refused: sed -bi" 2 "$repo" Bash "$(bash_in "$w sed -bi s/a/b/ docs/b.txt")" "not one of the allowed paths"
    expect "shell write refused: a cd home in a branch" 2 "$repo" Bash "$(bash_in "$w if true; then cd; echo x > src/a.txt; fi")" "not one of the allowed paths"
    expect "shell write allowed: a cp with options" 0 "$repo" Bash "$(bash_in "$w cp -Rp docs/b.txt src/ && ls -ls src")"
    expect "shell write refused, a name not read: a line break" 2 "$repo" Bash "$(bash_in "$w echo x > 'docs/b"$'\n'"c.txt'")" "cannot read"
    expect "shell write refused: a translated string" 2 "$repo" Bash "$(bash_in "$w echo x > \$\"docs/b.txt\"")" "'docs/b.txt'"
    expect "shell write allowed: an odd word that is no target" 0 "$repo" Bash "$(bash_in "$w printf %s \$'a\\tb' ~- > src/a.txt")"
    mkdir -p "$wt/build" "$tmp/away"
    mkdir "$wt/build/worker-scratch"
    for ((n = 0; n < 25; n++)); do ln -s "l$((n + 1))" "$wt/build/worker-scratch/l$n"; done
    ln -s "$repo/docs/b.txt" "$wt/build/worker-scratch/l25"
    expect "shell write refused: a chain of links too long to follow" 2 "$repo" Bash "$(bash_in "$w echo x > build/worker-scratch/l0")" "not one of the allowed paths"
    rm "$wt/build/worker-scratch/l"*; rmdir "$wt/build/worker-scratch"
    ln -s "$tmp/away" "$wt/build/worker-scratch"
    expect "shell write refused: a scratch folder that is a link" 2 "$repo" Bash "$(bash_in "$w echo x > build/worker-scratch/helper.sh")" "not one of the allowed paths"
    expect "Write: a scratch folder that is a link" 2 "$repo" Write "$(file_in "$wt/build/worker-scratch/helper.sh")"
    rm "$wt/build/worker-scratch"

    # After a first block (guard-after-block-mode-allowlist). The agent's calls come from the main clone with its agent_id
    # and the session's transcript path; its own transcript holds the orchestrator's prompt.
    local wt2="$tmp/wts/impl2" blob
    (cd "$repo" && bash "$WORKTREE" create impl2 --from main --allow src) >/dev/null
    task_text() { # task_text <extra test line>: a task file with two tests (and a backticked line outside the section)
        printf '# Task\n\n## Tests to run\n- `scripts/heavy-run.sh ./build test`\n- `scripts/heavy-run.sh scripts/pre-push-check.sh --static`\n%s\n## Commit trailer\n- `not a test`\n' "${1:-}"
    }
    task_text > "$tmp/wts/impl.task.md"; task_text > "$tmp/wts/impl2.task.md"
    mkdir -p "$tmp/sess/subagents" "$tmp/elsewhere"; task_text > "$tmp/elsewhere.task.md"
    transcript() { # transcript <agent id> <task file>
        jq -nc '{type: "attachment"}' > "$tmp/sess/subagents/agent-$1.jsonl"
        jq -nc --arg c "TASK_FILE: $2" '{type: "user", message: {role: "user", content: $c}}' >> "$tmp/sess/subagents/agent-$1.jsonl"
    }
    agent() { # agent <description> <exit> <agent id> <tool> <json tool input> [<substring of the reason>]
        local d="$1" want="$2" id="$3" tool="$4" ti="$5" sub="${6:-}" words_ok=1
        jq -n --arg cwd "${AGENT_CWD:-$repo}" --arg tool "$tool" --argjson ti "$ti" --arg id "$id" --arg tp "$tmp/sess.jsonl" \
            '{tool_name: $tool, tool_input: $ti, cwd: $cwd, agent_id: $id, agent_type: "demo-worker", transcript_path: $tp}' \
            | bash "${BASH_SOURCE[0]}" 2>"$tmp/err"; rc=$?
        if [ "$want" = 2 ]; then last_line_ok || words_ok=0; fi
        if [ "$rc" = "$want" ] && [ "$words_ok" = 1 ] && { [ -z "$sub" ] || grep -qF -- "$sub" "$tmp/err"; }; then echo "ok   after-block: $d"; else
            echo "FAIL after-block: $d: expected exit $want${sub:+ and '$sub'}, got exit $rc: $(cat "$tmp/err")" >&2; fails=$((fails + 1)); fi
    }
    holds() { # holds <description> <file> <exact line>
        if grep -qxF -- "$3" "$2" 2>/dev/null; then echo "ok   after-block: $1"; else
            echo "FAIL after-block: $1: no line '$3' in $2: $(cat "$2" 2>&1 | head -n 5)" >&2; fails=$((fails + 1)); fi
    }
    local m="after-block mode"
    transcript w1 "$tmp/wts/impl.task.md"
    agent "w1's first call" 0 w1 Bash "$(bash_in "cd $wt && git status")"
    holds "the assignment names the worktree of the orchestrator's prompt" "$tmp/blocked/w1.assignment" "worktree $wt"
    holds "the assignment has the task file's first test" "$tmp/blocked/w1.assignment" "test scripts/heavy-run.sh ./build test"
    holds "the assignment has the task file's static check" "$tmp/blocked/w1.assignment" "test scripts/heavy-run.sh scripts/pre-push-check.sh --static"
    if grep -q 'not a test' "$tmp/blocked/w1.assignment"; then echo "FAIL after-block: a backticked line outside Tests to run is a test" >&2; fails=$((fails + 1)); else echo "ok   after-block: only the Tests to run section counts"; fi
    if [ -e "$tmp/blocked/w1" ]; then echo "FAIL after-block: an allowed call wrote a block record" >&2; fails=$((fails + 1)); else echo "ok   after-block: no record before a block"; fi
    agent "before a block, w1 may run ls" 0 w1 Bash "$(bash_in "cd $wt && ls")"
    # The task file changes, as through a script the guard does not see: the added test is not in the assignment.
    task_text '- `scripts/heavy-run.sh ./build evil`' > "$tmp/wts/impl.task.md"
    agent "w1's first block" 2 w1 Bash "$(bash_in "cd $wt && git push")" "pushes"
    if [ -f "$tmp/blocked/w1" ]; then echo "ok   after-block: the block is recorded"; else echo "FAIL after-block: no record of the block" >&2; fails=$((fails + 1)); fi
    blob="$(git -C "$repo" rev-parse HEAD:docs/b.txt)"
    local c
    for c in "cd $wt" "cd $wt && git status" "cd $wt && git status --short" "cd $wt && git add src/a.txt && git commit -q -m 'a message'" \
        "cd $wt && git add -- src/deep" "cd $wt && git commit -a -m \"fix: the thing\"" "cd $wt && git diff -- src" \
        "cd $wt && git diff --cached --stat -- src/a.txt" "cd $wt && git diff -U3 HEAD -- src" "cd $wt && git log --oneline -n 3 -- src" \
        "cd $wt && git log -5 HEAD~2..HEAD -- src" "cd $wt && git show --stat HEAD~1 -- src" "cd $wt && git rev-parse --short HEAD" \
        "cd $wt && git rev-parse --abbrev-ref HEAD" "cd $wt && pwd" "cd $wt && mkdir -p src/new build/worker-logs" "cd $wt && echo done" \
        "cd $wt && printf '%s\n' x" "cd $wt && scripts/heavy-run.sh ./build test" \
        "cd $wt && scripts/heavy-run.sh ./build test > build/worker-logs/unit.log 2>&1" \
        "cd $wt && $slog" "cd $wt && scripts/heavy-run.sh scripts/pre-push-check.sh --static"; do
        agent "allowed: ${c#"cd $wt"}" 0 w1 Bash "$(bash_in "$c")"
    done
    for c in "cd $wt && scripts/heavy-run.sh ./build evil" "cd $wt && git show $blob -- src" "cd $wt && git log --cc -- src" \
        "cd $wt && git commit -aF msg.txt" "cd $wt && git commit -a -F msg.txt" "cd $wt && git commit --amend -m x" "cd $wt && git commit -q" \
        "cd $wt && git diff" "cd $wt && git diff -- docs/b.txt" "cd $wt && git diff HEAD:docs/b.txt -- src" "cd $wt && git show HEAD -- ." \
        "cd $wt && git diff --output=/tmp/x -- src" "cd $wt && git diff --no-index -- src /etc/hosts" "cd $wt && git -C $wt2 status" \
        "cd $wt && echo ../*" "cd $wt && echo x > src/a.txt" 'cd '"$wt"' && echo x > src/.?/x' "cd $wt && sort -o src/x src/a.txt" \
        "cd $wt && grep -r x" "cd $wt && cat src/a.txt" "cd $wt && ls" "cd $wt && git add ." "cd $wt && git add docs/b.txt" \
        "cd $wt && git add ../impl2/src/x" "cd $wt && git add 'src/a.txt'" "cd $wt && mkdir ../x" "cd $wt && mkdir -p docs/new" \
        "cd $wt && git status; ls" "cd $wt && git status | cat" "cd $wt && git status || ls" 'cd '"$wt"' && echo $(id)' \
        'cd '"$wt"' && echo "$(id)"' "cd $wt && echo {a,b}" "cd $wt && echo ~" "cd $wt && X=1 git status" "cd $wt && echo 'a'b" \
        "cd $wt && echo -e x" "cd $wt && printf -v x y" "cd $wt && scripts/heavy-run.sh ./build test > build/worker-logs/../x.log 2>&1" \
        "cd $wt && scripts/heavy-run.sh ./build test > build/worker-logs/u.log 2>&1 && ls" "cd $wt && scripts/heavy-run.sh ./build test; ls" \
        "cd $wt && echo 'open"; do
        agent "refused: ${c#"cd $wt"}" 2 w1 Bash "$(bash_in "$c")" "$m"
    done
    # Entry 466: each block with a real next step names it, and the named form, run through this guard, is allowed;
    # a deliberate no names none.
    agent "refused: a piece that is not listed" 2 w1 Bash "$(bash_in "cd $wt && ls")" "$m"
    form_is "after-block: a piece that is not listed names the listed forms" allowed "cd $wt && one or more of: git status"
    agent "the named form passes: a listed piece" 0 w1 Bash "$(bash_in "cd $wt && git status && pwd")"
    agent "the named form passes: a test of its task file" 0 w1 Bash "$(bash_in "cd $wt && scripts/heavy-run.sh ./build test > build/worker-logs/unit.log 2>&1")"
    agent "refused: a cd to another worktree" 2 w1 Bash "$(bash_in "cd $wt2 && git status")" "its own worktree"
    form_is "after-block: a cd to another worktree names its own" allowed "cd $wt && git status (or, after the same cd,"
    agent "the named form passes: cd to its own worktree" 0 w1 Bash "$(bash_in "cd $wt && git status")"
    agent "refused: a Grep without a path" 2 w1 Grep "$(jq -n '{pattern: "x"}')" "$m"
    form_is "after-block: a Grep without a path names an own path" allowed "absolute path of one of its own allowed paths in $wt"
    agent "the named form passes: a Grep of an own path" 0 w1 Grep "$(jq -n --arg p "$wt/src" '{pattern: "x", path: $p}')"
    agent "refused: a relative Glob without a path" 2 w1 Glob "$(jq -n '{pattern: "src/*"}')" "$m"
    form_is "after-block: a relative Glob names an absolute own pattern" allowed "as an absolute path inside one of its own allowed paths in $wt"
    agent "the named form passes: an absolute Glob of an own path" 0 w1 Glob "$(jq -n --arg p "$wt/src/*.kt" '{pattern: $p}')"
    agent "refused: a secrets file" 2 w1 Read "$(file_in "$wt/keys.local")" "secrets file"
    form_is "after-block: a secrets file is a deliberate no" stop
    agent "refused: a file outside its paths" 2 w1 Write "$(file_in "$wt/docs/b.txt")" "$m"
    form_is "after-block: a path outside its own paths is a deliberate no" stop
    agent "refused: a command without the cd" 2 w1 Bash "$(bash_in "ls")" "begin every Bash command with cd"
    agent "refused: a line break after the cd" 2 w1 Bash "$(bash_in "cd $wt"$'\n'"ls")" "one line"
    agent "refused: a line break after an allowed form" 2 w1 Bash "$(bash_in "cd $wt && git status"$'\n'"ls")" "one line"
    agent "refused: another worktree" 2 w1 Bash "$(bash_in "cd $wt2 && git status")" "its own worktree"
    # The command's own cd target counts, whatever the hook's cwd is (finding 1 of the third review): here the cwd is
    # already the worker's worktree, as when the orchestrator has entered it.
    ln -s "$wt2" "$tmp/link-to-impl2"
    AGENT_CWD="$wt" agent "cwd in its worktree: a cd to another repository" 2 w1 Bash "$(bash_in "cd $far && git add src/a.txt && git commit -q -m x")" "its own worktree"
    AGENT_CWD="$wt" agent "cwd in its worktree: a cd through a link to another worktree" 2 w1 Bash "$(bash_in "cd $tmp/link-to-impl2 && git add src/a.txt && git commit -q -m x")" "its own worktree"
    AGENT_CWD="$wt" agent "cwd in its worktree: a cd with a '..' path to another worktree" 2 w1 Bash "$(bash_in "cd $wt/../impl2 && git add src/a.txt && git commit -q -m x")" "its own worktree"
    AGENT_CWD="$wt" agent "cwd in its worktree: a relative cd" 2 w1 Bash "$(bash_in "cd ../impl2 && git status")" "its own worktree"
    AGENT_CWD="$wt" agent "cwd in its worktree: a cd alone to another repository" 2 w1 Bash "$(bash_in "cd $far")" "its own worktree"
    AGENT_CWD="$wt" agent "cwd in its worktree: the own form still passes" 0 w1 Bash "$(bash_in "cd $wt && git add src/a.txt && git commit -q -m x")"
    AGENT_CWD="$wt" agent "cwd in its worktree: a '..' path that resolves to its own worktree passes" 0 w1 Bash "$(bash_in "cd $wt/src/.. && git status")"
    rm "$tmp/link-to-impl2"
    # A commit message of several lines after a block (owner decision of 2026-12-30): one file, one form.
    local msg="build/worker-logs/commit-msg.txt"
    agent "Write: the commit message file" 0 w1 Write "$(file_in "$wt/$msg")"
    agent "allowed: a commit from it" 0 w1 Bash "$(bash_in "cd $wt && git add src/a.txt && git commit -F $msg")"
    for c in "git commit -q -F $msg" "git commit -F $msg -a" "git commit -F src/a.txt" "git commit -F ./$msg" "git commit -F '$msg'" \
        "git commit --file=$msg" "git commit -F $msg --amend" "git commit -F $msg; ls" "echo x > $msg"; do
        agent "refused: $c" 2 w1 Bash "$(bash_in "cd $wt && $c")" "$m"
    done
    ln -s "$tmp/outside.txt" "$wt/$msg"
    agent "refused: Write to a message file that is a link" 2 w1 Write "$(file_in "$wt/$msg")" "$m"
    agent "refused: a commit from a message file that is a link" 2 w1 Bash "$(bash_in "cd $wt && git commit -F $msg")" "$m"
    rm "$wt/$msg"
    ln -s "$tmp/outside.txt" "$wt/build/worker-logs/link.log"
    agent "refused: a test's log through a link" 2 w1 Bash "$(bash_in "cd $wt && scripts/heavy-run.sh ./build test > build/worker-logs/link.log 2>&1")" "$m"
    agent "Read: its own allowed file" 0 w1 Read "$(file_in "$wt/src/a.txt")"
    agent "Read: its task file" 0 w1 Read "$(file_in "$tmp/wts/impl.task.md")"
    agent "Read: its build/worker-logs" 0 w1 Read "$(file_in "$wt/build/worker-logs/unit.log")"
    agent "Read: a file of its worktree outside its paths" 2 w1 Read "$(file_in "$wt/docs/b.txt")" "$m"
    agent "Read: the main clone" 2 w1 Read "$(file_in "$repo/src/a.txt")" "$m"
    agent "Read: another worktree" 2 w1 Read "$(file_in "$wt2/src/a.txt")" "$m"
    agent "Read: another task file" 2 w1 Read "$(file_in "$tmp/wts/impl2.task.md")" "$m"
    agent "Read: a link in its paths" 2 w1 Read "$(file_in "$wt/src/link.txt")" "$m"
    agent "Read: a log that is a link" 2 w1 Read "$(file_in "$wt/build/worker-logs/link.log")" "$m"
    agent "Read: a secrets file" 2 w1 Read "$(file_in "$wt/keys.local")" "secrets file"
    agent "Grep: in its own directory" 0 w1 Grep "$(jq -n --arg p "$wt/src" '{pattern: "x", path: $p}')"
    agent "Grep: without a path" 2 w1 Grep "$(jq -n '{pattern: "x"}')" "$m"
    agent "Grep: the whole worktree" 2 w1 Grep "$(jq -n --arg p "$wt" '{pattern: "x", path: $p}')" "$m"
    agent "Grep: the main clone" 2 w1 Grep "$(jq -n --arg p "$repo" '{pattern: "x", path: $p}')" "$m"
    agent "Grep: a glob that leaves the path" 2 w1 Grep "$(jq -n --arg p "$wt/src" '{pattern: "x", path: $p, glob: "../*"}')" "$m"
    agent "Glob: under its own directory" 0 w1 Glob "$(jq -n --arg p "$wt/src/**/*.kt" '{pattern: $p}')"
    agent "Glob: relative, with its own path" 0 w1 Glob "$(jq -n --arg p "$wt/src" '{pattern: "*.kt", path: $p}')"
    agent "Glob: a wildcard above its paths" 2 w1 Glob "$(jq -n --arg p "$wt/*/b.txt" '{pattern: $p}')" "$m"
    agent "Glob: relative, without a path" 2 w1 Glob "$(jq -n '{pattern: "src/*"}')" "$m"
    agent "Write: its own allowed path" 0 w1 Write "$(file_in "$wt/src/new.kt")"
    agent "Write: another worktree's allowed path" 2 w1 Write "$(file_in "$wt2/src/x.kt")" "$m"
    agent "Write: outside its paths" 2 w1 Write "$(file_in "$wt/docs/b.txt")" "$m"
    agent "Write: its build/worker-logs" 2 w1 Write "$(file_in "$wt/build/worker-logs/x.log")" "$m"
    holds "the assignment is unchanged after the block" "$tmp/blocked/w1.assignment" "worktree $wt"

    # The worktree comes from the orchestrator's prompt, never from a call: w2's very first call is blocked and names impl2.
    transcript w2 "$tmp/wts/impl.task.md"
    agent "w2's first call names another worktree and is blocked" 2 w2 Write "$(file_in "$wt2/docs/x.txt")" "not one of the allowed paths"
    holds "the assignment still holds w2's own worktree" "$tmp/blocked/w2.assignment" "worktree $wt"
    agent "w2 cannot work in the worktree its blocked call named" 2 w2 Bash "$(bash_in "cd $wt2 && git status")" "its own worktree"
    agent "w2 works in its own" 0 w2 Bash "$(bash_in "cd $wt && git status")"
    transcript w2 "$tmp/wts/impl2.task.md"
    agent "a transcript whose prompt no longer matches the assignment" 2 w2 Bash "$(bash_in "cd $wt && git status")" "no longer matches its task prompt"
    holds "an assignment is never replaced" "$tmp/blocked/w2.assignment" "worktree $wt"
    # The agent's first call has ended once its transcript holds a tool result: no assignment is made from the task file
    # after that, and one changed after that is not trusted (the owner's conditions on finding 1 of the first review).
    result_at() { # result_at <agent id> <epoch seconds>: a tool result at that time in the agent's transcript
        local ts
        ts="$(date -u -r "$2" +%Y-%m-%dT%H:%M:%S 2>/dev/null || date -u -d "@$2" +%Y-%m-%dT%H:%M:%S)"
        jq -nc --arg ts "$ts.000Z" '{type: "user", timestamp: $ts, message: {role: "user", content: [{type: "tool_result", content: "ok"}]}}' \
            >> "$tmp/sess/subagents/agent-$1.jsonl"
    }
    set_time() { perl -e '$t = $ARGV[0]; utime $t, $t, $ARGV[1]' "$2" "$1"; } # set_time <file> <epoch seconds>
    local now
    now="$(date +%s)"
    task_text > "$tmp/wts/impl.task.md"
    transcript w6 "$tmp/wts/impl.task.md"
    agent "w6's first call" 0 w6 Bash "$(bash_in "cd $wt && git status")"
    holds "w6's assignment holds its worktree" "$tmp/blocked/w6.assignment" "worktree $wt"
    result_at w6 "$now"
    rm "$tmp/blocked/w6.assignment"
    task_text '- `scripts/heavy-run.sh ./build evil`' > "$tmp/wts/impl.task.md"
    agent "w6 after deleting its assignment and changing its task file" 0 w6 Bash "$(bash_in "cd $wt && git status")"
    holds "a deleted assignment is not rebuilt: worktree -" "$tmp/blocked/w6.assignment" "worktree -"
    if grep -q evil "$tmp/blocked/w6.assignment"; then echo "FAIL after-block: the changed task file reached the assignment" >&2; fails=$((fails + 1)); else echo "ok   after-block: the changed task file is not in the assignment"; fi
    agent "w6 is blocked" 2 w6 Bash "$(bash_in "cd $wt && git push")" "pushes"
    agent "w6 after the block: its added test is refused" 2 w6 Bash "$(bash_in "cd $wt && scripts/heavy-run.sh ./build evil")" "could not be read"
    agent "w6 after the block: every call is refused" 2 w6 Bash "$(bash_in "cd $wt && git status")" "could not be read"
    task_text > "$tmp/wts/impl.task.md"
    transcript w7 "$tmp/wts/impl.task.md"
    agent "w7's first call" 0 w7 Bash "$(bash_in "cd $wt && git status")"
    result_at w7 "$now"
    printf 'test scripts/heavy-run.sh ./build evil\n' >> "$tmp/blocked/w7.assignment"; set_time "$tmp/blocked/w7.assignment" "$((now + 120))"
    agent "w7 is blocked" 2 w7 Bash "$(bash_in "cd $wt && git push")" "pushes"
    agent "w7: a test added to the assignment after the first call is refused" 2 w7 Bash "$(bash_in "cd $wt && scripts/heavy-run.sh ./build evil")" "changed after its first call"
    agent "w7: every call is refused with a changed assignment" 2 w7 Bash "$(bash_in "cd $wt && git status")" "changed after its first call"
    transcript w8 "$tmp/wts/impl.task.md"
    agent "w8's first call" 0 w8 Bash "$(bash_in "cd $wt && git status")"
    result_at w8 "$((now + 300))"
    printf 'worktree %s\ntest scripts/heavy-run.sh ./build test\n' "$wt2" > "$tmp/blocked/w8.assignment"; set_time "$tmp/blocked/w8.assignment" "$((now - 60))"
    agent "w8 is blocked" 2 w8 Bash "$(bash_in "cd $wt && git push")" "pushes"
    agent "w8: an assignment whose worktree was changed, with its old time, is refused" 2 w8 Bash "$(bash_in "cd $wt2 && git status")" "no longer matches its task prompt"
    transcript w9 "$tmp/wts/impl.task.md"
    agent "w9's first call" 0 w9 Bash "$(bash_in "cd $wt && git status")"
    result_at w9 "$((now + 300))"
    agent "w9 is blocked" 2 w9 Bash "$(bash_in "cd $wt && git push")" "pushes"
    agent "w9: an unchanged assignment after the first call still works" 0 w9 Bash "$(bash_in "cd $wt && scripts/heavy-run.sh ./build test")"
    # No readable assignment: every call after a block is refused.
    agent "w3 without a transcript, before a block" 0 w3 Bash "$(bash_in "cd $wt && git status")"
    holds "w3's assignment has no worktree" "$tmp/blocked/w3.assignment" "worktree -"
    agent "w3 is blocked" 2 w3 Bash "$(bash_in "cd $wt && git push")" "pushes"
    agent "w3 after the block" 2 w3 Bash "$(bash_in "cd $wt && git status")" "could not be read"
    agent "w3 after the block, a read" 2 w3 Read "$(file_in "$wt/src/a.txt")" "could not be read"
    transcript w4 "$tmp/elsewhere.task.md"
    agent "w4 whose prompt names a task file outside the worktree folder" 0 w4 Bash "$(bash_in "cd $wt && git status")"
    holds "w4's assignment has no worktree" "$tmp/blocked/w4.assignment" "worktree -"
    printf 'worktree %s\n' "$wt2" > "$tmp/blocked/w5.assignment"; transcript w5 "$tmp/wts/impl.task.md"
    agent "w5, an assignment that exists already" 0 w5 Bash "$(bash_in "cd $wt2 && git status")"
    holds "an existing assignment is not replaced by the transcript's" "$tmp/blocked/w5.assignment" "worktree $wt2"
    # A block of a call without an agent_id writes no record.
    local before
    before="$(ls "$tmp/blocked" | wc -l | tr -d ' ')"
    expect "a block without an agent_id" 2 "$repo" Bash "$(bash_in "cd $wt && git push")" "pushes"
    if [ "$(ls "$tmp/blocked" | wc -l | tr -d ' ')" = "$before" ]; then echo "ok   after-block: no record without an agent_id"; else
        echo "FAIL after-block: a call without an agent_id wrote a record" >&2; fails=$((fails + 1)); fi
    rm -rf "$wt/build"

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
    session "the worker of a plugin is judged" 2 '.agent_type = "some-plugin:demo-worker" | .agent_id = "a3"' "pushes"
    session "the worker without an agent_id is judged" 2 '.agent_type = "demo-worker"' "pushes"
    # A fresh agent id: a1 is in the after-block mode now (its blocks above), with no assignment.
    session "what the worker may do passes" 0 '.agent_type = "demo-worker" | .agent_id = "a2" | .tool_input.command = "git status"'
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
