#!/bin/bash
# Waits until every check run of a commit is completed, or until one has failed (agent-loop, section 6,
# watching-ci.md). The wait is a command, so an agent runs it in the background and is re-invoked when it exits:
# a foreground `sleep` is blocked or capped in the agent's shell.
#
#   scripts/wait-for-checks.sh [--until-complete] [--max-seconds <n>] [--expect-head <sha>] <PR number | head SHA (40 hex)>
#   scripts/wait-for-checks.sh --self-test
#
# --max-seconds <n> (n below the maximum wait) is for a call that must end within a cap, such as
# the 600 s of a foreground Bash call (use 540): when n seconds pass with the wait unfinished it
# prints the rows and `PENDING <names still running>[; missing: <names>]` (exit 3), and the
# caller runs the same command again (the 90 minutes are then the caller's to count: 10 PENDING
# in a row are a TIMEOUT). Without it the wait is one command up to 90 minutes, to run in the
# background (`run_in_background`, which has no 600 s cap; agent-loop, section 6, watching-ci.md). Every other
# result, and its exit code, is the same with or without it.
#
# --until-complete is the wait for a run to finish after a failed job was classified as a flake: no failed job
# ends it early; it waits until every run has completed (the earliest moment GitHub lets
# scripts/rerun-failed-once.sh re-run it).
#
# Given a PR number it resolves the head SHA, and reads the PR again on every step: a newer push
# changes the head. Given a SHA there is no PR to compare with, so SUPERSEDED cannot happen.
#
# --expect-head <sha> (40 hex, with a PR number only) is the wait right after a push: the SHA watched is the
# one pushed, not the PR's head at the first read. GitHub moves a PR's head a moment after the push command
# has returned (#518: the wait read the PR at 22:29:23Z, the pushed head's first check suite is from
# 22:29:24Z), so a wait that took the head from its first read watched the old head and printed
# `SUPERSEDED <pushed sha>` at its next read. With --expect-head a PR that does not show the SHA yet is read
# again (one step of sleep between reads), at most EXPECT_HEAD_READS reads in all (4; the fast step is 30 s,
# so 1.5 minutes); then `HEAD_NOT_ON_PR <PR head>; expected <sha>` (exit 1): the push did not reach the PR,
# or another push replaced it before it showed. Once the PR has shown the SHA, a different head is
# `SUPERSEDED <new sha>` as without the option.
# Reads only through REST (`gh api` GET):
#   repos/{owner}/{repo}/pulls/<N>
#   repos/{owner}/{repo}/commits/<sha>/check-runs?filter=latest&per_page=100   (first page only)
#   repos/{owner}/{repo}/actions/runs?head_sha=<sha>&per_page=100              (while a check suite is not among them)
# It never cancels or re-runs anything.
#
# GitHub-managed runs are not waited for and never judged. A check run whose check suite belongs to a workflow
# run with a path under `dynamic/` (a workflow GitHub generates, not a file of this repository: Automatic Dependency
# Submission, `dynamic/dependency-graph/auto-submission`, whose job `submit-<build tool>` runs on every branch push) is
# dropped before anything is judged and is not printed: green, red or still running, it changes nothing. It is
# found by its workflow run's path, read from the workflow runs of the SHA, not by the job's name, so a job of this
# repository's own workflows with the same name still counts. The workflow runs are read again at every step while a
# check suite of the SHA is not among them (a workflow run not listed yet, or a GitHub App's check with no workflow
# run): such a suite's check runs are kept and judged until then, so a late listing can only make the wait longer,
# never green. A check run with no check suite (the older fixtures) is kept.
#
# When a name has more than one check run for the SHA (a PR closed and reopened), only the newest
# counts: latest `started_at` (a run not started yet counts as newest), then highest run id. The
# older ones, cancelled or not, are neither printed nor judged.
#
# The wait ends at the first failed check run, not when the last one finishes: `FAILED <failed names>;
# still running: <names>` (below). Re-running a failed job is not possible before its whole run has
# completed (GitHub offers "Re-run failed jobs" only for a finished run), so the agent reads the failed
# job's log at once and, for a defect in the PR, pushes the fix without waiting (a new push cancels the
# running CI of the old head: ci.yml `cancel-in-progress` for pull requests); only a flake waits for the
# run to finish before scripts/rerun-failed-once.sh (agent-loop, section 6, watching-ci.md).
#
# Steps: every 30 s for the first 5 minutes, then every 5 minutes, at most 90 minutes in all.
# The check runs of a push appear one after another (jobs of ci.yml, a job that needs another one), so
# "every run I see is completed" is not enough: the run is finished only when every check run of the required checks
# (`required_checks` in the settings of the project of the current directory, config/workflow/project.json, read with
# scripts/lib/project-config.sh) exists and all runs are completed (a failure ends it early, see the output below). A SHA with no check run yet (CI not started) is not finished; it waits until the timeout.
# A failed `gh` call is retried: up to 3 failed reads in a row (one step of sleep between them, the
# count resets on a success); the 4th in a row exits 2.
#
# Output on exit: one tab-separated line per check run (name, status, conclusion; `-` when none), then, when the wait has
# ended (every summary line below but PENDING), the lines of main_red_report: `MAIN_RED <run line>` for each unacknowledged
# red push run of main and a `MAIN_RED_HINT` line, or `MAIN_UNKNOWN <reason>` when main's runs cannot be read, nothing when
# main has no unacknowledged red run (entry 425; the one-read probe, WAIT_FOR_CHECKS_MAX_SECONDS=0, reads nothing of main);
# then one summary line, always the last, and the exit code, the summary line's:
#   ALL_GREEN                       every run completed, all success or skipped          exit 0
#   FAILED <names>[; still running: <names>][; missing: <names>]
#                                   a check run is completed with a conclusion other than success
#                                   or skipped. The wait ends at once: runs still
#                                   running or not started are listed after "still running:" (their
#                                   row shows the status and `-`), required runs that do not exist yet
#                                   after "missing:". With nothing left running the line is the plain
#                                   `FAILED <names>`                                     exit 1
#   TIMEOUT <names still running>[; missing: <names>]
#                                   the maximum wait ran out; "(none running)" when only
#                                   required runs are missing                            exit 1
#   PENDING <names still running>[; missing: <names>]
#                                   --max-seconds only: n seconds passed, nothing is decided;
#                                   run the same command again                           exit 3
#   SUPERSEDED <new sha>            the PR head is no longer the SHA being watched       exit 1
#   HEAD_NOT_ON_PR <PR head>; expected <sha>
#                                   --expect-head only: the PR did not show the expected SHA
#                                   within EXPECT_HEAD_READS reads                       exit 1
# The tooling job of a pull request finishes in about 3 minutes (the platforms' build jobs, on a push of main or
# workflow_dispatch, in 15 to 40); a failed job is read by its log. With --until-complete no failure ends the wait
# early.
# Names are joined with "; ". Exit 2 is a usage error, a missing tool, settings that cannot be read (before any call of
# `gh`; the reason on stderr names the file), unreadable data, or a `gh` call that failed 4 times in a row.
#
# Environment (whole seconds), to shorten the wait for the self-test:
#   WAIT_FOR_CHECKS_MAX_SECONDS (5400)  WAIT_FOR_CHECKS_FAST_SECONDS (300, length of the fast phase)
#   WAIT_FOR_CHECKS_FAST_STEP (30)      WAIT_FOR_CHECKS_SLOW_STEP (300)
#   WF_MAIN_CI_STATUS (scripts/main-ci-status.sh): the script that main_red_report reads main's runs with (the self-test's stub)
#
# --self-test runs every case in scripts/wait-for-checks-fixtures/ against a fake `gh` (no network):
# a case directory holds `arg` (the argument), check-runs-N.json (the N-th read of the check runs;
# the last file repeats), pr-N.json (the N-th read of the PR, for a PR number), `expected` (the
# output), `expected-exit`, optionally `expected-stderr` (text the error output must contain), and
# `gh-fail` for a `gh` that always fails or `gh-fail-calls` (numbers of the `gh` calls that fail). Each case runs in a
# scratch project with the settings `project.json` of the case, or else those of the fixtures folder.
# The self-test replaces every `sleep` (the step between reads, the retry of a failed `gh` read) by scripts/wait-for-checks-fixtures/sleep-stub, which returns at once,
# through WAIT_FOR_CHECKS_SLEEP_CMD together with WAIT_FOR_CHECKS_SELF_TEST; either alone is ignored, so a
# real wait always sleeps. The elapsed time is a counter that advances by the step after each sleep, not
# the wall clock, so the fast phase, the slow phase, --max-seconds and the maximum keep their meaning.
# Bash 3.2 compatible.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SELF="$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")"
FIXTURES="$SCRIPT_DIR/wait-for-checks-fixtures"
READER="$SCRIPT_DIR/lib/project-config.sh"
# The check runs that must exist, by exact name, for ALL_GREEN: the required checks of a pull request
# (agent-loop section 8, merge.md, condition 1; branch protection), `required_checks` of the settings. The platforms' build jobs do not run on a pull request
# other than an epic PR (ci.yml, owner decisions of 2026-11-30 and 2026-12-03); where they run (a push of main,
# workflow_dispatch, an epic PR) every run that exists is still waited for. One name per line (names contain commas). If a check is renamed, the run waits until the timeout
# and names it as missing instead of turning green: update the settings with the rename. Set by read_required_checks.
REQUIRED_CHECKS=""
USAGE="usage: scripts/wait-for-checks.sh [--until-complete] [--max-seconds <n>] [--expect-head <sha>] <PR number | head SHA> | --self-test"
# --expect-head: how many reads of the PR, in all, may show another head before the expected one (see the header).
EXPECT_HEAD_READS=4

die() {
    echo "wait-for-checks: $1" >&2
    exit 2
}

# main_red_report: the unacknowledged red push runs of main, read once with scripts/main-ci-status.sh --recent 5 (entry
# 425), as report lines: `MAIN_RED <run line>` for each (the newest `unacknowledged-red=<n>` red lines: the acknowledged id
# is a highest id, so the unacknowledged runs are the newest red ones) and one `MAIN_RED_HINT ...` line; `MAIN_UNKNOWN
# <reason>` when the read gives no summary line; nothing when main has no unacknowledged red run. It never fails its caller.
# WF_MAIN_CI_STATUS names another script (the self-tests' stub).
main_red_report() {
    local status_script="${WF_MAIN_CI_STATUS:-$SCRIPT_DIR/main-ci-status.sh}" out n
    out="$(bash "$status_script" --recent 5 2>&1 < /dev/null)"
    n="$(printf '%s\n' "$out" | sed -n 's/^RECENT .*unacknowledged-red=\([0-9][0-9]*\).*$/\1/p' | tail -n 1)"
    if [ -z "$n" ]; then
        n="$(printf '%s\n' "$out" | grep -v '^[[:space:]]*$' | tail -n 1 | cut -c1-200)"
        case "$n" in MAIN_UNKNOWN*) echo "$n" ;; *) echo "MAIN_UNKNOWN ${n:-no answer from main-ci-status.sh}" ;; esac
        return 0
    fi
    [ "$n" -gt 0 ] || return 0
    printf '%s\n' "$out" | awk -v n="$n" '$4 ~ /^(failure|timed_out|startup_failure)$/ && c < n { print "MAIN_RED " $0; c++ }'
    echo "MAIN_RED_HINT main has $n unacknowledged red push run(s): stop before the next push and report it with the failed jobs and your classification (pr-workflow, \"Before starting\"); only a job that no hosted runner acquired is acknowledged without the owner"
}

# verdict <line> <exit>: the end of a wait. Before the verdict, which stays the last line, the lines of main_red_report
# (entry 425); the exit code is the verdict's. The one-read probe (WAIT_FOR_CHECKS_MAX_SECONDS=0, scripts/queue/watch-prs.sh)
# is not the end of a wait and reads nothing of main.
verdict() {
    [ "${MAX:-1}" = 0 ] || main_red_report
    echo "$1"
    exit "$2"
}

read_required_checks() {
    local why
    # shellcheck source=/dev/null
    if ! { [ -f "$READER" ] && . "$READER" && project_config_load && REQUIRED_CHECKS="$(project_config_list required_checks)" \
        && [ -n "$REQUIRED_CHECKS" ]; } 2>/dev/null; then
        why="${PROJECT_CONFIG_REASON:-$READER cannot be read}"
        die "the project's settings (config/workflow/project.json) cannot be used, so the required checks are not known: ${why#config/workflow/project.json: }"
    fi
}

elapsed=0
fails=0
SLEEP_CMD="sleep"
# Only the self-test may replace the sleep (it sets both variables): a leaked WAIT_FOR_CHECKS_SLEEP_CMD
# must not be able to turn a real wait into a busy loop of reads.
if [ -n "${WAIT_FOR_CHECKS_SELF_TEST:-}" ] && [ -n "${WAIT_FOR_CHECKS_SLEEP_CMD:-}" ]; then
    SLEEP_CMD="$WAIT_FOR_CHECKS_SLEEP_CMD"
fi

# pause <seconds>: every sleep of the wait goes through here (see the header).
pause() {
    "$SLEEP_CMD" "$1"
}

# The sleep before the next read: 30 s in the fast phase, 5 minutes after, never past the maximum.
next_step() {
    local remaining
    if [ "$elapsed" -lt "$FAST_PHASE" ]; then STEP="$FAST_STEP"; else STEP="$SLOW_STEP"; fi
    remaining=$((MAX - elapsed))
    [ "$remaining" -ge 0 ] || remaining=0
    [ "$STEP" -le "$remaining" ] || STEP="$remaining"
}

# fetch <output file> <endpoint> <what>: one `gh api` read. A failed call is retried after one step
# of sleep, up to 3 failures in a row; the 4th exits 2. A success resets the count.
fetch() {
    until gh api "$2" > "$1" 2>/dev/null; do
        fails=$((fails + 1))
        [ "$fails" -le 3 ] || die "gh api failed $fails times in a row reading $3"
        next_step
        pause "$STEP"
        elapsed=$((elapsed + STEP))
    done
    fails=0
}

# drop_dynamic_runs <scratch dir>: removes from <dir>/runs.json every check run whose check suite belongs to a
# GitHub-managed workflow run (path under `dynamic/`, see the header). The workflow runs of the SHA are read
# only while a check suite of runs.json has not been seen among them; seen suites are kept in <dir>/suites.json.
drop_dynamic_runs() {
    local dir="$1" unseen
    [ -f "$dir/suites.json" ] || echo '{"seen":[],"dynamic":[]}' > "$dir/suites.json"
    unseen="$(jq -r --slurpfile s "$dir/suites.json" '[.check_runs[] | .check_suite.id // empty]
        | unique | map(select(. as $id | $s[0].seen | any(. == $id) | not)) | length' "$dir/runs.json")" \
        || die "check run data is not readable"
    if [ "$unseen" -gt 0 ]; then
        fetch "$dir/workflow-runs.json" "repos/{owner}/{repo}/actions/runs?head_sha=$SHA&per_page=100" "the workflow runs of $SHA"
        jq --slurpfile r "$dir/workflow-runs.json" '($r[0].workflow_runs // error("no workflow_runs")) as $w
            | {seen: ((.seen + [$w[] | .check_suite_id // empty]) | unique),
               dynamic: ((.dynamic + [$w[] | select((.path // "") | startswith("dynamic/")) | .check_suite_id // empty]) | unique)}' \
            "$dir/suites.json" > "$dir/suites.new" 2>/dev/null || die "workflow run data is not readable"
        mv -- "$dir/suites.new" "$dir/suites.json"
    fi
    jq --slurpfile s "$dir/suites.json" '.check_runs |= map(select((.check_suite.id // null) as $id
        | $id == null or ($s[0].dynamic | any(. == $id) | not)))' "$dir/runs.json" > "$dir/kept.json" \
        || die "check run data is not readable"
    mv -- "$dir/kept.json" "$dir/runs.json"
}

wait_for_checks() {
    local new_sha total pending names missing d
    d="$(mktemp -d)"
    trap 'rm -rf "$d"' EXIT

    while :; do
        if [ -n "$PR" ]; then
            fetch "$d/pr.json" "repos/{owner}/{repo}/pulls/$PR" "PR $PR"
            new_sha="$(jq -r '.head.sha // empty' "$d/pr.json" 2>/dev/null)" || die "PR data is not readable"
            [ -n "$new_sha" ] || die "PR $PR has no head sha"
            if [ -z "$SHA" ]; then
                SHA="$new_sha"
            elif [ "$new_sha" = "$SHA" ]; then
                HEAD_SHOWN=1
            elif [ -n "$EXPECT_HEAD" ] && [ -z "$HEAD_SHOWN" ]; then
                # The PR does not show the pushed SHA yet (see the header): read it again, never adopt the old head.
                lag_reads=$((lag_reads + 1))
                if [ "$lag_reads" -ge "$EXPECT_HEAD_READS" ]; then
                    verdict "HEAD_NOT_ON_PR $new_sha; expected $SHA" 1
                fi
                next_step
                pause "$STEP"
                elapsed=$((elapsed + STEP))
                continue
            else
                verdict "SUPERSEDED $new_sha" 1
            fi
        fi

        fetch "$d/runs.json" "repos/{owner}/{repo}/commits/$SHA/check-runs?filter=latest&per_page=100" "the check runs of $SHA"
        jq -e '.check_runs | type == "array"' "$d/runs.json" > /dev/null 2>&1 || die "check run data is not readable"
        # Keep only the newest run per name and SHA: closing and reopening a PR leaves a second run
        # of a workflow for the same SHA, and the older one (often cancelled) must not decide.
        # Newest = latest started_at (a run not started yet counts as newest), then highest id.
        jq '.check_runs |= (. as $all | map(. as $r | ($r.started_at // "9999") as $s
            | select([$all[] | select(.name == $r.name and .head_sha == $r.head_sha
                and ([(.started_at // "9999"), (.id // 0)] > [$s, ($r.id // 0)]))] | length == 0)))' \
            "$d/runs.json" > "$d/newest.json" || die "check run data is not readable"
        mv -- "$d/newest.json" "$d/runs.json"
        drop_dynamic_runs "$d"
        total="$(jq -r '.check_runs | length' "$d/runs.json")"
        pending="$(jq -r '[.check_runs[] | select(.status != "completed")] | length' "$d/runs.json")"
        missing="$(jq -r --arg required "$REQUIRED_CHECKS" '[.check_runs[].name] as $have
            | [$required | split("\n")[] | select(. != "") | select(. as $n | ($have | index($n)) == null)] | join("; ")' "$d/runs.json")"

        if [ "$total" -gt 0 ] && [ "$pending" = 0 ] && [ -z "$missing" ]; then
            print_rows "$d/runs.json"
            names="$(jq -r '[.check_runs[] | select(.conclusion as $c | ["success", "skipped"] | index($c) | not) | .name] | join("; ")' "$d/runs.json")"
            if [ -z "$names" ]; then
                verdict "ALL_GREEN" 0
            fi
            verdict "FAILED $names" 1
        fi

        # A failed check ends the wait at once, whatever else still runs: the agent reads the failed log
        # and acts while the other jobs go on (agent-loop, section 6, watching-ci.md). With --until-complete no
        # failure ends the wait early.
        failed_names="$(jq -r --arg only "${UNTIL_COMPLETE:-}" '[.check_runs[]
            | select(.status == "completed" and (.conclusion as $c | ["success", "skipped"] | index($c) | not)
                and $only == "") | .name] | join("; ")' "$d/runs.json")"
        if [ -n "$failed_names" ]; then
            print_rows "$d/runs.json"
            names="$(jq -r '[.check_runs[] | select(.status != "completed") | .name] | join("; ")' "$d/runs.json")"
            verdict "FAILED $failed_names${names:+; still running: $names}${missing:+; missing: $missing}" 1
        fi

        if [ -n "${CALL_LIMIT:-}" ] && [ "$elapsed" -ge "$CALL_LIMIT" ] && [ "$elapsed" -lt "$MAX" ]; then
            print_rows "$d/runs.json"
            names="$(jq -r '[.check_runs[] | select(.status != "completed") | .name] | join("; ")' "$d/runs.json")"
            echo "PENDING ${names:-(none running)}${missing:+; missing: $missing}"
            exit 3
        fi

        if [ "$elapsed" -ge "$MAX" ]; then
            print_rows "$d/runs.json"
            names="$(jq -r '[.check_runs[] | select(.status != "completed") | .name] | join("; ")' "$d/runs.json")"
            verdict "TIMEOUT ${names:-(none running)}${missing:+; missing: $missing}" 1
        fi

        next_step
        pause "$STEP"
        elapsed=$((elapsed + STEP))
    done
}

print_rows() {
    jq -r '.check_runs[] | [.name, .status, (.conclusion // "-")] | @tsv' "$1"
}

self_test() {
    local failed=0 dir name expected expected_exit actual code state err
    # Every case runs in this scratch project, with the settings of the case or of the fixtures folder.
    local project settings
    project="$(mktemp -d)"
    # shellcheck disable=SC2064 # expanded now: project is local
    trap "rm -rf -- '$project'" EXIT
    unset GIT_DIR GIT_WORK_TREE
    settings="$project/config/workflow/project.json"
    mkdir -p "$(dirname "$settings")" && git init -q "$project" && cd "$project" || exit 1
    # Stubs of scripts/main-ci-status.sh (entry 425): every case reads a green main unless it says otherwise, so no case
    # reaches the network; the red one also records that it was called.
    printf '#!/bin/bash\necho "61 aaaa #9 success full"\necho "RECENT green=1 light=0 one-platform=0 red=0 running=0 unverified=0 unacknowledged-red=0"\n' > "$project/main-green.sh"
    printf '#!/bin/bash\necho called >> "%s/main-red.called"\necho "62 bbbb #10 failure failed: iOS build"\necho "61 aaaa #9 success full"\necho "RECENT green=1 light=0 one-platform=0 red=1 running=0 unverified=0 unacknowledged-red=1"\nexit 1\n' "$project" > "$project/main-red.sh"
    export WF_MAIN_CI_STATUS="$project/main-green.sh"
    for dir in "$FIXTURES"/*/; do
        name="$(basename "$dir")"
        if [ -e "$dir/project.json" ]; then cp "$dir/project.json" "$settings"; else cp "$FIXTURES/project.json" "$settings"; fi
        expected="$(cat "$dir/expected")"
        expected_exit="$(cat "$dir/expected-exit")"
        state="$(mktemp -d)"
        err="$state/stderr"
        actual="$(PATH="$FIXTURES:$PATH" FAKE_GH_DIR="$dir" FAKE_GH_STATE="$state" \
            WAIT_FOR_CHECKS_SELF_TEST=1 WAIT_FOR_CHECKS_SLEEP_CMD="$FIXTURES/sleep-stub" \
            WAIT_FOR_CHECKS_MAX_SECONDS=3 WAIT_FOR_CHECKS_FAST_SECONDS=2 \
            WAIT_FOR_CHECKS_FAST_STEP=1 WAIT_FOR_CHECKS_SLOW_STEP=1 "$SELF" $(cat "$dir/arg") 2>"$err")"
        code=$?
        if [ -e "$dir/expected-stderr" ] && ! grep -qF -- "$(cat "$dir/expected-stderr")" "$err"; then
            code="$code (stderr lacks '$(cat "$dir/expected-stderr")')"
        fi
        rm -rf "$state"
        if [ "$actual" = "$expected" ] && [ "$code" = "$expected_exit" ]; then
            echo "ok   $name (exit $code)"
        else
            echo "FAIL $name: expected exit $expected_exit and"
            echo "$expected" | sed 's/^/       /'
            echo "     got exit $code and"
            echo "$actual" | sed 's/^/       /'
            failed=1
        fi
    done
    # A red main (entry 425): the MAIN_RED lines come before the verdict, which stays the last line, and the exit code is
    # the verdict's, the same as with a green main; the one-read probe of watch-prs.sh reads nothing of main.
    local fx out_green out_red code_green code_red
    for fx in all-green-sha dependency-submission-failed-tooling-red; do
        state="$(mktemp -d)"
        out_green="$(PATH="$FIXTURES:$PATH" FAKE_GH_DIR="$FIXTURES/$fx" FAKE_GH_STATE="$state" WAIT_FOR_CHECKS_SELF_TEST=1 \
            WAIT_FOR_CHECKS_SLEEP_CMD="$FIXTURES/sleep-stub" WAIT_FOR_CHECKS_MAX_SECONDS=3 WAIT_FOR_CHECKS_FAST_SECONDS=2 \
            WAIT_FOR_CHECKS_FAST_STEP=1 WAIT_FOR_CHECKS_SLOW_STEP=1 "$SELF" $(cat "$FIXTURES/$fx/arg") 2>/dev/null)"; code_green=$?
        rm -rf "$state"; state="$(mktemp -d)"
        out_red="$(PATH="$FIXTURES:$PATH" FAKE_GH_DIR="$FIXTURES/$fx" FAKE_GH_STATE="$state" WAIT_FOR_CHECKS_SELF_TEST=1 \
            WAIT_FOR_CHECKS_SLEEP_CMD="$FIXTURES/sleep-stub" WAIT_FOR_CHECKS_MAX_SECONDS=3 WAIT_FOR_CHECKS_FAST_SECONDS=2 \
            WAIT_FOR_CHECKS_FAST_STEP=1 WAIT_FOR_CHECKS_SLOW_STEP=1 WF_MAIN_CI_STATUS="$project/main-red.sh" "$SELF" $(cat "$FIXTURES/$fx/arg") 2>/dev/null)"; code_red=$?
        rm -rf "$state"
        if [ "$code_red" = "$code_green" ] && [ "$(printf '%s\n' "$out_red" | tail -n 1)" = "$(printf '%s\n' "$out_green" | tail -n 1)" ] \
            && printf '%s\n' "$out_red" | grep -qx 'MAIN_RED 62 bbbb #10 failure failed: iOS build' \
            && printf '%s\n' "$out_red" | grep -q '^MAIN_RED_HINT ' && ! printf '%s\n' "$out_green" | grep -q '^MAIN_'; then
            echo "ok   $fx with a red main: the MAIN_RED lines, then the same last line and exit $code_red"
        else
            echo "FAIL $fx with a red main: exit $code_red against $code_green, last line '$(printf '%s\n' "$out_red" | tail -n 1)'"; failed=1
        fi
    done
    rm -f "$project/main-red.called"; state="$(mktemp -d)"
    out="$(PATH="$FIXTURES:$PATH" FAKE_GH_DIR="$FIXTURES/all-green-sha" FAKE_GH_STATE="$state" WAIT_FOR_CHECKS_MAX_SECONDS=0 \
        WF_MAIN_CI_STATUS="$project/main-red.sh" "$SELF" $(cat "$FIXTURES/all-green-sha/arg") 2>/dev/null)"
    if [ ! -e "$project/main-red.called" ] && ! printf '%s\n' "$out" | grep -q '^MAIN_'; then echo "ok   the one-read probe reads nothing of main"
    else echo "FAIL the one-read probe read main's runs"; failed=1; fi
    rm -rf "$state"
    # No settings file at all, next to check runs that are all green: no answer, and `gh` is not even called.
    rm -f "$settings"
    state="$(mktemp -d)"
    out="$(PATH="$FIXTURES:$PATH" FAKE_GH_DIR="$FIXTURES/all-green-sha" FAKE_GH_STATE="$state" WAIT_FOR_CHECKS_MAX_SECONDS=0 \
        "$SELF" "$(cat "$FIXTURES/all-green-sha/arg")" 2>"$state/stderr")"; code=$?
    if [ "$code" = 2 ] && [ -z "$out" ] && grep -qF 'config/workflow/project.json' "$state/stderr" && [ "$(ls "$state")" = stderr ]; then
        echo "ok   without settings there is no answer"; else
        echo "FAIL without settings: exit $code, '$out', $(cat "$state/stderr"), $(ls "$state")"; failed=1; fi
    rm -rf "$state"
    cp "$FIXTURES/project.json" "$settings"
    # usage errors exit 2
    "$SELF" > /dev/null 2>&1; [ $? = 2 ] || { echo "FAIL no argument does not exit 2"; failed=1; }
    "$SELF" abc > /dev/null 2>&1; [ $? = 2 ] || { echo "FAIL a non-numeric, non-SHA argument does not exit 2"; failed=1; }
    # The sleep stub records each call in $FAKE_GH_STATE/slept. Under the self-test it replaces the sleep: this case
    # sleeps once between its two reads, so the record exists.
    state="$(mktemp -d)"
    out="$(PATH="$FIXTURES:$PATH" FAKE_GH_DIR="$FIXTURES/not-started-then-green" FAKE_GH_STATE="$state" \
        WAIT_FOR_CHECKS_SELF_TEST=1 WAIT_FOR_CHECKS_SLEEP_CMD="$FIXTURES/sleep-stub" \
        WAIT_FOR_CHECKS_MAX_SECONDS=3 WAIT_FOR_CHECKS_FAST_SECONDS=2 \
        WAIT_FOR_CHECKS_FAST_STEP=1 WAIT_FOR_CHECKS_SLOW_STEP=1 "$SELF" "$(cat "$FIXTURES/not-started-then-green/arg")" 2>/dev/null)"; code=$?
    if [ "$code" = 0 ] && [ -s "$state/slept" ]; then echo "ok   the self-test replaces the sleep"; else
        echo "FAIL the sleep stub was not used under the self-test (exit $code, record: $(cat "$state/slept" 2>/dev/null)): $out"; failed=1; fi
    rm -rf "$state"
    # A leaked override of the sleep is ignored outside the self-test: the wait sleeps for real (one step of 1 s
    # before the timeout) and the stub leaves no record.
    state="$(mktemp -d)"
    out="$(PATH="$FIXTURES:$PATH" FAKE_GH_DIR="$FIXTURES/not-started-timeout" FAKE_GH_STATE="$state" \
        WAIT_FOR_CHECKS_SLEEP_CMD="$FIXTURES/sleep-stub" WAIT_FOR_CHECKS_MAX_SECONDS=1 WAIT_FOR_CHECKS_FAST_SECONDS=1 \
        WAIT_FOR_CHECKS_FAST_STEP=1 WAIT_FOR_CHECKS_SLOW_STEP=1 "$SELF" "$(cat "$FIXTURES/not-started-timeout/arg")" 2>/dev/null)"; code=$?
    if [ "$code" = 1 ] && printf '%s' "$out" | grep -q '^TIMEOUT' && [ ! -e "$state/slept" ]; then
        echo "ok   the sleep cannot be replaced outside the self-test"; else
        echo "FAIL a leaked WAIT_FOR_CHECKS_SLEEP_CMD was honored (exit $code, record: $(cat "$state/slept" 2>/dev/null)): $out"; failed=1; fi
    rm -rf "$state"
    "$SELF" --review-first 12 > /dev/null 2>&1; [ $? = 2 ] || { echo "FAIL the removed --review-first is not a usage error"; failed=1; }
    "$SELF" --max-seconds > /dev/null 2>&1; [ $? = 2 ] || { echo "FAIL --max-seconds without a value does not exit 2"; failed=1; }
    "$SELF" --max-seconds x 12 > /dev/null 2>&1; [ $? = 2 ] || { echo "FAIL a non-numeric --max-seconds does not exit 2"; failed=1; }
    "$SELF" 12 13 > /dev/null 2>&1; [ $? = 2 ] || { echo "FAIL two arguments do not exit 2"; failed=1; }
    "$SELF" --expect-head abc 12 > /dev/null 2>&1; [ $? = 2 ] || { echo "FAIL --expect-head with a short SHA does not exit 2"; failed=1; }
    "$SELF" --expect-head 12 > /dev/null 2>&1; [ $? = 2 ] || { echo "FAIL --expect-head without a SHA does not exit 2"; failed=1; }
    "$SELF" --expect-head aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb > /dev/null 2>&1; [ $? = 2 ] \
        || { echo "FAIL --expect-head with a SHA argument does not exit 2"; failed=1; }
    WAIT_FOR_CHECKS_MAX_SECONDS=x "$SELF" 12 > /dev/null 2>&1; [ $? = 2 ] || { echo "FAIL a non-numeric time does not exit 2"; failed=1; }
    if [ "$failed" = 0 ]; then echo "wait-for-checks: self-test passed"; else echo "wait-for-checks: self-test FAILED"; fi
    exit "$failed"
}

if [ "${1:-}" = "--self-test" ] && [ "$#" = 1 ]; then
    self_test
fi

MAX="${WAIT_FOR_CHECKS_MAX_SECONDS:-5400}"
FAST_PHASE="${WAIT_FOR_CHECKS_FAST_SECONDS:-300}"
FAST_STEP="${WAIT_FOR_CHECKS_FAST_STEP:-30}"
SLOW_STEP="${WAIT_FOR_CHECKS_SLOW_STEP:-300}"
for v in "$MAX" "$FAST_PHASE" "$FAST_STEP" "$SLOW_STEP"; do
    case "$v" in
        '' | *[!0-9]*) echo "$USAGE" >&2; echo "the WAIT_FOR_CHECKS_* times are whole seconds" >&2; exit 2 ;;
    esac
done
if [ "$FAST_STEP" = 0 ] || [ "$SLOW_STEP" = 0 ]; then
    echo "the WAIT_FOR_CHECKS_*_STEP times must be at least 1 second" >&2
    exit 2
fi

PR=""
SHA=""
CALL_LIMIT=""
EXPECT_HEAD=""
HEAD_SHOWN=""
lag_reads=0
while [ "$#" -gt 0 ]; do
    case "$1" in
        --until-complete) UNTIL_COMPLETE=1; shift ;;
        --max-seconds)
            [ "$#" -ge 2 ] || { echo "$USAGE" >&2; exit 2; }
            case "$2" in '' | *[!0-9]*) echo "$USAGE" >&2; echo "--max-seconds takes whole seconds" >&2; exit 2 ;; esac
            [ "$2" -ge 1 ] || { echo "$USAGE" >&2; echo "--max-seconds must be at least 1" >&2; exit 2; }
            CALL_LIMIT="$2"; shift 2 ;;
        --expect-head)
            { [ "$#" -ge 2 ] && [[ "$2" =~ ^[0-9a-f]{40}$ ]]; } || { echo "$USAGE" >&2; echo "--expect-head takes a full 40-hex SHA" >&2; exit 2; }
            EXPECT_HEAD="$2"; shift 2 ;;
        *) break ;;
    esac
done
if [ "$#" != 1 ]; then
    echo "$USAGE" >&2
    exit 2
fi
if [[ "$1" =~ ^[0-9a-f]{40}$ ]]; then
    [ -z "$EXPECT_HEAD" ] || { echo "$USAGE" >&2; echo "--expect-head needs a PR number, not a SHA" >&2; exit 2; }
    SHA="$1"
elif [[ "$1" =~ ^[0-9]+$ ]]; then
    PR="$1"
    SHA="$EXPECT_HEAD"
else
    echo "$USAGE" >&2
    exit 2
fi
for tool in gh jq; do
    command -v "$tool" >/dev/null 2>&1 || die "$tool is not installed"
done
read_required_checks
wait_for_checks
