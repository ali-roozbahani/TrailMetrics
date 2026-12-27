#!/usr/bin/env bash
# Claude Code hook with two jobs, told apart by `.hook_event_name` of the stdin JSON.
#
# PreToolUse (matcher "Bash"): blocks `git push` and `gh pr create` unless a local review of the
# commit that would be pushed is recorded and allows it (scripts/local-review-gate.sh check). The
# pushed ref is resolved to a SHA: no refspec = HEAD, `src:dst` and `src` = src, so
# `git push origin other:branch` needs the review of `other`. `--all`, `--mirror`, `--tags`, a
# ref that does not resolve and a `gh pr create --head owner:branch` block (nothing to resolve).
# A push that only deletes a remote ref pushes no commit and passes. A command that mentions
# `git push` or `gh pr create` where this script finds no such command (`env git push`,
# `bash -c "git push"`, `xargs git push`) is blocked: the pushed ref cannot be resolved there. A
# `cd <dir>` or `pushd <dir>` earlier in the same command moves the directory the refs are resolved
# in; one whose target cannot be read (variable, ~, -, none, a missing directory, or any cd in a
# group or `||` list, or a cd that is not the command word of its segment but stands where a command
# can start: after `{`, `then`, `builtin`, `command` and the like) blocks a later push or PR creation.
# A `cd` in argument position is a word (a branch named cd).
#
# The same push or PR creation is also checked against the local PR queue (owner decision of
# 2026-11-26): for each branch it writes (no refspec or `HEAD` = the checked-out branch, `src` = src,
# `src:dst` = dst, `refs/heads/` dropped; a deletion or a tag is none) or opens a PR from (`--head`, or
# the checked-out branch), `scripts/queue/queue.sh may-push <branch>` must allow it. A branch that is no
# queue entry (a task outside the queue, an epic branch) passes; an entry's branch passes only when
# `queue.sh next` says PUSH for it or the entry is `pushed` (a new commit for its open PR); every other
# state blocks. `scripts/queue/update-branch.sh` pushes nothing locally, so it is not affected.
#
# The hook also blocks the main session from calling `local-review-gate.sh record`
# or touching the review records through the shell: the records come from the reviewer itself.
#
# The project's settings (config/workflow/project.json, read with scripts/lib/project-config.sh) give the reviewer's name
# and the state folder; LOCAL_REVIEWS_DIR, when set, wins for the records. They are read only once a command has a push or
# a PR creation to check, or names the records (for the name in the message): every other command passes without them, so a
# broken settings file stops neither `ls` nor its own repair. Settings that cannot be read block the push and the PR.
#
# SubagentStop (matcher: the reviewer's name): acts on the agent `reviewer_agent` of the settings, also as
# `<plugin>:<reviewer_agent>`, and on no other name (is-agent.jq). With settings that cannot be read it records nothing and
# stores that reason. It records the reviewer's final report (the `message` of its
# last SubagentHandback call in `.agent_transcript_path`) with `local-review-gate.sh record`, keyed by the SHA the reviewer was
# started on (the `SHA:` line of its first message, read from `.agent_transcript_path`); the gate
# refuses a report whose REVIEWED_SHA differs. Only a reviewer that ran from the review tree
# (`<the clone's git dir>/review-tree`, which scripts/local-review-prepare.sh makes at that SHA with the
# base's instruction files) is recorded, in the clone that holds the tree. A reviewer of one part of a split review has a
# `PART: <k>/<n>` line in its first message too; its report is recorded for that part only, and the gate accepts the parts only
# together. A PART line in another form, or more than one, records nothing. The transcript is read line by line (a line that is
# not valid JSON is skipped) and polled every 0.25 s until the report appears or
# LOCAL_REVIEW_CAPTURE_WAIT_SECONDS (default 10) are over, because the hook can run before the
# handback line is flushed; a wait that ends with no report says the lines read, the type of the last
# parseable line and the time waited, and writes the input's keys and paths to
# <state_dir>/hook-debug (newest 10 kept). It never blocks the subagent (exit 0) and says on
# stderr what it did.
#
# After a reviewer run, `scripts/local-review-gate.sh check <sha>` shows whether its report was
# recorded (the capture reads the transcript format of Claude Code 2.1.310; if a later version
# changes it, nothing is recorded and every push is blocked, which is the safe failure: the hook
# prints why on stderr, and a SubagentStop that records nothing is the first thing to look at).
#
# Wire format: as block-git-push.sh (stdin JSON, command at `.tool_input.command`, session
# directory at `.cwd`; exit 0 = no decision, exit 2 = block with stderr as the reason). Fail
# closed: a PreToolUse input that mentions a push or a PR creation and cannot be read (no jq, no
# gate script) blocks. Without jq it blocks any input that mentions a push, a PR creation or the
# review records.
#
# Limits (accepted by the owner on 2026-12-09, queue 6): a guardrail against an accidental push, not a
# security boundary. It reads command text, so it does not see a push built by shell syntax it does not
# parse: an ANSI-C quoted or escaped command word (`$'git'`, `\git`), a command built from a variable or
# run through `eval`, a script the agent writes and runs; and it reads a command linearly, so a `cd` that
# may not run (`false && cd x; git push`) is applied anyway. A path into the records is matched when it
# names the folder with a slash (`local-reviews/`, `/local-reviews`) or the folder's full path; a command
# run from inside the state folder that names the bare folder (`rm -r local-reviews`) is not seen.
# `.claude/settings.json`, which wires this hook, is not guarded against edits (the owner's earlier
# decision: a guard would block the owner's own protected tasks). Why that is accepted: a push that
# dodges this hook still cannot carry a full gate pass without the local review, because
# scripts/pre-push-check.sh refuses to start unless the verdict recorded for HEAD is APPROVE or
# ESCALATE_TO_HUMAN, and block-git-push.sh needs that pass's marker. The agent can still run
# `local-review-gate.sh disposition` (it supplies text there; the gate checks form and count, not truth).
# The records are guarded against the shell tool and the Write/Edit/MultiEdit/NotebookEdit tools; a
# process the agent starts that writes there (a script it wrote and runs) is out of reach of a hook.
#
# BREAK-GLASS (human only): remove this hook's entries from .claude/settings.json. There is
# deliberately no environment-variable or flag bypass.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GATE="$SCRIPT_DIR/../local-review-gate.sh"
QUEUE="$SCRIPT_DIR/../queue/queue.sh"
# A segment that has the words git ... push or gh ... pr ... create in order, whatever sits between
# them (global options, option arguments): when its command is not git / gh itself it is a wrapper.
PUSH_OR_PR_RE='(^|[^[:alnum:]_-])(git[[:space:]]([^|]*[[:space:]])?push|gh[[:space:]]([^|]*[[:space:]])?pr[[:space:]]+create)([^[:alnum:]_-]|$)'
READER="$SCRIPT_DIR/../lib/project-config.sh"
REVIEWER="" STATE_DIR="" PROJECT="" SETTINGS_PROBLEM=""

# read_settings <dir>: the settings of the project <dir> is in: sets REVIEWER and STATE_DIR, and the records folder and the
# queue file for this process and the scripts it starts, so that a push reads the settings once. Returns 1 with
# SETTINGS_PROBLEM, which names the file, when they cannot be used.
read_settings() {
    # shellcheck source=/dev/null
    if { [ -f "$READER" ] && . "$READER" && project_config_load "$1" && REVIEWER="$(project_config_get reviewer_agent)" \
        && STATE_DIR="$(project_config_get state_dir)"; } 2>/dev/null; then
        export LOCAL_REVIEWS_DIR="${LOCAL_REVIEWS_DIR:-$STATE_DIR/local-reviews}"
        export QUEUE_FILE="${QUEUE_FILE:-$STATE_DIR/queue/queue.tsv}"
        return 0
    fi
    SETTINGS_PROBLEM="${PROJECT_CONFIG_REASON:-$READER cannot be read}"
    SETTINGS_PROBLEM="the project's settings (config/workflow/project.json) cannot be used: ${SETTINGS_PROBLEM#config/workflow/project.json: }"
    return 1
}

# git_in <dir> <args...>
git_in() { local d="$1"; shift; git -C "$d" "$@"; }

# split_segments <text>: simple commands, one per line.
# Redirections are dropped before the command is split, because the `&` of `2>&1` would split it and
# leave `2>` as a word of the push (read as a refspec). Only a redirection whose target is a plain word
# (`> out.txt`, `2>> "log"`, `&>/dev/null`, `2>&1`) is removed with its target. For a target that holds a
# command substitution or a backtick (`>$(git ...)`, `> "$(git ...)"`) only the operator is removed and
# the target stays in the text, so a push or PR creation inside it is still found as a command.
split_segments() {
    local plain='("[^"$`]*"|'"'"'[^'"'"'$`]*'"'"'|[^[:space:]&|;()$`<>"'"'"']+)'
    printf '%s\n' "$1" \
        | sed -E "s/[0-9]*>&[0-9-]*//g; s/(&>>?|[0-9]*>>?)[[:space:]]*$plain([[:space:]&|;)]|\$)/\\3/g; s/&>>?/ /g; s/[0-9]*>>?/ /g" \
        | tr '&|;()`' '\n\n\n\n\n\n'
}

# Print the SHAs a push or PR creation needs reviewed, one per line, or "BLOCK <reason>".
# resolve_commit <dir> <ref> [<allowed form>]: <allowed form> is the reason's allowed form when <ref> does not resolve; a
# push's by default, a PR creation names its own.
resolve_commit() {
    local sha form="${3:-git push -u origin <a local branch that exists>}"
    if sha="$(git_in "$1" rev-parse --verify --quiet "$2^{commit}" 2>/dev/null)"; then
        echo "$sha"
    else
        echo "BLOCK cannot resolve '$2' to a commit, so the review of what would be pushed cannot be checked. Run instead: $form"
    fi
}

# targets <dir> <command text>: print one line per needed review: a SHA, "BLOCK <reason>", or
# nothing when no push / PR creation is in the command.
targets() {
    local dir="$1" text="$2" segment i k sub word dir2 found=0 cur="$1" cdunknown=0 grouped=0 target
    local -a tokens
    # Backslash-newline continues a command: join the lines before splitting into segments.
    text="${text//\\$'\n'/ }"
    # A cd inside a group, a command substitution or an `||` list does not change the directory of
    # the following segments the way a linear reading says, so it counts as unreadable.
    case "$text" in *[\(\)\`]* | *"||"*) grouped=1 ;; esac
    # A segment that mentions a push or PR creation but whose command is not git / gh (env, bash -c,
    # xargs, sudo, echo "..."): the pushed ref is hidden from this parser, so it is blocked, whatever
    # plain pushes the rest of the command has.
    while IFS= read -r segment; do
        segment="${segment//[\"\']/}" # quotes do not change which command runs
        read -ra tokens <<<"$segment" || true
        i=0
        while [ "$i" -lt "${#tokens[@]}" ] && [[ "${tokens[$i]}" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; do i=$((i + 1)); done
        printf '%s\n' "$segment" | grep -qE "$PUSH_OR_PR_RE" || continue
        case "${tokens[$i]:-}" in
            git | */git | gh | */gh) ;;
            *)
                echo "BLOCK a push or PR creation inside a wrapper (env, bash -c, xargs, echo, a quoted string) hides the pushed ref from the local review check. Run instead: git push -u origin <branch> or gh pr create --base main --title '<PR title>' --body-file <file> as the command itself (a suffix such as 2>&1 | tail -5 is fine)"
                found=1
                ;;
        esac
    done < <(split_segments "$text")
    while IFS= read -r segment; do
        segment="${segment//[\"\']/}"
        read -ra tokens <<<"$segment" || true
        i=0
        while [ "$i" -lt "${#tokens[@]}" ] && [[ "${tokens[$i]}" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; do i=$((i + 1)); done
        [ "$i" -lt "${#tokens[@]}" ] || continue
        # A cd that is not the command word of its segment ({ cd x, then cd x, builtin cd x,
        # command cd x) cannot be followed: a later push or PR creation blocks.
        # A cd/pushd/popd word only where a command can start (after a keyword or a prefix such as builtin);
        # in argument position it is a plain word, such as a branch named cd (`git push origin cd`).
        for ((k = 0; k < ${#tokens[@]}; k++)); do
            [ "$k" -ne "$i" ] || continue
            case "${tokens[$k]}" in cd | pushd | popd) ;; *) continue ;; esac
            if [ "$k" -gt 0 ]; then
                case "${tokens[$((k - 1))]}" in
                    '{' | '(' | then | do | else | elif | if | while | until | '!' | builtin | command | exec | time | nohup | sudo) ;;
                    *) continue ;;
                esac
            fi
            cdunknown=1
        done
        dir2="$cur"
        case "${tokens[$i]##*/}" in
            cd | pushd)
                # The refs of the later segments are resolved in the directory this changes to.
                # A target that cannot be read from the text (variable, ~, -, none, a directory that
                # does not exist) makes a later push or PR creation in this command a block.
                i=$((i + 1))
                [ "${tokens[$i]:-}" != -- ] || i=$((i + 1))
                target="${tokens[$i]:-}"
                if [ "$grouped" = 1 ] || [ -z "$target" ] || [[ "$target" == -* ]] || [[ "$target" == *[\$~\`\*\?\[]* ]]; then
                    cdunknown=1
                    continue
                fi
                [ "${target#/}" != "$target" ] || target="$cur/$target"
                if [ -d "$target" ]; then
                    cur="$(cd "$target" && pwd)"
                else
                    cdunknown=1
                fi
                ;;
            popd) cdunknown=1 ;;
            git)
                i=$((i + 1))
                while [ "$i" -lt "${#tokens[@]}" ]; do
                    case "${tokens[$i]}" in
                        -C) dir2="${tokens[$((i + 1))]:-.}"; [ "${dir2#/}" != "$dir2" ] || dir2="$cur/$dir2"; i=$((i + 2)) ;;
                        -c) case "${tokens[$((i + 1))]:-}" in alias.*) echo "BLOCK git -c alias.* is not allowed"; found=1 ;; esac; i=$((i + 2)) ;;
                        --git-dir | --work-tree | --namespace | --config-env | --exec-path | --super-prefix)
                            echo "BLOCK git ${tokens[$i]} <path> changes the repository the push runs in, which this hook cannot follow. Run instead: cd <absolute path of the clone> && git push -u origin <branch>"
                            found=1; i=$((i + 2)) ;;
                        -*) i=$((i + 1)) ;;
                        *) break ;;
                    esac
                done
                [ "$i" -lt "${#tokens[@]}" ] || continue
                sub="${tokens[$i]}"
                i=$((i + 1))
                if [ "$sub" != push ]; then
                    # A configured alias that runs a push is a push.
                    if git_in "$dir2" config --get "alias.$sub" 2>/dev/null | grep -qE '(^|[^[:alnum:]_-])push([^[:alnum:]_-]|$)'; then
                        echo "BLOCK git alias '$sub' runs a push, which this hook cannot resolve to one reviewed commit. Run instead: git push -u origin <branch>"
                        found=1
                    fi
                    continue
                fi
                found=1
                if [ "$cdunknown" = 1 ]; then
                    echo "BLOCK a cd with a target this hook cannot read (a variable, ~, -, a missing directory, or a cd inside a group or || list) comes before this push. Run instead: cd <absolute path of the clone> && git push -u origin <branch>, or git -C <absolute path> push -u origin <branch>, or the push alone from the session directory"
                else
                    push_targets "$dir2" "${tokens[@]:$i}"
                fi
                ;;
            gh)
                i=$((i + 1))
                while [ "$i" -lt "${#tokens[@]}" ] && [[ "${tokens[$i]}" == -* ]]; do
                    case "${tokens[$i]}" in -R | --repo | --hostname) i=$((i + 2)) ;; *) i=$((i + 1)) ;; esac
                done
                if [ "${tokens[$i]:-}" = pr ] && [ "${tokens[$((i + 1))]:-}" = create ]; then
                    found=1
                    if [ "$cdunknown" = 1 ]; then
                        echo "BLOCK a cd with a target this hook cannot read (a variable, ~, -, a missing directory, or a cd inside a group or || list) comes before this PR creation. Run instead: cd <absolute path of the clone> && gh pr create --base main --title '<PR title>' --body-file <file>, or the command alone from the session directory"
                    else
                        pr_targets "$dir2" "${tokens[@]:$((i + 2))}"
                    fi
                elif [ "${tokens[$i]:-}" = api ]; then
                    # A PR created through the API: POST to .../pulls.
                    case " ${tokens[*]:$i} " in
                        *"/pulls "* | *"/pulls?"*)
                            case " ${tokens[*]:$i} " in
                                *" -X POST "* | *" --method POST "* | *" -f "* | *" -F "* | *" --field "* | *" --raw-field "* | *" --input "*)
                                    found=1; echo "BLOCK a pull request created through 'gh api' is not allowed. Run instead: gh pr create --base main --title '<PR title>' --body-file <file>"
                                    ;;
                            esac
                            ;;
                    esac
                fi
                ;;
        esac
    done < <(split_segments "$text")
}

push_targets() {
    local dir="$1" word remote_seen=0 delete=0 refs=0 src
    shift
    local -a args=("$@") positional=()
    local i=0
    while [ "$i" -lt "${#args[@]}" ]; do
        word="${args[$i]}"
        case "$word" in
            --all | --mirror | --tags | --branches) echo "BLOCK 'git push $word' pushes refs this hook cannot resolve to one reviewed commit. Run instead: git push -u origin <branch>"; return 0 ;;
            --delete | -d) delete=1 ;;
            -o | --push-option | --repo | --receive-pack | --exec) i=$((i + 1)) ;;
            -*) ;;
            *) positional+=("$word") ;;
        esac
        i=$((i + 1))
    done
    # positional[0] is the remote, the rest are refspecs.
    if [ "${#positional[@]}" -le 1 ]; then
        resolve_commit "$dir" HEAD
        [ "$delete" = 1 ] || dest_branch "$dir" HEAD
        return 0
    fi
    for word in "${positional[@]:1}"; do
        refs=1
        word="${word#+}"
        if [ "$delete" = 1 ]; then continue; fi
        if [[ "$word" == *:* ]]; then
            src="${word%%:*}"
            [ -n "$src" ] || continue # ":dst" deletes dst
            dest_branch "$dir" "${word#*:}"
        else
            src="$word"
            dest_branch "$dir" "$src"
        fi
        resolve_commit "$dir" "$src"
    done
    [ "$refs" = 1 ] || resolve_commit "$dir" HEAD
}

# dest_branch <dir> <ref>: "BRANCH <name>" for the branch a push writes or a PR is opened from, which
# the queue check reads (queue.sh may-push). HEAD is the checked-out branch (none when detached); a
# ref outside refs/heads/ (a tag) is no branch.
dest_branch() {
    local ref="$2"
    if [ "$ref" = HEAD ]; then
        ref="$(git_in "$1" symbolic-ref --short -q HEAD 2>/dev/null)" || return 0
    fi
    case "$ref" in
        refs/heads/*) ref="${ref#refs/heads/}" ;;
        refs/*) return 0 ;;
    esac
    [ -z "$ref" ] || echo "BRANCH $ref"
}

pr_targets() {
    local dir="$1" head="" i=0
    shift
    local -a args=("$@")
    while [ "$i" -lt "${#args[@]}" ]; do
        case "${args[$i]}" in
            --head | -H) head="${args[$((i + 1))]:-}"; i=$((i + 1)) ;;
            --head=*) head="${args[$i]#--head=}" ;;
            -H?*) head="${args[$i]#-H}" ;;
        esac
        i=$((i + 1))
    done
    if [ -z "$head" ]; then
        resolve_commit "$dir" HEAD
        dest_branch "$dir" HEAD
    elif [[ "$head" == *:* ]]; then
        echo "BLOCK gh pr create --head $head names a branch of another owner; the review of its commit cannot be checked"
    else
        resolve_commit "$dir" "$head" "gh pr create --base main --title '<PR title>' --body-file <file> --head <a local branch that exists>"
        dest_branch "$dir" "$head"
    fi
}

# Shell commands that would put a report in the records or call record themselves. The folder is `<state_dir>/local-reviews`
# in every project, so its name is enough and no setting is read: this holds when the settings are broken too.
# touches_records <text>: 0 when the text touches the records, with RECORDS_MATCH set to what it matched:
#   write  a `record` call, a path into the records (named by its folder or by its full path), or a use of the records'
#          variable: an expansion, an assignment, a declaration or export, or a read from the environment by name;
#   name   the variable's name alone, as a word (a search pattern, a file's text), with none of the above.
# Both block, as every mention of the name did before (queue entry push-hook-marker-and-block-message, owner choice A of
# 2026-12-20: what blocks is unchanged); only a `name` block has an allowed form.
touches_records() {
    RECORDS_MATCH=""
    if printf '%s\n' "$1" | grep -qE 'local-review-gate(\.sh)?[[:space:]]+record|local-reviews/|/local-reviews' \
        || { [ -n "${LOCAL_REVIEWS_DIR:-}" ] && case "$1" in *"$LOCAL_REVIEWS_DIR"*) true ;; *) false ;; esac; } \
        || printf '%s\n' "$1" | grep -qE '\$\{?[#!]?LOCAL_REVIEWS_DIR|LOCAL_REVIEWS_DIR[[:space:]]*\+?=|(export|declare|typeset|readonly|local|unset|env|printenv)([[:space:]]+-[^[:space:]]+)*[[:space:]]+LOCAL_REVIEWS_DIR|(environ|getenv|ENV|env)[^[:space:]]{0,8}LOCAL_REVIEWS_DIR'; then
        RECORDS_MATCH=write
        return 0
    fi
    if printf '%s\n' "$1" | grep -qF 'LOCAL_REVIEWS_DIR'; then
        RECORDS_MATCH=name
        return 0
    fi
    return 1
}

handle_pre_tool_use() {
    local input="$1" command cwd root target reason out rc=0 tool fpath
    tool="$(printf '%s' "$input" | jq -r '.tool_name // empty')"
    cwd="$(printf '%s' "$input" | jq -r '.cwd // empty')"
    case "$tool" in
        Write | Edit | MultiEdit | NotebookEdit)
            # The file tools must not write the records either.
            fpath="$(printf '%s' "$input" | jq -r '.tool_input.file_path // .tool_input.notebook_path // empty')"
            if touches_records "$fpath"; then
                echo "Blocked: the local review records are written by the reviewer's own report only (SubagentStop hook), not by file tools." >&2
                return 2
            fi
            return 0
            ;;
    esac
    command="$(printf '%s' "$input" | jq -r '.tool_input.command // empty')"
    if touches_records "$command"; then
        read_settings "${cwd:-$PWD}" || REVIEWER=reviewer # blocked either way: only the name in the message needs them
        echo "Blocked: the local review records are written by the reviewer's own report only (SubagentStop hook): no shell command calls 'local-review-gate.sh record' or touches the local-reviews directory; the $REVIEWER's report is what fills them. 'local-review-gate.sh disposition' and 'check' are allowed." >&2
        # disposition/check are the allowed uses of the script; they do not mention the directory.
        if [ "$RECORDS_MATCH" = name ]; then
            # The name alone, with no path into the records, no record call and no use of the variable: the command may
            # only edit or search a file whose text names it. The file tools are checked by the file's path, so an edit of
            # the records themselves stays blocked there.
            echo "This command names the records' variable and nothing else of the records." >&2
            ALLOWED_FORMS="when this command only edits or searches a file whose text names the records' variable (never a file of the records): the Edit tool for the edit, the Grep tool for the search; both are checked by the file's path."
        fi
        return 2
    fi
    # targets ends its output with END; a run that died before that (unbound variable, bash 3.2
    # quirk) is a block, not "no push in this command".
    out="$(targets "${cwd:-$PWD}" "$command"; echo END)" || out=""
    if [ "$(printf '%s\n' "$out" | tail -n1)" != END ]; then
        echo "Blocked: could not parse this command to check the local review (internal error in $(basename "${BASH_SOURCE[0]}"))." >&2
        return 2
    fi
    out="$(printf '%s\n' "$out" | sed '$d')"
    [ -n "$out" ] || return 0
    root="$(git -C "${cwd:-$PWD}" rev-parse --show-toplevel 2>/dev/null)" || {
        echo "Blocked: this command pushes or opens a PR but the session directory is not a git work tree, so the local review cannot be checked." >&2
        return 2
    }
    [ -x "$GATE" ] || { echo "Blocked: $GATE is missing or not executable, so the local review cannot be checked." >&2; return 2; }
    read_settings "$root" || { echo "Blocked: $SETTINGS_PROBLEM. The local review of this push or PR cannot be checked; repair that file first." >&2; return 2; }
    while IFS= read -r target; do
        [ -n "$target" ] || continue
        if [[ "$target" == BLOCK\ * ]]; then
            target="${target#BLOCK }"
            # A reason that names the plain form of the same push or PR creation (". Run instead: <form>") has that form as
            # its allowed form; a push inside a wrapper or a quoted string, or behind a cd this hook cannot read (a heredoc after
            # `cd ~/...`, a commit message that quotes such a form), may also be text that runs no push.
            if [[ "$target" == *". Run instead: "* ]]; then
                echo "Blocked: ${target%%. Run instead: *}." >&2
                ALLOWED_FORMS="${target#*. Run instead: }."
                if [[ "$target" == "a push or PR creation inside a wrapper"* || "$target" == "a cd with a target this hook cannot read"* ]]; then
                    ALLOWED_FORMS="$ALLOWED_FORMS
when this command only holds a push or a PR creation as text and runs none (a file's text, a search pattern): the Edit or Write tool for the file's text, the Grep tool for a search."
                fi
            else
                echo "Blocked: $target." >&2
            fi
            return 2
        fi
        if [[ "$target" == BRANCH\ * ]]; then
            # The queue's push rule (queue.sh may-push): the branch of a queue entry is pushed, and its PR
            # opened, only when `queue.sh next` says PUSH for it or the entry's PR is the open one.
            [ -f "$QUEUE" ] || { echo "Blocked: $QUEUE is missing, so the queue's push rule cannot be checked." >&2; return 2; }
            reason="$(bash "$QUEUE" may-push "${target#BRANCH }" 2>&1)" || {
                {
                    echo "Blocked by the queue: ${reason#REFUSE }."
                    echo "A PR of the queue is pushed only when 'scripts/queue/queue.sh next' prints PUSH for it, after the previous PR of the queue is merged (agent-loop, section 9)."
                } >&2
                ALLOWED_FORMS="this same command, unchanged, once 'scripts/queue/queue.sh next' prints PUSH for this branch; until then the entry is built locally."
                return 2
            }
            continue
        fi
        if ! reason="$(cd "$root" && "$GATE" check "$target" 2>&1 >/dev/null)"; then
            {
                echo "$reason"
                echo "No push and no PR until the local review of this exact commit allows it (pr-workflow, \"Push and PR\")."
            } >&2
            ALLOWED_FORMS="the local review of this exact commit (review the final commit, fix, review again, write the dispositions with scripts/local-review-gate.sh disposition); then this same command, unchanged."
            return 2
        fi
    done <<<"$out"
    return 0
}

# The transcript is read line by line: a line that is not valid JSON (a half-written last line) is
# skipped, so it cannot empty the result.
transcript_entries() { jq -R 'fromjson? // empty' "$1" 2>/dev/null || true; }

transcript_report() {
    transcript_entries "$1" | jq -rs '
        ([.[] | select(.type == "assistant") | .message.content[]? | select(.type == "tool_use" and .name == "SubagentHandback") | .input.message] | last)
        // ([.[] | select(.type == "assistant") | .message.content | if type == "array" then map(select(.type == "text") | .text) | join("") else . end | select(type == "string" and test("^(NO_)?VERDICT: "))] | last)
        // empty' 2>/dev/null || true
}

# The hook input (keys and paths, never the report text) for a capture that found no report, in
# <state_dir>/hook-debug (not the records directory); the newest 10 files are kept.
write_capture_debug() { # write_capture_debug <input> <transcript> <lines> <last type> <waited>
    local dir="$STATE_DIR/hook-debug" f
    f="$dir/subagent-stop-$(date +%Y%m%dT%H%M%S)-$$.json"
    {
        mkdir -p "$dir" \
            && printf '%s' "$1" | jq --arg lines "$3" --arg last "$4" --arg waited "$5" \
                '{keys: keys, paths: (to_entries | map(select(.key | test("path|cwd|dir"; "i"))) | from_entries), transcript_lines: ($lines | tonumber? // 0), last_parseable_type: $last, waited_seconds: ($waited | tonumber? // 0)}' > "$f" \
            && { ls -1t "$dir"/subagent-stop-*.json 2>/dev/null | tail -n +11 | while IFS= read -r old; do rm -f -- "$old"; done; }
    } 2>/dev/null || true
}

# not_recorded <sha|-> <reason>: says on stderr why a review is not recorded, and stores the reason with
# `local-review-gate.sh not-recorded`, because this hook ends on exit 0 and its stderr never reaches the session:
# `local-review-gate.sh check <sha>` and scripts/local-review-record-verdict.sh print it (entry 7 of the queue of
# 2026-12-07 was refused three times with no reason the session could read).
not_recorded() {
    echo "local review not recorded: $2" >&2
    (cd "${PROJECT:-.}" && "$GATE" not-recorded "$1" "$2") >/dev/null 2>&1 || echo "local review: the reason could not be stored" >&2
}

# project_of <dir>: the top directory of the clone <dir> belongs to, also for its review tree and any other place inside its
# git directory, where `git rev-parse --show-toplevel` gives another answer or none.
project_of() {
    local common
    [ -n "$1" ] && common="$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" \
        && common="$(cd "$common" 2>/dev/null && pwd -P)" || return 1
    case "$common" in
        */.git/review-tree/.git) dirname "${common%/review-tree/.git}" ;;
        */.git) dirname "$common" ;;
        *) git -C "$1" rev-parse --show-toplevel 2>/dev/null ;;
    esac
}

handle_subagent_stop() {
    local input="$1" agent msg transcript cwd root sha rc=0
    agent="$(printf '%s' "$input" | jq -r '.agent_type // empty')"
    [ -n "$agent" ] || return 0
    cwd="$(printf '%s' "$input" | jq -r '.cwd // empty')"
    # A reviewer that ran outside git is the reviewer of the project the hook runs in: its reason is stored there.
    PROJECT="$(project_of "${cwd:-$PWD}" || project_of "${CLAUDE_PROJECT_DIR:-}" || project_of "$PWD")" || PROJECT=""
    if ! read_settings "${PROJECT:-$PWD}"; then
        not_recorded - "$SETTINGS_PROBLEM. So it is not known whether the agent '$agent' is the reviewer"
        return 0
    fi
    printf '%s' "$input" | jq -e --arg name "$REVIEWER" -f "$SCRIPT_DIR/is-agent.jq" >/dev/null 2>&1 || rc=$?
    case "$rc" in
        0) ;;
        1) return 0 ;;
        *) not_recorded - "$SCRIPT_DIR/is-agent.jq could not compare the agent '$agent' with the reviewer's name"; return 0 ;;
    esac
    transcript="$(printf '%s' "$input" | jq -r '.agent_transcript_path // empty')"
    if [ ! -f "$transcript" ]; then
        not_recorded "${sha:--}" "the reviewer's transcript is missing"
        return 0
    fi
    # Verified on Claude Code 2.1.310 (2026-10-25): the SubagentStop input has no
    # `last_assistant_message` for a reviewer that hands its report back; the report is the `message`
    # input of its last SubagentHandback tool call in the transcript (JSONL). A final plain-text
    # message that starts like a report is used when that call is absent. The hook can run before
    # the handback line is flushed, so it polls the transcript until a report appears or the wait
    # (LOCAL_REVIEW_CAPTURE_WAIT_SECONDS, default 10; it only sets the wait) is over.
    local wait_s polls=0 max_polls waited lines last_type
    wait_s="${LOCAL_REVIEW_CAPTURE_WAIT_SECONDS:-10}"
    case "$wait_s" in ''|*[!0-9.]*|*.*.*) wait_s=10 ;; esac
    max_polls="$(awk -v w="$wait_s" 'BEGIN { printf "%d", w * 4 }')"
    msg="$(transcript_report "$transcript")"
    while [ -z "$msg" ] && [ "$polls" -lt "$max_polls" ]; do
        sleep 0.25
        polls=$((polls + 1))
        msg="$(transcript_report "$transcript")"
    done
    if [ -z "$msg" ]; then
        waited="$(awk -v n="$polls" 'BEGIN { printf "%.2f", n * 0.25 }')"
        lines="$(grep -c '' "$transcript" 2>/dev/null || true)"
        last_type="$(transcript_entries "$transcript" | jq -r '.type // "none"' 2>/dev/null | tail -n 1)"
        echo "local review: no report in the reviewer's transcript after waiting ${waited}s (lines read: ${lines:-0}, type of the last parseable line: ${last_type:-none})" >&2
        write_capture_debug "$input" "$transcript" "${lines:-0}" "${last_type:-none}" "$waited"
        msg="$(printf '%s' "$input" | jq -r '.last_assistant_message // empty')"
    fi
    if [ -z "$msg" ]; then
        not_recorded "${sha:--}" "no final report in the reviewer's transcript"
        return 0
    fi
    # The SHA the reviewer was started on: the `SHA: <full sha>` line of the first user message
    # of its transcript (the session's four inputs), before anything the reviewer read.
    local first part
    first="$(transcript_entries "$transcript" | jq -rs '[.[] | select(.type == "user")][0] | .message.content | if type == "array" then map(.text // "") | join("\n") else . end // empty' 2>/dev/null || true)"
    sha="$(grep -E -m1 '^SHA: ([0-9a-f]{40}|[0-9a-f]{64})$' <<<"$first" | sed 's/^SHA: //' || true)"
    if [ -z "$sha" ]; then
        not_recorded "${sha:--}" "no 'SHA: <full sha>' line in the reviewer's first message"
        return 0
    fi
    # The part of a split review, from the same message. Any other PART line would record a part's report as something else.
    part="$(grep -E '^[[:space:]]*PART:' <<<"$first" || true)"
    if [ -n "$part" ]; then
        if ! [[ "$part" =~ ^PART:\ ([1-9][0-9]*/[1-9][0-9]*)$ ]]; then
            not_recorded "$sha" "the reviewer's first message has no single line of the form 'PART: <k>/<n>'; use the prompt as scripts/local-review-prepare.sh --split printed it"
            return 0
        fi
        part="${BASH_REMATCH[1]}"
    fi
    # The reviewer reads the repository's files from the session's working directory, and judges the PR by the rule files
    # it finds there. So only a review run from the review tree is recorded: `<the clone's git dir>/review-tree`, the
    # repository scripts/local-review-prepare.sh makes at the reviewed commit with the base's instruction files
    # (.claude/, CLAUDE.md files, .github/CODEOWNERS), as CI's "Build review inputs" step gives them (owner decision of
    # 2026-12-07: a PR is not judged by rules it changes itself). In the first epic run a reviewer started in
    # .git/review-input approved, and its report was dropped with "not a git work tree" and no word on where to start it.
    local where="${cwd:-$PWD}" here common tree tree_head
    if ! common="$(git -C "$where" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" \
        || ! common="$(cd "$common" 2>/dev/null && pwd -P)"; then
        not_recorded "${sha:--}" "the reviewer ran in $where, which is not in a git repository; run scripts/local-review-prepare.sh, start the reviewer from the review tree it names and review again"
        return 0
    fi
    # The review tree is a repository of its own inside the clone's git directory, so from there the git directory is
    # the tree's (<clone>/.git/review-tree/.git): the clone's is two levels up.
    case "$common" in */.git/review-tree/.git) common="${common%/review-tree/.git}" ;; esac
    tree="$common/review-tree"
    if [ "$(basename "$common")" != .git ]; then
        not_recorded "${sha:--}" "the reviewer ran in $where, whose git directory $common is not a clone's .git; review from the main clone's review tree"
        return 0
    fi
    root="$(dirname "$common")"
    here="$(cd "$where" 2>/dev/null && pwd -P)" || here="$where"
    if [ "$here" != "$tree" ] || [ "$(git -C "$where" rev-parse --show-toplevel 2>/dev/null)" != "$tree" ]; then
        not_recorded "${sha:--}" "the reviewer ran in $where, not in the review tree, and read the rule files from there; run scripts/local-review-prepare.sh, start the reviewer from the review tree (cd $tree) and review again. The cd is a tool call of its own turn, before the Agent call: a cd sent in the same message as the Agent call does not move the reviewer"
        return 0
    fi
    tree_head="$(git -C "$tree" rev-parse HEAD 2>/dev/null || true)"
    if [ "$tree_head" != "$sha" ]; then
        not_recorded "${sha:--}" "the review tree is at ${tree_head:-no commit}, the reviewer was started on $sha; run scripts/local-review-prepare.sh again and review again"
        return 0
    fi
    local out
    if out="$(printf '%s\n' "$msg" | (cd "$root" && "$GATE" record "$sha" ${part:+"$part"}) 2>&1)"; then
        echo "$out" >&2
    else
        not_recorded "$sha" "the record step refused the report${part:+ of part $part}: $out"
    fi
    return 0
}

self_test() {
    local hook tmp fails=0 repo sha parent other rc name want
    hook="$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")"
    tmp="$(mktemp -d)"
    trap 'rm -rf -- "$tmp"' RETURN
    export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null HOME="$tmp" LOCAL_REVIEWS_DIR="$tmp/reviews"
    repo="$tmp/repo"
    git init -q -b main "$repo"
    git -C "$repo" config user.email t@example.com
    git -C "$repo" config user.name t
    # The settings of another project (reviewer demo-reviewer), so that a name left in the code is found.
    settings() { # settings <repo> [<sed edit>]
        mkdir -p "$1/config/workflow"
        sed -e 's#"/srv/demo-state"#"~/demo-state"#' -e "${2:-}" "$SCRIPT_DIR/../check-workflow-config-fixtures/project/project.json" > "$1/config/workflow/project.json"
    }
    settings "$repo"
    git -C "$repo" commit -q --allow-empty -m one
    parent="$(git -C "$repo" rev-parse HEAD)"
    git -C "$repo" switch -q -c other
    git -C "$repo" commit -q --allow-empty -m side
    git -C "$repo" switch -q main
    git -C "$repo" commit -q --allow-empty -m two
    sha="$(git -C "$repo" rev-parse HEAD)"
    other="$(git -C "$repo" rev-parse other)"
    git -C "$repo" config alias.sneak 'push origin HEAD'
    # A second checkout (stands for a linked worktree or another repo) with its own commit.
    local repo2 sha2
    repo2="$tmp/repo2"
    git init -q -b main "$repo2"
    git -C "$repo2" config user.email t@example.com
    git -C "$repo2" config user.name t
    settings "$repo2"
    git -C "$repo2" commit -q --allow-empty -m "other checkout"
    sha2="$(git -C "$repo2" rev-parse HEAD)"
    for r in "$repo" "$repo2"; do git -C "$r" update-ref refs/remotes/origin/main "$(git -C "$r" rev-list --max-parents=0 HEAD)"; done # the gate's record needs a readable origin/main

    review() { # review <sha> <verdict> [extra report lines...]
        local s="$1" v="$2"
        shift 2
        { printf 'VERDICT: %s\nREVIEWED_SHA: %s\nPROTECTED: none\n' "$v" "$s"; printf '%s\n' "$@"; } | (cd "$repo" && "$GATE" record "$s") >/dev/null 2>&1 || true
    }
    review_in() { # review_in <dir> <sha> (an APPROVE report recorded from that checkout)
        printf 'VERDICT: APPROVE\nREVIEWED_SHA: %s\nPROTECTED: none\nNo findings.\n' "$2" | (cd "$1" && "$GATE" record "$2") >/dev/null 2>&1 || true
    }
    # expect <name> <want exit> <command>
    expect() {
        name="$1"; want="$2"; rc=0
        jq -n --arg c "$3" --arg d "$repo" '{hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c},cwd:$d}' \
            | bash "$hook" >/dev/null 2>"$tmp/err" || rc=$?
        if [ "$rc" = "$want" ] && last_line_ok; then echo "ok   $name (exit $rc)"; else echo "FAIL $name: expected exit $want (a block ends with one of the two last lines), got $rc: $(head -c 300 "$tmp/err")" >&2; fails=$((fails + 1)); fi
    }
    # last_line_ok: after a block (rc 2) the message ends with exactly one of the two last lines and invites no rewording.
    # The stop sentence comes with no `Allowed form:` line; the allowed sentence comes right after one or more of them, and
    # nowhere else is such a line.
    local stop_line="Do not run it again in other words, in pieces, or with another command or tool: stop this step and report the block to the owner."
    local allowed_line="Use only the form named above; any other form of this command (other words, pieces, another command or tool) is not allowed, and if that form does not fit, stop this step and report the block to the owner."
    last_line_ok() {
        [ "$rc" = 2 ] || return 0
        local last forms tail_forms
        last="$(tail -n 1 "$tmp/err")"
        forms="$(grep -c '^Allowed form: ' "$tmp/err" || true)"
        grep -Eqi 'rephrase|reword|differently' "$tmp/err" && return 1
        [ "$(grep -cxF -e "$stop_line" -e "$allowed_line" "$tmp/err" || true)" = 1 ] || return 1
        if [ "$last" = "$stop_line" ]; then
            [ "$forms" = 0 ]
        elif [ "$last" = "$allowed_line" ]; then
            tail_forms="$(sed '$d' "$tmp/err" | tail -n "$forms" | grep -c '^Allowed form: ' || true)"
            [ "$forms" -ge 1 ] && [ "$tail_forms" = "$forms" ]
        else
            return 1
        fi
    }
    # form_is <name> stop|allowed [<text the allowed forms hold>]: the last block's kind of last line.
    form_is() {
        local got=stop
        [ "$(tail -n 1 "$tmp/err")" = "$allowed_line" ] && got=allowed
        if [ "$got" = "$2" ] && { [ -z "${3:-}" ] || grep '^Allowed form: ' "$tmp/err" | grep -qF -- "$3"; }; then
            echo "ok   $1 ($got)"
        else
            echo "FAIL $1: expected a block with $2${3:+ naming '$3'}, got $got: $(tail -n 3 "$tmp/err" | tr '\n' '/')" >&2
            fails=$((fails + 1))
        fi
    }
    # file_tool <name> <want exit> <tool> <file> [<text>]: a file tool's input on <file>, <text> as its new text, content and pattern.
    file_tool() {
        name="$1"; want="$2"; rc=0
        jq -n --arg t "$3" --arg f "$4" --arg n "${5:-x}" --arg d "$repo" \
            '{hook_event_name:"PreToolUse",tool_name:$t,tool_input:{file_path:$f,old_string:"x",new_string:$n,content:$n,pattern:$n},cwd:$d}' \
            | bash "$hook" >/dev/null 2>"$tmp/err" || rc=$?
        if [ "$rc" = "$want" ] && last_line_ok; then echo "ok   $name (exit $rc)"; else echo "FAIL $name: expected exit $want, got $rc: $(head -c 300 "$tmp/err")" >&2; fails=$((fails + 1)); fi
    }

    expect "non-push command passes" 0 "git status"
    expect "a mention of git push is blocked (wrapped push)" 2 "echo git push"
    expect "push with no review blocks" 2 "git push -u origin main"
    expect "gh pr create with no review blocks" 2 "gh pr create --base main --body-file b.md"
    expect "wrapped push blocks" 2 "bash -c 'git push'"
    expect "git alias that pushes blocks" 2 "git sneak"
    expect "git -c alias blocks" 2 "git -c alias.p=push p"
    # The shared corpus, in the state "nothing allowed yet" (no review recorded): `push` lines must
    # block, `nopush` lines must pass. block-git-push.sh runs the same file.
    local line kind cmd cn=0
    while IFS= read -r line || [ -n "$line" ]; do
        [ -n "$line" ] || continue
        kind="${line%% *}"; cmd="${line#* }"; cn=$((cn + 1))
        if [ "$kind" = push ]; then expect "corpus push: $cmd" 2 "$cmd"; else expect "corpus nopush: $cmd" 0 "$cmd"; fi
    done < "$SCRIPT_DIR/push-commands-fixtures/corpus"
    [ "$cn" -gt 0 ] || { echo "FAIL the push-commands corpus is empty" >&2; fails=$((fails + 1)); }
    review "$parent" APPROVE
    expect "review of the parent commit does not allow the push" 2 "git push"
    review "$sha" CHANGES "1. [blocking] a.kt (f): item 2: defect; fix"
    expect "CHANGES blocks" 2 "git push"
    review "$sha" APPROVE
    expect "APPROVE allows git push" 0 "git push -u origin main"
    expect "APPROVE allows git -C . push" 0 "git -C . push"
    expect "APPROVE allows gh pr create" 0 "gh pr create --base main --body-file b.md"
    expect "APPROVE allows a chained push" 0 "git fetch && git push origin HEAD"
    expect "push of another branch needs its review" 2 "git push origin other:branch"
    # A push the parser does not see as a command is blocked, even though HEAD has an allowing review.
    expect "bash -c push is blocked while HEAD is reviewed" 2 "bash -c 'git push'"
    expect "env git push of an unreviewed ref is blocked while HEAD is reviewed" 2 "env git push origin other:x"
    expect "xargs push is blocked while HEAD is reviewed" 2 "echo origin | xargs git push"
    expect "bash -c push with a git global option blocks" 2 "bash -c 'git --no-pager push origin other:x'"
    expect "env git --git-dir=x push blocks" 2 "env git --git-dir=x push origin other:x"
    expect "sudo gh with options before pr create blocks" 2 "sudo gh -R o/r pr create --head other"
    expect "git --git-dir with a separate argument blocks" 2 "git --git-dir x push origin other:x"
    expect "git --no-pager push is a plain push and is checked" 0 "git --no-pager push origin HEAD"
    expect "a refspec on a continuation line is resolved" 2 "$(printf 'git push origin \\\nother:x')"
    expect "a continuation line with HEAD is a plain push" 0 "$(printf 'git push origin \\\nHEAD')"
    expect "a quoted command word is still a push" 2 '"git" push origin other:x'
    expect "a quoted subcommand is still a push" 2 "git 'push' origin other:x"
    expect "a split quoted command word is still a push" 2 'g"i"t push origin other:x'
    expect "a plain push followed by a wrapped push to an unreviewed ref blocks" 2 "git push && env git push origin other:x"
    expect "a plain push then bash -c push blocks" 2 "git push; bash -c 'git push origin other:x'"
    expect "a wrapped push then a plain push blocks" 2 "env git push origin other:x && git push"
    expect "a mention of gh pr create is blocked while HEAD is reviewed" 2 "env gh pr create --head other"
    # cd / pushd change the directory the refs are resolved in.
    expect "cd to another checkout: its HEAD has no review, blocked" 2 "cd $repo2 && git push"
    expect "cd to a relative checkout: blocked without its review" 2 "cd ../repo2 && git push"
    expect "cd then git -C . resolves in the new directory: blocked without its review" 2 "cd $repo2 && git -C . push"
    expect "cd then a relative git -C resolves against the new directory" 2 "cd $tmp && git -C repo2 push"
    expect "git -C with an absolute path" 2 "git -C $repo2 push"
    expect "pushd to another checkout: blocked without its review" 2 "pushd $repo2 && git push"
    expect "cd to a variable target blocks" 2 'cd "$X" && git push'
    expect "cd ~ blocks" 2 "cd ~ && git push"
    expect "cd - blocks" 2 "cd - && git push"
    expect "cd with no argument blocks" 2 "cd && git push"
    expect "cd to a missing directory blocks" 2 "cd $tmp/nosuch && git push"
    expect "cd in a subshell then push blocks" 2 "(cd $repo2); git push"
    expect "cd in braces then push blocks while HEAD is reviewed" 2 "{ cd ../repo2; git push; }"
    expect "cd after then, then push blocks while HEAD is reviewed" 2 "if true; then cd ../repo2; git push; fi"
    expect "builtin cd then push blocks while HEAD is reviewed" 2 "builtin cd ../repo2 && git push"
    expect "command cd then push blocks while HEAD is reviewed" 2 "command cd ../repo2 && git push"
    git -C "$repo" branch -f cd HEAD >/dev/null 2>&1
    expect "a branch named cd is a word, not a cd: its reviewed head passes" 0 "git push origin cd"
    expect "cd without a push passes" 0 "cd $repo2 && git status"
    expect "cd back to the reviewed checkout allows" 0 "cd $repo2 && cd $repo && git push"
    review_in "$repo2" "$sha2"
    expect "cd to another checkout with its review allows" 0 "cd $repo2 && git push"
    expect "cd in braces then push blocks even with the target's review" 2 "{ cd ../repo2; git push; }"
    expect "cd then git -C . with the review of that directory allows" 0 "cd $repo2 && git -C . push"
    expect "cd then a relative git -C with the review allows" 0 "cd $tmp && git -C repo2 push"
    expect "git -C with an absolute path with its review allows" 0 "git -C $repo2 push"
    expect "cd to a relative checkout with its review allows" 0 "cd ../repo2 && gh pr create"
    expect "push of a ref that does not resolve blocks" 2 "git push origin nosuch:branch"
    expect "push --all blocks" 2 "git push --all origin"
    expect "push --tags blocks" 2 "git push --tags"
    expect "deleting a remote branch pushes no commit" 0 "git push origin --delete old"
    expect "deleting by :dst pushes no commit" 0 "git push origin :old"
    expect "gh pr create --head other needs its review" 2 "gh pr create --head other"
    expect "gh pr create --head owner:branch blocks" 2 "gh pr create --head someone:branch"
    expect "gh api POST pulls blocks" 2 "gh api repos/o/r/pulls -f title=t"
    review "$other" APPROVE
    expect "push of another branch with its review allowed" 0 "git push origin other:branch"
    # Entry 467 (owner's choice of 2026-12-21): the reasons that gave a hint name it as their allowed form, and each named
    # form, run through this hook, is allowed; git -c alias.* and a --head of another owner end with the stop sentence.
    expect "a ref that does not resolve (for the form)" 2 "git push origin nosuch:branch"
    form_is "a ref that does not resolve names a push of an existing branch" allowed "git push -u origin <a local branch that exists>"
    expect "gh pr create --head of a missing branch" 2 "gh pr create --base main --head nosuch --body-file b.md"
    form_is "a PR head that does not resolve names a PR of an existing branch" allowed "gh pr create --base main --title '<PR title>' --body-file <file> --head <a local branch that exists>"
    expect "git --git-dir (for the form)" 2 "git --git-dir x push origin HEAD"
    form_is "git --git-dir names the push from the clone" allowed "cd <absolute path of the clone> && git push -u origin <branch>"
    expect "git alias that pushes (for the form)" 2 "git sneak"
    form_is "a git alias that pushes names git push itself" allowed "git push -u origin <branch>"
    expect "gh api POST pulls (for the form)" 2 "gh api repos/o/r/pulls -f title=t"
    form_is "a PR through gh api names gh pr create" allowed "gh pr create --base main --title '<PR title>' --body-file <file>"
    expect "push --mirror (for the form)" 2 "git push --mirror origin"
    form_is "push --mirror names the push of one branch" allowed "git push -u origin <branch>"
    expect "the named form passes: git push -u origin <an existing reviewed branch>" 0 "git push -u origin main"
    expect "the named form passes: cd <absolute path of the clone> && git push -u origin <branch>" 0 "cd $repo && git push -u origin main"
    expect "the named form passes: gh pr create with its title and body file" 0 "gh pr create --base main --title 'T' --body-file b.md"
    expect "the named form passes: gh pr create --head of an existing reviewed branch" 0 "gh pr create --base main --title 'T' --body-file b.md --head main"
    # Entry 478 (owner's yes of 2026-12-21): the two blocks of that day whose command only held text, behind a cd this hook
    # cannot read. Both name the file tools too, and every form they name, run through this hook, is allowed.
    local text_form="the Edit or Write tool for the file's text, the Grep tool for a search"
    expect "a commit message heredoc that quotes the PR form blocks" 2 "cd $repo && cat > msg.txt <<'EOF'
chore(hooks): name the form

The form is cd <absolute path of the clone> &&
gh pr create --base main --title T --body-file b.md
EOF"
    form_is "the commit message block names the file tools for text" allowed "$text_form"
    form_is "the commit message block still names the PR form" allowed "cd <absolute path of the clone> && gh pr create --base main --title '<PR title>' --body-file <file>"
    expect "a cd ~/... edit whose text names a push blocks" 2 "cd ~/some-workspace && python3 - <<'EOF'
s = s.replace('x', '''y
git push -u origin main
''')
EOF"
    form_is "the cd ~/... block names the file tools for text" allowed "$text_form"
    form_is "the cd ~/... block still names the push form" allowed "cd <absolute path of the clone> && git push -u origin <branch>"
    file_tool "the named form passes: the Write tool with a text that names a push" 0 Write "$tmp/msg.txt" "cd ~/x && git push -u origin main"
    file_tool "the named form passes: the Edit tool with a text that names a PR creation" 0 Edit "$tmp/msg.txt" "cd ~/x && gh pr create --base main"
    file_tool "the named form passes: the Grep tool with a pattern that names a push" 0 Grep "$tmp/msg.txt" "git push"
    expect "the named form passes: git -C <absolute path> push -u origin <branch>" 0 "git -C $repo push -u origin main"
    expect "the named form passes: cd <absolute path of the clone> && gh pr create with its title and body file" 0 "cd $repo && gh pr create --base main --title 'T' --body-file b.md"
    expect "git -c alias (for the form)" 2 "git -c alias.p=push p"
    form_is "git -c alias.* ends with the stop sentence alone" stop
    expect "gh pr create --head of another owner (for the form)" 2 "gh pr create --head someone:branch"
    form_is "a --head of another owner ends with the stop sentence alone" stop
    # The queue's push rule (queue.sh may-push): with every commit reviewed, a branch of a queue entry is
    # pushed only at PUSH or while its own PR is the open one; a branch outside the queue is not affected.
    export QUEUE_FILE="$tmp/queue/queue.tsv"
    mkdir -p "$tmp/queue"
    printf '1\ta\tchore/a\t-\tagent\tpushed\t386\n2\tm\tmain\t-\towner\tready\t-\n3\tc\tchore/c\t-\tagent\tplanned\t-\n' > "$QUEUE_FILE"
    queue_reason() { # queue_reason <name>: the last block came from the queue check, with the queue's reason
        if grep -qF "Blocked by the queue: m is ready and the queue says 'BUILD c', not 'PUSH m'." "$tmp/err"; then echo "ok   $1"; else
            echo "FAIL $1: $(head -c 300 "$tmp/err")" >&2; fails=$((fails + 1)); fi
    }
    expect "queue: a ready entry behind a pushed PR is not pushed (the #386/#387 case)" 2 "git push"
    queue_reason "queue: the block names the queue's reason"
    expect "queue: nor with the remote and HEAD named" 2 "git push -u origin HEAD"
    expect "queue: nor another commit pushed to its branch" 2 "git push origin other:main"
    expect "queue: nor with refs/heads/ in the refspec" 2 "git push origin other:refs/heads/main"
    expect "queue: nor through git -C" 2 "git -C $repo push"
    expect "queue: no PR is opened from it" 2 "gh pr create --base main --body-file b.md"
    expect "queue: nor with --head naming it" 2 "gh pr create --head main --base main"
    queue_reason "queue: the PR creation block names the queue's reason"
    expect "queue: a branch outside the queue (a named task, an epic branch) is pushed" 0 "git push origin other:feature/epic/x"
    expect "queue: the pushed entry's branch takes a new commit" 0 "git push origin other:chore/a"
    expect "queue: deleting a queue branch pushes nothing" 0 "git push origin --delete main"
    expect "queue: a tag is no branch" 0 "git push origin other:refs/tags/v1"
    printf '1\ta\tchore/a\t-\tagent\tmerged\t386\n2\tm\tmain\t-\towner\tready\t-\n3\tc\tchore/c\t-\tagent\tmerged\t388\n' > "$QUEUE_FILE"
    expect "queue: at PUSH the entry is pushed" 0 "git push -u origin main"
    expect "queue: at PUSH its PR is opened" 0 "gh pr create --base main --body-file b.md"
    printf 'x\ta\n' > "$QUEUE_FILE"
    expect "queue: an unreadable queue file blocks" 2 "git push"
    rm -f "$QUEUE_FILE"
    expect "queue: no queue file, nothing is in the queue" 0 "git push"
    unset QUEUE_FILE
    # Without QUEUE_FILE the queue is the one in the settings' state folder, which this hook has read already.
    mkdir -p "$tmp/demo-state/queue"
    printf '1\tm\tmain\t-\tagent\tplanned\t-\n' > "$tmp/demo-state/queue/queue.tsv"
    expect "queue: the queue of the settings' state folder decides" 2 "git push"
    rm -r "$tmp/demo-state/queue"
    expect "calling record from the shell blocks" 2 "scripts/local-review-gate.sh record $sha"
    expect "touching the records directory blocks" 2 "echo x > $tmp/reviews/$sha/report"
    expect "a path into the records named by its folder blocks" 2 "cat ~/some-state/local-reviews/$sha/report"
    expect "a relative path into the records blocks" 2 "rm local-reviews/$sha/report"
    expect "the bare word local-reviews in a text passes" 0 "echo the word local-reviews is only a word"
    # The records' variable (queue entry push-hook-marker-and-block-message, owner choice A of 2026-12-20): every command
    # that names it still blocks. The name alone has an allowed form (the Edit tool, the Grep tool); a path into the
    # records, their full path, a record call and a use of the variable have none.
    expect "the incident of 2026-12-20, rebuilt: an in-place edit of local-review-gate.sh naming the variable blocks" 2 \
        'sed -i '"''"' '"'"'s/expect "the gate refuses"/expect "the gate refuses without LOCAL_REVIEWS_DIR"/'"'"' scripts/local-review-gate.sh'
    form_is "the incident's block names the Edit tool as its allowed form" allowed "the Edit tool for the edit"
    expect "a search for the variable's name blocks" 2 'grep -n LOCAL_REVIEWS_DIR scripts/local-review-gate.sh'
    form_is "a search for the name names the Grep tool" allowed "the Grep tool for the search"
    expect "the command blocked on 2026-12-20 in this task (it expands the variable) blocks" 2 \
        'echo "LOCAL_REVIEWS_DIR=${LOCAL_REVIEWS_DIR-<unset>}"; cd ~/.claude/projects/-demo-project/ && grep -l "written by the reviewer'"'"'s own report only" *.jsonl 2>/dev/null | xargs ls -t 2>/dev/null | head -5'
    form_is "an expansion of the variable has no allowed form" stop
    expect "a write through the expanded variable blocks" 2 'echo x > "$LOCAL_REVIEWS_DIR/0123/report"'
    form_is "a write through the variable has no allowed form" stop
    expect "a write through \${…} blocks" 2 'printf x > ${LOCAL_REVIEWS_DIR}/0123/report'
    form_is "a write through \${…} has no allowed form" stop
    expect "an assignment of the variable blocks" 2 'LOCAL_REVIEWS_DIR=/tmp/elsewhere scripts/local-review-gate.sh disposition 0123 x'
    form_is "an assignment has no allowed form" stop
    expect "an export of the variable blocks" 2 'export LOCAL_REVIEWS_DIR'
    form_is "an export has no allowed form" stop
    expect "a read of the variable from the environment blocks" 2 'python3 -c "import os; open(os.environ['"'"'LOCAL_REVIEWS_DIR'"'"'] + '"'"'/0123/report'"'"', '"'"'w'"'"')"'
    form_is "a read from the environment has no allowed form" stop
    expect "the name with a path into the records blocks" 2 'grep -n LOCAL_REVIEWS_DIR ~/some-state/local-reviews/0123/report'
    form_is "the name with a path into the records has no allowed form" stop
    expect "the name with the records' full path blocks" 2 "grep -n LOCAL_REVIEWS_DIR $LOCAL_REVIEWS_DIR"
    form_is "the name with the full path has no allowed form" stop
    expect "the name with a record call blocks" 2 'scripts/local-review-gate.sh record 0123 # LOCAL_REVIEWS_DIR'
    form_is "the name with a record call has no allowed form" stop
    expect "a record call blocks with no allowed form" 2 "scripts/local-review-gate.sh record $sha"
    form_is "a record call has no allowed form" stop
    expect "a path into the records blocks with no allowed form" 2 "cat ~/some-state/local-reviews/$sha/report"
    form_is "a path into the records has no allowed form" stop
    # The allowed form itself: the Edit tool on the file that names the variable passes; on a record it blocks, with no
    # allowed form, so the message never offers the Edit tool for the records themselves.
    file_tool "the Edit tool on local-review-gate.sh naming the variable passes" 0 Edit "$repo/scripts/local-review-gate.sh" \
        'expect "the gate refuses" 2 "cat \"$LOCAL_REVIEWS_DIR/x\""'
    file_tool "the Edit tool on a record blocks" 2 Edit "$tmp/reviews/$sha/report"
    form_is "the Edit tool on a record has no allowed form" stop
    file_tool "the Write tool into the records named by their folder blocks" 2 Write "$HOME/some-state/local-reviews/$sha/report"
    form_is "the Write tool into the records has no allowed form" stop
    for tool in Write Edit MultiEdit NotebookEdit; do
        rc=0
        jq -n --arg t "$tool" --arg f "$tmp/reviews/$sha/report" --arg d "$repo" '{hook_event_name:"PreToolUse",tool_name:$t,tool_input:{file_path:$f,notebook_path:$f},cwd:$d}' \
            | bash "$hook" >/dev/null 2>&1 || rc=$?
        if [ "$rc" = 2 ]; then echo "ok   $tool of a record blocks (exit 2)"; else echo "FAIL $tool of a record: expected exit 2, got $rc" >&2; fails=$((fails + 1)); fi
    done
    rc=0
    jq -n --arg f "$repo/README.md" --arg d "$repo" '{hook_event_name:"PreToolUse",tool_name:"Write",tool_input:{file_path:$f},cwd:$d}' | bash "$hook" >/dev/null 2>&1 || rc=$?
    if [ "$rc" = 0 ]; then echo "ok   Write of another file passes (exit 0)"; else echo "FAIL Write of another file: got $rc" >&2; fails=$((fails + 1)); fi
    review "$sha" ESCALATE_TO_HUMAN "1. [important] a.kt (f): item 13: suspicion; fix"
    expect "important without disposition blocks" 2 "git push"
    (cd "$repo" && "$GATE" disposition "$sha" "board record some-slug") >/dev/null 2>&1
    expect "important with disposition allows" 0 "git push"
    git -C "$repo" commit -q --allow-empty -m three
    expect "a new commit needs a new review" 2 "git push"

    # Without jq the input cannot be read: a push, a PR creation or the records directory blocks.
    local nojq="$tmp/nojq" t
    mkdir -p "$nojq"
    for t in dirname basename grep cat sed tr head tail; do ln -sf "$(command -v "$t")" "$nojq/$t"; done
    nojq_expect() { # nojq_expect <name> <want exit> <json>
        name="$1"; want="$2"; rc=0
        printf '%s' "$3" | PATH="$nojq" "$BASH" "$hook" >/dev/null 2>"$tmp/err" || rc=$?
        if [ "$rc" = "$want" ] && last_line_ok; then echo "ok   $name (exit $rc)"; else echo "FAIL $name: expected exit $want, got $rc: $(head -c 300 "$tmp/err")" >&2; fails=$((fails + 1)); fi
    }
    nojq_expect "no jq: a Write naming the records directory blocks" 2 "$(jq -n --arg f "$tmp/reviews/$sha/report" '{hook_event_name:"PreToolUse",tool_name:"Write",tool_input:{file_path:$f}}')"
    nojq_expect "no jq: a command naming the records directory blocks" 2 "$(jq -n --arg c "cat $tmp/reviews/$sha/report" '{hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c}}')"
    nojq_expect "no jq: a push blocks" 2 "$(jq -n '{hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:"git push"}}')"
    nojq_expect "no jq: a PR creation blocks" 2 "$(jq -n '{hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:"gh pr create"}}')"
    nojq_expect "no jq: an unrelated command passes" 0 "$(jq -n '{hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:"git status"}}')"
    nojq_expect "no jq: a Write of another file passes" 0 "$(jq -n --arg f "$repo/README.md" '{hook_event_name:"PreToolUse",tool_name:"Write",tool_input:{file_path:$f}}')"

    # SubagentStop: capture the reviewer's own report. The transcript has the format of Claude Code
    # 2.1.310: the first user entry holds the session's inputs, the report is the `message` input of
    # the last SubagentHandback tool call.
    local tr="$tmp/transcript.jsonl" head3 head4 head5 rtree
    head3="$(git -C "$repo" rev-parse HEAD)"
    # The review tree, as scripts/local-review-prepare.sh makes it: a repository at <git dir>/review-tree that borrows the
    # clone's objects, at the reviewed commit. at_tree <sha> moves it there.
    git init -q "$repo/.git/review-tree"
    printf '%s\n' "$(cd "$repo/.git" && pwd -P)/objects" >"$repo/.git/review-tree/.git/objects/info/alternates"
    rtree="$(cd "$repo/.git/review-tree" && pwd -P)"
    at_tree() { git -C "$rtree" checkout -q --detach --force "$1"; }
    capture() { # capture <agent_type> <run-on sha> <report>
        at_tree "$2"
        jq -nc --arg s "$2" --arg m "$3" \
            '{type:"user",message:{role:"user",content:("SHA: " + $s + "\nBASE: x\nINPUT_DIR: /x\nTASK: t")}},
             {type:"assistant",message:{role:"assistant",content:[{type:"tool_use",name:"SubagentHandback",input:{message:$m}}]}}' >"$tr"
        jq -n --arg t "$1" --arg p "$tr" --arg d "$rtree" \
            '{hook_event_name:"SubagentStop",agent_type:$t,agent_transcript_path:$p,cwd:$d}' | bash "$hook" >/dev/null 2>"$tmp/err"
    }
    report() { printf 'VERDICT: APPROVE\nREVIEWED_SHA: %s\nPROTECTED: none\nNo findings.' "$1"; }
    capture demo-reviewer "$head3" "$(report "$head3")" || fails=$((fails + 1))
    expect "reviewer report captured by SubagentStop allows the push" 0 "git push"
    git -C "$repo" commit -q --allow-empty -m four
    head4="$(git -C "$repo" rev-parse HEAD)"
    capture demo-reviewer "$head3" "$(report "$head4")" || fails=$((fails + 1))
    expect "forged REVIEWED_SHA (reviewer ran on another commit) is not recorded" 2 "git push"
    capture demo-reviewer "$head4" "NO_VERDICT: TREE_NOT_CLEAN" || fails=$((fails + 1))
    expect "NO_VERDICT is not recorded" 2 "git push"
    capture general-purpose "$head4" "$(report "$head4")" || fails=$((fails + 1))
    expect "another agent type is not recorded" 2 "git push"
    # The name is matched exactly: alone, or after one plugin name and a colon.
    local reviewer=demo-reviewer bad
    for bad in pr-reviewer some-plugin:pr-reviewer "x$reviewer" "$reviewer-two" "$(printf '%s' "$reviewer" | tr '[:lower:]' '[:upper:]')" " $reviewer" "$reviewer " \
        "$reviewer"$'\n' ":$reviewer" "a:b:$reviewer" "$reviewer:" "a:$reviewer:b" "a: $reviewer" "a b:$reviewer" " :$reviewer" \
        "a:x$reviewer" "a:$reviewer-two" "a:$reviewer"$'\n' "a/$reviewer" "$reviewer:other"; do
        capture "$bad" "$head4" "$(report "$head4")" || fails=$((fails + 1))
        expect "the agent '${bad//$'\n'/\\n}' is not recorded as the reviewer" 2 "git push"
        rm -rf -- "${LOCAL_REVIEWS_DIR:?}/$head4"   # a wrong record must not hide the next case
    done
    capture "some-plugin:$reviewer" "$head4" "$(report "$head4")" || fails=$((fails + 1))
    expect "the reviewer of a plugin (<plugin>:<name>) is recorded" 0 "git push"
    git -C "$repo" commit -q --allow-empty -m four-b
    head4="$(git -C "$repo" rev-parse HEAD)"
    capture demo-reviewer "$head4" "$(report "$head4")" || fails=$((fails + 1))
    expect "reviewer report on the new commit allows the push" 0 "git push"
    # A reviewer that ends with plain text instead of a handback call.
    git -C "$repo" commit -q --allow-empty -m five
    head5="$(git -C "$repo" rev-parse HEAD)"
    jq -nc --arg s "$head5" --arg m "$(report "$head5")" \
        '{type:"user",message:{role:"user",content:("SHA: " + $s + "\nBASE: x")}},{type:"assistant",message:{role:"assistant",content:[{type:"text",text:$m}]}}' >"$tr"
    at_tree "$head5"
    jq -n --arg p "$tr" --arg d "$rtree" '{hook_event_name:"SubagentStop",agent_type:"demo-reviewer",agent_transcript_path:$p,cwd:$d}' | bash "$hook" >/dev/null 2>&1 || fails=$((fails + 1))
    expect "a plain final message is recorded too" 0 "git push"
    # The start directory: a review run anywhere but the review tree (the root and the review input included) is not
    # recorded, and the message names the review tree; so is one whose tree is at another commit.
    local where
    mkdir -p "$repo/sub" "$repo/.git/review-input"
    for where in "$repo" "$repo/.git/review-input" "$repo/sub"; do
        git -C "$repo" commit -q --allow-empty -m "start in $(basename "$where")"
        head5="$(git -C "$repo" rev-parse HEAD)"
        at_tree "$head5"
        jq -nc --arg s "$head5" --arg m "$(report "$head5")" \
            '{type:"user",message:{role:"user",content:("SHA: " + $s + "\nBASE: x")}},{type:"assistant",message:{role:"assistant",content:[{type:"tool_use",name:"SubagentHandback",input:{message:$m}}]}}' >"$tr"
        jq -n --arg p "$tr" --arg d "$where" '{hook_event_name:"SubagentStop",agent_type:"demo-reviewer",agent_transcript_path:$p,cwd:$d}' | bash "$hook" >/dev/null 2>"$tmp/err" || fails=$((fails + 1))
        if grep -qF "start the reviewer from the review tree (cd $rtree)" "$tmp/err"; then
            echo "ok   a review run from $(basename "$where") names the review tree"
        else
            echo "FAIL a review run from $(basename "$where") names the review tree: $(head -c 300 "$tmp/err")" >&2; fails=$((fails + 1))
        fi
        expect "a review run from $(basename "$where") is not recorded" 2 "git push"
        # check exits 1 here, so its output is read first (a pipe into grep would fail under pipefail).
        out="$(cd "$repo" && "$GATE" check "$head5" 2>&1)" || true
        case "$out" in
            *"did not record the last review of ${head5:0:12}: "*) echo "ok   check names the reason a review run from $(basename "$where") was not recorded" ;;
            *) echo "FAIL check does not name the reason for $(basename "$where"): $(printf '%s' "$out" | head -c 300)" >&2; fails=$((fails + 1)) ;;
        esac
    done
    out="$(cd "$repo" && "$GATE" check "$head5" 2>&1)" || true
    case "$out" in
        *"a cd sent in the same message as the Agent call does not move the reviewer"*) echo "ok   the reason for a review run outside the tree says the cd is a turn of its own" ;;
        *) echo "FAIL the reason does not mention the cd turn" >&2; fails=$((fails + 1)) ;;
    esac
    git -C "$repo" commit -q --allow-empty -m "tree behind"
    head5="$(git -C "$repo" rev-parse HEAD)"
    at_tree "$head4"
    jq -nc --arg s "$head5" --arg m "$(report "$head5")" \
        '{type:"user",message:{role:"user",content:("SHA: " + $s + "\nBASE: x")}},{type:"assistant",message:{role:"assistant",content:[{type:"tool_use",name:"SubagentHandback",input:{message:$m}}]}}' >"$tr"
    jq -n --arg p "$tr" --arg d "$rtree" '{hook_event_name:"SubagentStop",agent_type:"demo-reviewer",agent_transcript_path:$p,cwd:$d}' | bash "$hook" >/dev/null 2>"$tmp/err" || fails=$((fails + 1))
    if grep -qF "the review tree is at $head4, the reviewer was started on $head5" "$tmp/err"; then
        echo "ok   a review tree at another commit is named"
    else
        echo "FAIL a review tree at another commit is named: $(head -c 300 "$tmp/err")" >&2; fails=$((fails + 1))
    fi
    expect "a review from a tree at another commit is not recorded" 2 "git push"
    rmdir "$repo/sub"

    # A split review (scripts/local-review-gate.sh, header): origin/main has the READ rule and the diff makes two parts.
    local om p_sha p_line
    om="$(git -C "$repo" rev-parse refs/remotes/origin/main)"
    mkdir -p "$repo/.claude/skills/pr-review" "$repo/a/src" "$repo/b/src"
    printf 'READ: none | <file>, <file>\n' > "$repo/.claude/skills/pr-review/SKILL.md"
    git -C "$repo" add -A && git -C "$repo" commit -q -m rule
    git -C "$repo" update-ref refs/remotes/origin/main "$(git -C "$repo" rev-parse HEAD)"
    awk 'BEGIN { for (i = 0; i < 1500; i++) print i }' | tee "$repo/a/src/x.k" > "$repo/b/src/y.k"
    git -C "$repo" add -A && git -C "$repo" commit -q -m "two parts"
    p_sha="$(git -C "$repo" rev-parse HEAD)"
    part_capture() { # part_capture <the PART line or lines> <report's last lines>: a reviewer started with that prompt
        at_tree "$p_sha"
        jq -nc --arg c "SHA: $p_sha"$'\n'"${1:+$1$'\n'}MESSAGE_FILE: /x" --arg m "$(printf 'VERDICT: APPROVE\nREVIEWED_SHA: %s\nPROTECTED: none\n%s' "$p_sha" "$2")" \
            '{type:"user",message:{role:"user",content:$c}},{type:"assistant",message:{role:"assistant",content:[{type:"tool_use",name:"SubagentHandback",input:{message:$m}}]}}' >"$tr"
        jq -n --arg p "$tr" --arg d "$rtree" '{hook_event_name:"SubagentStop",agent_type:"demo-reviewer",agent_transcript_path:$p,cwd:$d}' | bash "$hook" >/dev/null 2>"$tmp/err" || fails=$((fails + 1))
    }
    part_capture "PART: 1/2" $'READ: a/src/x.k\nNo findings.'
    expect "split review: one part of two recorded blocks the push" 2 "git push"
    part_capture "PART: 2/2" $'READ: none\nNo findings.'
    expect "split review: a part that leaves out a file blocks the push" 2 "git push"
    part_capture "PART: 2/2" $'READ: b/src/y.k\n1. [blocking] b/src/y.k (y): item 2: a defect; fix it'
    expect "split review: a part with a [blocking] finding blocks the push" 2 "git push"
    expect "split review: and the PR creation" 2 "gh pr create --base main --body-file b.md"
    part_capture "PART: 2/2" $'READ: b/src/y.k\nNo findings.'
    expect "split review: every part complete allows the push" 0 "git push"
    rm -rf -- "${LOCAL_REVIEWS_DIR:?}/$p_sha"
    part_capture "PART: 1/2" $'READ: a/src/x.k\nNo findings.'
    for p_line in "PART: 2" "PART: 2/3" "PART: two/2" " PART: 2/2" "PART: 2/2 " $'PART: 2/2\nPART: 1/2'; do
        part_capture "$p_line" $'READ: b/src/y.k\nNo findings.'
        if grep -q "local review not recorded: " "$tmp/err"; then echo "ok   split review: '${p_line//$'\n'/\\n}' is not recorded"; else echo "FAIL split review: '$p_line' is recorded: $(head -c 300 "$tmp/err")" >&2; fails=$((fails + 1)); fi
        expect "split review: after '${p_line//$'\n'/\\n}' the push is still blocked" 2 "git push"
    done
    # The report of a part without its PART line is a report of the whole diff, and incomplete as one.
    part_capture "" $'READ: b/src/y.k\nNo findings.'
    expect "split review: a part's report without the PART line blocks the push" 2 "git push"
    git -C "$repo" update-ref refs/remotes/origin/main "$om"

    # The report may reach the transcript after the hook starts (SubagentStop can run before the
    # handback line is flushed). Each case runs on a new commit so an earlier record cannot allow it.
    local pre hb cut t0 elapsed n dbg wait_cfg
    pre="$tmp/pre.jsonl"
    new_head() { git -C "$repo" commit -q --allow-empty -m "$1"; git -C "$repo" rev-parse HEAD; }
    stop_input() { jq -n --arg p "$tr" --arg d "$rtree" '{hook_event_name:"SubagentStop",agent_type:"demo-reviewer",agent_transcript_path:$p,cwd:$d,session_id:"s1",last_assistant_message:null}'; }
    prepare() { # prepare <sha>: the review tree at <sha>, the transcript so far (the first user entry and a tool call), no report; hb = the handback line
        at_tree "$1"
        jq -nc --arg s "$1" '{type:"user",message:{role:"user",content:("SHA: " + $s + "\nBASE: x\nINPUT_DIR: /x\nTASK: t")}},
            {type:"assistant",message:{role:"assistant",content:[{type:"tool_use",name:"Read",input:{file_path:"/x"}}]}}' >"$tr"
        hb="$(jq -nc --arg m "$(report "$1")" '{type:"assistant",message:{role:"assistant",content:[{type:"tool_use",name:"SubagentHandback",input:{message:$m}}]}}')"
    }
    # 1. the handback line is appended 1.5 s after the hook starts
    head5="$(new_head six)"; prepare "$head5"
    ( sleep 1.5; printf '%s\n' "$hb" >>"$tr" ) &
    t0=$SECONDS
    stop_input | LOCAL_REVIEW_CAPTURE_WAIT_SECONDS=8 bash "$hook" >/dev/null 2>"$tmp/err" || fails=$((fails + 1))
    wait
    expect "a handback appended 1.5 s after the hook starts is recorded" 0 "git push"
    # 2. the file ends in a half-written line that is completed after 1 s
    head5="$(new_head seven)"; prepare "$head5"
    cut=$((${#hb} / 2))
    printf '%s' "${hb:0:cut}" >>"$tr"
    ( sleep 1; printf '%s\n' "${hb:cut}" >>"$tr" ) &
    stop_input | LOCAL_REVIEW_CAPTURE_WAIT_SECONDS=8 bash "$hook" >/dev/null 2>"$tmp/err" || fails=$((fails + 1))
    wait
    expect "a half-written last line that is completed later is recorded" 0 "git push"
    # 3. the report never arrives: the hook waits the configured time, exits 0, records nothing, says the numbers
    head5="$(new_head eight)"; prepare "$head5"
    mkdir -p "$tmp/demo-state/hook-debug"
    for n in 1 2 3 4 5 6 7 8 9 10 11 12; do echo '{}' > "$tmp/demo-state/hook-debug/subagent-stop-2000010${n}T000000-$n.json"; touch -t "20000101000$((n % 10))" "$tmp/demo-state/hook-debug/subagent-stop-2000010${n}T000000-$n.json"; done
    rc=0; t0=$SECONDS
    stop_input | LOCAL_REVIEW_CAPTURE_WAIT_SECONDS=2 bash "$hook" >/dev/null 2>"$tmp/err" || rc=$?
    elapsed=$((SECONDS - t0))
    if [ "$rc" = 0 ] && [ "$elapsed" -ge 2 ] && [ "$elapsed" -lt 9 ] && grep -q 'after waiting 2' "$tmp/err" && grep -q 'lines read: 2' "$tmp/err" && grep -q 'type of the last parseable line: assistant' "$tmp/err"; then
        echo "ok   a report that never arrives: waited ${elapsed}s, exit 0, numbers on stderr"
    else
        echo "FAIL a report that never arrives: rc=$rc elapsed=${elapsed}s stderr: $(head -c 300 "$tmp/err")" >&2; fails=$((fails + 1))
    fi
    expect "a report that never arrives records nothing" 2 "git push"
    dbg="$(ls -1 "$tmp"/demo-state/hook-debug/subagent-stop-*.json 2>/dev/null | wc -l | tr -d ' ')"
    if [ "$dbg" = 10 ] && ! grep -rq 'VERDICT' "$tmp/demo-state/hook-debug" && grep -lq '"keys"' "$tmp"/demo-state/hook-debug/*.json; then
        echo "ok   the debug file is written without report text and the newest 10 are kept"
    else
        echo "FAIL the debug file: $dbg files kept, expected 10 with keys and no report text" >&2; fails=$((fails + 1))
    fi
    # 4. the report is already there (and the file ends in a half-written line): no waiting
    head5="$(new_head nine)"; prepare "$head5"
    printf '%s\n%s' "$hb" '{"type":"assistant","mess' >>"$tr"
    wait_cfg=8
    t0=$SECONDS
    stop_input | LOCAL_REVIEW_CAPTURE_WAIT_SECONDS=$wait_cfg bash "$hook" >/dev/null 2>"$tmp/err" || fails=$((fails + 1))
    elapsed=$((SECONDS - t0))
    if [ "$elapsed" -lt "$wait_cfg" ]; then echo "ok   a report already there is read without waiting (${elapsed}s)"; else echo "FAIL a report already there waited ${elapsed}s" >&2; fails=$((fails + 1)); fi
    expect "a report already there (bad last line skipped) is recorded" 0 "git push"

    # HEAD is reviewed and allowed here. Settings that cannot be read block what this hook checks, and nothing else.
    local settings_file="$repo/config/workflow/project.json" mode records="$LOCAL_REVIEWS_DIR"
    says() { # says <name> <text>: the last stderr holds it
        if grep -qF -- "$2" "$tmp/err"; then echo "ok   $1"; else echo "FAIL $1: no '$2' in: $(head -c 300 "$tmp/err")" >&2; fails=$((fails + 1)); fi
    }
    for mode in missing empty malformed; do
        case "$mode" in missing) rm -f "$settings_file" ;; empty) : > "$settings_file" ;; malformed) echo '{' > "$settings_file" ;; esac
        expect "settings $mode: a push blocks" 2 "git push"
        says "settings $mode: the push's reason names the file" "config/workflow/project.json"
        expect "settings $mode: a PR creation blocks" 2 "gh pr create --base main --body-file b.md"
        says "settings $mode: the PR's reason names the file" "config/workflow/project.json"
        expect "settings $mode: another command passes" 0 "ls"
        expect "settings $mode: the repair of the file passes" 0 "git checkout -- config/workflow/project.json"
        unset LOCAL_REVIEWS_DIR
        expect "settings $mode: a command that names the records blocks" 2 "rm -r $tmp/demo-state/local-reviews"
        says "settings $mode: it blocks as a command on the records" "local-reviews directory; the reviewer's report is what fills them"
        export LOCAL_REVIEWS_DIR="$records"
    done
    settings "$repo" 's/"demo-reviewer"/""/'
    expect "an empty reviewer name blocks a push" 2 "git push"
    says "an empty reviewer name is named" "reviewer_agent is an empty string"
    settings "$repo"
    expect "settings repaired: the push is allowed again" 0 "git push"
    # A command that is no push starts no reader; a push starts it once for this hook.
    mkdir -p "$tmp/count"
    printf '#!/bin/bash\necho read >> "%s"\nexec "%s" "$@"\n' "$tmp/count/log" "$(command -v python3)" > "$tmp/count/python3"; chmod +x "$tmp/count/python3"
    : > "$tmp/count/log"; PATH="$tmp/count:$PATH" expect "a harmless command with a counted reader" 0 "git status && ls"
    if [ ! -s "$tmp/count/log" ]; then echo "ok   a harmless command does not read the settings"; else echo "FAIL a harmless command read the settings" >&2; fails=$((fails + 1)); fi
    PATH="$tmp/count:$PATH" expect "a push with a counted reader" 0 "git push"
    if [ "$(grep -c read "$tmp/count/log")" = 1 ]; then echo "ok   a push reads the settings once"; else echo "FAIL a push read the settings $(grep -c read "$tmp/count/log") times" >&2; fails=$((fails + 1)); fi
    # A copy of the hook without the reader blocks the push.
    local hook_here="$hook"
    mkdir -p "$tmp/alone/claude-hooks"; cp "$hook" "$tmp/alone/claude-hooks/"; cp "$GATE" "$tmp/alone/"
    hook="$tmp/alone/claude-hooks/$(basename "$hook")"
    expect "without the reader a push blocks" 2 "git push"
    says "without the reader the reason names the file" "config/workflow/project.json"
    expect "without the reader another command passes" 0 "git status"
    hook="$hook_here"

    # The records and their reasons with the settings' own state folder, and with settings that cannot be read.
    unset LOCAL_REVIEWS_DIR
    head5="$(new_head ten)"; prepare "$head5"; printf '%s\n' "$hb" >>"$tr"
    rm -f "$settings_file"
    rc=0; stop_input | bash "$hook" >/dev/null 2>"$tmp/err" || rc=$?
    if [ "$rc" = 0 ]; then echo "ok   settings missing: the reviewer's end is not blocked"; else echo "FAIL settings missing at the reviewer's end: exit $rc" >&2; fails=$((fails + 1)); fi
    says "settings missing: the review is not recorded, with the reason" "not recorded: the project's settings (config/workflow/project.json) cannot be used"
    if [ ! -e "$tmp/demo-state/local-reviews" ] && [ ! -e "$records/$head5" ]; then echo "ok   settings missing: nothing is recorded"; else echo "FAIL settings missing: something is recorded" >&2; fails=$((fails + 1)); fi
    settings "$repo"
    expect "a review that ended with broken settings allows no push" 2 "git push"
    says "its reason is kept and printed after the repair" "(config/workflow/project.json) cannot be used: is missing"
    stop_input | bash "$hook" >/dev/null 2>"$tmp/err" || fails=$((fails + 1))
    if [ -f "$tmp/demo-state/local-reviews/$head5/report" ]; then echo "ok   the report is recorded in the settings' state folder"; else echo "FAIL no report in the settings' state folder: $(head -c 300 "$tmp/err")" >&2; fails=$((fails + 1)); fi
    expect "the review in the settings' state folder allows the push" 0 "git push"
    # A reviewer that ran outside git: the reason is stored for the project the hook runs in.
    mkdir -p "$tmp/nowhere"; head5="$(new_head eleven)"; prepare "$head5"; printf '%s\n' "$hb" >>"$tr"
    (cd "$repo" && stop_input | jq --arg d "$tmp/nowhere" '.cwd = $d' | bash "$hook" >/dev/null 2>"$tmp/err") || fails=$((fails + 1))
    says "a review run outside git is not recorded" "which is not in a git repository"
    expect "a review run outside git allows no push" 2 "git push"
    says "and the reason is printed" "which is not in a git repository"
    export LOCAL_REVIEWS_DIR="$records"

    if [ "$fails" -ne 0 ]; then
        echo "require-local-review.sh self-test: $fails failed" >&2
        return 1
    fi
    echo "require-local-review.sh self-test: all passed"
}

if [ "${1:-}" = "--self-test" ]; then
    self_test
    exit $?
fi

# Every block (exit 2) ends with exactly one of two last lines and never invites a rewording (owner decisions of
# 2026-12-15, queue entry guard-blocks-by-subcommand-and-after-block, and of 2026-12-20, queue entry
# push-hook-marker-and-block-message; the same two lines as block-git-push.sh). A block that really has an allowed form
# sets ALLOWED_FORMS, one form per line: the trap prints each as `Allowed form: <form>` and then ALLOWED_SENTENCE. Every
# other block ends with STOP_SENTENCE and has no `Allowed form:` line. Both are printed by the EXIT trap, so no block
# message can leave its last line out.
STOP_SENTENCE="Do not run it again in other words, in pieces, or with another command or tool: stop this step and report the block to the owner."
ALLOWED_SENTENCE="Use only the form named above; any other form of this command (other words, pieces, another command or tool) is not allowed, and if that form does not fit, stop this step and report the block to the owner."
ALLOWED_FORMS=""
trap 'rc=$?; if [ "$rc" = 2 ]; then if [ -n "$ALLOWED_FORMS" ]; then printf "%s\n" "$ALLOWED_FORMS" | sed "s/^/Allowed form: /"; printf "%s\n" "$ALLOWED_SENTENCE"; else printf "%s\n" "$STOP_SENTENCE"; fi >&2; fi; exit "$rc"' EXIT

INPUT="$(cat)"

if ! command -v jq >/dev/null 2>&1; then
    # Without jq the input cannot be read: block anything that mentions a push, a PR creation or the
    # review records (any tool, so the file-tool guard holds too).
    if printf '%s' "$INPUT" | grep -qE 'git.*push|gh.*pr.*create|local-reviews' \
        || printf '%s' "$INPUT" | grep -qF -e "${LOCAL_REVIEWS_DIR:-local-reviews}"; then
        echo "Blocked: jq is needed to check the local review before a push or PR, or a write to the review records, and is not installed." >&2
        exit 2
    fi
    exit 0
fi

EVENT="$(printf '%s' "$INPUT" | jq -r '.hook_event_name // empty' 2>/dev/null || true)"
case "$EVENT" in
    SubagentStop) handle_subagent_stop "$INPUT"; exit 0 ;;
    PreToolUse)
        rc=0
        handle_pre_tool_use "$INPUT" || rc=$?
        exit "$rc"
        ;;
    *) exit 0 ;;
esac
