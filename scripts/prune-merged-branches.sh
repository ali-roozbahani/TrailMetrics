#!/usr/bin/env bash
# Deletes the local branches whose pull request is merged (pr-workflow, "Before starting").
#
# For every local branch except `main` and the checked-out one:
#   gh pr list --head <branch> --state all --json number,state
#   - a MERGED PR (and no OPEN one): `git branch -D <branch>`. The repo squash-merges, so git
#     never sees the branch as merged: `git branch -d` and `--merged` would keep it.
#   - an OPEN PR: the branch is kept.
#   - no PR (a PR that was only closed counts as none) and the branch's tip is an ancestor of `origin/main` that is not
#     on origin/main's own first-parent line (its work came to main through a merge, for example an epic subtask merged
#     into the epic that is on main): `git branch -d <branch>` (never -D), printed as `NO_PR-on-main-deleted`. Why: the
#     12 subtask branches of the epic route-redesign have no PR and stayed as `NO_PR` after the epic's merge
#     (2026-12-19). A branch whose tip is a commit of that first-parent line was made from main and has no commit of its
#     own (a new branch): it is kept as `NO_PR`. `git branch -d` judges "merged" against the branch's upstream or, without
#     one, the checked-out branch: when it would refuse, the branch is kept as `NO_PR-on-main-kept <reason>` (not a
#     branch left, so it blocks nothing; run the prune again from main).
#   - no PR and a commit that is not on `origin/main`, or `origin/main` cannot be resolved: the branch is kept (`NO_PR`).
#   - a MERGED PR whose branch is checked out in another linked worktree: kept (git refuses to
#     delete it), printed as `<branch> MERGED-in-worktree <path>`, not counted as a merged
#     branch left, and named in the summary. Removing that worktree is the human's call. The same for a no-PR branch on
#     main (`NO_PR-on-main-in-worktree <path>`).
#
# Output: one line per branch, `<branch> <MERGED-deleted|MERGED-in-worktree <path>|NO_PR-on-main-deleted|
# NO_PR-on-main-in-worktree <path>|OPEN #n|NO_PR>`, then
# one summary line.
#
# Usage:
#   scripts/prune-merged-branches.sh [--check]
#   scripts/prune-merged-branches.sh --self-test
#
# --check deletes nothing and prints the same lines, with `MERGED` and `NO_PR-on-main` in place of `MERGED-deleted` and
# `NO_PR-on-main-deleted`; both count as a branch left.
#
# Exit codes:
#   0  done (or, with --check, no merged branch is left)
#   1  --check only: at least one merged branch is left
#   2  usage error
#   4  unknown, with the reason on stderr (a failed `gh` call, output that is not JSON, a branch
#      that could not be deleted for any reason other than a worktree). Fail closed: unknown is not clean.
#
# scripts/claude-hooks/block-branch-create-while-merged-branches.sh runs `--check` before a
# branch is created.

set -euo pipefail

self_test() {
    local script tmp stub repo fails=0 out rc
    script="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
    tmp="$(mktemp -d)"
    trap 'rm -rf -- "$tmp"' RETURN
    export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null HOME="$tmp"

    # A stub `gh` that answers `pr list --head <branch> ...` from files named after the branch
    # (`/` becomes `_`); a branch without a file has no PR. STUB_GH_FAIL makes every call fail.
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
    export PATH="$stub:$PATH" STUB_GH_DIR="$tmp/prs"

    repo="$tmp/repo"
    git init -q -b main "$repo"
    git -C "$repo" config user.email t@example.com
    git -C "$repo" config user.name t
    git -C "$repo" commit -q --allow-empty -m init
    for b in chore/merged-b open-b nopr-b closed-b cur-b; do git -C "$repo" branch "$b"; done
    git -C "$repo" switch -q cur-b
    echo '[{"number":3,"state":"MERGED"}]' >"$tmp/prs/chore_merged-b"
    echo '[{"number":7,"state":"OPEN"}]' >"$tmp/prs/open-b"
    echo '[{"number":8,"state":"CLOSED"}]' >"$tmp/prs/closed-b"
    echo '[{"number":9,"state":"MERGED"}]' >"$tmp/prs/cur-b" # the checked-out branch is never deleted

    has_branch() { git -C "$repo" show-ref --verify --quiet "refs/heads/$1"; }
    lacks_branch() { ! has_branch "$1"; }
    # run <args...>: runs the script in $repo, sets $out (stdout) and $rc.
    run() { rc=0; out="$(cd "$repo" && bash "$script" "$@" 2>"$tmp/err")" || rc=$?; }
    # check <name> <command...>: reports ok/FAIL for the command given.
    check() {
        local name="$1"; shift
        if "$@"; then echo "ok   $name"; else echo "FAIL $name" >&2; fails=$((fails + 1)); fi
    }
    contains() { printf '%s\n' "$out" | grep -qxF -- "$1"; }
    not_listed() { ! printf '%s\n' "$out" | grep -q "^$1 "; }
    last_line_is_summary() { printf '%s\n' "$out" | tail -n 1 | grep -q '^prune-merged-branches: '; }

    run --check
    check "--check exits 1 with a merged branch (got $rc)" test "$rc" = 1
    check "--check names the merged branch" contains "chore/merged-b MERGED"
    check "--check deletes nothing" has_branch chore/merged-b

    run
    check "run exits 0 (got $rc)" test "$rc" = 0
    check "merged branch is reported deleted" contains "chore/merged-b MERGED-deleted"
    check "merged branch is gone" lacks_branch chore/merged-b
    check "open branch is reported" contains "open-b OPEN #7"
    check "open branch is kept" has_branch open-b
    check "branch without a PR is reported" contains "nopr-b NO_PR"
    check "branch without a PR is kept" has_branch nopr-b
    check "branch with only a closed PR is kept" has_branch closed-b
    check "current branch is kept" has_branch cur-b
    check "current branch is not listed" not_listed cur-b
    check "main is kept" has_branch main
    check "main is not listed" not_listed main
    check "summary line is last" last_line_is_summary

    run --check
    check "--check exits 0 when none is merged (got $rc)" test "$rc" = 0

    # A merged branch checked out in another linked worktree is kept, listed, and not an error.
    git -C "$repo" worktree add -q -b wt-merged-b "$tmp/wt" main
    echo '[{"number":12,"state":"MERGED"}]' >"$tmp/prs/wt-merged-b"
    run --check
    check "--check exits 0 with only a merged branch in a worktree (got $rc)" test "$rc" = 0
    check "worktree branch is listed with its path" contains "wt-merged-b MERGED-in-worktree $(cd "$tmp/wt" && pwd -P)"
    check "summary names the worktree branch" bash -c 'printf "%s\n" "$1" | tail -n 1 | grep -q "worktree, kept: wt-merged-b"' _ "$out"
    run
    check "run exits 0 with a merged branch in a worktree (got $rc)" test "$rc" = 0
    check "worktree branch is kept" has_branch wt-merged-b
    check "worktree branch is not reported deleted" bash -c '! printf "%s\n" "$1" | grep -q "wt-merged-b MERGED-deleted"' _ "$out"

    # No PR, tip on origin/main: deleted with -d; a no-PR branch with a commit beyond origin/main is kept; one held by a
    # worktree is kept; no origin/main: nothing of them is deleted.
    git -C "$repo" worktree remove --force "$tmp/wt"
    git -C "$repo" branch -D wt-merged-b >/dev/null
    rm -f "$tmp/prs/wt-merged-b"
    # onmain-b has a commit of its own that main took in with a merge commit (an epic subtask's case); new-b was made from
    # main and has no commit (a new branch); ahead-b has a commit main does not have.
    git -C "$repo" switch -q -c onmain-b main; git -C "$repo" commit -q --allow-empty -m "the subtask's work"
    git -C "$repo" switch -q main; git -C "$repo" merge -q --no-ff --no-edit onmain-b
    git -C "$repo" branch new-b main
    git -C "$repo" switch -q -c ahead-b main; git -C "$repo" commit -q --allow-empty -m "not on main"
    git -C "$repo" switch -q -c behind-b main~1; git -C "$repo" switch -q cur-b; git -C "$repo" merge -q --no-edit main
    run --check
    check "no origin/main: a no-PR branch stays NO_PR" contains "onmain-b NO_PR"
    check "no origin/main: the summary says so" bash -c 'printf "%s\n" "$1" | tail -n 1 | grep -q "origin/main not found"' _ "$out"
    run
    check "no origin/main: the no-PR branch is not deleted" has_branch onmain-b
    git -C "$repo" update-ref refs/remotes/origin/main "$(git -C "$repo" rev-parse main)"
    run --check
    check "--check exits 1 with a no-PR branch on origin/main (got $rc)" test "$rc" = 1
    check "--check names it NO_PR-on-main" contains "onmain-b NO_PR-on-main"
    check "--check deletes nothing (no-PR on main)" has_branch onmain-b
    check "a no-PR branch with a commit beyond origin/main is NO_PR" contains "ahead-b NO_PR"
    check "a new branch made from main, with no commit, is NO_PR, not on main" contains "new-b NO_PR"
    # From a checked-out branch that does not hold onmain-b, git branch -d would refuse it: kept, not left, no exit 4.
    # cur-b's stub PR is MERGED; it is not the checked-out branch here, so it is set aside for these two runs.
    mv "$tmp/prs/cur-b" "$tmp/cur-b.pr"
    git -C "$repo" switch -q behind-b
    run --check
    check "--check from a branch without the tip: exit 0 (got $rc)" test "$rc" = 0
    check "and the branch is kept with the reason" bash -c 'printf "%s\n" "$1" | grep -q "^onmain-b NO_PR-on-main-kept (not in the checked-out branch behind-b"' _ "$out"
    run
    check "a run from a branch without the tip exits 0 (got $rc)" test "$rc" = 0
    check "and deletes nothing there" has_branch onmain-b
    git -C "$repo" switch -q cur-b
    mv "$tmp/cur-b.pr" "$tmp/prs/cur-b"
    run
    check "run exits 0 (no-PR on main) (got $rc)" test "$rc" = 0
    check "the no-PR branch on origin/main is reported deleted" contains "onmain-b NO_PR-on-main-deleted"
    check "the no-PR branch on origin/main is gone" lacks_branch onmain-b
    check "the no-PR branch with a commit beyond origin/main is kept" has_branch ahead-b
    check "the new branch with no commit is kept" has_branch new-b
    git -C "$repo" switch -q -c wt-onmain-b main; git -C "$repo" commit -q --allow-empty -m "work in a worktree"
    git -C "$repo" switch -q main; git -C "$repo" merge -q --no-ff --no-edit wt-onmain-b
    git -C "$repo" update-ref refs/remotes/origin/main main
    git -C "$repo" switch -q cur-b; git -C "$repo" merge -q --no-edit main
    git -C "$repo" worktree add -q "$tmp/wt2" wt-onmain-b
    run
    check "a no-PR branch on origin/main held by a worktree is kept" has_branch wt-onmain-b
    check "and listed with its path" contains "wt-onmain-b NO_PR-on-main-in-worktree $(cd "$tmp/wt2" && pwd -P)"
    git -C "$repo" worktree remove --force "$tmp/wt2"
    git -C "$repo" branch -D wt-onmain-b ahead-b new-b behind-b >/dev/null

    git -C "$repo" branch late-merged-b
    echo '[{"number":11,"state":"MERGED"}]' >"$tmp/prs/late-merged-b"
    STUB_GH_FAIL=1 run --check
    check "gh failure exits 4 with --check (got $rc)" test "$rc" = 4
    check "gh failure gives a reason" test -s "$tmp/err"
    STUB_GH_FAIL=1 run
    check "gh failure exits 4 (got $rc)" test "$rc" = 4
    check "gh failure deletes nothing" has_branch late-merged-b

    echo 'not json' >"$tmp/prs/open-b"
    run --check
    check "unreadable gh output exits 4 (got $rc)" test "$rc" = 4

    run --bogus
    check "unknown option exits 2 (got $rc)" test "$rc" = 2

    if [ "$fails" -ne 0 ]; then
        echo "prune-merged-branches.sh self-test: $fails failed" >&2
        return 1
    fi
    echo "prune-merged-branches.sh self-test: all passed"
}

MODE=prune
case "${1:-}" in
    "") ;;
    --self-test) self_test; exit $? ;;
    --check) MODE=check ;;
    *) echo "usage: $0 [--check | --self-test]" >&2; exit 2 ;;
esac
if [ "$#" -gt 1 ]; then
    echo "usage: $0 [--check | --self-test]" >&2
    exit 2
fi

fail() {
    echo "prune-merged-branches: $*" >&2
    exit 4
}

command -v gh >/dev/null 2>&1 || fail "gh is not installed"
command -v jq >/dev/null 2>&1 || fail "jq is not installed"

CURRENT="$(git branch --show-current 2>/dev/null)" || fail "not inside a git work tree"
BRANCHES="$(git for-each-ref --format='%(refname:short)' refs/heads)" || fail "could not list the local branches"

# `branch<TAB>path` for every branch checked out in a linked worktree (the current one is skipped
# below). Plain `worktree <path>` / `branch refs/heads/<name>` lines of the porcelain output.
WORKTREES="$(git worktree list --porcelain 2>/dev/null | awk '
    /^worktree / { path = substr($0, 10) }
    /^branch refs\/heads\// { print substr($0, 19) "\t" path }')" || fail "could not list the worktrees"

# The branch tips of no-PR branches are compared with origin/main; when it cannot be resolved, none of them is deleted.
ORIGIN_MAIN="$(git rev-parse --verify --quiet refs/remotes/origin/main 2>/dev/null)" || ORIGIN_MAIN=""
MAIN_LINE=""
if [ -n "$ORIGIN_MAIN" ]; then
    MAIN_LINE="$(git rev-list --first-parent "$ORIGIN_MAIN")" || fail "could not read the history of origin/main"
fi

merged=0
kept=0
in_worktree=""
while IFS= read -r branch; do
    [ -n "$branch" ] || continue
    [ "$branch" = main ] && continue
    [ "$branch" = "$CURRENT" ] && continue

    prs="$(gh pr list --head "$branch" --state all --json number,state 2>&1)" \
        || fail "gh pr list failed for $branch: $prs"
    status="$(printf '%s' "$prs" | jq -r '
        if any(.[]; .state == "OPEN") then "OPEN #\(first(.[] | select(.state == "OPEN")).number)"
        elif any(.[]; .state == "MERGED") then "MERGED"
        else "NO_PR" end' 2>&1)" || fail "gh pr list gave unreadable output for $branch: $status"

    # No PR, and the tip came to origin/main through a merge: the branch's work is on main (an epic subtask merged into
    # the epic). A tip on main's own first-parent line is a branch made from main with no commit of its own: kept.
    if [ "$status" = NO_PR ] && [ -n "$ORIGIN_MAIN" ] && git merge-base --is-ancestor "$branch" "$ORIGIN_MAIN" 2>/dev/null; then
        tip="$(git rev-parse "$branch")"
        if ! grep -qxF "$tip" <<<"$MAIN_LINE"; then
            status=NO_PR-on-main
            # What `git branch -d` checks: the upstream when there is one, else the checked-out branch.
            upstream="$(git rev-parse --abbrev-ref "$branch@{upstream}" 2>/dev/null)" || upstream=""
            if ! git merge-base --is-ancestor "$branch" "${upstream:-HEAD}" 2>/dev/null; then
                status="NO_PR-on-main-kept (not in ${upstream:-the checked-out branch $CURRENT}, so git branch -d would refuse it: run the prune from main)"
            fi
        fi
    fi

    wt_path=""
    if [ "$status" = MERGED ] || [ "$status" = NO_PR-on-main ]; then
        wt_path="$(printf '%s\n' "$WORKTREES" | awk -F '\t' -v b="$branch" '$1 == b { print $2; exit }')"
    fi
    if { [ "$status" = MERGED ] || [ "$status" = NO_PR-on-main ]; } && [ -n "$wt_path" ]; then
        status="$status-in-worktree $wt_path"
        in_worktree="$in_worktree${in_worktree:+, }$branch"
    elif [ "$status" = MERGED ]; then
        merged=$((merged + 1))
        if [ "$MODE" = prune ]; then
            deleted="$(git branch -D "$branch" 2>&1)" || fail "could not delete $branch: $deleted"
            status="MERGED-deleted"
        fi
    elif [ "$status" = NO_PR-on-main ]; then
        merged=$((merged + 1))
        if [ "$MODE" = prune ]; then
            # -d, not -D: git checks once more that nothing on the branch is lost.
            deleted="$(git branch -d "$branch" 2>&1)" || fail "could not delete $branch (no PR, on origin/main): $deleted"
            status="NO_PR-on-main-deleted"
        fi
    else
        kept=$((kept + 1))
    fi
    echo "$branch $status"
done <<<"$BRANCHES"

wt_note=""
[ -z "$in_worktree" ] || wt_note="; merged but checked out in a worktree, kept: $in_worktree"
[ -n "$ORIGIN_MAIN" ] || wt_note="$wt_note; origin/main not found, so no branch without a PR was compared with it"
if [ "$MODE" = check ]; then
    echo "prune-merged-branches: check: $merged merged branch(es) left, $kept kept$wt_note"
    [ "$merged" -eq 0 ] || exit 1
else
    echo "prune-merged-branches: $merged deleted, $kept kept$wt_note"
fi
