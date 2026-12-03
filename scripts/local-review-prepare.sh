#!/usr/bin/env bash
# Prepares the local pr-reviewer run (tm-pr-review, "Orchestrator's part", steps 1 and 2) in one
# command: fills the review input directory from git and writes the reviewer's whole message to a
# file in it, so the session pastes neither the input block nor the ~7 KB message by hand.
#
#   scripts/local-review-prepare.sh [--base <ref>] <body file>     <body file> = the draft PR description,
#                                                   ~/agent-workspace/pr-body-<slug>.md
#   scripts/local-review-prepare.sh --self-test
#
# BASE is the merge-base of HEAD and origin/main, or, with `--base <ref>`, the merge-base of HEAD and <ref>. The
# option is for the review of an epic's subtask branch (epic-orchestration, subtask-merge.md): its reviewer must see
# the subtask's own commits and diff, so <ref> is the integration branch (`feature/epic/<slug>`) that the subtask will
# be merged into, and BASE is that branch's tip once the subtask branch holds it. Without the option a subtask's
# review got the whole epic so far (the earlier subtasks' files included) and answered "cannot judge" for them. The
# protected-path classification and the rule-change script are computed against the same BASE. The review of the
# whole integration branch before the one push (and of any ordinary branch) uses no option: its base is origin/main.
#
# Run it from the repository root (`git rev-parse --show-toplevel`) after the last commit (the working tree must be
# clean). Anywhere else it refuses and names the root: the pr-reviewer started next runs from the session's working
# directory and reads the repository's files from there, so a review started in a subdirectory reads wrong paths,
# and one started inside the git directory (.git/review-input, in the first epic run) is not recorded by the
# SubagentStop hook (scripts/claude-hooks/require-local-review.sh, which records only a review run from the root).
# It writes, in
# the review input directory (`git rev-parse --git-path review-input`): head, base, branch, status,
# commits, diff, protected, rule-changes (the files the reviewer's Inputs list) and `message`, the
# output of scripts/review-task.sh --base <BASE> <body file> (SHA, BASE, INPUT_DIR and TASK, as CI's reviewer gets
# them; BASE is the one written to `base`, also with --base <ref>). It then prints the two-line prompt to give the reviewer (Agent tool, subagent_type
# pr-reviewer): `SHA:` (the SubagentStop hook reads the commit from that line) and `MESSAGE_FILE:`
# (the reviewer reads the file; tm-pr-review, "Inputs"). Exit 0 prepared, 1 refused (reason on
# stderr), 2 usage error.
#
# Bash 3.2 compatible.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SELF="$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")"
USAGE="usage: scripts/local-review-prepare.sh [--base <ref>] <body file> | --self-test"

refuse() { echo "local-review-prepare: refused: $*" >&2; exit 1; }

prepare() {
    local body="$1" against="${2:-origin/main}" sha base in rc_on_base rc status problems
    [ -f "$body" ] || refuse "the PR description draft '$body' does not exist"
    local root here gd
    if ! root="$(git rev-parse --show-toplevel 2>/dev/null)"; then
        gd="$(git rev-parse --absolute-git-dir 2>/dev/null)" || refuse "not inside a git work tree"
        # Inside the git directory (.git/review-input, say) there is no work tree: name the clone's root when it is the
        # git directory's parent (the main clone).
        if [ "$(basename "$gd")" = .git ]; then
            refuse "the working directory $PWD is inside the git directory, not in the work tree: run it from the repository root (cd $(dirname "$gd"))"
        fi
        refuse "the working directory $PWD is inside the git directory $gd, not in the work tree: run it from the repository root"
    fi
    here="$(pwd -P)"
    [ "$here" = "$root" ] || refuse "run it from the repository root (cd $root), not from $PWD: the pr-reviewer runs from the session's working directory and reads the repository's files from there"
    # CI's reviewer reads the description when its run starts, so it is final before the first push: its structure is
    # checked here, before the local review and long before the push (scripts/check-pr-description.sh).
    problems="$("$SCRIPT_DIR/check-pr-description.sh" "$body" 2>&1)" || refuse "the PR description draft is not in the form CI's reviewer reads it by:
$problems"
    git rev-parse --git-dir >/dev/null 2>&1 || refuse "not inside a git work tree"
    status="$(git status --porcelain)"
    [ -z "$status" ] || refuse "the working tree is not clean (git status --porcelain is not empty); commit first"
    sha="$(git rev-parse HEAD)"
    base="$(git merge-base HEAD "$against")" || refuse "no merge-base with $against (git fetch origin first, or name an existing branch)"
    [ "$base" != "$sha" ] || refuse "HEAD is already in $against: there is nothing to review against it"
    in="$(git rev-parse --path-format=absolute --git-path review-input)"
    mkdir -p "$in"
    rm -f -- "${in:?}/head" "${in:?}/base" "${in:?}/branch" "${in:?}/status" "${in:?}/commits" \
        "${in:?}/diff" "${in:?}/protected" "${in:?}/rule-changes" "${in:?}/message"
    echo "$sha" > "$in/head"
    echo "$base" > "$in/base"
    git rev-parse --abbrev-ref HEAD > "$in/branch"
    printf '%s' "$status" > "$in/status"
    git log --reverse --format='commit %H%n%B' --name-status "$base..$sha" > "$in/commits"
    git diff --no-color --find-renames "$base" "$sha" > "$in/diff"
    "$SCRIPT_DIR/check-protected-paths.sh" --base "$base" > "$in/protected" 2>&1
    # rule-changes: the script as it is on BASE, never the working tree's copy. If it can't be
    # read or fails, no file is written and the reviewer answers NO_VERDICT: INPUT_MISSING.
    if ! rc_on_base="$(git ls-tree --name-only "$base" scripts/check-skill-rule-changes.sh)"; then
        echo "local-review-prepare: rule-changes: cannot read $base" >&2
    elif [ -z "$rc_on_base" ]; then
        echo 'none (script not on the base)' > "$in/rule-changes"
    else
        rc="$(mktemp -d)"
        if git archive "$base" -- scripts/check-skill-rule-changes.sh scripts/check-skill-rule-changes.py \
            | tar -x -C "$rc" && bash "$rc/scripts/check-skill-rule-changes.sh" "$base" "$sha" > "$rc/out"; then
            mv -- "$rc/out" "$in/rule-changes"
        else
            echo "local-review-prepare: rule-changes: the script failed on $base" >&2
        fi
        rm -rf -- "$rc"
    fi
    "$SCRIPT_DIR/review-task.sh" --base "$base" "$body" > "$in/message.tmp"
    mv -- "$in/message.tmp" "$in/message"
    echo "prepared the review of $sha (base $base)"
    echo "input directory: $in"
    echo "message file: $in/message ($(wc -c < "$in/message" | tr -d ' ') bytes)"
    echo "The session's working directory is the repository root $root: start the reviewer from here, with no cd before it."
    echo "Start the reviewer (Agent tool, subagent_type pr-reviewer) with exactly this prompt and nothing else:"
    echo "---"
    printf 'SHA: %s\nMESSAGE_FILE: %s\n' "$sha" "$in/message"
    echo "---"
    [ -s "$in/rule-changes" ] || echo "WARNING: $in/rule-changes was not written; the reviewer will answer NO_VERDICT: INPUT_MISSING rule-changes" >&2
}

self_test() {
    local tmp fails=0 repo out rc
    tmp="$(mktemp -d)"
    trap 'rm -rf -- "$tmp"' EXIT
    export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
    check() { # check <description> <expected substring> <expected exit> <command...>
        local d="$1" want="$2" wantrc="$3"
        shift 3
        out="$("$@" 2>&1)" && rc=0 || rc=$?
        if [ "$rc" = "$wantrc" ] && printf '%s' "$out" | grep -qF -- "$want"; then
            echo "ok   $d"
        else
            echo "FAIL $d: expected exit $wantrc and '$want', got exit $rc:" >&2
            printf '%s\n' "$out" | sed 's/^/       /' >&2
            fails=$((fails + 1))
        fi
    }
    # A scratch repository with an origin, the scripts this one calls, and one commit on a branch.
    repo="$tmp/repo"
    git init -q --bare "$tmp/origin.git"
    git init -q -b main "$repo"
    git -C "$repo" config user.email t@example.com
    git -C "$repo" config user.name t
    mkdir -p "$repo/scripts" "$repo/.github"
    for f in local-review-prepare.sh review-task.sh set-pr-body.sh check-protected-paths.sh check-protected-paths.py check-pr-description.sh; do
        cp "$SCRIPT_DIR/$f" "$repo/scripts/$f"
    done
    printf '/scripts/ @owner\n' > "$repo/.github/CODEOWNERS"
    printf '# Board\n\n## Tasks\n\n### gone-task\n- Type: task\n' > "$repo/BOARD.md"
    git -C "$repo" add -A && git -C "$repo" commit -q -m base
    git -C "$repo" remote add origin "$tmp/origin.git"
    git -C "$repo" push -q origin main 2>/dev/null
    git -C "$repo" fetch -q origin
    git -C "$repo" switch -q -c chore/x
    echo hello > "$repo/a.txt"
    git -C "$repo" add -A && git -C "$repo" commit -q -m "chore: add a"
    printf '## What changed\nx\n\n## Skills/docs followed\ny\n\n## Tier 1\nz\n\n## Tier 2\nn\n\nBoard: -gone-task\n' > "$tmp/body.md"
    local sha
    sha="$(git -C "$repo" rev-parse HEAD)"
    run() { (cd "$repo" && bash scripts/local-review-prepare.sh "$@"); }
    check "prepares a clean committed branch" "SHA: $sha" 0 run "$tmp/body.md"
    local in="$repo/.git/review-input"
    check "head file holds the SHA" "$sha" 0 cat "$in/head"
    check "diff file holds the change" "+hello" 0 cat "$in/diff"
    check "protected file says unprotected" "unprotected" 0 cat "$in/protected"
    check "rule-changes file is written" "none (script not on the base)" 0 cat "$in/rule-changes"
    check "message file starts with SHA" "SHA: $sha" 0 cat "$in/message"
    check "message file carries the description" "Board: -gone-task" 0 cat "$in/message"
    check "message file carries the board record" "### gone-task" 0 cat "$in/message"
    printf 'What changed only\n\nBoard: no changes\n' > "$tmp/bad.md"
    check "a description that CI's reviewer would fault is refused" "missing heading: skills/docs followed" 1 run "$tmp/bad.md"
    check "a missing draft is refused" "refused: the PR description draft" 1 run "$tmp/none.md"
    echo dirty > "$repo/b.txt"
    check "a dirty tree is refused" "working tree is not clean" 1 run "$tmp/body.md"
    check "usage error exits 2" "usage:" 2 bash "$SELF"
    # --base: a second commit on an integration branch that the subtask branch holds; only the subtask's own commit is reviewed.
    rm "$repo/b.txt"
    git -C "$repo" switch -q -c feature/epic/e
    echo two > "$repo/two.txt"; git -C "$repo" add -A; git -C "$repo" commit -q -m "feat: earlier subtask"
    git -C "$repo" switch -q -c chore/e-s2
    echo three > "$repo/three.txt"; git -C "$repo" add -A; git -C "$repo" commit -q -m "chore: this subtask"
    check "--base reviews only the subtask's own commits" "prepared the review of $(git -C "$repo" rev-parse HEAD) (base $(git -C "$repo" rev-parse feature/epic/e))" 0 run --base feature/epic/e "$tmp/body.md"
    in="$repo/.git/review-input"
    check "--base diff holds the subtask's file" "+three" 0 cat "$in/diff"
    check "--base starts the review after the earlier subtask" "0" 0 bash -c "grep -c two.txt '$in/diff' || true"
    check "without --base the diff is against origin/main" "two.txt" 0 bash -c "cd '$repo' && bash scripts/local-review-prepare.sh '$tmp/body.md' >/dev/null && grep two.txt '$in/diff'"
    check "--base with a branch that does not exist is refused" "no merge-base with feature/epic/none" 1 run --base feature/epic/none "$tmp/body.md"
    check "--base without a body is a usage error" "usage:" 2 run --base feature/epic/e
    # The message's BASE line is the base this script used (the queue entry local-review-message-base: with --base, the
    # message said origin/main's merge-base, and the reviewer answered NO_VERDICT: HEAD_OR_BASE_MISMATCH).
    local epic_tip main_mb
    epic_tip="$(git -C "$repo" rev-parse feature/epic/e)"
    main_mb="$(git -C "$repo" merge-base HEAD origin/main)"
    run --base feature/epic/e "$tmp/body.md" >/dev/null 2>&1 || true
    check "--base: the message's BASE is the integration branch's merge-base" "BASE: $epic_tip" 0 cat "$in/message"
    check "--base: the message's BASE equals the base file" "same" 0 bash -c "[ \"\$(sed -n 's/^BASE: //p' '$in/message')\" = \"\$(cat '$in/base')\" ] && echo same"
    check "--base: the message does not carry origin/main's merge-base" "absent" 0 bash -c "grep -qx 'BASE: $main_mb' '$in/message' && echo present || echo absent"
    run "$tmp/body.md" >/dev/null 2>&1 || true
    check "without --base the message's BASE is origin/main's merge-base" "BASE: $main_mb" 0 cat "$in/message"
    check "without --base the message's BASE equals the base file" "same" 0 bash -c "[ \"\$(sed -n 's/^BASE: //p' '$in/message')\" = \"\$(cat '$in/base')\" ] && echo same"
    check "review-task.sh --base with a non-commit is a usage error" "--base takes the full SHA" 2 bash -c "cd '$repo' && bash scripts/review-task.sh --base 0123 '$tmp/body.md'"
    # The start directory: only the root (where the reviewer reads the repository's files from).
    mkdir -p "$repo/sub"
    check "a run from a subdirectory is refused and names the root" "run it from the repository root (cd $(cd "$repo" && pwd -P))" 1 bash -c "cd '$repo/sub' && bash ../scripts/local-review-prepare.sh '$tmp/body.md'"
    check "a run from inside the git directory is refused and names the root" "inside the git directory, not in the work tree: run it from the repository root (cd $(cd "$repo" && pwd -P))" 1 bash -c "cd '$repo/.git/review-input' && bash '$repo/scripts/local-review-prepare.sh' '$tmp/body.md'"
    check "the prompt says the reviewer starts from the root" "start the reviewer from here, with no cd before it" 0 run "$tmp/body.md"
    if [ "$fails" = 0 ]; then echo "local-review-prepare.sh self-test: all passed"; else echo "local-review-prepare.sh self-test: $fails failed" >&2; fi
    [ "$fails" = 0 ]
    exit $?
}

case "${1:-}" in
    --self-test) [ "$#" = 1 ] || { echo "$USAGE" >&2; exit 2; }; self_test ;;
    --base) [ "$#" = 3 ] || { echo "$USAGE" >&2; exit 2; }; prepare "$3" "$2" ;;
    "" | -*) echo "$USAGE" >&2; exit 2 ;;
    *) [ "$#" = 1 ] || { echo "$USAGE" >&2; exit 2; }; prepare "$1" ;;
esac
