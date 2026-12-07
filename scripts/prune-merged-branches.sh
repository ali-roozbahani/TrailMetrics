#!/usr/bin/env bash
# Deletes the local branches whose pull request is merged (tm-pr-workflow, "Before starting").
#
# For every local branch except `main`, the checked-out one and `local-review-tree` (the branch of the local review
# tree, which scripts/local-review-prepare.sh resets on every review; it never has a PR, see below):
#   gh pr list --head <branch> --state all --json number,state
#   - a MERGED PR (and no OPEN one): `git branch -D <branch>`. The repo squash-merges, so git
#     never sees the branch as merged: `git branch -d` and `--merged` would keep it.
#   - an OPEN PR, or no PR (a PR that was only closed counts as none): the branch is kept.
#   - a MERGED PR whose branch is checked out in another linked worktree: kept (git refuses to
#     delete it), printed as `<branch> MERGED-in-worktree <path>`, not counted as a merged
#     branch left, and named in the summary. Removing that worktree is the human's call.
#
# The review tree's branch `local-review-tree` is never deleted: tm-pr-review's input check GIT_HEAD_MISMATCH wants the
# review tree's HEAD to name a branch, so the tree keeps a branch of its own (scripts/local-review-prepare.sh). But it
# keeps the tip of the last reviewed PR branch, and after that PR is squash-merged it was the one ref still pointing at
# the branch's commits: a side line next to `main` in an IDE's git graph. So, without --check and after the branches
# above are deleted, the branch is moved to the local `main` when no other local branch or remote-tracking ref contains
# its tip (the branch it reviewed is merged and gone, nothing is in flight). Only the review tree itself,
# `<git common dir>/review-tree` (the path scripts/local-review-prepare.sh uses), is checked out again there
# (`checkout --force -B`, then `clean -ffdx`, as the next review does anyway). The branch checked out in any other
# worktree, the primary clone included, is left alone, because `clean -ffdx` would delete that worktree's untracked
# and ignored files (local.properties, signing properties): `KEPT checked out in <path>`. A tip
# that another ref contains (an open PR, an unpushed queue entry, a branch under review, a merged branch kept in a
# worktree) is left alone, and so is a tip already on `main`. One line: `local-review-tree <RESET <old> -> main <new>|
# KEPT checked out in <path>|KEPT held by <ref>|ON-main>`; none when the branch does not exist or with --check.
#
# Output: one line per branch, `<branch> <MERGED-deleted|MERGED-in-worktree <path>|OPEN #n|NO_PR>`, the review tree's
# line, then one summary line.
#
# Usage:
#   scripts/prune-merged-branches.sh [--check]
#   scripts/prune-merged-branches.sh --self-test
#
# --check deletes nothing and prints the same lines, with `MERGED` in place of `MERGED-deleted`.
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
    for b in chore/merged-b open-b nopr-b closed-b cur-b local-review-tree; do git -C "$repo" branch "$b"; done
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
    check "the review tree's branch is listed only as on main" contains "local-review-tree ON-main"
    check "the review tree's branch is not listed with a PR state" bash -c '! printf "%s\n" "$1" | grep -q "^local-review-tree \(MERGED\|OPEN\|NO_PR\)"' _ "$out"
    check "the review tree's branch is kept" has_branch local-review-tree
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

    # The review tree: a linked worktree on local-review-tree. new_commit <parent> <file> <content> prints a new commit
    # on <parent> that writes <file>, made without a checkout.
    new_commit() {
        local blob tree
        GIT_INDEX_FILE="$tmp/idx" git -C "$repo" read-tree "$1"
        blob="$(printf '%s\n' "$3" | git -C "$repo" hash-object -w --stdin)"
        GIT_INDEX_FILE="$tmp/idx" git -C "$repo" update-index --add --cacheinfo "100644,$blob,$2"
        tree="$(GIT_INDEX_FILE="$tmp/idx" git -C "$repo" write-tree)"
        git -C "$repo" commit-tree "$tree" -p "$1" -m "$2"
    }
    side_count() { git -C "$repo" rev-list --count main..local-review-tree; }
    rt_at() { test "$(git -C "$repo" rev-parse local-review-tree)" = "$1"; }
    no_side_ref() {
        local r
        for r in $(git -C "$repo" for-each-ref --format='%(refname)'); do
            [ "$(git -C "$repo" rev-list --count "main..$r")" = 0 ] || return 1
        done
    }
    rtree="$(cd "$repo/.git" && pwd -P)/review-tree"

    # 1. A finished queue: the reviewed branch is squash-merged and deleted, the tree still holds its tip, with the
    #    base's instruction files written over it (a changed tracked file and an untracked one).
    a1="$(new_commit main a.txt one)"
    a2="$(new_commit "$a1" a.txt two)"
    git -C "$repo" branch feat-a "$a2"
    git -C "$repo" worktree add -q -B local-review-tree "$rtree" "$a2"
    echo base-rules >"$rtree/a.txt"
    echo extracted >"$rtree/CLAUDE.md"
    git -C "$repo" update-ref refs/heads/main "$(new_commit main a.txt two)" # the squash merge
    echo '[{"number":20,"state":"MERGED"}]' >"$tmp/prs/feat-a"
    run --check
    check "--check leaves the stale review tree alone" rt_at "$a2"
    check "--check prints no review tree line" bash -c '! printf "%s\n" "$1" | grep -q "^local-review-tree "' _ "$out"
    run
    check "run exits 0 after a merged review (got $rc)" test "$rc" = 0
    check "the merged reviewed branch is deleted" lacks_branch feat-a
    check "the review tree is reported reset" contains "local-review-tree RESET ${a2:0:8} -> main $(git -C "$repo" rev-parse --short=8 main)"
    check "main..local-review-tree is empty" test "$(side_count)" = 0
    check "no ref of the workspace is off main" no_side_ref
    check "the review tree's HEAD still names its branch" test "$(git -C "$rtree" symbolic-ref HEAD)" = refs/heads/local-review-tree
    check "the review tree is at main" test "$(git -C "$rtree" rev-parse HEAD)" = "$(git -C "$repo" rev-parse main)"
    check "the review tree is clean" test -z "$(git -C "$rtree" status --porcelain)"
    run
    check "a second run reports it on main" contains "local-review-tree ON-main"

    # 2. A review in flight: its branch is still local (an open PR, an unpushed queue entry, a review not done).
    b1="$(new_commit main b.txt one)"
    git -C "$repo" branch feat-b "$b1"
    git -C "$rtree" checkout -q --force -B local-review-tree "$b1"
    echo '[{"number":21,"state":"OPEN"}]' >"$tmp/prs/feat-b"
    run
    check "a tree held by a local branch is kept" contains "local-review-tree KEPT held by heads/feat-b"
    check "a tree held by a local branch is not moved" rt_at "$b1"
    check "its tree is not checked out again" test "$(git -C "$rtree" rev-parse HEAD)" = "$b1"

    # 3. Only a remote-tracking ref holds it (the local branch is gone, the PR is not merged yet).
    git -C "$repo" update-ref refs/remotes/origin/feat-b "$b1"
    git -C "$repo" branch -D -q feat-b
    run
    check "a tree held by a remote-tracking ref is kept" contains "local-review-tree KEPT held by remotes/origin/feat-b"
    check "a tree held by a remote-tracking ref is not moved" rt_at "$b1"
    git -C "$repo" update-ref -d refs/remotes/origin/feat-b

    # 4. The branch checked out in a worktree that is not <git common dir>/review-tree, holding an ignored file: nothing
    #    moves, nothing is cleaned.
    git -C "$repo" worktree remove --force "$rtree"
    git -C "$repo" worktree add -q "$tmp/other-wt" local-review-tree
    echo local.properties >>"$repo/.git/info/exclude"
    echo sdk.dir=/x >"$tmp/other-wt/local.properties"
    run
    check "a branch checked out elsewhere is kept" contains "local-review-tree KEPT checked out in $(cd "$tmp/other-wt" && pwd -P)"
    check "a branch checked out elsewhere is not moved" rt_at "$b1"
    check "the other worktree is not checked out again" test "$(git -C "$tmp/other-wt" rev-parse HEAD)" = "$b1"
    check "the other worktree's ignored file stays" test "$(cat "$tmp/other-wt/local.properties")" = sdk.dir=/x
    git -C "$repo" worktree remove --force "$tmp/other-wt"

    # 5. The branch without its worktree (the tree was removed): the branch alone is moved.
    run
    check "a branch without its tree is reported reset" contains "local-review-tree RESET ${b1:0:8} -> main $(git -C "$repo" rev-parse --short=8 main)"
    check "a branch without its tree is moved to main" test "$(side_count)" = 0
    check "no ref of the workspace is off main at the end" no_side_ref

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

merged=0
kept=0
in_worktree=""
while IFS= read -r branch; do
    [ -n "$branch" ] || continue
    [ "$branch" = main ] && continue
    [ "$branch" = "$CURRENT" ] && continue
    [ "$branch" = local-review-tree ] && continue

    prs="$(gh pr list --head "$branch" --state all --json number,state 2>&1)" \
        || fail "gh pr list failed for $branch: $prs"
    status="$(printf '%s' "$prs" | jq -r '
        if any(.[]; .state == "OPEN") then "OPEN #\(first(.[] | select(.state == "OPEN")).number)"
        elif any(.[]; .state == "MERGED") then "MERGED"
        else "NO_PR" end' 2>&1)" || fail "gh pr list gave unreadable output for $branch: $status"

    wt_path=""
    if [ "$status" = MERGED ]; then
        wt_path="$(printf '%s\n' "$WORKTREES" | awk -F '\t' -v b="$branch" '$1 == b { print $2; exit }')"
    fi
    if [ "$status" = MERGED ] && [ -n "$wt_path" ]; then
        status="MERGED-in-worktree $wt_path"
        in_worktree="$in_worktree${in_worktree:+, }$branch"
    elif [ "$status" = MERGED ]; then
        merged=$((merged + 1))
        if [ "$MODE" = prune ]; then
            deleted="$(git branch -D "$branch" 2>&1)" || fail "could not delete $branch: $deleted"
            status="MERGED-deleted"
        fi
    else
        kept=$((kept + 1))
    fi
    echo "$branch $status"
done <<<"$BRANCHES"

# The review tree's branch: moved to `main` once nothing else holds its tip (header).
if [ "$MODE" = prune ] && git show-ref --verify --quiet refs/heads/local-review-tree \
    && git show-ref --verify --quiet refs/heads/main; then
    rt_tip="$(git rev-parse refs/heads/local-review-tree)" || fail "could not read local-review-tree"
    main_tip="$(git rev-parse refs/heads/main)" || fail "could not read main"
    if git merge-base --is-ancestor "$rt_tip" "$main_tip"; then
        echo "local-review-tree ON-main"
    else
        # Only <git common dir>/review-tree, the path scripts/local-review-prepare.sh uses, is ever checked out again
        # and cleaned. The branch checked out anywhere else (the primary clone included) is left alone: `clean -ffdx`
        # there would delete its untracked and ignored files (local.properties, signing properties).
        rt_expected="$(git rev-parse --path-format=absolute --git-common-dir)" || fail "could not read the git common dir"
        rt_expected="$(cd "$rt_expected" && pwd -P)/review-tree" || fail "could not resolve the git common dir"
        rt_path="$(printf '%s\n' "$WORKTREES" | awk -F '\t' '$1 == "local-review-tree" { print $2; exit }')"
        rt_real="$rt_path"
        [ -z "$rt_path" ] || rt_real="$(cd "$rt_path" 2>/dev/null && pwd -P)" || rt_real="$rt_path"
        holder="$(git for-each-ref --contains "$rt_tip" --format='%(refname)' refs/heads refs/remotes \
            | grep -v -x -e refs/heads/local-review-tree -e 'refs/remotes/.*/HEAD' | head -n 1 || true)"
        if [ -n "$rt_path" ] && [ "$rt_real" != "$rt_expected" ]; then
            echo "local-review-tree KEPT checked out in $rt_real"
        elif [ -n "$holder" ]; then
            echo "local-review-tree KEPT held by ${holder#refs/}"
        else
            if [ -n "$rt_path" ] && [ -e "$rt_expected/.git" ]; then
                moved="$(git -C "$rt_expected" checkout -q --force -B local-review-tree "$main_tip" 2>&1 \
                    && git -C "$rt_expected" clean -q -f -f -d -x 2>&1)" \
                    || fail "could not move the review tree $rt_expected to main: $moved"
            else
                [ -z "$rt_path" ] || git worktree prune || fail "could not prune the missing review tree $rt_path"
                moved="$(git branch -f local-review-tree "$main_tip" 2>&1)" \
                    || fail "could not move local-review-tree to main: $moved"
            fi
            echo "local-review-tree RESET ${rt_tip:0:8} -> main ${main_tip:0:8}"
        fi
    fi
fi

wt_note=""
[ -z "$in_worktree" ] || wt_note="; merged but checked out in a worktree, kept: $in_worktree"
if [ "$MODE" = check ]; then
    echo "prune-merged-branches: check: $merged merged branch(es) left, $kept kept$wt_note"
    [ "$merged" -eq 0 ] || exit 1
else
    echo "prune-merged-branches: $merged deleted, $kept kept$wt_note"
fi
