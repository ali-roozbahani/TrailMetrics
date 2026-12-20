#!/usr/bin/env bash
# Claude Code PreToolUse hook. Fires before every Bash tool call; we only care
# about ones that look like `git push`. If the local gate hasn't been run and
# passed, block the push so the agent fixes things locally instead of pushing
# broken code and looping against GitHub CI.
#
# Wire format verified 2026-09-28 against the Claude Code hooks reference
# (https://code.claude.com/docs/en/hooks): stdin is a JSON object with the
# shell command at `.tool_input.command`; exit 0 = no decision (normal
# permission flow), exit 2 = block, with stderr fed back to Claude as the reason.
# Registered in .claude/settings.json under PreToolUse with matcher "Bash".
#
# The epic exception (owner decision of 2026-12-12, W4 of docs/epics/workflow-speed-and-rules.md). Without the gate's
# pass marker, one push is allowed: the integration branch of an epic, `feature/epic/<slug>`, while its final gate runs.
# All of these must hold (epic_gate_running): that branch is checked out; `.gate-running` in the git dir names HEAD and a
# live scripts/pre-push-check.sh process (the gate writes it only once its repo checks, self-tests and static checks have
# passed for that commit); and the command is a plain `git push [-u] origin <that branch>`, or a plain `gh pr create`
# with `--draft`. The review of HEAD is required as for every push. GitHub does not merge a draft, and `gh pr ready` is
# blocked here until the gate has passed on HEAD, so a PR whose gate runs or is red cannot be merged.
#
# The project's settings (config/workflow/project.json, read with scripts/lib/project-config.sh) have to be readable for a
# push, a PR creation and `gh pr ready`; they give the reviewer's name for the message.

set -euo pipefail

self_test() {
    local hook tmp fails=0 case_name want rc repo sha other
    hook="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
    tmp="$(mktemp -d)"
    trap 'rm -rf -- "$tmp"' RETURN
    export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null HOME="$tmp"

    # mkrepo <name> <gh|other|none>: a repo with one commit and the given credential helper.
    mkrepo() {
        repo="$tmp/$1"
        git init -q "$repo"
        git -C "$repo" config user.email t@example.com
        git -C "$repo" config user.name t
        if [ "$2" = gh ]; then
            git -C "$repo" config --add credential.helper '!gh auth git-credential'
        elif [ "$2" = other ]; then
            git -C "$repo" config --add credential.helper osxkeychain
        fi
        # The settings of another project (reviewer demo-reviewer), so that a name left in the code is found.
        mkdir -p "$repo/config/workflow"
        cp "$(dirname "$hook")/../check-workflow-config-fixtures/project/project.json" "$repo/config/workflow/project.json"
        git -C "$repo" commit -q --allow-empty -m init
        sha="$(git -C "$repo" rev-parse HEAD)"
        other="$(printf '%040d' 1)"
    }
    # marker: the gate's pass marker for the commit in $sha (one line, as gate_finish_full writes it);
    # raw_marker <printf format> [<args>]: a marker with exactly these bytes.
    marker() { printf '%s\n' "$sha" > "$(git -C "$repo" rev-parse --path-format=absolute --git-path .pre-push-check-passed)"; }
    raw_marker() { local f="$1"; shift; printf "$f" "$@" > "$(git -C "$repo" rev-parse --path-format=absolute --git-path .pre-push-check-passed)"; }
    verdict() { printf '%s\n' "$1" > "$(git -C "$repo" rev-parse --path-format=absolute --git-path .review-verdict)"; }
    # expect <name> <want exit> <command>: run the hook in $repo and compare its own exit code.
    expect() {
        case_name="$1"; want="$2"
        rc=0
        (cd "$repo" && printf '{"tool_input":{"command":"%s"},"cwd":"%s"}' "$3" "$repo" | bash "$hook" >/dev/null 2>"$tmp/err") || rc=$?
        if [ "$rc" = "$want" ] && last_line_ok; then
            echo "ok   $case_name (exit $rc)"
        else
            echo "FAIL $case_name: expected exit $want (a block ends with one of the two last lines), got $rc: $(head -c 300 "$tmp/err")" >&2
            fails=$((fails + 1))
        fi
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
    # expect_cmd <name> <want exit> <command>: as expect, with the input built by jq, for a command with newlines or quotes.
    expect_cmd() {
        case_name="$1"; want="$2"
        rc=0
        (cd "$repo" && jq -n --arg c "$3" --arg d "$repo" '{tool_input:{command:$c},cwd:$d}' | bash "$hook" >/dev/null 2>"$tmp/err") || rc=$?
        if [ "$rc" = "$want" ] && last_line_ok; then
            echo "ok   $case_name (exit $rc)"
        else
            echo "FAIL $case_name: expected exit $want (a block ends with one of the two last lines), got $rc: $(head -c 300 "$tmp/err")" >&2
            fails=$((fails + 1))
        fi
    }
    says() { # says <name> <text>: the last message holds it
        if grep -qF -- "$2" "$tmp/err"; then echo "ok   $1"; else echo "FAIL $1: no '$2' in: $(head -c 300 "$tmp/err")" >&2; fails=$((fails + 1)); fi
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

    mkrepo plain gh;          expect "non-push command passes" 0 "git status"
    mkrepo nohelper none;     marker; verdict "$sha APPROVE"; expect "no credential helper blocks" 2 "git push"
                              form_is "the credential block has no allowed form" stop
    mkrepo wronghelper other; marker; verdict "$sha APPROVE"; expect "wrong credential helper blocks" 2 "git push"
    mkrepo nomarker gh;       verdict "$sha APPROVE"; expect "no gate marker blocks" 2 "git push"
                              form_is "the gate block names the gate as its allowed form" allowed "scripts/pre-push-check.sh as a command of its own"
                              says "the gate block says to run the gate again" "Run the gate again."
    # The marker is bound to the commit (queue entry push-hook-marker-and-block-message, 394): no time is compared.
    mkrepo samesec gh;        marker; git -C "$repo" commit -q --allow-empty -m next
    touch -t 203001010000 "$repo/.git/.pre-push-check-passed"
    sha="$(git -C "$repo" rev-parse HEAD)"; verdict "$sha APPROVE"
    expect "a commit in the same second as the marker (the marker newer than it) blocks" 2 "git push"
    says "a marker of the old commit says to run the gate again" "Run the gate again."
    # HEAD moved during the gate: the gate wrote no marker for the new HEAD (pre-push-check.sh's own self-test), and the
    # marker of the commit it checked does not cover the new one.
    mkrepo moved gh;          marker; git -C "$repo" commit -q --allow-empty -m moved
    sha="$(git -C "$repo" rev-parse HEAD)"; verdict "$sha APPROVE"; expect "HEAD moved during the gate: the push of the new HEAD blocks" 2 "git push"
    rm "$repo/.git/.pre-push-check-passed"; expect "HEAD moved during the gate, the marker removed: blocks" 2 "git push"
    mkrepo markerok gh;       marker; verdict "$sha APPROVE"; expect "a marker that is exactly HEAD's SHA passes" 0 "git push"
    mkrepo markerother gh;    raw_marker '%s\n' "$other"; verdict "$sha APPROVE"; expect "a marker with another SHA blocks" 2 "git push"
    mkrepo markerempty gh;    raw_marker ''; verdict "$sha APPROVE"; expect "an empty marker (the old format) blocks" 2 "git push"
                              says "an empty marker says to run the gate again" "Run the gate again."
    mkrepo markergarbage gh;  raw_marker 'passed\n'; verdict "$sha APPROVE"; expect "a garbage marker blocks" 2 "git push"
    mkrepo markerspace gh;    raw_marker '%s \n' "$sha"; verdict "$sha APPROVE"; expect "a marker of HEAD's SHA with a trailing space blocks" 2 "git push"
    mkrepo markerline gh;     raw_marker '%s\n\n' "$sha"; verdict "$sha APPROVE"; expect "a marker of HEAD's SHA with an extra line blocks" 2 "git push"
    mkrepo markertwo gh;      raw_marker '%s\n%s\n' "$sha" "$sha"; verdict "$sha APPROVE"; expect "a marker of HEAD's SHA twice blocks" 2 "git push"
    mkrepo markernonl gh;     raw_marker '%s' "$sha"; verdict "$sha APPROVE"; expect "a marker of HEAD's SHA without its newline blocks" 2 "git push"
    mkrepo markerupper gh;    raw_marker '%s\n' "$(printf '%s' "$sha" | tr a-f A-F)"; verdict "$sha APPROVE"; expect "a marker of HEAD's SHA in capitals blocks" 2 "git push"
    mkrepo norecord gh;       marker; expect "no verdict record blocks" 2 "git push"
                              form_is "the review block names the review as its allowed form" allowed "scripts/local-review-record-verdict.sh"
    # A push named only as text (the second false positive of 2026-12-20): a Python heredoc doing exact text replacements
    # in this hook, whose replaced text quotes the hook's old message. It is still blocked, and its allowed form for text
    # names the Edit and Write tools.
    mkrepo heredoc gh
    expect_cmd "a heredoc edit that quotes a push in its text blocks" 2 "python3 - <<'EOF'
p='scripts/claude-hooks/block-git-push.sh'
s=open(p).read()
s=s.replace('        echo \"Then push with: git push -u origin <branch>   (alone, or with a suffix such as 2>&1 | tail -5)\"\n', '')
open(p,'w').write(s)
EOF"
    form_is "the heredoc block names the Edit and Write tools for text" allowed "the Edit or Write tool for the file's text"
    mkrepo otherrec gh;       marker; verdict "$other APPROVE"; expect "verdict for another SHA blocks" 2 "git push"
    mkrepo changes gh;        marker; verdict "$sha CHANGES"; expect "CHANGES blocks" 2 "git push"
    mkrepo malformed gh;      marker; verdict "$sha MAYBE"; expect "malformed record blocks" 2 "git push"
    mkrepo approve gh;        marker; verdict "$sha APPROVE"; expect "APPROVE passes" 0 "git push -u origin x"
    mkrepo escalate gh;       marker; verdict "$sha ESCALATE_TO_HUMAN"; expect "ESCALATE_TO_HUMAN passes" 0 "git -C . push"
    # The verdict is recorded before the full gate (which refuses to start without it), so it is older than the marker.
    mkrepo order gh;          verdict "$sha APPROVE"; sleep 1; marker; expect "verdict older than marker passes" 0 "git push"

    # The settings: the reviewer's name in the message; unreadable ones block what this hook checks and nothing else.
    local mode settings
    mkrepo named gh;          marker; expect "no verdict blocks in another project" 2 "git push"
                              says "the message names the settings' reviewer" "no local demo-reviewer verdict"
    for mode in missing empty malformed; do
        mkrepo "settings-$mode" gh; marker; verdict "$sha APPROVE"; settings="$repo/config/workflow/project.json"
        case "$mode" in missing) rm "$settings" ;; empty) : > "$settings" ;; malformed) echo '{' > "$settings" ;; esac
        for cmd in "git push" "gh pr create --base main --body-file b.md" "gh pr ready 12"; do
            expect "settings $mode: $cmd blocks" 2 "$cmd"
            says "settings $mode: the reason of $cmd names the file" "config/workflow/project.json"
            form_is "settings $mode: the block of $cmd has no allowed form" stop
        done
        expect "settings $mode: another command passes" 0 "ls"
        expect "settings $mode: the repair of the file passes" 0 "git checkout -- config/workflow/project.json"
        expect "settings $mode: gh pr ready --undo passes" 0 "gh pr ready 12 --undo"
    done
    # A command that is no push starts no reader.
    mkrepo counted gh;        marker; verdict "$sha APPROVE"; mkdir -p "$tmp/count"
    printf '#!/bin/bash\necho read >> "%s"\nexec "%s" "$@"\n' "$tmp/count/log" "$(command -v python3)" > "$tmp/count/python3"; chmod +x "$tmp/count/python3"; : > "$tmp/count/log"
    PATH="$tmp/count:$PATH" expect "a harmless command with a counted reader" 0 "git status"
    if [ ! -s "$tmp/count/log" ]; then echo "ok   a harmless command does not read the settings"; else echo "FAIL a harmless command read the settings" >&2; fails=$((fails + 1)); fi
    PATH="$tmp/count:$PATH" expect "a push with a counted reader" 0 "git push"
    if [ "$(grep -c read "$tmp/count/log")" = 1 ]; then echo "ok   a push reads the settings once"; else echo "FAIL a push did not read the settings once" >&2; fails=$((fails + 1)); fi
    # A copy of the hook without the reader blocks the push, with the exit code that blocks.
    local hook_here="$hook"
    mkdir -p "$tmp/alone/claude-hooks"; cp "$hook" "$tmp/alone/claude-hooks/"; hook="$tmp/alone/claude-hooks/$(basename "$hook")"
    expect "without the reader a push blocks" 2 "git push"
    says "without the reader the reason names the file" "config/workflow/project.json"
    expect "without the reader another command passes" 0 "git status"
    hook="$hook_here"

    # The epic exception. A stand-in for the running gate: a script named pre-push-check.sh that sleeps.
    local gate_pid dead_pid epic=feature/epic/demo
    mkdir -p "$tmp/fake" && printf '#!/bin/bash\nwhile :; do sleep 0.2; done\n' > "$tmp/fake/pre-push-check.sh"
    bash "$tmp/fake/pre-push-check.sh" & gate_pid=$!
    # running <head> <pid>: the gate's note
    running() { echo "$1 $2" > "$(git -C "$repo" rev-parse --path-format=absolute --git-path .gate-running)"; }
    # epicrepo <name>: a reviewed epic branch whose final gate runs
    epicrepo() { mkrepo "$1" gh; git -C "$repo" switch -q -c "$epic"; verdict "$sha ESCALATE_TO_HUMAN"; running "$sha" "$gate_pid"; }
    epicrepo e-push;  expect "epic, gate running: the push passes" 0 "git push -u origin $epic"
                      expect "epic, gate running: the push with an output suffix passes" 0 "git push -u origin $epic 2>&1 | tail -3"
                      expect "epic, gate running: a draft PR passes" 0 "gh pr create --draft --base main --title x --body-file b.md"
                      expect "epic, gate running: a draft PR with a real title passes" 0 "gh pr create --draft --base main --title 'feat(theme): x & y; z' --body-file b.md"
                      expect "epic, gate running: a PR without --draft blocks" 2 "gh pr create --base main --title x --body-file b.md"
                      expect "epic, gate running: --draft inside the title is not the flag" 2 "gh pr create --base main --title 'x --draft y' --body-file b.md"
                      expect "epic, gate running: a command after a quoted title blocks" 2 "gh pr create --draft --title 'x'; git push origin main"
                      expect "epic, gate running: a draft PR that names the epic branch passes" 0 "gh pr create --draft --base main --head $epic --title x --body-file b.md"
                      expect "epic, gate running: a draft PR of a longer branch name blocks" 2 "gh pr create --draft --base main --head $epic-two --title x"
                      expect "epic, gate running: a draft PR of another branch blocks" 2 "gh pr create --draft --head other --base main"
                      expect "epic, gate running: a bare push blocks" 2 "git push"
                      expect "epic, gate running: a push of another branch blocks" 2 "git push -u origin chore/other"
                      expect "epic, gate running: a forced push blocks" 2 "git push --force origin $epic"
                      expect "epic, gate running: a second command blocks" 2 "git push -u origin $epic && git push origin main"
                      expect "epic, gate running: ending the draft blocks" 2 "gh pr ready 12"
                      expect "epic, gate running: making a draft again passes" 0 "gh pr ready 12 --undo"
    epicrepo e-noreview; verdict "$other APPROVE"; expect "epic, gate running: no review of HEAD blocks" 2 "git push -u origin $epic"
    epicrepo e-changes;  verdict "$sha CHANGES"; expect "epic, gate running: a CHANGES review blocks" 2 "git push -u origin $epic"
    epicrepo e-nonote;   rm "$repo/.git/.gate-running"; expect "epic, no gate running: blocks" 2 "git push -u origin $epic"
    epicrepo e-other;    running "$other" "$gate_pid"; expect "epic, the gate runs on another commit: blocks" 2 "git push -u origin $epic"
    epicrepo e-notgate;  running "$sha" "$$"; expect "epic, the process is no gate: blocks" 2 "git push -u origin $epic"
    epicrepo e-garbage;  running "$sha" "x 1"; expect "epic, a malformed note: blocks" 2 "git push -u origin $epic"
    epicrepo e-branch;   git -C "$repo" switch -q -c chore/demo-s1; expect "another branch, gate running: blocks" 2 "git push -u origin chore/demo-s1"
    sleep 0 & dead_pid=$!; wait "$dead_pid"
    epicrepo e-dead;     running "$sha" "$dead_pid"; expect "epic, the gate has ended: blocks" 2 "git push -u origin $epic"
    epicrepo e-ready;    rm "$repo/.git/.gate-running"; marker; expect "epic, the gate passed: ending the draft passes" 0 "gh pr ready 12"
                         expect "epic, the gate passed: a PR that is no draft passes" 0 "gh pr create --base main --title x --body-file b.md"
    kill "$gate_pid" 2>/dev/null; wait "$gate_pid" 2>/dev/null || true

    # The shared corpus, in the state "nothing allowed yet" (no marker, no review): `push` lines must
    # block, `nopush` lines must pass. require-local-review.sh runs the same file.
    local corpus kind cmd line n=0
    corpus="$(dirname "$hook")/push-commands-fixtures/corpus"
    mkrepo corpus gh
    while IFS= read -r line || [ -n "$line" ]; do
        [ -n "$line" ] || continue
        kind="${line%% *}"; cmd="${line#* }"; n=$((n + 1))
        if [ "$kind" = push ]; then want=2; else want=0; fi
        rc=0
        jq -n --arg c "$cmd" --arg d "$repo" '{tool_input:{command:$c},cwd:$d}' | bash "$hook" >/dev/null 2>"$tmp/err" || rc=$?
        if [ "$rc" = "$want" ] && last_line_ok; then
            echo "ok   corpus $kind: $cmd (exit $rc)"
        else
            echo "FAIL corpus $kind: $cmd: expected exit $want, got $rc" >&2
            fails=$((fails + 1))
        fi
    done < "$corpus"
    [ "$n" -gt 0 ] || { echo "FAIL the corpus $corpus is empty or missing" >&2; fails=$((fails + 1)); }

    if [ "$fails" -ne 0 ]; then
        echo "block-git-push.sh self-test: $fails failed" >&2
        return 1
    fi
    echo "block-git-push.sh self-test: all passed"
}

if [ "${1:-}" = "--self-test" ]; then
    self_test
    exit $?
fi

# Every block (exit 2) ends with exactly one of two last lines and never invites a rewording (owner decisions of
# 2026-12-15, queue entry guard-blocks-by-subcommand-and-after-block, and of 2026-12-20, queue entry
# push-hook-marker-and-block-message). A block that really has an allowed form sets ALLOWED_FORMS, one form per line: the
# trap prints each as `Allowed form: <form>` and then ALLOWED_SENTENCE. Every other block ends with STOP_SENTENCE and has
# no `Allowed form:` line. Both are printed by the EXIT trap, so no block message can leave its last line out.
STOP_SENTENCE="Do not run it again in other words, in pieces, or with another command or tool: stop this step and report the block to the owner."
ALLOWED_SENTENCE="Use only the form named above; any other form of this command (other words, pieces, another command or tool) is not allowed, and if that form does not fit, stop this step and report the block to the owner."
# The form a push block has when the command only holds a push or a PR creation as text and runs none: the hook reads
# command text, so a search pattern or a file's text that names a push is matched like a push.
TEXT_FORM="when this command only holds a push or a PR creation as text and runs none (a file's text, a search pattern): the Edit or Write tool for the file's text, the Grep tool for a search."
ALLOWED_FORMS=""
trap 'rc=$?; if [ "$rc" = 2 ]; then if [ -n "$ALLOWED_FORMS" ]; then printf "%s\n" "$ALLOWED_FORMS" | sed "s/^/Allowed form: /"; printf "%s\n" "$ALLOWED_SENTENCE"; else printf "%s\n" "$STOP_SENTENCE"; fi >&2; fi; exit "$rc"' EXIT

INPUT="$(cat)"

# jq handles escaped quotes inside the command (e.g. `git commit -m \"x\" && git push`).
# Without jq, fall back to scanning the raw JSON: it may over-match, which blocks
# rather than lets a push through.
if command -v jq >/dev/null 2>&1 && COMMAND="$(printf '%s' "$INPUT" | jq -r '.tool_input.command // empty' 2>/dev/null)"; then
    :
else
    COMMAND="$INPUT"
fi

# Only act on git push and gh pr create; let every other command through untouched. Quotes are
# dropped first (`git "push"`, `bash -c 'git push'`), and any run of global options (`-C <dir>`,
# `-c k=v`, `--git-dir=<dir>`, `-R <repo>`) may sit before the subcommand, but another word may not
# (`git log --grep push` is not a push). Only the global options that take a separate value
# (VALUE_OPTS) consume the next word, so `git --no-pager log --grep push` is not a push either; a
# `git` right after `=` is an option's value, not a command (`git log --grep="git push"`).
# scripts/claude-hooks/push-commands-fixtures/corpus holds the commands both this hook and
# require-local-review.sh must decide the same way.
VALUE_OPTS='(-C|-c|--git-dir|--work-tree|--namespace|--config-env|--super-prefix|-R|--repo|--hostname)'
OPTS="([[:space:]]+${VALUE_OPTS}[[:space:]]+[^[:space:]]+|[[:space:]]+-[^[:space:]]+)*"
PUSH_RE="(^|[^[:alnum:]_=-])(git${OPTS}[[:space:]]+push|gh${OPTS}[[:space:]]+pr[[:space:]]+create)([^[:alnum:]_-]|\$)"
# `gh pr ready` ends a draft: it needs the gate's pass marker and the review like a push, with no exception. `--undo`
# makes a draft again and is let through.
READY_RE="(^|[^[:alnum:]_=-])gh${OPTS}[[:space:]]+pr[[:space:]]+ready([^[:alnum:]_-]|\$)"
STRIPPED="$(printf '%s\n' "$COMMAND" | tr -d "\"'")"
IS_READY=false
if printf '%s\n' "$STRIPPED" | grep -qE "$READY_RE" && ! printf '%s\n' "$STRIPPED" | grep -qE '[[:space:]]--undo([[:space:]]|$)'; then
    IS_READY=true
fi
if [ "$IS_READY" = false ] && ! printf '%s\n' "$STRIPPED" | grep -qE "$PUSH_RE"; then
    exit 0
fi

# Check the checkout the push runs from (the session's cwd, which may be a linked
# worktree), not the one this script lives in. Fall back to this script's checkout
# when the cwd isn't inside a git work tree.
HOOK_CWD="$(printf '%s' "$INPUT" | jq -r '.cwd // empty' 2>/dev/null || true)"
REPO_ROOT="$(git -C "${HOOK_CWD:-$PWD}" rev-parse --show-toplevel 2>/dev/null \
    || { cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd; })"

# The project's settings, read only here, where a push, a PR creation or `gh pr ready` is decided: settings that cannot be
# read block it, and every other command has passed above without them, the repair of that file included.
READER="$(dirname "${BASH_SOURCE[0]}")/../lib/project-config.sh"
# shellcheck source=/dev/null
if ! { [ -f "$READER" ] && . "$READER" && project_config_load "$REPO_ROOT" && REVIEWER="$(project_config_get reviewer_agent)"; } 2>/dev/null; then
    SETTINGS_PROBLEM="${PROJECT_CONFIG_REASON:-$READER cannot be read}"
    echo "Blocked: the project's settings (config/workflow/project.json) in $REPO_ROOT cannot be used: ${SETTINGS_PROBLEM#config/workflow/project.json: }. Repair that file, then push." >&2
    exit 2
fi

# Pushes must authenticate with the machine token through `gh` only (agent-loop section 5,
# Decision 1 of the agentic-dev-loop plan). git asks credential helpers in config order
# (system, global, local), and an empty value resets the list so far, so the keychain helper
# of the system config would otherwise answer first with the human's login. Compute the
# effective list the way git does and block unless it is exactly the gh helper. Only helper
# names from the config are read and printed, never a credential or an environment value.
GH_HELPER='!gh auth git-credential'
HELPERS=()
while IFS= read -r helper || [ -n "$helper" ]; do
    if [ -z "$helper" ]; then
        HELPERS=()
    else
        HELPERS+=("$helper")
    fi
done < <(git -C "$REPO_ROOT" config --get-all credential.helper 2>/dev/null || true)

if [ "${#HELPERS[@]}" -ne 1 ] || [ "${HELPERS[0]}" != "$GH_HELPER" ]; then
    {
        echo "Blocked: git could use a credential other than the machine token for this push."
        echo "The effective credential.helper list must be exactly one entry: $GH_HELPER"
        echo "Effective list (${#HELPERS[@]} entries):"
        for helper in "${HELPERS[@]+"${HELPERS[@]}"}"; do
            echo "  $helper"
        done
        echo "The owner's fix, in this checkout: remove the local helper entries, then reset the inherited list and add gh:"
        echo "  git config --local --unset-all credential.helper"
        echo "  git config --local --add credential.helper ''"
        echo "  git config --local --add credential.helper '$GH_HELPER'"
    } >&2
    exit 2
fi

GATE_SCRIPT="$REPO_ROOT/scripts/pre-push-check.sh"
# Same resolution as pre-push-check.sh: .git/ in the main checkout,
# .git/worktrees/<name>/ in a linked worktree. Exit 2 on failure: exit 1 wouldn't block.
MARKER="$(git -C "$REPO_ROOT" rev-parse --path-format=absolute --git-path .pre-push-check-passed 2>/dev/null)" || {
    echo "Blocked: could not locate the pre-push marker for $REPO_ROOT." >&2
    exit 2
}

# epic_gate_running: 0 when the epic exception of the header holds for this command, else prints why not and returns 1.
epic_gate_running() {
    local branch file head pid extra rest
    [ "$IS_READY" = false ] || { echo "a draft is ended only after the gate has passed"; return 1; }
    branch="$(git -C "$REPO_ROOT" symbolic-ref --quiet --short HEAD 2>/dev/null)" || { echo "HEAD is not on a branch"; return 1; }
    [[ "$branch" =~ ^feature/epic/[A-Za-z0-9._-]+$ ]] || { echo "$branch is not an epic's integration branch"; return 1; }
    file="$(git -C "$REPO_ROOT" rev-parse --path-format=absolute --git-path .gate-running 2>/dev/null)" || return 1
    [ -f "$file" ] || { echo "no full gate is running its long steps here"; return 1; }
    read -r head pid extra < "$file" || true
    [ -z "$extra" ] && [[ "$pid" =~ ^[0-9]+$ ]] && [ "$head" = "$(git -C "$REPO_ROOT" rev-parse HEAD 2>/dev/null)" ] \
        || { echo "the running gate is not on HEAD"; return 1; }
    kill -0 "$pid" 2>/dev/null && ps -p "$pid" -o command= 2>/dev/null | grep -qE '(^|[ /])pre-push-check\.sh( |$)' \
        || { echo "the gate that wrote the note has ended"; return 1; }
    # One plain command, so that nothing else rides on the exception. A quoted text (a PR title such as 'feat(x): y') is
    # one word here, whatever it says; one in double quotes with a `$` or a backquote stays as it is and blocks below. An
    # output suffix is allowed.
    rest="$(printf '%s' "$COMMAND" | sed -E "s/'[^']*'/QUOTED/g; s/\"[^\"\$\`]*\"/QUOTED/g" | sed -E 's/[[:space:]]+2>&1([[:space:]]*\|[[:space:]]*tail[[:space:]]+-[0-9]+)?[[:space:]]*$//; s/[[:space:]]+$//')"
    case "$rest" in
        *[\;\&\|\`\$\(\)\<\>]* | *$'\n'*) echo "the command is not one plain command"; return 1 ;;
        "git push origin $branch" | "git push -u origin $branch") return 0 ;;
        'gh pr create '*)
            rest=" $rest "
            rest="${rest/ --head $branch / }"
            case "$rest" in
                *' --head '* | *' -H '* | *' --head='* | *' --repo '* | *' --repo='* | *' -R '*) echo "the PR must be of the branch that is checked out"; return 1 ;;
                *' --draft '*) return 0 ;;
            esac
            echo "while the gate runs the PR is opened with --draft"
            return 1 ;;
    esac
    echo "while the gate runs only a plain push of $branch and a draft PR are allowed"
    return 1
}

# The gate must have passed on HEAD itself, or the epic exception holds. The gate writes the commit it checked into the
# marker, one line, and only when HEAD is still that commit at its end (gate_finish_full in pre-push-check.sh). The
# marker is valid only when it is exactly that line: 40 hex characters equal to HEAD, then a newline, nothing else. An
# empty marker, the old format (an empty file whose time was compared), extra bytes and another commit's SHA all block.
# No time is compared, so a commit made in the same second as the marker is not covered by it.
HEAD_SHA="$(git -C "$REPO_ROOT" rev-parse HEAD 2>/dev/null || true)"
MARKER_OK=false
if [[ "$HEAD_SHA" =~ ^[0-9a-f]{40}$ ]] && [ -f "$MARKER" ] && [ "$(wc -c <"$MARKER" 2>/dev/null | tr -d ' ')" = 41 ] \
    && cmp -s "$MARKER" <(printf '%s\n' "$HEAD_SHA"); then
    MARKER_OK=true
fi
EPIC_WHY_NOT=""
EPIC_RUNNING=false
if [ "$MARKER_OK" = false ]; then
    if EPIC_WHY_NOT="$(epic_gate_running)"; then EPIC_RUNNING=true; fi
fi
if [ "$EPIC_RUNNING" = false ] && [ "$MARKER_OK" = false ]; then
    {
        if [ ! -f "$MARKER" ]; then
            echo "Blocked: scripts/pre-push-check.sh has not passed on HEAD ${HEAD_SHA:0:12} in $REPO_ROOT (the checkout of the session directory): there is no pass marker. Run the gate again."
        else
            echo "Blocked: the gate's pass marker in $REPO_ROOT is not for HEAD ${HEAD_SHA:0:12} (it names another commit, is empty, has extra bytes or is in the old format). Run the gate again."
        fi
        echo "The exception for an epic whose final gate runs does not hold: $EPIC_WHY_NOT."
    } >&2
    ALLOWED_FORMS="scripts/pre-push-check.sh as a command of its own, from the clone, after the local review of HEAD (a new commit needs a new review and a new gate); then this same command, unchanged.
$TEXT_FORM"
    exit 2
fi

# The local reviewer's verdict for HEAD must be recorded and be APPROVE or ESCALATE_TO_HUMAN
# (pr-review, "Orchestrator's part"). Same file and format the gate reads
# (report_review_verdict in pre-push-check.sh): one line `<full sha> <VERDICT>` in the git dir.
# The session records it before the full gate, which refuses to start without it, so this reads only that record and
# nothing the gate writes later.
VERDICT_FILE="$(git -C "$REPO_ROOT" rev-parse --path-format=absolute --git-path .review-verdict 2>/dev/null)" || {
    echo "Blocked: could not locate the review verdict file for $REPO_ROOT." >&2
    exit 2
}
VERDICT_CONTENT=""
# A valid file is one short line; anything larger is malformed without reading it.
if [ -f "$VERDICT_FILE" ] && [ "$(wc -c <"$VERDICT_FILE" 2>/dev/null | tr -d ' ')" -le 100 ]; then
    VERDICT_CONTENT="$(LC_ALL=C tr -d '\000' <"$VERDICT_FILE" 2>/dev/null || true)"
fi
if [[ "$VERDICT_CONTENT" =~ ^([0-9a-f]{40}|[0-9a-f]{64})\ (APPROVE|CHANGES|ESCALATE_TO_HUMAN)$ ]] \
    && [ -n "$HEAD_SHA" ] && [ "${BASH_REMATCH[1]}" = "$HEAD_SHA" ] \
    && [ "${BASH_REMATCH[2]}" != "CHANGES" ]; then
    exit 0
fi
{
    echo "Blocked: no local $REVIEWER verdict of APPROVE or ESCALATE_TO_HUMAN is recorded for HEAD ${HEAD_SHA:0:12}."
    echo "A missing or malformed record, a verdict for another commit, and CHANGES all block."
} >&2
ALLOWED_FORMS="the local review of HEAD (pr-review, \"Orchestrator's part\"): scripts/local-review-prepare.sh <pr body draft>, the $REVIEWER started from the review tree it names, its reply recorded with scripts/local-review-record-verdict.sh; then this same command, unchanged.
$TEXT_FORM"
exit 2
