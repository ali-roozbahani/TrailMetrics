#!/bin/bash
# Cancels the workflow runs of an open pull request's current head that have not finished, at the moment
# the agent decides to push a fix (tm-agent-loop, section 6, watching-ci.md): the fix replaces that head, and
# the old head's CI would otherwise keep a runner busy until the push cancels it (ci.yml uses `cancel-in-progress`). The one place where the loop cancels a run; it never cancels
# anything else, and `scripts/rerun-failed-once.sh` and `scripts/wait-for-checks.sh` never do.
#
#   scripts/cancel-head-ci.sh <PR number>
#   scripts/cancel-head-ci.sh --self-test
#
# Reads the PR (`gh api repos/{owner}/{repo}/pulls/<N>`) and refuses, exit 1, unless it is open, from a
# branch of this repository, and authored by the account `gh` is logged in as. Then lists the runs of
# the PR's head SHA (`actions/runs?head_sha=<sha>`), keeps those with event `pull_request` and that same
# head SHA whose status is not `completed`, and cancels each with `POST actions/runs/<id>/cancel`.
# Output: one line `CANCELLED <run id> <workflow name>` per run, then
# `CANCEL_DONE <n> cancelled, <m> already finished` (exit 0). A run that finished meanwhile is a refusal
# of GitHub's cancel call, HTTP 409 ("Cannot cancel a workflow run that is completed"): it is counted as
# finished, not as an error. Any other failure of a cancel call (the network, a permission, a rate limit)
# prints `CANCEL_FAILED <run id>`, the other runs are still tried, and the exit is 2: the old head's CI
# may still be running. Exit 1: refused (reason on stderr). Exit 2: usage error, a missing tool, a `gh`
# read that failed or a cancel that failed. Cancelling takes a few
# seconds to show; the runs of the superseded head then end as `cancelled`, which is expected
# (tm-agent-loop, section 6, watching-ci.md, "SUPERSEDED").
#
# --self-test runs every case in scripts/cancel-head-ci-fixtures/ against a fake `gh` (no network): a case
# directory holds `arg`, pr.json, runs.json, `login` (the account), `expected` (output), `expected-exit`,
# `expected-posts` (the cancel calls the fake recorded, one run id per line; empty when none) and optionally
# `gh-fail` (a `gh` that always fails), `cancel-fails` (every cancel call is refused with HTTP 409, as for a
# finished run) or `cancel-errors` (every cancel call fails with HTTP 500).
# Bash 3.2 compatible.
set -u

# Where things are (owner decision D12 of docs/epics/neutral-workflow.md): the repository of the PR is the git work tree of the
# current directory (`gh` reads its remote there); the fixtures are found from this script's own folder. Outside a git work
# tree it fails closed: exit 2 with the reason on stderr, nothing read and nothing cancelled.
SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)" || { echo "cancel-head-ci: cannot find its own folder" >&2; exit 2; }
SELF="$SELF_DIR/$(basename "${BASH_SOURCE[0]}")"
FIXTURES="$SELF_DIR/cancel-head-ci-fixtures"
USAGE="usage: scripts/cancel-head-ci.sh <PR number> | --self-test"

cancel_runs() {
    local pr="$1" d me json sha state author head_repo base_repo n=0 done_n=0 failed_n=0 id name rows status out top
    top="$(git rev-parse --show-toplevel 2>/dev/null)" && [ -n "$top" ] && cd "$top" \
        || { echo "cancel-head-ci: $PWD is in no git work tree: the PR's repository is the current directory's" >&2; exit 2; }
    d="$(mktemp -d)"
    CANCEL_TMP="$d"
    trap 'rm -rf "$CANCEL_TMP"' EXIT
    gh api "repos/{owner}/{repo}/pulls/$pr" > "$d/pr.json" 2>/dev/null || { echo "cancel-head-ci: reading PR $pr failed" >&2; exit 2; }
    me="$(gh api user --jq .login 2>/dev/null)" || { echo "cancel-head-ci: reading the gh login failed" >&2; exit 2; }
    state="$(jq -r '.state // empty' "$d/pr.json" 2>/dev/null)" || { echo "cancel-head-ci: PR data is not readable" >&2; exit 2; }
    sha="$(jq -r '.head.sha // empty' "$d/pr.json")"
    author="$(jq -r '.user.login // empty' "$d/pr.json")"
    head_repo="$(jq -r '.head.repo.full_name // empty' "$d/pr.json")"
    base_repo="$(jq -r '.base.repo.full_name // empty' "$d/pr.json")"
    [ -n "$sha" ] && [ -n "$me" ] || { echo "cancel-head-ci: PR data is incomplete" >&2; exit 2; }
    [ "$state" = open ] || { echo "cancel-head-ci: refused: PR $pr is $state, not open" >&2; exit 1; }
    [ "$author" = "$me" ] || { echo "cancel-head-ci: refused: PR $pr is by $author, not by $me" >&2; exit 1; }
    [ -n "$head_repo" ] && [ "$head_repo" = "$base_repo" ] || { echo "cancel-head-ci: refused: PR $pr is not from a branch of this repository" >&2; exit 1; }

    gh api "repos/{owner}/{repo}/actions/runs?head_sha=$sha&per_page=100" > "$d/runs.json" 2>/dev/null || { echo "cancel-head-ci: reading the runs of $sha failed" >&2; exit 2; }
    rows="$(jq -r --arg sha "$sha" '.workflow_runs[] | select(.head_sha == $sha and .event == "pull_request" and .status != "completed") | "\(.id)\t\(.name)"' "$d/runs.json" 2>/dev/null)" \
        || { echo "cancel-head-ci: run data is not readable" >&2; exit 2; }
    done_n="$(jq -r --arg sha "$sha" '[.workflow_runs[] | select(.head_sha == $sha and .event == "pull_request" and .status == "completed")] | length' "$d/runs.json" 2>/dev/null)" \
        || { echo "cancel-head-ci: run data is not readable" >&2; exit 2; }
    while IFS="$(printf '\t')" read -r id name; do
        [ -n "$id" ] || continue
        if out="$(gh api -X POST "repos/{owner}/{repo}/actions/runs/$id/cancel" 2>&1)"; then
            echo "CANCELLED $id $name"
            n=$((n + 1))
        elif printf '%s' "$out" | grep -q 'HTTP 409'; then
            done_n=$((done_n + 1))
        else
            echo "CANCEL_FAILED $id $name"
            failed_n=$((failed_n + 1))
        fi
    done <<< "$rows"
    echo "CANCEL_DONE $n cancelled, $done_n already finished$([ "$failed_n" = 0 ] || echo ", $failed_n failed")"
    [ "$failed_n" = 0 ] || exit 2
}

self_test() {
    local failed=0 dir name expected expected_exit actual code state posts want_posts errout tmp
    # The cases run in a scratch git work tree, the repository of the PR (D12); GIT_CEILING_DIRECTORIES keeps git from looking
    # above the scratch folder.
    tmp="$(cd "$(mktemp -d)" && pwd -P)" && mkdir -p "$tmp/repo/sub" "$tmp/plain" && git init -q "$tmp/repo" \
        || { echo "FAIL no scratch repository"; echo "cancel-head-ci: self-test FAILED"; exit 1; }
    for dir in "$FIXTURES"/*/; do
        name="$(basename "$dir")"
        expected="$(cat "$dir/expected")"
        expected_exit="$(cat "$dir/expected-exit")"
        want_posts="$(cat "$dir/expected-posts" 2>/dev/null)"
        state="$(mktemp -d)"
        # shellcheck disable=SC2046 # the case's argument, one word
        actual="$(cd "$tmp/repo/sub" && GIT_CEILING_DIRECTORIES="$tmp" PATH="$FIXTURES:$PATH" FAKE_GH_DIR="$dir" FAKE_GH_STATE="$state" "$SELF" $(cat "$dir/arg") 2>"$state/stderr")"
        code=$?
        posts="$(cat "$state/posts" 2>/dev/null)"
        errout="$(cat "$state/stderr" 2>/dev/null)"
        rm -rf "$state"
        # A successful run prints nothing on stderr (a leaked shell error would show here).
        [ "$expected_exit" != 0 ] || [ -z "$errout" ] || { code="$code, stderr: $errout"; }
        if [ "$actual" = "$expected" ] && [ "$code" = "$expected_exit" ] && [ "$posts" = "$want_posts" ]; then
            echo "ok   $name (exit $code)"
        else
            echo "FAIL $name: expected exit $expected_exit, output and cancel calls"
            echo "$expected" | sed 's/^/       /'; echo "       posts: [$want_posts]"
            echo "     got exit $code, output and cancel calls"
            echo "$actual" | sed 's/^/       /'; echo "       posts: [$posts]"
            failed=1
        fi
    done
    # Outside a git work tree: exit 2 with the reason, no output, no cancel call, even for a PR whose runs would be cancelled.
    state="$(mktemp -d)"
    actual="$(cd "$tmp/plain" && GIT_CEILING_DIRECTORIES="$tmp" PATH="$FIXTURES:$PATH" FAKE_GH_DIR="$FIXTURES/cancels-the-unfinished-runs" FAKE_GH_STATE="$state" "$SELF" 12 2>"$state/stderr")"
    code=$?
    posts="$(cat "$state/posts" 2>/dev/null)"
    errout="$(cat "$state/stderr" 2>/dev/null)"
    rm -rf "$state"
    if [ -z "$actual" ] && [ "$code" = 2 ] && [ -z "$posts" ] \
        && [ "$errout" = "cancel-head-ci: $tmp/plain is in no git work tree: the PR's repository is the current directory's" ]; then
        echo "ok   outside a git work tree: fails closed (exit $code, no cancel call)"
    else
        echo "FAIL outside a git work tree: exit $code, output [$actual], posts [$posts], stderr [$errout]"
        failed=1
    fi
    rm -rf -- "$tmp"
    "$SELF" > /dev/null 2>&1; [ $? = 2 ] || { echo "FAIL no argument does not exit 2"; failed=1; }
    "$SELF" abc > /dev/null 2>&1; [ $? = 2 ] || { echo "FAIL a non-numeric argument does not exit 2"; failed=1; }
    "$SELF" 1 2 > /dev/null 2>&1; [ $? = 2 ] || { echo "FAIL two arguments do not exit 2"; failed=1; }
    if [ "$failed" = 0 ]; then echo "cancel-head-ci: self-test passed"; else echo "cancel-head-ci: self-test FAILED"; fi
    exit "$failed"
}

if [ "${1:-}" = "--self-test" ] && [ "$#" = 1 ]; then
    self_test
fi
[ "$#" = 1 ] && [[ "$1" =~ ^[0-9]+$ ]] || { echo "$USAGE" >&2; exit 2; }
for tool in gh jq; do
    command -v "$tool" >/dev/null 2>&1 || { echo "cancel-head-ci: $tool is not installed" >&2; exit 2; }
done
cancel_runs "$1"
