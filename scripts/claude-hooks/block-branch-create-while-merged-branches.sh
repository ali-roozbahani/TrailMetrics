#!/usr/bin/env bash
# Claude Code PreToolUse hook. Fires before every Bash tool call; it acts only on a command that
# creates a branch or a worktree branch:
#   git switch -c/-C/--create/--force-create, git checkout -b/-B, git branch <name>,
#   git worktree add -b/-B (each also as `git -C <dir> ...`, and anywhere in a command chained
#   with && || ; |).
# For those it runs `scripts/prune-merged-branches.sh --check` in the session's cwd and blocks
# when a local branch whose PR is merged is left (exit 1 of the check) or the answer is unknown
# (exit 4, or anything else). A merged branch kept because it is checked out in another linked
# worktree (`MERGED-in-worktree` in the script's output) is not left: the check exits 0 and the
# creation passes. Every other command passes untouched. The hook deletes nothing.
#
# Why: pr-workflow, "Before starting", used to tell the agent in prose to delete the merged
# local branches, and three runs in a row created the next branch anyway.
#
# Wire format: same as block-git-push.sh (stdin JSON with the command at `.tool_input.command`
# and the session's directory at `.cwd`; exit 0 = no decision, exit 2 = block, stderr is fed back
# to Claude as the reason). Registered in .claude/settings.json under PreToolUse, matcher "Bash".
#
# The check runs in the session's cwd (`.cwd` of the hook input), not in the directory of a
# `git -C <dir>`; a hook input without a readable `.cwd` blocks (fail closed).
#
# Needs jq (blocks without it when the input mentions git).
#
# Limits: this is a guardrail, not a wall. It reads the command text, so a branch created through
# a wrapper (`bash -c "git switch -c x"`) or a variable is not seen.
#
# BREAK-GLASS (human only): if this hook ever locks the agent out, remove its entry from
# .claude/settings.json (the PreToolUse hook that runs this file). There is deliberately no
# environment-variable or flag bypass.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PRUNE="$SCRIPT_DIR/../prune-merged-branches.sh"

# creates_branch <command text>: succeeds when some simple command in it creates a branch.
creates_branch() {
    local text="$1" segment word sub i
    local -a tokens
    # Split into simple commands at && || ; | & ( ) ` and newlines.
    while IFS= read -r segment; do
        read -ra tokens <<<"$segment" || true
        i=0
        # Leading VAR=value assignments.
        while [ "$i" -lt "${#tokens[@]}" ] && [[ "${tokens[$i]}" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; do i=$((i + 1)); done
        [ "$i" -lt "${#tokens[@]}" ] || continue
        [ "${tokens[$i]##*/}" = git ] || continue
        i=$((i + 1))
        # git's own options: -C <dir> and -c <k=v> take an argument, any other -x is skipped.
        while [ "$i" -lt "${#tokens[@]}" ]; do
            case "${tokens[$i]}" in
                -C | -c) i=$((i + 2)) ;;
                -*) i=$((i + 1)) ;;
                *) break ;;
            esac
        done
        [ "$i" -lt "${#tokens[@]}" ] || continue
        sub="${tokens[$i]}"
        i=$((i + 1))
        case "$sub" in
            switch)
                for word in "${tokens[@]:$i}"; do
                    [ "$word" = -- ] && break
                    case "$word" in
                        --create | --create=* | --force-create | --force-create=*) return 0 ;;
                        --*) ;;
                        *) [[ "$word" =~ ^-[a-zA-Z]*[cC] ]] && return 0 ;;
                    esac
                done
                ;;
            checkout)
                for word in "${tokens[@]:$i}"; do
                    [ "$word" = -- ] && break
                    case "$word" in
                        --orphan | --orphan=*) return 0 ;;
                        --*) ;;
                        *) [[ "$word" =~ ^-[a-zA-Z]*[bB] ]] && return 0 ;;
                    esac
                done
                ;;
            worktree)
                [ "${tokens[$i]:-}" = add ] || continue
                for word in "${tokens[@]:$((i + 1))}"; do
                    [ "$word" = -- ] && break
                    case "$word" in
                        --orphan | --orphan=*) return 0 ;;
                        --*) ;;
                        *) [[ "$word" =~ ^-[a-zA-Z]*[bB] ]] && return 0 ;;
                    esac
                done
                ;;
            branch)
                # `git branch <name> [<start>]` creates; any option other than the ones that
                # modify a creation (-f -t -q --force --track --no-track --quiet) makes it a
                # listing, deletion, rename or similar.
                local positional=0 other_option=0
                for word in "${tokens[@]:$i}"; do
                    case "$word" in
                        -f | --force | -t | --track | --track=* | --no-track | -q | --quiet) ;;
                        -*) other_option=1 ;;
                        *) positional=1 ;;
                    esac
                done
                if [ "$positional" = 1 ] && [ "$other_option" = 0 ]; then return 0; fi
                ;;
        esac
    done < <(printf '%s\n' "$text" | tr '&|;()`' '\n\n\n\n\n\n')
    return 1
}

self_test() {
    local hook tmp fails=0 repo stub rc case_name want ORIG_PATH nojq tool
    hook="$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")"
    tmp="$(mktemp -d)"
    trap 'rm -rf -- "$tmp"' RETURN
    export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null HOME="$tmp"

    # Stub `gh` as in prune-merged-branches.sh --self-test: one file per branch holds its PRs.
    stub="$tmp/bin"
    mkdir -p "$stub" "$tmp/prs"
    cat >"$stub/gh" <<'STUB'
#!/usr/bin/env bash
if [ -n "${STUB_GH_FAIL:-}" ]; then
    echo "stub gh: simulated failure" >&2
    exit 1
fi
head=""
while [ $# -gt 0 ]; do
    if [ "$1" = "--head" ]; then head="$2"; fi
    shift
done
f="$STUB_GH_DIR/${head//\//_}"
if [ -f "$f" ]; then cat "$f"; else echo '[]'; fi
STUB
    chmod +x "$stub/gh"
    ORIG_PATH="$PATH"
    export PATH="$stub:$PATH" STUB_GH_DIR="$tmp/prs"

    repo="$tmp/repo"
    git init -q -b main "$repo"
    git -C "$repo" config user.email t@example.com
    git -C "$repo" config user.name t
    git -C "$repo" commit -q --allow-empty -m init
    git -C "$repo" branch old-merged
    git -C "$repo" branch open-b
    echo '[{"number":5,"state":"OPEN"}]' >"$tmp/prs/open-b"

    # expect <name> <want exit> <command>: run the hook in $repo and compare its own exit code.
    expect() {
        case_name="$1"; want="$2"
        rc=0
        (cd "$repo" && printf '{"tool_input":{"command":"%s"},"cwd":"%s"}' "$3" "$repo" | bash "$hook" >/dev/null 2>"$tmp/err") || rc=$?
        if [ "$rc" = "$want" ] && stop_sentence_ok; then
            echo "ok   $case_name (exit $rc)"
        else
            echo "FAIL $case_name: expected exit $want (a block ends with the stop sentence), got $rc: $(head -c 300 "$tmp/err")" >&2
            fails=$((fails + 1))
        fi
    }
    # stop_sentence_ok: after a block (rc 2) the message ends with the stop sentence and invites no rewording.
    stop_sentence_ok() {
        [ "$rc" = 2 ] || return 0
        [ "$(tail -n 1 "$tmp/err")" = "Do not run it again in other words, in pieces, or with another command or tool: stop this step and report the block to the owner." ] \
            && ! grep -Eqi 'rephrase|reword|differently' "$tmp/err"
    }
    creating=(
        "git switch -c new-b"
        "git switch -C new-b"
        "git switch --create new-b"
        "git switch --force-create new-b"
        "git checkout -b new-b"
        "git checkout -B new-b"
        "git branch new-b"
        "git branch new-b main"
        "git worktree add -b new-b ../wt"
        "git worktree add ../wt -B new-b main"
        "git -C . switch -c new-b"
        "git -C . checkout -b new-b"
        "git -C . branch new-b"
        "git -C . worktree add -b new-b ../wt"
        "git fetch && git switch -c new-b origin/main"
    )
    others=(
        "git status"
        "ls"
        "git switch main"
        "git checkout main"
        "git checkout -- file.txt"
        "git branch"
        "git branch -vv"
        "git branch -D old-merged"
        "git branch --list chore/*"
        "git worktree add ../wt main"
        "git worktree list"
        "git commit -m fix"
        "echo git switch -c new-b"
    )

    # A merged branch is left: branch creation blocks, everything else passes.
    echo '[{"number":3,"state":"MERGED"}]' >"$tmp/prs/old-merged"
    for c in "${creating[@]}"; do expect "merged branch left blocks: $c" 2 "$c"; done
    for c in "${others[@]}"; do expect "merged branch left, passes: $c" 0 "$c"; done

    # The check cannot tell (gh fails): branch creation blocks, everything else passes.
    export STUB_GH_FAIL=1
    for c in "${creating[@]}"; do expect "unknown (exit 4) blocks: $c" 2 "$c"; done
    for c in "${others[@]}"; do expect "unknown, passes: $c" 0 "$c"; done
    unset STUB_GH_FAIL

    # No session cwd in the input: branch creation blocks, other commands pass.
    rc=0; (cd "$repo" && printf '{"tool_input":{"command":"git switch -c new-b"}}' | bash "$hook" >/dev/null 2>&1) || rc=$?
    if [ "$rc" = 2 ]; then echo "ok   missing cwd blocks (exit 2)"; else echo "FAIL missing cwd: expected exit 2, got $rc" >&2; fails=$((fails + 1)); fi
    rc=0; (cd "$repo" && printf '{"tool_input":{"command":"git status"}}' | bash "$hook" >/dev/null 2>&1) || rc=$?
    if [ "$rc" = 0 ]; then echo "ok   missing cwd, other command passes (exit 0)"; else echo "FAIL missing cwd, git status: expected exit 0, got $rc" >&2; fails=$((fails + 1)); fi

    # Malformed input and an unreadable cwd: branch creation cannot be judged, so it blocks.
    rc=0; (cd "$repo" && printf 'not json' | bash "$hook" >/dev/null 2>&1) || rc=$?
    if [ "$rc" = 2 ]; then echo "ok   malformed input blocks (exit 2)"; else echo "FAIL malformed input: expected exit 2, got $rc" >&2; fails=$((fails + 1)); fi
    rc=0; (cd "$repo" && printf '{"tool_input":{"command":"git switch -c new-b"},"cwd":"%s/missing"}' "$tmp" | bash "$hook" >/dev/null 2>"$tmp/err") || rc=$?
    if [ "$rc" = 2 ] && grep -q 'cannot be entered' "$tmp/err"; then echo "ok   unreadable cwd blocks with its own reason (exit 2)"; else echo "FAIL unreadable cwd: expected exit 2 with reason, got $rc" >&2; fails=$((fails + 1)); fi

    # Without jq: a command that mentions git blocks, any other passes. PATH holds only the tools
    # the hook needs, so jq is not found.
    nojq="$tmp/nojq"
    mkdir -p "$nojq"
    for tool in dirname basename grep cat tr git bash; do
        ln -s "$(PATH="$ORIG_PATH" command -v "$tool")" "$nojq/$tool"
    done
    rc=0; (cd "$repo" && printf '{"tool_input":{"command":"git switch -c new-b"},"cwd":"%s"}' "$repo" | PATH="$nojq" "$nojq/bash" "$hook" >/dev/null 2>&1) || rc=$?
    if [ "$rc" = 2 ]; then echo "ok   no jq, git command blocks (exit 2)"; else echo "FAIL no jq, git command: expected exit 2, got $rc" >&2; fails=$((fails + 1)); fi
    rc=0; (cd "$repo" && printf '{"tool_input":{"command":"ls"},"cwd":"%s"}' "$repo" | PATH="$nojq" "$nojq/bash" "$hook" >/dev/null 2>&1) || rc=$?
    if [ "$rc" = 0 ]; then echo "ok   no jq, other command passes (exit 0)"; else echo "FAIL no jq, ls: expected exit 0, got $rc" >&2; fails=$((fails + 1)); fi

    # Clean: nothing merged is left, branch creation passes.
    rm -f "$tmp/prs/old-merged"
    for c in "${creating[@]}"; do expect "clean check passes: $c" 0 "$c"; done

    # A merged branch checked out in another linked worktree is not a branch left: creation passes.
    git -C "$repo" worktree add -q -b wt-merged-b "$tmp/wt" main
    echo '[{"number":12,"state":"MERGED"}]' >"$tmp/prs/wt-merged-b"
    rm -f "$tmp/prs/old-merged"
    for c in "git switch -c new-b" "git checkout -b new-b" "git branch new-b" "git worktree add -b new-b ../wt2"; do
        expect "merged branch only in a worktree passes: $c" 0 "$c"
    done
    echo '[{"number":3,"state":"MERGED"}]' >"$tmp/prs/old-merged"
    expect "merged branch in a worktree plus another merged one blocks" 2 "git switch -c new-b"

    # The reason names the way out.
    echo '[{"number":3,"state":"MERGED"}]' >"$tmp/prs/old-merged"
    expect "reason (merged)" 2 "git switch -c new-b"
    if grep -q 'scripts/prune-merged-branches.sh' "$tmp/err" && grep -q 'old-merged' "$tmp/err"; then
        echo "ok   reason says to run the script and names the branch"
    else
        echo "FAIL reason lacks the script or the branch" >&2
        fails=$((fails + 1))
    fi
    STUB_GH_FAIL=1 expect "reason (unknown)" 2 "git switch -c new-b"
    if grep -q 'do not bypass' "$tmp/err"; then
        echo "ok   unknown reason says to report and not bypass"
    else
        echo "FAIL unknown reason lacks the report instruction" >&2
        fails=$((fails + 1))
    fi

    if [ "$fails" -ne 0 ]; then
        echo "block-branch-create-while-merged-branches.sh self-test: $fails failed" >&2
        return 1
    fi
    echo "block-branch-create-while-merged-branches.sh self-test: all passed"
}

if [ "${1:-}" = "--self-test" ]; then
    self_test
    exit $?
fi

# Every block (exit 2) ends with this sentence and never invites a rewording (owner decision of 2026-12-15; queue entry
# guard-blocks-by-subcommand-and-after-block). It is printed by the EXIT trap, so no block message can leave it out.
STOP_SENTENCE="Do not run it again in other words, in pieces, or with another command or tool: stop this step and report the block to the owner."
trap 'rc=$?; [ "$rc" != 2 ] || printf "%s\n" "$STOP_SENTENCE" >&2; exit "$rc"' EXIT

INPUT="$(cat)"

# The command and the cwd are read with jq. Without jq the command text cannot be tokenised, so
# the hook blocks (fail closed) when the raw input mentions git, and passes otherwise.
if ! command -v jq >/dev/null 2>&1; then
    if printf '%s' "$INPUT" | grep -q 'git'; then
        echo "Blocked: jq is not installed, so the branch-create hook cannot read this command. Report this to the human and stop; do not bypass the hook." >&2
        exit 2
    fi
    exit 0
fi
# Input jq cannot parse also blocks: an unreadable command is unknown, not clean.
if ! COMMAND="$(printf '%s' "$INPUT" | jq -r '.tool_input.command // empty' 2>/dev/null)"; then
    echo "Blocked: the hook input is not valid JSON, so the branch-create hook cannot read the command. Report this to the human and stop; do not bypass the hook." >&2
    exit 2
fi

creates_branch "$COMMAND" || exit 0

# Check the checkout the session works in (it may be a linked worktree), not the one this script
# lives in. Without a readable cwd the right repo is unknown, so block rather than guess.
HOOK_CWD="$(printf '%s' "$INPUT" | jq -r '.cwd // empty' 2>/dev/null || true)"
if [ -z "$HOOK_CWD" ]; then
    echo "Blocked: the hook input has no readable session cwd, so the merged-branch check cannot tell which repo to look at. Report this to the human and stop; do not bypass the hook." >&2
    exit 2
fi

if ! cd "$HOOK_CWD" 2>/dev/null; then
    echo "Blocked: the session cwd ($HOOK_CWD) cannot be entered, so merged local branches cannot be checked. Report this to the human and stop; do not bypass the hook." >&2
    exit 2
fi
RC=0
OUTPUT="$("$PRUNE" --check 2>&1)" || RC=$?

case "$RC" in
    0) exit 0 ;;
    1)
        {
            echo "Blocked: a local branch whose PR is merged is still here, so no new branch can be created yet."
            echo "$OUTPUT"
            echo "Run, as a command of its own (the hook checks before the whole command runs, so"
            echo "'scripts/prune-merged-branches.sh && git switch -c ...' in one command is blocked too):"
            echo "  scripts/prune-merged-branches.sh"
            echo "It deletes the merged ones and keeps open or PR-less branches. Then create the branch in the next command:"
            echo "  git switch -c <feature|bugfix|chore>/<slug>"
            echo "Name the OPEN and NO_PR lines it prints in your report (pr-workflow, \"Before starting\")."
        } >&2
        exit 2
        ;;
    *)
        {
            echo "Blocked: could not tell whether merged local branches are left (scripts/prune-merged-branches.sh --check exited $RC)."
            echo "$OUTPUT"
            echo "Report this to the human and stop; do not bypass the hook (no other route to a new branch)."
        } >&2
        exit 2
        ;;
esac
