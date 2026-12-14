#!/usr/bin/env bash
# Local quality gate — must pass before an agent (or a human) pushes a branch.
# Mirrors ci.yml's jobs so CI is a confirmation, not a discovery step.
#
#   scripts/pre-push-check.sh               the gate: every step its scope needs, last line `GATE_EXIT <n> HEAD <sha>`.
#                                           It starts only after the local review: it refuses (exit 1, before any step)
#                                           unless the verdict recorded for HEAD is APPROVE or ESCALATE_TO_HUMAN
#                                           (gate_review_precondition; the order and why: tm-agent-loop, section 5)
#   scripts/pre-push-check.sh --static      only the repo checks, the self-tests and the static checks (groups a and b
#                                           below), same commands, same lock; last line `STATIC_EXIT <n> HEAD <sha>`.
#                                           NOT a gate pass: no push hook, gate-result.sh or merge-subtask.sh accepts
#                                           it. A pass on a clean tree is noted in `.static-passed` in the git dir, so
#                                           that the full gate of the same commit and scope does not repeat it ("Static
#                                           pass" below). The implementer may run it in its worktree.
#   scripts/pre-push-check.sh --self-test   the self-test of the log prune, the step order (full, light, test-only), the static pass,
#                                           the stop at the first failure, --static, the workflow config step, when the
#                                           gate wiring step runs, the review precondition, the
#                                           epic-subtask detection, the UI risk, the iOS UI selection and the narrowed pass (no real
#                                           step runs; exit 0 = all ok)
#
# Exit codes: 0 = all required checks passed. Non-zero = do not push (2: usage).
#
# Stop at the first failure. When a step fails, no later step runs: the gate prints the step's failure block, then
# `Gate stopped after "<step>". Fix it and run the gate again. Do not push.` and exits 1. That holds for the quiet
# self-test steps too. Why: a failed run cost about 20 minutes whatever failed, and in the session-ended epic five of
# twelve red runs were found by a check of a few seconds only after the builds and the UI tests had run.
#
# Order: by measured cost (the PR that set it has the table: chore/gate-stop-at-first-failure), across both platforms,
# a step never before one it depends on:
#   (a) the repo checks and the script self-tests (no build)
#   (b) the static checks of both platforms: SwiftLint pin, SwiftLint and its rules' self-tests, Android lint, detekt
#       (detekt detektTyped, all source sets, androidTest and androidHostTest included). Android lint before detekt
#       because it is cheaper: median 4.4 s against 15.8 s over the gate logs of 2026-11-29 to 2026-12-03 (68 and 69
#       runs). A tie would put detekt first: it caught most of the late failures.
#   A stop in (a) or (b), and any --static run, is not a fix attempt of the retry budget (tm-pr-workflow, retry-budget.md).
#       -- end of --static; then, before the long steps, the iOS secrets config and the stray UI emulator --
#   (w) the gate's own wiring: scripts/checks/gate-wiring.sh plants one violation per step of (a) and (b) in a scratch
#       copy and fails when the gate does not stop on it. 1.5 to 2.5 minutes, so it runs only when the branch's own diff
#       has a file that can disconnect a check (GATE_WIRING_PATHS), whatever the decision is: in a light gate too, and
#       also when (a) and (b) were left out for a noted --static pass. Otherwise a `skip` line says why. A diff that
#       cannot be read runs it. Never in --static.
#   (c) unit tests: Android/KMP allTests test, then the iOS package tests (after the test-only XCFramework they link)
#       with coverage, and their logic coverage against config/ios-package-coverage-floors.properties
#   (d) coverage verify, assembleDebug and the checks of its output, the production XCFramework and the iOS build
#   (e) the Android UI tests, then the iOS UI tests
# Static pass (owner decision of 2026-12-12, W3 of docs/epics/workflow-speed-and-rules.md): the full gate leaves (a) and
# (b) out when `.static-passed` of this checkout says that --static passed for exactly this commit, base, decision and
# scope, and the tree is clean (gate_static_reusable). It prints the skip with the time and the logs of that run. A note
# that is missing, malformed or for anything else runs them. Room's stale schema output is still cleared, and the WEAKER
# lines of the workflow config step are printed again from that run's log. The note is
# not taken on its own word: the log folder it names must hold that run's own last line, `STATIC_EXIT 0 HEAD <commit>`,
# as the last line of `static-exit.log`, which the run writes when it ends (gate_static_exit).
# Running note (owner decision of 2026-12-12, W4 of docs/epics/workflow-speed-and-rules.md): a full gate that is not
# narrowed writes `<head> <pid>` to `.gate-running` in the git dir once (a) and (b) have passed or were skipped for a
# noted --static pass, and (w) has passed or was skipped, and removes it when it ends. While that process lives, the push hook lets an epic's integration
# branch be pushed and its PR be opened as a draft, so CI runs next to the long steps. It is not a pass.
# The light/test-only/full decision, the iOS and UI scopes, the limits and the pins decide which steps run, not their
# order.
#
# test-only (scripts/classify-changes.sh --test-scope: every changed file is a test source, owner decision D6 of
# docs/epics/gate-speed-and-live-activity-flake.md): (a) as always; (b) SwiftLint, detekt and, when a Kotlin test
# changed (a `gradle:` line), Android lint; (c) only the named Gradle test tasks, and for named iOS packages the
# test-only XCFramework variant they link and only those packages' tests and coverage floors; (d) coverage verify and
# the Room schema export check. Skipped, each with a `skip` line that says why (a skipped step is not a pass): the full unit tests,
# the coverage report, assembleDebug and its analytics check, the production XCFramework and its check, the iOS build
# and its analytics check, the checks before the long steps and both UI suites.
# An epic subtask (gate_epic_subtask_tip: the branch is `<type>/<slug>-<subtask>`, exactly one local
# `feature/epic/<slug>` matches it and its tip is an ancestor of HEAD) is classified for test-only, for the UI scope and
# for the iOS steps from that tip, not from the merge-base with origin/main, and so is (w), in a light gate too; every
# base-compared check keeps the merge-base. Such a narrowed
# pass is recorded in `.gate-passed-heads` (scripts/epic/merge-subtask.sh) but writes no push marker, and removes a
# marker an earlier run left: no push can rest on it.
# UI risk (owner decision of 2026-12-12, W1 of docs/epics/workflow-speed-and-rules.md): an epic subtask found the same
# way runs no UI suite when its plan says `ui_risk: none` for it and for every subtask of its `gate_with`; the epic's
# final gate runs both. Any other answer (a reason, no line, no plan, no matching block, something unreadable) runs the
# suites its UI scope names (gate_ui_risk). A pass without them is a narrowed pass as above: recorded, no push marker.
# iOS UI selection (owner decision D7 of docs/epics/gate-speed-and-live-activity-flake.md): on an epic subtask found the same way, when the iOS UI suite
# runs anyway, scripts/classify-changes.sh --ui-select maps the changed paths since that tip to iOS UI-test classes, and
# the iOS UI step runs only those (scripts/ios-ui-tests.sh --tests <class>, once per class, one run). The gate prints
# the selection and the paths behind it. Any other path, a mixed diff, an error, no integration branch or an answer
# gate_read_ui_select does not accept is the full suite; an ordinary branch and the integration branch always run the
# full suite, and the Android UI suite is never narrowed. A pass with a selection is a narrowed pass as above: recorded,
# no push marker.
# CI's order is its own (ci.yml); this order is local only. The self-test pins the order: a change of it changes
# the self-test's expected list in the same diff.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

# prune_gate_logs <root>: removes the run directories of the gate's logs that are older than 3 days, and only those:
# a directory directly under <root> whose whole name is YYYYMMDD-HHMMSS-<pid>, the name the gate gives its own run
# (GATE_LOG_DIR below). Any other directory under <root> stays, whatever its age, because <root> may be set with
# TM_GATE_LOG_DIR to a directory that holds other things.
prune_gate_logs() {
    local root="$1" dir name
    for dir in "$root"/*/; do
        [ -d "$dir" ] || continue
        name="$(basename "$dir")"
        [[ "$name" =~ ^[0-9]{8}-[0-9]{6}-[0-9]+$ ]] || continue
        find "${dir%/}" -maxdepth 0 -type d -mtime +3 -exec rm -rf {} + 2>/dev/null || true
    done
}

# What reaches the terminal: one line per step, and for the failed step the failure block. The full output of every
# step goes to a log file in the agent workspace, so a red run costs about a page, not the whole build log
# (the output of a gate run used to be thousands of lines). The first failed step stops the gate (header).
GATE_STEP_NO=0
GATE_QUIET_PASSED=0
GATE_CURRENT_STEP=""
GATE_STEP_LOG=""   # the log of the step that runs now (run_step); the iOS UI step writes its simulator log next to it

# gate_failure_excerpt <log>: what a failed step shows. Gradle's "What went wrong" block (at most 20 lines), then the
# first 40 error lines of the log (compiler errors, failed tests, assertion and exception lines, detekt findings,
# the gate's own "!!" lines). A log with neither shows its last 40 lines, so a failure is never printed empty.
gate_failure_excerpt() {
    local log="$1" went errors
    went="$(awk '/^\* What went wrong:/{f=1} /^\* Try:/{f=0} f' "$log" | head -n 20)"
    errors="$(grep -E '^e: |: error:|: Error:|FAILED|Exception|AssertionError|\[[A-Za-z]+\]$|^!! ' "$log" | head -n 40)"
    if [ -z "$went" ] && [ -z "$errors" ]; then
        errors="$(tail -n 40 "$log")"
    fi
    [ -n "$went" ] && printf '%s\n' "$went" | sed 's/^/      /'
    [ -n "$errors" ] && printf '%s\n' "$errors" | sed 's/^/      /'
    return 0
}

# gate_exec <command...>: runs one step's command. The one place a step's command is started, so the self-test can
# replace it (and record GATE_CURRENT_STEP, the step's name) without running anything.
gate_exec() {
    "$@"
}

# gate_stop <step>: the end of a run whose step failed. No later step runs.
gate_stop() {
    echo
    echo "Logs of every step: $GATE_LOG_DIR"
    echo "Gate stopped after \"$1\". Fix it and run the gate again. Do not push."
    exit 1
}

# run_step <name> <command...>: runs the command with all its output in a log file, prints one line (status, name,
# seconds, log path) and, for a failed step, the failure block, then stops the gate (gate_stop). With GATE_QUIET=true
# a step that passed prints nothing (the caller prints one summary line, `gate_quiet_summary`): for the self-test
# loops, which have dozens of steps; a failed quiet step stops the gate like any other.
run_step() {
    local name="$1"; shift
    local log started elapsed status slug
    GATE_STEP_NO=$((GATE_STEP_NO + 1))
    GATE_CURRENT_STEP="$name"
    slug="$(printf '%s' "$name" | tr -c 'A-Za-z0-9' '-' | cut -c1-48)"
    log="$(printf '%s/%02d-%s.log' "$GATE_LOG_DIR" "$GATE_STEP_NO" "$slug")"
    GATE_STEP_LOG="$log"
    started=$SECONDS
    gate_exec "$@" >"$log" 2>&1
    status=$?
    elapsed=$((SECONDS - started))
    if [ $status -eq 0 ]; then
        if [ "${GATE_QUIET:-false}" = true ]; then
            GATE_QUIET_PASSED=$((GATE_QUIET_PASSED + 1))
        else
            printf '  ok    %-40s %4ss  %s\n' "$name" "$elapsed" "$log"
        fi
        return 0
    fi
    printf '  FAIL  %-40s %4ss  %s\n' "$name" "$elapsed" "$log"
    gate_failure_excerpt "$log"
    echo "      full log: $log"
    gate_stop "$name"
}

# One line for a loop of quiet steps: how many passed. A failed one printed its own FAIL line and stopped the gate.
gate_quiet_summary() {
    printf '  ok    %-40s %4s  %s\n' "$1: $GATE_QUIET_PASSED passed" "" "$GATE_LOG_DIR"
    GATE_QUIET_PASSED=0
}

# gate_skip <name> <reason>: one line for a step that the test-only class does not run, or that this branch's diff does not
# call for (gate_wiring_check). It is not a pass, and it starts nothing (no gate_exec), so the self-test's step lists do
# not hold it.
gate_skip() {
    printf '  skip  %-40s        %s\n' "$1" "$2"
}

# gate_self_test_list <group>...: the self-tests of the groups, one `<name>\t<script>` line each
# (scripts/checks/self-tests.sh). Its own function so the self-test of this script can give a fixed list.
gate_self_test_list() {
    scripts/checks/self-tests.sh --list "$@"
}

# gate_run_self_tests <summary label> <group>...: one quiet gate step per self-test of the groups, each with its own
# log (numbered like run_step's), up to TM_GATE_SELF_TEST_JOBS at once (default 8; 1 runs them one after another).
# The split is fixed before any worker starts: worker w runs the self-tests at list positions w, w+jobs, w+2*jobs, ...,
# in list order, so no worker claims anything another one could also claim (no shared claim at all). After a failure no
# worker starts another, the running ones end, then each failed one prints its FAIL line and failure block and the gate
# stops on the first failed in list order (the self-tests not started are counted). A passing group prints the one
# summary line. The list is read on fd 3 and every self-test's stdin is /dev/null. Fail closed: a list that cannot be
# read, or no temp directory for the workers' state, stops the gate; a self-test that left no result is a failure.
# Parallel since S6 of docs/epics/gate-speed-and-live-activity-flake.md: 10 parallel runs in a row passed after the
# cause of the one parallel failure was fixed (a pipe race in scripts/classify-changes.sh's fixture check).
# The split replaced a shared claim (each worker took the next index with `mkdir "$state/claim-$i"`): in CI two workers
# once claimed the same index although mkdir is atomic, and the self-test ran twice (CI_FLAKES.md,
# tooling-gate-parallel-self-test-double-start, run 47680419198). The owner decided not to look for the cause and to
# remove the shared claim, at some cost of the balance between workers.
# TM_GATE_SELF_TEST_RUNS=<file> (the self-test sets it): each worker appends one line per self-test it starts (index,
# name, worker number, pid, time).
gate_run_self_tests() {
    local label="$1" list name script jobs state n i w rc elapsed result first_failed="" not_started=0
    local -a names=() scripts=() logs=() pids=()
    shift
    if ! list="$(gate_self_test_list "$@")"; then
        echo "  FAIL  self-test list (scripts/checks/self-tests.sh --list $* failed)"
        gate_stop "self-test list ($*)"
    fi
    while IFS=$'\t' read -r -u 3 name script; do
        [ -n "$name" ] || continue
        GATE_STEP_NO=$((GATE_STEP_NO + 1))
        names+=("$name")
        scripts+=("$script")
        logs+=("$(printf '%s/%02d-%s.log' "$GATE_LOG_DIR" "$GATE_STEP_NO" \
            "$(printf '%s' "$name" | tr -c 'A-Za-z0-9' '-' | cut -c1-48)")")
    done 3<<< "$list"
    n=${#names[@]}
    jobs="${TM_GATE_SELF_TEST_JOBS:-8}"
    case "$jobs" in '' | *[!0-9]* | 0) jobs=8 ;; esac
    if ! state="$(mktemp -d 2>/dev/null)"; then
        echo "  FAIL  self-tests ($label): no temp directory for the workers"
        gate_stop "$label"
    fi
    w=0
    while [ "$w" -lt "$jobs" ] && [ "$w" -lt "$n" ]; do
        (
            # This worker's own positions only: w, w+jobs, ... (the started-, done- files of an index are written by
            # its one worker; the stop file is the only one every worker reads).
            i=$w
            while [ "$i" -lt "$n" ] && [ ! -e "$state/stop" ]; do
                : >"$state/started-$i"
                [ -z "${TM_GATE_SELF_TEST_RUNS:-}" ] \
                    || echo "run $i (${names[$i]}) worker $w pid ${BASHPID:-$$} at ${SECONDS}s" >>"$TM_GATE_SELF_TEST_RUNS"
                GATE_CURRENT_STEP="${names[$i]}"
                started=$SECONDS
                gate_exec "${scripts[$i]}" --self-test >"${logs[$i]}" 2>&1 </dev/null
                rc=$?
                echo "$rc $((SECONDS - started))" >"$state/done-$i"
                [ "$rc" -eq 0 ] || : >"$state/stop"
                i=$((i + jobs))
            done
        ) &
        pids+=("$!")
        w=$((w + 1))
    done
    [ "${#pids[@]}" -eq 0 ] || wait "${pids[@]}"
    i=0
    while [ "$i" -lt "$n" ]; do
        if [ -f "$state/done-$i" ]; then
            read -r rc elapsed <"$state/done-$i" || { rc=1; elapsed=0; }
            result="$rc"
        elif [ -f "$state/started-$i" ]; then
            result=noresult; elapsed=0
        else
            not_started=$((not_started + 1)); i=$((i + 1)); continue
        fi
        if [ "$result" = 0 ]; then
            GATE_QUIET_PASSED=$((GATE_QUIET_PASSED + 1))
        else
            printf '  FAIL  %-40s %4ss  %s\n' "${names[$i]}" "$elapsed" "${logs[$i]}"
            [ "$result" = noresult ] && echo "      !! the self-test left no result (its worker ended early)"
            gate_failure_excerpt "${logs[$i]}"
            echo "      full log: ${logs[$i]}"
            [ -n "$first_failed" ] || first_failed="${names[$i]}"
        fi
        i=$((i + 1))
    done
    rm -rf "$state"
    if [ -n "$first_failed" ]; then
        GATE_CURRENT_STEP="$first_failed"
        [ "$not_started" -eq 0 ] || echo "      $not_started self-test(s) of $label not started after the failure"
        GATE_QUIET_PASSED=0
        gate_stop "$first_failed"
    fi
    gate_quiet_summary "$label"
}

gate_have_swiftlint() {
    command -v swiftlint >/dev/null 2>&1
}

# run_limited <seconds> <command> [args...]: runs the command with a hard limit for the whole step
# (scripts/run-limited.sh: it kills the command's process group when the limit is hit, exit code 124).
run_limited() {
    scripts/run-limited.sh "$@"
}

# One UI-test step: the platform's runner script under a time limit, with its own elapsed time. The runner prints
# the pins it ran on (emulator and image, simulator and runtime, Xcode). No retry: red is red (tm-testing). The run
# is recorded by scripts/ui-flake.sh (its log, its result), which says when a pass follows a failure that nothing
# related explains: a local flake, counted and logged like a CI flake (tm-pr-workflow, "Flake log"). The record never
# changes the step's result. The runner gets the step's log as TM_UI_STEP_LOG: scripts/ios-ui-tests.sh keeps the
# simulator's log of a run that did not pass next to it (`<step log without .log>-simulator.log`),
# scripts/android-ui-tests.sh the device log (`<step log without .log>-logcat.log`). An iOS run of an epic subtask's
# selection (IOS_UI_CLASSES, gate_ui_select) is recorded with --selected, so ui-flake.sh never takes its pass as the
# pass of a flake.
ui_tests_step() {
    local label="$1" platform="$2" limit="$3" started=$SECONDS status log result
    local -a selected=()
    shift 3
    log="$(mktemp)"
    TM_UI_STEP_LOG="$GATE_STEP_LOG" run_limited "$limit" "$@" 2>&1 | tee "$log"
    status=${PIPESTATUS[0]}
    if [ $status -eq 124 ]; then
        echo "$label: timeout, the step was killed at the limit of ${limit} s"
    fi
    echo "$label: $((SECONDS - started)) s (limit ${limit} s)"
    result=fail
    [ $status -eq 0 ] && result=pass
    if [ "$platform" = ios ] && [ -n "${IOS_UI_CLASSES:-}" ]; then selected=(--selected); fi
    gate_ui_flake_record --platform "$platform" --result "$result" --log "$log" --context gate ${selected[@]+"${selected[@]}"} || true
    rm -f "$log"
    return $status
}
# gate_ui_flake_record <args>: records a UI-test run with scripts/ui-flake.sh. Its own function so the self-test can
# see the arguments.
gate_ui_flake_record() {
    scripts/ui-flake.sh --record "$@"
}

# Limits for the whole UI step of each platform: config/ui-test-limits.properties is their one source of truth
# (scripts/main-ui-run.sh reads the same file), with the measurements they come from.
ui_test_limit() {
    local value
    value="$(sed -n "s/^$1=\([0-9][0-9]*\)\$/\1/p" config/ui-test-limits.properties 2>/dev/null)"
    if [ -z "$value" ]; then
        echo "pre-push-check: no integer $1 in config/ui-test-limits.properties" >&2
        exit 1
    fi
    printf '%s' "$value"
}

# Coverage floors (config/kover-floors.properties) only go up: compared with the merge base, in
# every classification, light included (no Gradle needed). Same check as CI's tooling job, which
# compares with the PR's base commit. Fail closed: a missing or non-executable script, or no
# merge-base with origin/main (BASE_REF fell back to HEAD~1, which is not this branch's base),
# fails the step.
check_kover_floors() {
    local script="$REPO_ROOT/scripts/check-kover-floors.sh"
    if [ ! -f "$script" ] || [ ! -x "$script" ]; then
        echo "scripts/check-kover-floors.sh is missing or not executable"
        return 1
    fi
    if [ "$BASE_REF" = HEAD~1 ]; then
        echo "no merge-base with origin/main: nothing to compare the floors with"
        return 1
    fi
    "$script" --base "$BASE_REF"
}

# iOS coverage floors (config/ios-package-coverage-floors.properties) only go up, every entry has its package and every
# package with Tests/ its entry: compared with the merge base, in every classification (no Xcode needed), like the
# Kover floors. Same check as CI's tooling job. Fail closed like check_kover_floors.
check_ios_coverage_floors() {
    local script="$REPO_ROOT/scripts/check-ios-coverage.sh"
    if [ ! -f "$script" ] || [ ! -x "$script" ]; then
        echo "scripts/check-ios-coverage.sh is missing or not executable"
        return 1
    fi
    if [ "$BASE_REF" = HEAD~1 ]; then
        echo "no merge-base with origin/main: nothing to compare the floors with"
        return 1
    fi
    "$script" --base "$BASE_REF"
}

# Room schema (Decision 4 of docs/epics/protected-paths-review-2.md): exported schema files are
# append-only, a version bump has its schema file, migration and test, no destructive fallback.
# Compared with the merge base, in every classification, light included (no Gradle needed). Same
# check as CI's tooling job, which compares with the PR's base commit. Fail closed as above.
check_room_schema() {
    local script="$REPO_ROOT/scripts/check-room-schema.sh"
    if [ ! -f "$script" ] || [ ! -x "$script" ]; then
        echo "scripts/check-room-schema.sh is missing or not executable"
        return 1
    fi
    if [ "$BASE_REF" = HEAD~1 ]; then
        echo "no merge-base with origin/main: nothing to compare the Room schema with"
        return 1
    fi
    "$script" --base "$BASE_REF"
}

# The project's settings (config/workflow/): valid, fitting the repository, and compared with the merge base. A setting that
# became weaker does not fail the step: it is for the reviewer, and gate_weaker_lines shows it. In every classification
# (no build needed). Fail closed as check_kover_floors.
check_workflow_config() {
    local script="$REPO_ROOT/scripts/check-workflow-config.sh"
    if [ ! -f "$script" ] || [ ! -x "$script" ]; then
        echo "scripts/check-workflow-config.sh is missing or not executable"
        return 1
    fi
    "$script" --validate || return 1
    if [ "$BASE_REF" = HEAD~1 ]; then
        echo "no merge-base with origin/main: nothing to compare the settings with"
        return 1
    fi
    "$script" --base "$BASE_REF"
}

# gate_weaker_lines <log>...: the WEAKER lines of a workflow config step in the gate's own output. A log that is not there
# has none (the step itself passed or failed on its own).
gate_weaker_lines() {
    grep -h '^WEAKER ' "$@" 2>/dev/null | sed 's/^/        /'
    return 0
}

# --- (a) the repo checks and the script self-tests: every classification, no build ---
gate_repo_checks() {
    # --base: the slug of a record this branch deleted must not be named in any other file (CI: same check, base fetched by the script).
    run_step "board check" scripts/check-board.sh --base "$BASE_REF"

    # Protected paths (.github/CODEOWNERS): the file must be valid. Same command as CI's tooling job.
    run_step "protected paths" scripts/check-protected-paths.sh --validate

    # The workflow's settings. CI's tooling job runs the script's --self-test, which also validates the committed settings.
    run_step "workflow config" check_workflow_config
    gate_weaker_lines "$GATE_STEP_LOG"

    # A diff that touches .github/workflows/pr-review.yml, or adds a reference to secrets in a workflow file, is pushed
    # by the owner, not the agent (tm-agent-loop, section 5). The push hook allows a push only after this gate passed,
    # so a failure here keeps the agent from pushing such a branch. Every other workflow change passes.
    run_step "workflow guard" scripts/check-workflow-guard.sh --base "$BASE_REF"

    # A push trigger may name only branches that never have a pull request (main): a push run and a pull_request run for the
    # same head commit are two runs. CI's tooling job runs this script's --self-test, which also scans the committed workflows.
    run_step "ci triggers" scripts/check-ci-triggers.sh

    # No println/print in production Kotlin: detekt cannot see them (config/detekt/detekt.yml). Same command as CI's tooling job.
    run_step "no println" scripts/check-no-println.sh

    # Every swiftlint:disable comment under iosApp/ has a ` - <reason>` (SwiftLint accepts one without). Same command as CI's tooling job.
    run_step "swiftlint disable reason" scripts/check-swiftlint-disable-reason.sh

    # The app and the widget carry one version and one build number: every MARKETING_VERSION and every
    # CURRENT_PROJECT_VERSION of the Xcode project is equal (docs/release/ios-release-build.md). Same as CI's tooling job.
    run_step "ios version settings" scripts/check-ios-version-settings.sh

    # The colors in the code of both apps equal the color tokens of design/tokens.json, light and dark, and no production
    # Kotlin under androidApp/ reads a Material color role without a token. Same command as CI's tooling job.
    run_step "design tokens" scripts/check-design-tokens.sh

    # scripts/README.md indexes every script under scripts/ (one line each). Same as CI's tooling job.
    run_step "scripts index check" scripts/checks/scripts-index.sh --check

    # The list of heavy scripts (scripts/classify-changes.sh) must name every script that a build or test
    # step runs, or a script change would be called light by mistake. In CI `classify-changes.sh --github`
    # runs the same check first and fails its step.
    run_step "heavy scripts check" scripts/check-heavy-scripts.sh

    run_step "kover floors" check_kover_floors
    run_step "ios coverage floors" check_ios_coverage_floors
    run_step "room schema" check_room_schema

    # Script self-tests: the lists scripts/checks/self-tests-tooling.list and scripts/checks/self-tests.list, which
    # CI runs too. Their check fails when a script with a --self-test is on neither. Last in (a): together they take
    # minutes, every other check of (a) about a second.
    run_step "self-test list check" scripts/checks/self-tests.sh --check
    gate_run_self_tests "script self-tests (tooling, macos)" tooling macos
}

# --- (b) the static checks of both platforms (unless the decision is light), cheapest first ---
gate_static_checks() {
    # test-only keeps SwiftLint on whatever the test source is (D6: the steps that stay on).
    if [ "$RUN_IOS_STEPS" = true ] || [ "$DECISION" = test-only ]; then
        if ! gate_have_swiftlint; then
            echo "  FAIL  swiftlint: not installed (scripts/swiftlint-pin.sh --install <dir>, then put <dir> first on PATH)"
            gate_stop "swiftlint"
        fi
        # The version in config/swiftlint.pin is what CI installs; another version here could pass what CI fails.
        run_step "swiftlint version" scripts/swiftlint-pin.sh --check
        run_step "swiftlint" bash -c 'cd iosApp && swiftlint lint --strict'
        # The SwiftLint rules' self-tests, group `ios-swiftlint` of scripts/checks/self-tests.list: the
        # two rules that keep hardcoded user-visible strings out of iOS code, and the `optional_try`
        # custom rule with its "Invalid configuration" check. They need swiftlint, like the step above.
        gate_run_self_tests "script self-tests (ios-swiftlint)" ios-swiftlint
    fi
    if [ "$DECISION" = full ]; then
        # Clear Room's schema build output before the first Gradle step (lint, the tests and assembleDebug all run
        # :data:copyRoomSchemas). Room writes it only when the schema differs from the committed one, so an entity
        # change that was built and then reverted leaves a stale file that copyRoomSchemas would copy back over
        # data/schemas/, a false red in "room schema export fresh". Without it the KSP tasks run again (about 2 seconds
        # on a warm build) and write it only for a real difference; copyRoomSchemas finds no source and leaves
        # data/schemas/ alone. scripts/check-room-schema.sh --self-test checks that this line comes first.
        rm -rf "$REPO_ROOT/data/build/intermediates/room/schemas"
        run_step "android lint"  ./gradlew lint --console=plain
        # All of detekt's source sets, androidTest and androidHostTest included (detektTyped is the type-resolution run).
        run_step "detekt"        ./gradlew detekt detektTyped --console=plain
    elif [ "$DECISION" = test-only ]; then
        # The same clearing first (the test tasks run :data:copyRoomSchemas as well), then detekt, and Android lint
        # only for a Kotlin test change (D6; O2: KMP test sources count as Kotlin).
        rm -rf "$REPO_ROOT/data/build/intermediates/room/schemas"
        if [ -n "$TEST_GRADLE_TASKS" ]; then
            run_step "android lint"  ./gradlew lint --console=plain
        else
            gate_skip "android lint" "test-only: no Kotlin test source changed"
        fi
        run_step "detekt"        ./gradlew detekt detektTyped --console=plain
    fi
}

# The iOS build needs this git-ignored file (README "iOS", step 2; CI writes a placeholder).
# Without it xcodebuild fails at settings resolution (LEARNINGS.md, item 4). It holds a Maps key: this is an
# existence test only, the file is never read, sourced or printed, and the gate never creates it. Fail-safe:
# anything that makes the test false (no file, a directory, an unreadable parent directory) stops the gate;
# nothing here can skip the iOS steps.
IOS_SECRETS_CONFIG="iosApp/TrailMetrics/Secrets.xcconfig"
ios_secrets_config_present() {
    [ -f "$REPO_ROOT/$IOS_SECRETS_CONFIG" ] && return 0
    echo "!!  iOS secrets config missing: $IOS_SECRETS_CONFIG"
    echo "    This branch's changes need the iOS steps, and the iOS build cannot start without"
    echo "    this git-ignored file. Create it as README.md, \"Setup\" > \"iOS\", step 2 describes,"
    echo "    in this checkout (a new clone or worktree does not have it). Never commit it."
    return 1
}

# pre_long_check <name> <command...>: a check of the machine, not of the branch, that stops the gate before the long
# steps when they could not run anyway. Its output is printed either way, so a pass that checked nothing (no adb)
# says so.
pre_long_check() {
    local name="$1" out
    shift
    GATE_CURRENT_STEP="$name"
    if ! out="$(gate_exec "$@" 2>&1)"; then
        printf '%s\n' "$out"
        echo
        echo "Gate stopped before the long steps. Do not push."
        exit 1
    fi
    echo "==> $name"
    [ -n "$out" ] && printf '%s\n' "$out" | sed 's/^/    /'
    return 0
}

# --- before the long steps (full gate only): what would make them fail for a reason that is not the branch ---
gate_pre_long_checks() {
    if [ "$RUN_IOS_STEPS" = true ]; then
        pre_long_check "iOS secrets config" ios_secrets_config_present
    fi
    # Gate run 9 of the session-ended epic: the Android UI step failed after about 20 minutes because another
    # subtask's emulator-5560 was still attached. Only that serial, the dedicated one (scripts/check-ui-emulator-free.sh);
    # the developer's own emulator does not trip it, and the gate never ends an emulator.
    if [ "$RUN_ANDROID_UI" = true ]; then
        pre_long_check "ui emulator free" scripts/check-ui-emulator-free.sh
    fi
    if [ "$DECISION" = test-only ]; then
        gate_skip "iOS secrets config" "test-only: no iOS app build (the package tests do not read it)"
        gate_skip "ui emulator free" "test-only: no UI suite"
    fi
}

# --- (w) the gate's own wiring (full gate only, any decision) ---

# The files that can disconnect a check, as patterns of a `case` (`*` also matches `/`): every script, the workflow's
# settings, detekt's settings, SwiftLint's settings at any depth and its pin, the Gradle build files at any depth and the
# version catalog.
GATE_WIRING_PATHS=(
    'scripts/*'
    'config/workflow/*'
    'config/detekt/*'
    '.swiftlint.yml' '*/.swiftlint.yml'
    'config/swiftlint.pin'
    '*.gradle.kts' '*.gradle'
    'gradle.properties' '*/gradle.properties'
    'gradle/libs.versions.toml'
)

# gate_diff_has <pattern>...: 0 when the branch's own diff has a file that matches a pattern, and when the diff cannot be read
# (fail safe); 1 when it has none. GATE_DIFF_WHY says why. An epic subtask's own diff starts at its integration tip
# (gate_epic_subtask_tip, asked here because a light decision has not asked it), any other branch's at the merge-base with
# origin/main. A renamed file counts with both its paths.
gate_diff_has() {
    local base="$BASE_REF" from="the merge-base with origin/main" out list path pattern found=""
    if [ "$base" = HEAD~1 ]; then
        GATE_DIFF_WHY="the diff cannot be read: no merge-base with origin/main"
        return 0
    fi
    if out="$(gate_epic_subtask_tip)"; then
        base="${out%% *}"
        from="the tip of ${out#* }"
    fi
    if ! list="$(mktemp 2>/dev/null)"; then
        GATE_DIFF_WHY="the diff cannot be read: no temporary file"
        return 0
    fi
    if ! git -C "$REPO_ROOT" diff --no-ext-diff --no-renames --name-only -z --end-of-options "$base" HEAD >"$list" 2>/dev/null; then
        rm -f "$list"
        GATE_DIFF_WHY="the diff cannot be read: git diff from ${base:0:12} failed"
        return 0
    fi
    while IFS= read -r -d '' path; do
        for pattern in "$@"; do
            # shellcheck disable=SC2254 # a pattern on purpose
            case "$path" in $pattern) found="$path"; break 2 ;; esac
        done
    done <"$list"
    rm -f "$list"
    if [ -n "$found" ]; then
        GATE_DIFF_WHY="$found changed since $from"
        return 0
    fi
    GATE_DIFF_WHY="no changed file since $from can disconnect a check"
    return 1
}

gate_wiring_check() {
    if gate_diff_has "${GATE_WIRING_PATHS[@]}"; then
        echo "==> gate wiring: $GATE_DIFF_WHY"
        run_step "gate wiring" scripts/checks/gate-wiring.sh
    else
        gate_skip "gate wiring" "$GATE_DIFF_WHY"
    fi
}

# --- (c) unit tests of both platforms ---
gate_unit_tests() {
    local ios_packages=""
    if [ "$DECISION" = full ]; then
        run_step "unit tests"    ./gradlew allTests test --console=plain
    elif [ "$DECISION" = test-only ]; then
        if [ -n "$TEST_GRADLE_TASKS" ]; then
            # One word per task; gate_read_test_scope accepted only task names (letters, digits, `:`, `_`, `-`).
            # shellcheck disable=SC2086
            run_step "unit tests (test-only)" ./gradlew $TEST_GRADLE_TASKS --console=plain
        else
            gate_skip "unit tests" "test-only: no Kotlin test source changed"
        fi
        if [ -z "$TEST_IOS_PACKAGES" ]; then
            gate_skip "KMP XCFramework (test-only variant)" "test-only: no iOS package test changed"
            gate_skip "iOS package tests" "test-only: no iOS package test changed"
            gate_skip "iOS package coverage" "test-only: no iOS package test changed"
        fi
        ios_packages="$TEST_IOS_PACKAGES"
    fi
    # test-only with iOS packages: the test-only variant still builds (O10: the package tests link it), and only the
    # named packages are tested.
    if [ "$RUN_IOS_STEPS" = true ] || [ -n "$ios_packages" ]; then
        # The Swift package tests use the Kotlin test support (SwiftTestFlow and the rest), which only
        # the test-only variant of the framework holds (:shared-uitest, ADR-002 "Amendment"). So the
        # variant is built here first (a dependency: it runs before the package tests that link it), the
        # way CI's ios-build job builds it. The production build in (d) switches back (the stamp records the variant).
        run_step "KMP XCFramework (test-only variant)" scripts/build-kmp-framework.sh --variant uitest

        # Every iosApp/Packages/<Name>/ with a Tests/ directory is tested; others are skipped. With arguments
        # (test-only), only the packages they name; a named package that does not exist fails the step. Each package's
        # coverage (docs/quality/ios-coverage.md) goes to <coverage dir>/<Name>.xcresult and, as xccov's JSON report,
        # <Name>.json, which the next step reads.
        local coverage_dir="$GATE_LOG_DIR/ios-coverage"
        # shellcheck disable=SC2016,SC2086 # the script is single-quoted on purpose; one word per package name
        run_step "iOS package tests" bash -c '
            set -uo pipefail
            coverage_dir="$1"
            shift
            mkdir -p "$coverage_dir" || exit 1
            filter="$PWD/scripts/filter-xcode-log.sh"
            if [ ! -f "$filter" ] || [ ! -x "$filter" ]; then
                echo "scripts/filter-xcode-log.sh is missing or not executable: xcodebuild not run"
                exit 1
            fi
            SIM_ID="$(xcrun simctl list devices available iPhone \
                | grep -oE "[0-9A-F]{8}-([0-9A-F]{4}-){3}[0-9A-F]{12}" | tail -1)"
            if [ -z "$SIM_ID" ]; then
                echo "No available iPhone simulator (see LEARNINGS.md: xcodebuild -downloadPlatform iOS)"
                exit 1
            fi
            status=0
            if [ "$#" -gt 0 ]; then
                pkgs=()
                for name in "$@"; do
                    if [ ! -f "iosApp/Packages/$name/Package.swift" ]; then
                        echo "--- $name: no iosApp/Packages/$name/Package.swift, but the test-only scope names it"
                        exit 1
                    fi
                    pkgs+=("iosApp/Packages/$name/")
                done
            else
                pkgs=(iosApp/Packages/*/)
            fi
            for pkg in "${pkgs[@]}"; do
                name="$(basename "$pkg")"
                if [ ! -d "$pkg/Tests" ]; then
                    echo "--- $name: no Tests/, skipped"
                    continue
                fi
                echo "--- $name: xcodebuild test"
                rm -rf "$coverage_dir/$name.xcresult" "$coverage_dir/$name.json"
                (cd "$pkg" && xcodebuild test \
                    -scheme "$name" \
                    -destination "platform=iOS Simulator,id=$SIM_ID" \
                    -skipMacroValidation \
                    -enableCodeCoverage YES \
                    -resultBundlePath "$coverage_dir/$name.xcresult" \
                    CODE_SIGNING_ALLOWED=NO 2>&1 | "$filter") || status=1
                xcrun xccov view --report --json "$coverage_dir/$name.xcresult" >"$coverage_dir/$name.json" \
                    || { echo "--- $name: no coverage report from xccov"; status=1; }
            done
            exit $status
        ' ios-package-tests "$coverage_dir" $ios_packages
        # Each package's logic-file line coverage and its floor, printed on every run (config/ios-package-coverage-floors.properties).
        # shellcheck disable=SC2086 # one word per package name
        run_step "iOS package coverage" scripts/check-ios-coverage.sh --results "$coverage_dir" $ios_packages
    fi
}

# Coverage report (Kover, merged across modules in the root project). Best-effort: never stops the gate; the
# enforced part is the "coverage verify" step.
gate_coverage_report() {
    local out line
    out="$(mktemp 2>/dev/null || echo "")"
    if [ -n "$out" ] \
        && ./gradlew :koverXmlReport :koverHtmlReport :koverLog --console=plain >"$out" 2>&1; then
        line="$(grep -m1 'line coverage:' "$out" | sed 's/^.*line coverage: *//' || true)"
        echo "    merged line coverage: ${line:-unknown}"
        echo "    report: $REPO_ROOT/build/reports/kover/html/index.html (XML: build/reports/kover/report.xml)"
    else
        echo "    warning: coverage report failed; continuing (does not affect the gate result)"
        [ -n "$out" ] && tail -n 20 "$out" | sed 's/^/    /'
    fi
    [ -n "$out" ] && rm -f "$out"
    return 0
}

# --- (d) coverage verify and the builds ---
gate_builds() {
    if [ "$DECISION" = full ]; then
        echo "==> coverage report (best-effort, non-blocking)"
        GATE_CURRENT_STEP="coverage report"
        gate_exec gate_coverage_report || true

        # Regression gate: each module's koverVerify rules (minimum line coverage in domain, data and
        # the three androidApp feature modules, values in config/kover-floors.properties; the other
        # modules have no rules yet).
        run_step "coverage verify" ./gradlew koverVerify --console=plain

        run_step "assembleDebug" ./gradlew assembleDebug --console=plain
        # Crashlytics without Analytics or the advertising ID (owner decision 2026-11-25): reads the merged manifest
        # that assembleDebug just wrote.
        run_step "no analytics (android)" scripts/check-no-analytics-linked.sh --android

        # Schema export freshness: the build must leave data/schemas/ as committed. Room's KSP step
        # rewrites the current version's schema file when an entity changed without a version bump,
        # and adds a file for a new version. A converter that keeps its column type does not change
        # the exported schema, so this step does not see it (the migration harness and tm-pr-review
        # item 12 do). Only after the Gradle build ran.
        run_step "room schema export fresh" scripts/check-room-schema.sh --check-export-fresh
    elif [ "$DECISION" = test-only ]; then
        # D6 keeps koverVerify on and skips the builds. The schema export check is a check of what the Gradle steps
        # left (koverVerify builds :data too), so it stays; the analytics check reads assembleDebug's output, so not.
        gate_skip "coverage report" "test-only: not run (the enforced part, coverage verify, runs)"
        run_step "coverage verify" ./gradlew koverVerify --console=plain
        gate_skip "assembleDebug" "test-only: no app build"
        gate_skip "no analytics (android)" "test-only: no app build to read"
        run_step "room schema export fresh" scripts/check-room-schema.sh --check-export-fresh
        gate_skip "KMP XCFramework" "test-only: no production framework build"
        gate_skip "production framework check" "test-only: no production framework build"
        gate_skip "swift api dump" "test-only: no production framework build"
        gate_skip "iOS build" "test-only: no iOS app build"
        gate_skip "no analytics (ios)" "test-only: no iOS app build to read"
    fi
    if [ "$RUN_IOS_STEPS" = true ]; then
        # Same hash-gated script as the Xcode scheme pre-action, so the iOS build never links a stale
        # XCFramework, whichever Xcode scheme is picked up.
        run_step "KMP XCFramework" scripts/build-kmp-framework.sh

        # No test-only Kotlin (the Swift test support of :shared-uitest) in the production framework
        # that was just built; the same check runs in CI's ios-build job.
        run_step "production framework check" scripts/check-production-framework.sh

        # The Swift-visible API of the framework just built equals the committed dump (config/swift-api/);
        # the same check runs in CI's ios-build job.
        run_step "swift api dump" scripts/check-swift-api.sh

        # Both xcodebuild steps print their output (stderr too) through scripts/filter-xcode-log.sh,
        # which drops Xcode's dumps of the build settings it passes to script phases (`export NAME\=value`
        # lines, a Maps key among them). pipefail keeps xcodebuild's failure. Fail closed: without an
        # executable filter the step fails before xcodebuild starts, so nothing unfiltered is printed.
        run_step "iOS build" bash -c '
            set -o pipefail
            filter="$PWD/scripts/filter-xcode-log.sh"
            if [ ! -f "$filter" ] || [ ! -x "$filter" ]; then
                echo "scripts/filter-xcode-log.sh is missing or not executable: xcodebuild not run"
                exit 1
            fi
            cd iosApp
            xcodebuild build \
                -project TrailMetrics.xcodeproj \
                -scheme TrailMetrics \
                -destination "generic/platform=iOS Simulator" \
                -skipMacroValidation \
                ARCHS=arm64 \
                EXCLUDED_ARCHS=x86_64 \
                ONLY_ACTIVE_ARCH=NO \
                CODE_SIGNING_ALLOWED=NO 2>&1 | "$filter"
        '
        # The app the step above built: no analytics or advertising-ID code linked (owner decision 2026-11-25).
        run_step "no analytics (ios)" scripts/check-no-analytics-linked.sh --ios
    fi
}

# --- (e) the UI tests: Android, then iOS ---
gate_ui_tests() {
    if [ "$DECISION" = test-only ]; then
        echo "==> Android UI tests"
        echo "    skipped: test-only diff (scripts/classify-changes.sh --test-scope): no UI suite runs"
        echo "==> iOS UI tests"
        echo "    skipped: test-only diff (scripts/classify-changes.sh --test-scope): no UI suite runs"
        return 0
    fi
    # The Android UI tests: the full instrumented suite on the dedicated AVD (scripts/android-ui-tests.sh boots
    # it, prints the emulator, image, API and ABI it ran on, and goes through heavy-run like every Gradle run).
    if [ "$RUN_ANDROID_UI" = true ]; then
        run_step "Android UI tests" ui_tests_step "Android UI tests" android "$ANDROID_UI_LIMIT" scripts/android-ui-tests.sh
    else
        echo "==> Android UI tests"
        if [ "${UI_RISK_SKIP:-false}" = true ]; then
            echo "    skipped: $UI_RISK_NOTE"
        else
            echo "    skipped: the UI scope of this branch is $UI_SCOPE (decision $DECISION)"
        fi
    fi
    # The iOS UI tests: the full suite of scheme TrailMetricsUITests on the pinned simulator
    # (scripts/ios-ui-tests.sh builds the test-only variant, prints the simulator, runtime and Xcode it ran
    # on and filters the log through scripts/filter-xcode-log.sh; a run that did not pass keeps the simulator's log
    # next to the step's log). Only when the branch's UI scope includes iOS.
    # Last: `--variant uitest` leaves the test-only framework at the debug path, and a normal build after it
    # rebuilds the production one. On an epic subtask with an iOS UI selection (gate_ui_select), only the selected
    # classes run, in the same one run of the script.
    if [ "$RUN_IOS_STEPS" = true ] && [ "$RUN_IOS_UI" = true ]; then
        if [ -n "${IOS_UI_CLASSES:-}" ]; then
            local class
            local -a selected=()
            for class in $IOS_UI_CLASSES; do selected+=(--tests "$class"); done
            echo "==> iOS UI tests: the selection of epic subtask $GATE_SUBTASK_LABEL ($((${#selected[@]} / 2)) classes, scripts/classify-changes.sh --ui-select)"
            run_step "iOS UI tests" ui_tests_step "iOS UI tests" ios "$IOS_UI_LIMIT" scripts/ios-ui-tests.sh "${selected[@]}"
        else
            run_step "iOS UI tests" ui_tests_step "iOS UI tests" ios "$IOS_UI_LIMIT" scripts/ios-ui-tests.sh
        fi
    else
        echo "==> iOS UI tests"
        if [ "${UI_RISK_SKIP:-false}" = true ]; then
            echo "    skipped: $UI_RISK_NOTE"
        else
            echo "    skipped: the UI scope of this branch is $UI_SCOPE (decision $DECISION)"
        fi
    fi
}

# The review verdict (report only): the pr-reviewer subagent's verdict, recorded by the session as one line
# `<full sha> <VERDICT>` (tm-pr-review skill), in the git dir like the pass marker. It never stops the gate, never
# changes the exit code and never writes the pass marker.
report_review_verdict() {
    local head short file content sha
    head="$(git -C "$REPO_ROOT" rev-parse HEAD 2>/dev/null)" || head=""
    short="$(git -C "$REPO_ROOT" rev-parse --short HEAD 2>/dev/null)" || short="unknown"
    file="$(git -C "$REPO_ROOT" rev-parse --path-format=absolute --git-path .review-verdict 2>/dev/null)" || file=""
    if [ -z "$file" ] || [ ! -e "$file" ]; then
        echo "no review verdict recorded for HEAD $short"
        return 0
    fi
    # A valid file is one short line; anything larger is malformed without reading it.
    if [ ! -f "$file" ] || [ "$(wc -c <"$file" 2>/dev/null | tr -d ' ')" -gt 100 ]; then
        echo "review verdict file is malformed"
        return 0
    fi
    content="$(LC_ALL=C tr -d '\000' <"$file" 2>/dev/null)" || content=""
    if [[ ! "$content" =~ ^([0-9a-f]{40}|[0-9a-f]{64})\ (APPROVE|CHANGES|ESCALATE_TO_HUMAN)$ ]]; then
        echo "review verdict file is malformed"
        return 0
    fi
    sha="${BASH_REMATCH[1]}"
    if [ -n "$head" ] && [ "$sha" = "$head" ]; then
        echo "review verdict for HEAD $short: ${BASH_REMATCH[2]}"
    else
        echo "no review verdict recorded for HEAD $short (last verdict was for ${sha:0:${#short}})"
    fi
    return 0
}

# The full gate runs only after the local review (owner decision of 2026-12-09, queue 6): the order is
# `scripts/pre-push-check.sh --static`, the local review, then the full gate; the reason is in tm-agent-loop, section 5.
# gate_review_allowed <sha>: does the local review of exactly <sha> allow a push (scripts/local-review-gate.sh check)?
# Its own function so the self-test can give fixed answers.
gate_review_allowed() {
    scripts/local-review-gate.sh check "$1" >/dev/null 2>&1
}

# gate_combination_reviewed: the one gate run with no review of its own commit by design, the combination of an epic's
# integration unit (`gate_with`: "the gate runs once on the combination, each is reviewed on its own", epic-orchestration,
# plan-format.md and subtask-merge.md, step 7). Yes (0) when HEAD is an epic subtask (gate_epic_subtask_tip), HEAD is a
# merge commit, at least two of its parents are not in the integration tip, and the local review of each of those
# parents allows it (gate_review_allowed). A subtask brought up to the tip (one parent outside it) is not a combination.
gate_combination_reviewed() {
    local out tip parent outside=0
    out="$(gate_epic_subtask_tip)" || return 1
    tip="${out%% *}"
    for parent in $(git -C "$REPO_ROOT" rev-list --parents -n 1 HEAD 2>/dev/null | cut -d' ' -f2-); do
        git -C "$REPO_ROOT" merge-base --is-ancestor "$parent" "$tip" 2>/dev/null && continue
        gate_review_allowed "$parent" || return 1
        outside=$((outside + 1))
    done
    [ "$outside" -ge 2 ]
}

# gate_review_precondition <mode>: 0 when the run may start. A --static run always may. A full run needs the recorded
# local-review verdict of HEAD (`.review-verdict` in the git dir, `<full sha> <VERDICT>`, written by
# scripts/local-review-record-verdict.sh) to be APPROVE or ESCALATE_TO_HUMAN; CHANGES, a verdict of another commit, a
# malformed file or none refuse, with the reason, unless HEAD is the combination of an epic integration unit
# (gate_combination_reviewed) and its own verdict is not CHANGES. report_review_verdict below still reports the verdict as before.
gate_review_precondition() {
    local head file content why changes=false
    [ "$1" = static ] && return 0
    head="$(git -C "$REPO_ROOT" rev-parse HEAD 2>/dev/null)" || head=""
    file="$(git -C "$REPO_ROOT" rev-parse --path-format=absolute --git-path .review-verdict 2>/dev/null)" || file=""
    if [ -z "$head" ]; then
        why="HEAD cannot be read"
    elif [ -z "$file" ] || [ ! -e "$file" ]; then
        why="no local-review verdict is recorded"
    elif [ ! -f "$file" ] || [ "$(wc -c <"$file" 2>/dev/null | tr -d ' ')" -gt 100 ]; then
        why="the review verdict file is malformed"
    else
        content="$(LC_ALL=C tr -d '\000' <"$file" 2>/dev/null)" || content=""
        if [[ ! "$content" =~ ^([0-9a-f]{40}|[0-9a-f]{64})\ (APPROVE|CHANGES|ESCALATE_TO_HUMAN)$ ]]; then
            why="the review verdict file is malformed"
        elif [ "${BASH_REMATCH[1]}" != "$head" ]; then
            why="the recorded verdict is for ${BASH_REMATCH[1]:0:12}, not for HEAD ${head:0:12} (a new commit needs a new review)"
        elif [ "${BASH_REMATCH[2]}" = CHANGES ]; then
            why="the verdict for HEAD ${head:0:12} is CHANGES: fix the findings as a new commit and review it"
            changes=true
        else
            return 0
        fi
    fi
    # A CHANGES verdict of HEAD itself refuses, also for a combination: the halves' reviews count only when HEAD has none.
    if [ "$changes" = false ] && gate_combination_reviewed; then
        echo "Review: HEAD is the combination of an epic integration unit; each half's own review allows it."
        return 0
    fi
    echo "!!  The full gate runs after the local review, and $why."
    echo "    Order: scripts/pre-push-check.sh --static, then the local review (tm-agent-loop, section 4; its verdict is"
    echo "    recorded by scripts/local-review-record-verdict.sh), then this gate. Why: tm-agent-loop, section 5."
    echo "Gate stopped before any step. Do not push."
    return 1
}

# Report only: the local UI flakes that were detected (a UI step that failed and then passed with no related change)
# and are not yet in CI_FLAKES.md, and the review verdict. Never stops the gate.
gate_end_reports() {
    echo "==> local UI flakes not yet logged (report only, never fails the gate)"
    scripts/ui-flake.sh --pending 2>&1 | sed 's/^/    /' || true
    echo
    echo "==> review verdict (report only, never fails the gate)"
    report_review_verdict || true
}

# gate_running_begin, gate_running_end: the running note (header, "Running note"). Only a full gate that may end in a push
# marker writes one, and a run removes only its own. A failure to write it is no failure of the gate: the hook then blocks.
gate_running_begin() {
    local file
    [ "$GATE_MODE" != static ] && [ "$DECISION" = full ] && [ "$GATE_NARROWED" != true ] || return 0
    file="$(git -C "$REPO_ROOT" rev-parse --path-format=absolute --git-path .gate-running 2>/dev/null)" || return 0
    if echo "$GATE_HEAD $$" > "$file"; then GATE_RUNNING_FILE="$file"; fi
}
gate_running_end() {
    [ -n "${GATE_RUNNING_FILE:-}" ] && [ "$(cat "$GATE_RUNNING_FILE" 2>/dev/null)" = "$GATE_HEAD $$" ] && rm -f "$GATE_RUNNING_FILE"
    return 0
}

# gate_static_file: the path of this checkout's static-pass note (a linked worktree has its own).
gate_static_file() {
    git -C "$REPO_ROOT" rev-parse --path-format=absolute --git-path .static-passed 2>/dev/null
}

# gate_static_scope: what decides which checks (a) and (b) run and against what, as one word: the base, the decision,
# whether the iOS steps run and whether a test-only diff has Gradle tests (Android lint).
gate_static_scope() {
    echo "$(git -C "$REPO_ROOT" rev-parse --verify --quiet "$BASE_REF^{commit}" 2>/dev/null || echo no-base):$DECISION:$RUN_IOS_STEPS:$([ -n "$TEST_GRADLE_TASKS" ] && echo gradle || echo -)"
}

# gate_tree_clean: no changed and no untracked file (git-ignored ones aside). An error is a no.
gate_tree_clean() {
    local out
    out="$(git -C "$REPO_ROOT" status --porcelain --untracked-files=all 2>/dev/null)" && [ -z "$out" ]
}

# gate_static_begin: a --static run starts. The note of an earlier run goes, so a run that fails leaves none, and the
# tree is looked at before the first check.
gate_static_begin() {
    local file
    GATE_STATIC_CLEAN=false
    file="$(gate_static_file)" && rm -f "$file"
    if gate_tree_clean; then GATE_STATIC_CLEAN=true; fi
}

# gate_static_note: a --static run passed. One line, `<head> <scope> <UTC time> <log directory>`, only when the tree was
# clean before and after the checks and HEAD is the commit they ran on. Anything else writes nothing.
gate_static_note() {
    local file
    [ "${GATE_STATIC_CLEAN:-false}" = true ] && gate_tree_clean \
        && [ "$(git -C "$REPO_ROOT" rev-parse HEAD 2>/dev/null)" = "$GATE_HEAD" ] \
        && [[ "$GATE_HEAD" =~ ^[0-9a-f]{40}$ ]] && file="$(gate_static_file)" || return 1
    printf '%s %s %s %s\n' "$GATE_HEAD" "$(gate_static_scope)" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$GATE_LOG_DIR" > "$file"
}

# gate_static_exit <exit code>: the last line of a --static run, also kept in its log folder for gate_static_reusable.
# It is called from the EXIT trap, so it states the exit code the process really has. A run that stopped before it had a
# log folder only prints it, and a line that cannot be written only means that the full gate runs the checks again.
gate_static_exit() {
    local line="STATIC_EXIT $1 HEAD $GATE_HEAD"
    if [ -d "${GATE_LOG_DIR:-}" ]; then { echo "$line" > "$GATE_LOG_DIR/static-exit.log"; } 2>/dev/null; fi
    echo "$line"
}

# gate_static_reusable: 0 when the full gate may leave (a) and (b) out (header, "Static pass"); sets GATE_STATIC_FROM to
# the time and the logs of the run it relies on, and GATE_STATIC_LOGS to its log folder. Every doubt is a 1.
gate_static_reusable() {
    local file head scope when logs extra
    GATE_STATIC_FROM=""
    GATE_STATIC_LOGS=""
    file="$(gate_static_file)" && [ -f "$file" ] && [ "$(wc -l < "$file" | tr -d ' ')" = 1 ] || return 1
    read -r head scope when logs extra < "$file" || return 1
    [ "$head" = "$GATE_HEAD" ] && [ "$head" = "$(git -C "$REPO_ROOT" rev-parse HEAD 2>/dev/null)" ] || return 1
    [ "$scope" = "$(gate_static_scope)" ] || return 1
    case "$scope" in no-base:*) return 1 ;; esac
    [[ "$when" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]] && [ -n "$logs" ] && [ -z "$extra" ] || return 1
    [ "$(tail -n 1 "$logs/static-exit.log" 2>/dev/null)" = "STATIC_EXIT 0 HEAD $GATE_HEAD" ] || return 1
    gate_tree_clean || return 1
    GATE_STATIC_FROM="$when, logs $logs"
    GATE_STATIC_LOGS="$logs"
}

# The end of a --static run that passed. No pass marker, no `.gate-passed-heads` line, and its last line is
# STATIC_EXIT, which scripts/gate-result.sh does not read. So no push and no merge can rest on it.
gate_finish_static() {
    echo
    echo "Logs of every step: $GATE_LOG_DIR"
    echo "Static checks passed (repo checks, self-tests, static checks). This is not a gate pass:"
    echo "run scripts/pre-push-check.sh before a push."
    if gate_static_note; then
        echo "Noted for this commit and scope: the full gate does not repeat these checks."
    else
        echo "Not noted (the tree was not clean, or HEAD moved): the full gate runs these checks again."
    fi
    exit 0
}

# The end of a full gate run: every step that ran passed (a failed one stopped the gate).
gate_finish_full() {
    local marker passed
    echo
    echo "Logs of every step: $GATE_LOG_DIR"
    # --git-path resolves to this checkout's own git dir: .git/ in the main checkout,
    # .git/worktrees/<name>/ in a linked worktree (where .git is a file, not a directory).
    # block-git-push.sh resolves the marker the same way.
    if [ "$GATE_NARROWED" = true ]; then
        # A narrowed pass of an epic subtask (test-only, or the iOS UI selection, classified from the integration tip):
        # recorded below for scripts/epic/merge-subtask.sh, but no push marker, and a marker an earlier run left is
        # removed, so no push rests on this run. Fail closed: a marker that cannot be removed fails the run.
        echo "All required checks of the ${GATE_NARROWED_KIND:-test-only class} passed for epic subtask $GATE_SUBTASK_LABEL."
        echo "Narrowed subtask pass: recorded for scripts/epic/merge-subtask.sh; no push marker written. A push needs a full gate."
        marker="$(git -C "$REPO_ROOT" rev-parse --path-format=absolute --git-path .pre-push-check-passed)" \
            && rm -f "$marker" \
            || { echo "!!  could not remove the push marker of an earlier run; this narrowed pass records nothing."; exit 1; }
    else
        echo "All required checks passed. Safe to commit/push."
        marker="$(git -C "$REPO_ROOT" rev-parse --path-format=absolute --git-path .pre-push-check-passed)" \
            && touch "$marker" \
            || { echo "!!  could not write the pass marker; the push hook will block. Re-run once fixed."; exit 1; }
    fi
    if [ "$(git -C "$REPO_ROOT" rev-parse HEAD 2>/dev/null)" = "$GATE_HEAD" ]; then
        passed="$(git -C "$REPO_ROOT" rev-parse --path-format=absolute --git-path .gate-passed-heads)" \
            && echo "$GATE_HEAD" >> "$passed" \
            || { echo "!!  could not record the gated commit; the epic merge step will refuse it."; exit 1; }
    else
        echo "!!  HEAD moved during the run: the pass is for $GATE_HEAD, which is no longer HEAD; run the gate again."
        exit 1
    fi
    exit 0
}

# The whole run, in the order of the header. --static ends after (b); a full run after a noted --static starts after (b).
gate_run_sequence() {
    if [ "$GATE_MODE" = static ]; then
        gate_static_begin
        gate_repo_checks
        gate_static_checks
        gate_finish_static
    fi
    if gate_static_reusable; then
        echo "==> repo checks, self-tests and static checks"
        echo "    skipped: --static passed for this commit and scope at $GATE_STATIC_FROM"
        gate_weaker_lines "$GATE_STATIC_LOGS"/*-workflow-config.log
        # gate_static_checks clears it before its first Gradle step; the reason is there.
        rm -rf "$REPO_ROOT/data/build/intermediates/room/schemas"
    else
        gate_repo_checks
        gate_static_checks
    fi
    gate_pre_long_checks
    gate_wiring_check
    gate_running_begin
    gate_unit_tests
    gate_builds
    gate_ui_tests
    gate_end_reports
    gate_finish_full
}

# The last line of every run, the early refusals included, with the exit code the process really has. A --static run
# says STATIC_EXIT: it is not a gate result and scripts/gate-result.sh never reads it.
gate_set_exit_trap() {
    if [ "$GATE_MODE" = static ]; then
        trap 'gate_static_exit "$?"' EXIT
    else
        trap 'rc=$?; gate_running_end; echo "GATE_EXIT $rc HEAD $GATE_HEAD"' EXIT
    fi
}

# gate_epic_subtask_tip: is HEAD an epic subtask (O1 of docs/epics/gate-speed-and-live-activity-flake.md, accepted by
# the owner)? Yes when all three hold: HEAD's branch is `<type>/<slug>-<subtask>` (type feature, bugfix or chore, no
# further `/`); exactly one local branch `feature/epic/<slug>` matches it (its slug followed by `-` and at least one
# character); and that branch's tip is an ancestor of HEAD (the subtask was brought up to it, subtask-merge.md, step 2).
# Then it prints `<tip sha> <integration branch>` and returns 0; otherwise it prints why not and returns 1. Any error
# is a no: the caller then keeps the merge-base with origin/main, the stricter base. No argument, so the hooks that
# match the gate's command text are not affected; the iOS UI selection of an epic subtask takes its base the same way.
gate_epic_subtask_tip() {
    local branch rest refs ref slug matches=0 match="" tip
    branch="$(git -C "$REPO_ROOT" symbolic-ref --quiet --short HEAD 2>/dev/null)" || { echo "HEAD is not on a branch"; return 1; }
    rest="${branch#*/}"
    case "$branch" in
        feature/* | bugfix/* | chore/*) ;;
        *) echo "branch $branch is not <type>/<slug>-<subtask>"; return 1 ;;
    esac
    case "$rest" in
        '' | */*) echo "branch $branch is not <type>/<slug>-<subtask>"; return 1 ;;
    esac
    refs="$(git -C "$REPO_ROOT" for-each-ref --format='%(refname)' refs/heads/feature/epic/ 2>/dev/null)" \
        || { echo "cannot list the local feature/epic/ branches"; return 1; }
    while IFS= read -r ref; do
        slug="${ref#refs/heads/feature/epic/}"
        case "$slug" in '' | */* | "$ref") continue ;; esac
        case "$rest" in
            "$slug"-?*) matches=$((matches + 1)); match="feature/epic/$slug" ;;
        esac
    done <<< "$refs"
    if [ "$matches" -eq 0 ]; then
        echo "no local feature/epic/<slug> matches branch $branch"
        return 1
    fi
    if [ "$matches" -gt 1 ]; then
        echo "$matches local feature/epic/<slug> branches match branch $branch"
        return 1
    fi
    tip="$(git -C "$REPO_ROOT" rev-parse --verify --quiet "refs/heads/$match^{commit}" 2>/dev/null)" \
        || { echo "cannot read the tip of $match"; return 1; }
    if ! git -C "$REPO_ROOT" merge-base --is-ancestor "$tip" HEAD 2>/dev/null; then
        echo "the tip of $match (${tip:0:12}) is not an ancestor of HEAD"
        return 1
    fi
    echo "$tip $match"
}

# gate_test_scope_base: the base the test-only class is computed from. TEST_SCOPE_BASE is the integration tip for an
# epic subtask (gate_epic_subtask_tip) and BASE_REF, the merge-base with origin/main, otherwise. GATE_SUBTASK_LABEL
# names the subtask (empty when it is none), GATE_SUBTASK_NOTE says which base was taken and why.
gate_test_scope_base() {
    local out branch
    TEST_SCOPE_BASE="$BASE_REF"
    GATE_SUBTASK_LABEL=""
    if out="$(gate_epic_subtask_tip)"; then
        TEST_SCOPE_BASE="${out%% *}"
        branch="$(git -C "$REPO_ROOT" symbolic-ref --quiet --short HEAD 2>/dev/null)"
        GATE_SUBTASK_LABEL="$branch of ${out#* } (tip ${TEST_SCOPE_BASE:0:12})"
        GATE_SUBTASK_NOTE="epic subtask $GATE_SUBTASK_LABEL: the test-only class is taken from that tip"
    else
        GATE_SUBTASK_NOTE="not an epic subtask ($out): the test-only class is taken from the merge-base with origin/main"
    fi
}

# gate_read_ui_risk <plan text> <subtask branch>: reads `ui_risk:` of the plan's subtask whose `branch:` is <subtask
# branch>, and of every subtask its `gate_with:` names (the gate runs once on such a pair). Returns 0 only when each of
# them says exactly `ui_risk: none`; otherwise returns 1 and prints why, and the caller runs the UI suites (fail safe).
# A block starts at `- id: <id>` and ends at the next one or at the end of the fenced yaml; a comment after ` #` is ignored.
gate_read_ui_risk() {
    local plan="$1" branch="$2"
    awk -v branch="$branch" '
        function value(line) {
            sub(/^[^:]*:/, "", line); sub(/[ \t]+#.*$/, "", line); gsub(/^[ \t]+|[ \t]+$/, "", line); return line
        }
        /^```/ { id = ""; next }
        /^- id:/ { id = value($0); if (id in seen) twice = id; seen[id] = 1; next }
        id == "" { next }
        /^  branch:/ { if (value($0) == branch) { own = id; owners++ } next }
        /^  ui_risk:/ { risk[id] = value($0); has[id]++; next }
        /^  gate_with:/ { with[id] = value($0); next }
        END {
            if (twice != "") { print "the plan has two subtasks with the id " twice; exit 1 }
            if (owners != 1) { print "the plan has " (owners + 0) " subtasks with the branch " branch; exit 1 }
            list = with[own]; gsub(/[][,]/, " ", list)
            n = split(own " " list, ids, " ")
            for (i = 1; i <= n; i++) {
                if (!(ids[i] in seen)) { print "gate_with names " ids[i] ", which the plan does not have"; exit 1 }
                if (has[ids[i]] != 1) { print ids[i] " has no single ui_risk line"; exit 1 }
                if (risk[ids[i]] != "none") { print ids[i] " is marked: " (risk[ids[i]] == "" ? "(empty)" : risk[ids[i]]); exit 1 }
            }
        }' <<< "$plan"
}

# gate_ui_risk: whether the UI suites of an epic subtask run (header, "UI risk"). Only when a suite would run and the
# branch is an epic subtask (GATE_SUBTASK_LABEL, set by gate_test_scope_base). The plan is the integration tip's copy,
# never the subtask's own, so a subtask cannot take its own mark away. When the plan says `none`, both suites
# are off and the pass is narrowed; UI_RISK_NOTE says what was decided and why, for the report.
gate_ui_risk() {
    local out branch why plan plan_path
    UI_RISK_NOTE=""
    UI_RISK_SKIP=false
    [ "$RUN_ANDROID_UI" = true ] || [ "$RUN_IOS_UI" = true ] || return 0
    [ -n "${GATE_SUBTASK_LABEL:-}" ] || return 0
    if ! out="$(gate_epic_subtask_tip)"; then
        UI_RISK_NOTE="the UI tests run: the epic of this subtask cannot be read ($out)"
        return 0
    fi
    branch="$(git -C "$REPO_ROOT" symbolic-ref --quiet --short HEAD 2>/dev/null)"
    plan_path="docs/epics/${out#* feature/epic/}.md"
    if ! plan="$(git -C "$REPO_ROOT" show "${out%% *}:$plan_path" 2>/dev/null)"; then
        UI_RISK_NOTE="the UI tests run: no plan at $plan_path on the integration tip"
    elif why="$(gate_read_ui_risk "$plan" "$branch" 2>&1)"; then
        RUN_ANDROID_UI=false
        RUN_IOS_UI=false
        UI_RISK_SKIP=true
        GATE_NARROWED=true
        GATE_NARROWED_KIND="gate without the UI suites"
        UI_RISK_NOTE="no UI suite runs: the plan says ui_risk: none. The epic's final gate runs both; this is not a UI pass"
    else
        UI_RISK_NOTE="the UI tests run: $why"
    fi
}

# gate_touches_ios <base>: prints true when the diff from <base> to HEAD has an iOS path (IOS_PATHS, not
# IOS_PATHS_EXCLUDED), false when it has none, and true when the list cannot be read (fail safe).
gate_touches_ios() {
    local list path answer=false
    list="$(mktemp 2>/dev/null)" || { echo true; return 0; }
    if git -C "$REPO_ROOT" diff --no-ext-diff --no-renames --name-only -z --end-of-options "$1" HEAD >"$list" 2>/dev/null; then
        while IFS= read -r -d '' path; do
            if [[ "$path" =~ $IOS_PATHS ]] && [[ ! "$path" =~ $IOS_PATHS_EXCLUDED ]]; then answer=true; fi
        done <"$list"
    else
        answer=true
    fi
    rm -f "$list"
    echo "$answer"
}

# gate_subtask_scope: an epic subtask is scoped by its own diff, from the integration tip (TEST_SCOPE_BASE), not by the
# diff to main, which also holds every subtask merged before it (owner decision of 2026-12-12, W2 of
# docs/epics/workflow-speed-and-rules.md). Sets UI_SCOPE_BASE and, for a subtask, TOUCHES_IOS_OR_SHARED. A problem of
# the iOS scope block (IOS_SCOPE_PROBLEM) keeps its `true`.
gate_subtask_scope() {
    UI_SCOPE_BASE="$BASE_REF"
    [ "$DECISION" = full ] && [ -n "${GATE_SUBTASK_LABEL:-}" ] || return 0
    UI_SCOPE_BASE="$TEST_SCOPE_BASE"
    [ -n "${IOS_SCOPE_PROBLEM:-}" ] || TOUCHES_IOS_OR_SHARED="$(gate_touches_ios "$UI_SCOPE_BASE")"
}

# gate_ios_steps_then_ui_risk: sets RUN_IOS_STEPS, then lets the plan's ui_risk turn the UI suites off. In this order: a
# file that needs the iOS UI suite but is not an iOS path (config/swift-api/, a heavy script) needs the iOS build steps
# too, and an epic subtask without the UI suites still runs them.
gate_ios_steps_then_ui_risk() {
    RUN_IOS_STEPS=false
    if [ "$DECISION" = full ] && { [ "$TOUCHES_IOS_OR_SHARED" = true ] || [ "$RUN_IOS_UI" = true ]; }; then
        RUN_IOS_STEPS=true
    fi
    gate_ui_risk
}

# gate_read_test_scope <output of classify-changes.sh --test-scope>: returns 0 and sets TEST_GRADLE_TASKS and
# TEST_IOS_PACKAGES (space-separated) when the first line is exactly `test-only`, there is at least one `gradle:` or
# `ios:` line and every one of them is a plain name (a Gradle task path, a package directory name). Anything else
# returns 1, and the gate stays full (fail safe).
gate_read_test_scope() {
    local out="$1" line gradle="" ios=""
    TEST_GRADLE_TASKS=""
    TEST_IOS_PACKAGES=""
    [ "${out%%$'\n'*}" = test-only ] || return 1
    while IFS= read -r line; do
        case "$line" in
            'gradle: '*)
                line="${line#gradle: }"
                [[ "$line" =~ ^:?[A-Za-z0-9_-]+(:[A-Za-z0-9_-]+)*$ ]] || return 1
                gradle="$gradle${gradle:+ }$line"
                ;;
            'ios: '*)
                line="${line#ios: }"
                [[ "$line" =~ ^[A-Za-z0-9_-]+$ ]] || return 1
                ios="$ios${ios:+ }$line"
                ;;
        esac
    done <<< "$out"
    [ -n "$gradle$ios" ] || return 1
    TEST_GRADLE_TASKS="$gradle"
    TEST_IOS_PACKAGES="$ios"
}

# gate_read_ui_select <output of classify-changes.sh --ui-select>: returns 0 and sets IOS_UI_CLASSES (space-separated
# `TrailMetricsUITests/<Class>`) when the first line is exactly `select`, every `class:` line names one plain class of
# the UI-test target, AccessibilityAuditUITests and LaunchUITests are among them and LaunchPerformanceTests is not.
# Anything else returns 1, and the full iOS UI suite runs (fail safe).
gate_read_ui_select() {
    local out="$1" line classes="" always=0
    IOS_UI_CLASSES=""
    [ "${out%%$'\n'*}" = select ] || return 1
    while IFS= read -r line; do
        case "$line" in
            'class: '*)
                line="${line#class: }"
                [[ "$line" =~ ^TrailMetricsUITests/[A-Za-z_][A-Za-z0-9_]*$ ]] || return 1
                case "$line" in
                    TrailMetricsUITests/LaunchPerformanceTests) return 1 ;;
                    TrailMetricsUITests/AccessibilityAuditUITests | TrailMetricsUITests/LaunchUITests) always=$((always + 1)) ;;
                esac
                case " $classes " in
                    *" $line "*) ;;
                    *) classes="$classes${classes:+ }$line" ;;
                esac
                ;;
        esac
    done <<< "$out"
    [ "$always" -ge 2 ] && [ -n "$classes" ] || return 1
    case " $classes " in
        *" TrailMetricsUITests/AccessibilityAuditUITests "*) ;;
        *) return 1 ;;
    esac
    case " $classes " in
        *" TrailMetricsUITests/LaunchUITests "*) ;;
        *) return 1 ;;
    esac
    IOS_UI_CLASSES="$classes"
}

# gate_classify_ui_select <base>: the classifier's --ui-select answer for the diff from <base> to HEAD. Its own function
# so the self-test can give a fixed answer.
gate_classify_ui_select() {
    scripts/classify-changes.sh --ui-select --base "$1" 2>&1
}

# gate_ui_select: the iOS UI selection of an epic subtask (D7). Only when the iOS UI suite runs (RUN_IOS_UI) and the
# branch is an epic subtask (GATE_SUBTASK_LABEL, set by gate_test_scope_base from gate_epic_subtask_tip, so the diff is
# taken from the integration tip, TEST_SCOPE_BASE). A well-formed `select` answer sets IOS_UI_CLASSES and makes the pass
# narrowed (GATE_NARROWED, no push marker); anything else leaves the full suite. UI_SELECT_OUT keeps the answer and
# UI_SELECT_NOTE says what was decided and why, for the report.
gate_ui_select() {
    IOS_UI_CLASSES=""
    UI_SELECT_OUT=""
    UI_SELECT_NOTE=""
    [ "$RUN_IOS_UI" = true ] || return 0
    if [ -z "${GATE_SUBTASK_LABEL:-}" ]; then
        UI_SELECT_NOTE="not an epic subtask: the full iOS UI suite runs"
        return 0
    fi
    if UI_SELECT_OUT="$(gate_classify_ui_select "$TEST_SCOPE_BASE")" && gate_read_ui_select "$UI_SELECT_OUT"; then
        GATE_NARROWED=true
        GATE_NARROWED_KIND="iOS UI selection"
        UI_SELECT_NOTE="epic subtask $GATE_SUBTASK_LABEL: the iOS UI step runs the selected classes only; a narrowed pass, no push marker"
    else
        IOS_UI_CLASSES=""
        UI_SELECT_NOTE="epic subtask $GATE_SUBTASK_LABEL: no selection, the full iOS UI suite runs"
    fi
}

# The self-test, run before anything else (no heavy-run lock, no real step).
gate_self_test() {
    local ST_ROOT ST_FAIL=0 st_repo st_sha
    ST_ROOT="$(mktemp -d)" || { echo "pre-push-check self-test: FAILED, no temp dir"; return 1; }
    # shellcheck disable=SC2064 # expanded now: ST_ROOT is local and gone when the trap runs
    trap "rm -rf '$ST_ROOT'" EXIT
    st_ok() { echo "ok: $1"; }
    st_bad() { echo "FAIL: $1"; ST_FAIL=$((ST_FAIL + 1)); }

    # 1. prune_gate_logs: a foreign directory under the root survives, even an old one, and so do a recent run
    # directory and a name that only starts like a run directory; an old run directory goes.
    local prune="$ST_ROOT/prune" old
    mkdir -p "$prune"
    mkdir "$prune/20200101-000000-123" "$prune/20990101-000000-123" "$prune/keep-me" "$prune/Documents" \
        "$prune/20200101-000000-abc" "$prune/20200101-000000-123-extra" "$prune/x20200101-000000-123"
    : > "$prune/loose-file"
    for old in 20200101-000000-123 keep-me Documents 20200101-000000-abc 20200101-000000-123-extra x20200101-000000-123; do
        touch -t 202001010000 "$prune/$old"
    done
    touch -t 202001010000 "$prune/loose-file"
    prune_gate_logs "$prune"
    st_expect() { # st_expect <present|absent> <name> <why>
        if [ "$1" = present ] && [ ! -e "$prune/$2" ]; then st_bad "$2 was removed ($3)"
        elif [ "$1" = absent ] && [ -e "$prune/$2" ]; then st_bad "$2 survived ($3)"
        else st_ok "$2 $1 ($3)"; fi
    }
    st_expect absent 20200101-000000-123 "an old run directory goes"
    st_expect present 20990101-000000-123 "a run directory that is not 3 days old stays"
    st_expect present keep-me "a foreign directory stays, old as it is"
    st_expect present Documents "a foreign directory stays, old as it is"
    st_expect present 20200101-000000-abc "the pid part must be digits"
    st_expect present 20200101-000000-123-extra "the whole name must match"
    st_expect present x20200101-000000-123 "the whole name must match"
    st_expect present loose-file "a file stays"

    # 2. The sequence, with the real run_step, gate_stop, finish and exit trap, and a fake gate_exec that runs nothing:
    # it appends the step's name to a file and fails the one step named by ST_FAIL_STEP. The pass marker and
    # .gate-passed-heads are written in a scratch repository.
    st_repo="$ST_ROOT/repo"
    git init -q "$st_repo" && git -C "$st_repo" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m base \
        || { st_bad "no scratch repository"; echo "pre-push-check self-test: $ST_FAIL failed"; return 1; }
    st_sha="$(git -C "$st_repo" rev-parse HEAD)"
    # st_run <mode> <decision> <ios steps> <android ui> <ios ui> <failing step or -> <name> [<test-only Gradle tasks>
    # [<test-only iOS packages> [<narrowed: true|false> [<iOS UI classes> [<narrowed kind>]]]]]: output in
    # $ST_ROOT/<name>.out, steps in $ST_ROOT/<name>.steps,
    # each step's command as `<step>: <command>` in $ST_ROOT/<name>.args, exit code in $ST_ROOT/<name>.rc. A narrowed run
    # starts with a push marker of an earlier run in place, to show that it is removed.
    st_run() {
        local name="$7"
        rm -f "$st_repo/.git/.pre-push-check-passed" "$st_repo/.git/.gate-passed-heads"
        if [ "${10:-false}" = true ]; then touch "$st_repo/.git/.pre-push-check-passed"; fi
        : > "$ST_ROOT/$name.steps"
        : > "$ST_ROOT/$name.args"
        (
            GATE_MODE="$1"; DECISION="$2"; RUN_IOS_STEPS="$3"; RUN_ANDROID_UI="$4"; RUN_IOS_UI="$5"; ST_FAIL_STEP="$6"
            TEST_GRADLE_TASKS="${8:-}"; TEST_IOS_PACKAGES="${9:-}"; GATE_NARROWED="${10:-false}"
            IOS_UI_CLASSES="${11:-}"; GATE_NARROWED_KIND="${12:-test-only class}"
            GATE_SUBTASK_LABEL="chore/demo-s1 of feature/epic/demo (tip 0123456789ab)"
            ST_STEPS="$ST_ROOT/$name.steps"; ST_ARGS="$ST_ROOT/$name.args"
            REPO_ROOT="$st_repo"; GATE_HEAD="$st_sha"; BASE_REF="$st_sha"; UI_SCOPE=both
            ANDROID_UI_LIMIT=1; IOS_UI_LIMIT=1
            # One self-test at a time, so the step lists below are exact; the parallel run has its own cases (2a).
            TM_GATE_SELF_TEST_JOBS=1
            GATE_LOG_DIR="$ST_ROOT/$name.logs"; mkdir -p "$GATE_LOG_DIR"
            gate_exec() {
                echo "$GATE_CURRENT_STEP" >> "$ST_STEPS"
                echo "$GATE_CURRENT_STEP: $*" >> "$ST_ARGS"
                if [ "$GATE_CURRENT_STEP" = "workflow config" ] && [ -n "${ST_WEAKER:-}" ]; then printf 'settings checked\n%s\n' "$ST_WEAKER"; fi
                if [ -n "${ST_RUNNING_LOG:-}" ] && grep -q "^$st_sha " "$st_repo/.git/.gate-running" 2>/dev/null; then echo "$GATE_CURRENT_STEP" >> "$ST_RUNNING_LOG"; fi
                [ "$GATE_CURRENT_STEP" != "$ST_FAIL_STEP" ]
            }
            gate_self_test_list() {
                case "$*" in
                    'tooling macos') printf 'fake tooling self-test 1\tscripts/x.sh\nfake tooling self-test 2\tscripts/y.sh\n' ;;
                    ios-swiftlint) printf 'fake swiftlint self-test\tscripts/z.sh\n' ;;
                    *) return 1 ;;
                esac
            }
            gate_have_swiftlint() { return 0; }
            # ST_WIRING=<file>: the diff has this file. Without it the real gate_diff_has reads the scratch repository,
            # whose diff is empty (the trigger has its own cases, 2f).
            if [ -n "${ST_WIRING:-}" ]; then gate_diff_has() { GATE_DIFF_WHY="$ST_WIRING changed since the start"; return 0; }; fi
            gate_end_reports() { :; }
            gate_set_exit_trap
            gate_run_sequence
        ) > "$ST_ROOT/$name.out" 2>&1
        echo $? > "$ST_ROOT/$name.rc"
    }
    st_steps() { tr '\n' '|' < "$ST_ROOT/$1.steps"; }
    st_last() { tail -n 1 "$ST_ROOT/$1.out"; }

    # The decided order (owner decision, chore/gate-stop-at-first-failure): (a) repo checks and self-tests, (b) static
    # checks of both platforms, the checks before the long steps, (c) unit tests, (d) coverage and builds, (e) UI
    # tests, Android then iOS. A change of the order changes this list in the same diff.
    local a b full
    a='board check|protected paths|workflow config|workflow guard|ci triggers|no println|swiftlint disable reason|ios version settings|design tokens|scripts index check|heavy scripts check|kover floors|ios coverage floors|room schema|self-test list check|fake tooling self-test 1|fake tooling self-test 2|'
    b='swiftlint version|swiftlint|fake swiftlint self-test|android lint|detekt|'
    full="$a$b"'iOS secrets config|ui emulator free|unit tests|KMP XCFramework (test-only variant)|iOS package tests|iOS package coverage|coverage report|coverage verify|assembleDebug|no analytics (android)|room schema export fresh|KMP XCFramework|production framework check|swift api dump|iOS build|no analytics (ios)|Android UI tests|iOS UI tests|'
    st_run full full true true true - order
    if [ "$(st_steps order)" = "$full" ]; then st_ok "the full gate runs its steps in the decided order"
    else st_bad "the order changed: got $(st_steps order) wanted $full"; fi
    if [ "$(cat "$ST_ROOT/order.rc")" = 0 ] && [ "$(st_last order)" = "GATE_EXIT 0 HEAD $st_sha" ] \
        && [ -e "$st_repo/.git/.pre-push-check-passed" ] && grep -qx "$st_sha" "$st_repo/.git/.gate-passed-heads" 2>/dev/null; then
        st_ok "a full pass ends with GATE_EXIT 0 and records the pass"
    else st_bad "a full pass: rc $(cat "$ST_ROOT/order.rc"), last line '$(st_last order)', or no record"; fi
    # Belt and braces for the one move the owner named: no UI step before detekt and the unit tests.
    case "$(st_steps order)" in
        *'Android UI tests|'*'detekt|'* | *'iOS UI tests|'*'detekt|'* | *'Android UI tests|'*'unit tests|'*) st_bad "a UI step runs before detekt or the unit tests" ;;
        *) st_ok "the UI steps come after detekt and the unit tests" ;;
    esac

    # A failing cheap step stops the gate: no later step runs, no later marker, the stop line, exit 1, no record.
    st_run full full true true true detekt stop-detekt
    if [ "$(st_steps stop-detekt)" = "$a$b" ]; then st_ok "a failed detekt is the last step that runs"
    else st_bad "after a failed detekt the gate ran: $(st_steps stop-detekt)"; fi
    if grep -qxF 'Gate stopped after "detekt". Fix it and run the gate again. Do not push.' "$ST_ROOT/stop-detekt.out" \
        && ! grep -qE '^  ok +(unit tests|assembleDebug|Android UI tests|iOS UI tests) ' "$ST_ROOT/stop-detekt.out" \
        && [ "$(cat "$ST_ROOT/stop-detekt.rc")" = 1 ] && [ "$(st_last stop-detekt)" = "GATE_EXIT 1 HEAD $st_sha" ] \
        && [ ! -e "$st_repo/.git/.pre-push-check-passed" ] && [ ! -e "$st_repo/.git/.gate-passed-heads" ]; then
        st_ok "a failed step prints the stop line, exits 1 with GATE_EXIT 1 and records nothing"
    else st_bad "a failed detekt: rc $(cat "$ST_ROOT/stop-detekt.rc"), output: $(tail -n 5 "$ST_ROOT/stop-detekt.out" | tr '\n' '/')"; fi
    st_run full full true true true "board check" stop-first
    if [ "$(st_steps stop-first)" = 'board check|' ] && [ "$(cat "$ST_ROOT/stop-first.rc")" = 1 ]; then st_ok "a failed first step runs nothing after it"
    else st_bad "after a failed board check the gate ran: $(st_steps stop-first)"; fi
    st_run full full true true true "fake tooling self-test 1" stop-quiet
    if [ "$(st_steps stop-quiet)" = 'board check|protected paths|workflow config|workflow guard|ci triggers|no println|swiftlint disable reason|ios version settings|design tokens|scripts index check|heavy scripts check|kover floors|ios coverage floors|room schema|self-test list check|fake tooling self-test 1|' ] \
        && grep -qxF 'Gate stopped after "fake tooling self-test 1". Fix it and run the gate again. Do not push.' "$ST_ROOT/stop-quiet.out"; then
        st_ok "the first failing self-test (a quiet step) stops the gate"
    else st_bad "after a failed quiet self-test the gate ran: $(st_steps stop-quiet)"; fi
    st_run full full true true true "ui emulator free" stop-emulator
    if [ "$(st_steps stop-emulator)" = "$a$b"'iOS secrets config|ui emulator free|' ] \
        && grep -qxF 'Gate stopped before the long steps. Do not push.' "$ST_ROOT/stop-emulator.out" \
        && [ "$(st_last stop-emulator)" = "GATE_EXIT 1 HEAD $st_sha" ]; then
        st_ok "the stray-emulator check stops the gate before the long steps"
    else st_bad "after the stray-emulator check the gate ran: $(st_steps stop-emulator)"; fi
    if grep -qxF '==> ui emulator free' "$ST_ROOT/order.out"; then st_ok "a passing check before the long steps prints its name and output"
    else st_bad "a passing check before the long steps printed nothing"; fi
    st_run full full false false false - android-only-no-ui
    if [ "$(st_steps android-only-no-ui)" = "${a}android lint|detekt|unit tests|coverage report|coverage verify|assembleDebug|no analytics (android)|room schema export fresh|" ]; then
        st_ok "without iOS and UI scope no iOS, emulator or UI step runs"
    else st_bad "Android-only, no UI: $(st_steps android-only-no-ui)"; fi

    # --static: (a) and (b) only, the same steps, the first failure stops it, and it never records a pass.
    st_run static full true true true - static
    if [ "$(st_steps static)" = "$a$b" ]; then st_ok "--static runs exactly (a) and (b)"
    else st_bad "--static ran: $(st_steps static)"; fi
    if [ "$(cat "$ST_ROOT/static.rc")" = 0 ] && [ "$(st_last static)" = "STATIC_EXIT 0 HEAD $st_sha" ] \
        && ! grep -q '^GATE_EXIT' "$ST_ROOT/static.out" \
        && [ ! -e "$st_repo/.git/.pre-push-check-passed" ] && [ ! -e "$st_repo/.git/.gate-passed-heads" ]; then
        st_ok "a --static pass ends with STATIC_EXIT 0 and records no pass"
    else st_bad "a --static pass: rc $(cat "$ST_ROOT/static.rc"), last line '$(st_last static)', or a record was written"; fi
    if [ ! -x "$REPO_ROOT/scripts/gate-result.sh" ]; then st_bad "scripts/gate-result.sh is missing or not executable"
    elif "$REPO_ROOT/scripts/gate-result.sh" "$ST_ROOT/static.out" "$st_sha" >/dev/null 2>&1; then st_bad "gate-result.sh accepted a --static output"
    else st_ok "gate-result.sh does not accept a --static output"; fi
    st_run static full true true true swiftlint static-stop
    if [ "$(st_steps static-stop)" = "${a}swiftlint version|swiftlint|" ] && [ "$(cat "$ST_ROOT/static-stop.rc")" = 1 ] \
        && [ "$(st_last static-stop)" = "STATIC_EXIT 1 HEAD $st_sha" ]; then
        st_ok "--static stops at its first failure"
    else st_bad "--static after a failed swiftlint ran: $(st_steps static-stop), last line '$(st_last static-stop)'"; fi
    st_run static light false false false - static-light
    if [ "$(st_steps static-light)" = "$a" ]; then st_ok "--static on a light diff runs (a) only"
    else st_bad "--static, light: $(st_steps static-light)"; fi

    # Group (w), the gate wiring step: after the static checks and the checks of the machine, before every long step; in a
    # light gate and after a noted --static pass too; never in --static; a skip line when the diff does not call for it.
    local gw_full gw_got
    rm -f "$st_repo/.git/.static-passed" # of the --static runs above
    gw_full="$(printf '%s' "$full" | sed 's/ui emulator free|/ui emulator free|gate wiring|/')"
    ST_WIRING=scripts/x.sh st_run full full true true true - wiring
    if [ "$(st_steps wiring)" = "$gw_full" ] && grep -qxF 'gate wiring: scripts/checks/gate-wiring.sh' "$ST_ROOT/wiring.args" \
        && grep -qxF '==> gate wiring: scripts/x.sh changed since the start' "$ST_ROOT/wiring.out" && [ "$(st_last wiring)" = "GATE_EXIT 0 HEAD $st_sha" ]; then
        st_ok "gate wiring runs after the static checks and before the unit tests, and the gate says which file calls for it"
    else st_bad "gate wiring in a full gate: $(st_steps wiring), $(grep 'gate wiring' "$ST_ROOT/wiring.out" | tr '\n' '/')"; fi
    if grep -qE '^  skip  gate wiring  .* no changed file since the merge-base with origin/main can disconnect a check$' "$ST_ROOT/order.out"; then
        st_ok "a gate that does not need gate wiring prints a skip line with the reason"
    else st_bad "no skip line for gate wiring: $(grep 'gate wiring' "$ST_ROOT/order.out")"; fi
    ST_WIRING=scripts/x.sh st_run full light false false false - wiring-light
    if [ "$(st_steps wiring-light)" = "${a}gate wiring|" ]; then st_ok "gate wiring runs in a light gate too"
    else st_bad "gate wiring in a light gate: $(st_steps wiring-light)"; fi
    ST_WIRING=scripts/x.sh st_run static full true true true - wiring-static
    if [ "$(st_steps wiring-static)" = "$a$b" ] && ! grep -q 'gate wiring' "$ST_ROOT/wiring-static.out"; then st_ok "--static never runs gate wiring and says nothing about it"
    else st_bad "gate wiring in --static: $(st_steps wiring-static)"; fi
    ST_WIRING=scripts/x.sh st_run full full true true true - wiring-reused
    if [ "$(st_steps wiring-reused)" = "${gw_full#"$a$b"}" ]; then st_ok "a static pass that is taken over does not leave gate wiring out"
    else st_bad "gate wiring after a noted --static pass: $(st_steps wiring-reused)"; fi
    rm -f "$st_repo/.git/.static-passed"
    ST_WIRING=scripts/x.sh st_run full full true true true "gate wiring" wiring-stop
    if [ "$(st_steps wiring-stop)" = "$a$b"'iOS secrets config|ui emulator free|gate wiring|' ] && [ "$(st_last wiring-stop)" = "GATE_EXIT 1 HEAD $st_sha" ] \
        && grep -qxF 'Gate stopped after "gate wiring". Fix it and run the gate again. Do not push.' "$ST_ROOT/wiring-stop.out" \
        && [ ! -e "$st_repo/.git/.pre-push-check-passed" ] && [ ! -e "$st_repo/.git/.gate-passed-heads" ]; then
        st_ok "a failed gate wiring stops the gate before the long steps and records nothing"
    else st_bad "a failed gate wiring: $(st_steps wiring-stop), $(st_last wiring-stop)"; fi

    # The workflow config step: its WEAKER lines are in the gate's own output, also when a full gate takes its static pass over.
    local wk='WEAKER config/workflow/project.json: required check removed: A -> (none)'
    ST_WEAKER="$wk" st_run static full true true true - weaker-static
    ST_WEAKER="" st_run full full true true true - weaker-reused
    for gw_got in weaker-static weaker-reused; do
        if grep -qxF "        $wk" "$ST_ROOT/$gw_got.out" && ! grep -q 'settings checked' "$ST_ROOT/$gw_got.out"; then
            st_ok "a weaker setting is shown in the gate's own output ($gw_got)"
        else st_bad "a weaker setting is not shown ($gw_got): $(head -n 8 "$ST_ROOT/$gw_got.out" | tr '\n' '/')"; fi
    done
    if [ "$(st_steps weaker-reused)" = "${full#"$a$b"}" ] && ! grep -q 'WEAKER' "$ST_ROOT/order.out"; then st_ok "the second one took the static pass over; without a weaker setting there is no such line"
    else st_bad "weaker-reused ran: $(st_steps weaker-reused)"; fi
    rm -f "$st_repo/.git/.static-passed"
    # check_workflow_config with a fake script that records its arguments and fails on the option named in ST_WC_FAIL.
    local wc_root="$ST_ROOT/wc"
    mkdir -p "$wc_root/scripts"
    # st_wc <base> <failing option or ->: `<exit code>|<the script's arguments>|<output>`
    st_wc() {
        local out rc
        : > "$ST_ROOT/wc.args"
        out="$(REPO_ROOT="$wc_root"; BASE_REF="$1"; export ST_WC_ARGS="$ST_ROOT/wc.args" ST_WC_FAIL="$2"; check_workflow_config 2>&1)"; rc=$?
        echo "$rc|$(tr '\n' ';' < "$ST_ROOT/wc.args")|$out"
    }
    st_wc_expect() { # st_wc_expect <why> <want> <base> <failing option>
        gw_got="$(st_wc "$3" "$4")"
        if [ "$gw_got" = "$2" ]; then st_ok "workflow config: $1"; else st_bad "workflow config: $1: got $gw_got, want $2"; fi
    }
    st_wc_expect "a missing script fails" "1||scripts/check-workflow-config.sh is missing or not executable" abc -
    # shellcheck disable=SC2016 # the fake script's own variables
    printf '%s\n' '#!/bin/bash' 'echo "$*" >> "$ST_WC_ARGS"' '[ "$1" != "$ST_WC_FAIL" ]' > "$wc_root/scripts/check-workflow-config.sh"
    st_wc_expect "a script that cannot be started fails" "1||scripts/check-workflow-config.sh is missing or not executable" abc -
    chmod +x "$wc_root/scripts/check-workflow-config.sh"
    st_wc_expect "both questions, against the merge-base" "0|--validate;--base abc;|" abc -
    st_wc_expect "invalid settings fail" "1|--validate;|" abc --validate
    st_wc_expect "a comparison that fails is a failure" "1|--validate;--base abc;|" abc --base
    st_wc_expect "no merge-base fails" "1|--validate;|no merge-base with origin/main: nothing to compare the settings with" HEAD~1 -

    # 2a. The self-tests in parallel (S6 of docs/epics/gate-speed-and-live-activity-flake.md): gate_run_self_tests with
    # a fake list and a fake gate_exec that writes its output, sleeps as its name says and records its start and end.
    # st_par <name> <jobs, empty for the default> <self-test name>...: output in $ST_ROOT/<name>.out, events in
    # $ST_ROOT/<name>.events, logs in $ST_ROOT/<name>.logs, exit code in $ST_ROOT/<name>.rc.
    st_par() {
        local name="$1" jobs="$2"
        shift 2
        : > "$ST_ROOT/$name.events"
        : > "$ST_ROOT/$name.runs"
        (
            ST_EVENTS="$ST_ROOT/$name.events"
            TM_GATE_SELF_TEST_RUNS="$ST_ROOT/$name.runs"
            ST_PAR_LIST="$(for st_n in "$@"; do printf '%s\tscripts/%s.sh\n' "$st_n" "$st_n"; done)"
            GATE_LOG_DIR="$ST_ROOT/$name.logs"; mkdir -p "$GATE_LOG_DIR"
            GATE_STEP_NO=0; GATE_QUIET_PASSED=0
            if [ -n "$jobs" ]; then TM_GATE_SELF_TEST_JOBS="$jobs"; else unset TM_GATE_SELF_TEST_JOBS; fi
            gate_self_test_list() { printf '%s\n' "$ST_PAR_LIST"; }
            gate_exec() {
                echo "start $GATE_CURRENT_STEP: $*" >> "$ST_EVENTS"
                echo "output of $GATE_CURRENT_STEP"
                case "$GATE_CURRENT_STEP" in
                    *-slower) sleep 2 ;;
                    *-slow | pass-*) sleep 1 ;;
                esac
                echo "end $GATE_CURRENT_STEP" >> "$ST_EVENTS"
                case "$GATE_CURRENT_STEP" in
                    fail-*) echo "!! FAILED $GATE_CURRENT_STEP"; return 1 ;;
                esac
                return 0
            }
            gate_run_self_tests "script self-tests (par)" tooling
            echo "AFTER the self-tests"
        ) > "$ST_ROOT/$name.out" 2>&1
        echo $? > "$ST_ROOT/$name.rc"
    }
    # The default runs them at once (a second one starts before the first ends), each in its own numbered log that holds
    # its own output only, with the one summary line.
    st_par par-pass "" pass-1 pass-2 pass-3
    if [ "$(cat "$ST_ROOT/par-pass.rc")" = 0 ] && grep -qF 'AFTER the self-tests' "$ST_ROOT/par-pass.out" \
        && grep -qE '^  ok    script self-tests \(par\): 3 passed' "$ST_ROOT/par-pass.out" \
        && [ "$(grep -c '^start ' "$ST_ROOT/par-pass.events")" = 3 ] \
        && grep -qxF 'start pass-2: scripts/pass-2.sh --self-test' "$ST_ROOT/par-pass.events"; then
        st_ok "parallel self-tests: all three ran once and the group prints its one summary line"
    else st_bad "parallel self-tests, a passing group: rc $(cat "$ST_ROOT/par-pass.rc"), output $(tr '\n' '/' < "$ST_ROOT/par-pass.out"), events $(tr '\n' '/' < "$ST_ROOT/par-pass.events"), runs $(tr '\n' '/' < "$ST_ROOT/par-pass.runs")"; fi
    # The run record (TM_GATE_SELF_TEST_RUNS): one line per self-test, each naming its self-test, its worker and a pid.
    if [ "$(wc -l < "$ST_ROOT/par-pass.runs" | tr -d ' ')" = 3 ] \
        && grep -qE '^run 1 \(pass-2\) worker 1 pid [0-9]+ at [0-9]+s$' "$ST_ROOT/par-pass.runs" \
        && [ "$(cut -d' ' -f2 "$ST_ROOT/par-pass.runs" | sort -u | tr '\n' ' ')" = '0 1 2 ' ]; then
        st_ok "parallel self-tests: the run record has one line per self-test, with its worker and pid"
    else st_bad "parallel self-tests, the run record: $(tr '\n' '/' < "$ST_ROOT/par-pass.runs")"; fi
    # The fixed split, no shared claim: with 2 workers and 5 self-tests, worker 0 runs positions 0, 2 and 4 and worker 1
    # runs 1 and 3, each in list order, each self-test once.
    st_par par-split 2 pass-1 pass-2 pass-3 pass-4 pass-5
    if [ "$(cat "$ST_ROOT/par-split.rc")" = 0 ] && grep -qE '^  ok    script self-tests \(par\): 5 passed' "$ST_ROOT/par-split.out" \
        && [ "$(grep -c '^start ' "$ST_ROOT/par-split.events")" = 5 ] \
        && [ "$(sed -E 's/^run ([0-9]+) \(([^)]*)\) worker ([0-9]+) .*/\3:\1:\2/' "$ST_ROOT/par-split.runs" | sort | tr '\n' ' ')" \
            = '0:0:pass-1 0:2:pass-3 0:4:pass-5 1:1:pass-2 1:3:pass-4 ' ]; then
        st_ok "parallel self-tests: the split is fixed, worker w runs positions w, w+jobs, ... once each"
    else st_bad "parallel self-tests, the split: rc $(cat "$ST_ROOT/par-split.rc"), runs $(tr '\n' '/' < "$ST_ROOT/par-split.runs"), events $(tr '\n' '/' < "$ST_ROOT/par-split.events")"; fi
    if [ "$(sed -n 2p "$ST_ROOT/par-pass.events" | cut -c1-6)" = 'start ' ]; then
        st_ok "parallel self-tests: by default the second one starts before the first one ends"
    else st_bad "parallel self-tests ran one after another: $(tr '\n' '/' < "$ST_ROOT/par-pass.events")"; fi
    local st_k st_log st_logs_ok=true
    for st_k in 1 2 3; do
        st_log="$ST_ROOT/par-pass.logs/0$st_k-pass-$st_k.log"
        [ -f "$st_log" ] && [ "$(cat "$st_log")" = "output of pass-$st_k" ] || st_logs_ok=false
    done
    if [ "$st_logs_ok" = true ] && [ "$(find "$ST_ROOT/par-pass.logs" -type f | wc -l | tr -d ' ')" = 3 ]; then
        st_ok "parallel self-tests: each one has its own numbered log with its own output only"
    else st_bad "parallel self-tests, the logs: $(cd "$ST_ROOT/par-pass.logs" && ls | tr '\n' ' ')"; fi
    # Two at once, both fail: no further self-test starts, the gate waits for the running one (its log is complete in
    # its failure block), prints both failure blocks, counts the ones not started and stops on the first in list order.
    st_par par-fail 2 fail-slow fail-slower quick-1 quick-2
    if [ "$(cat "$ST_ROOT/par-fail.rc")" = 1 ] && ! grep -qF 'AFTER the self-tests' "$ST_ROOT/par-fail.out" \
        && grep -qxF 'Gate stopped after "fail-slow". Fix it and run the gate again. Do not push.' "$ST_ROOT/par-fail.out"; then
        st_ok "parallel self-tests: a failure stops the gate on the first failed one in list order"
    else st_bad "parallel self-tests, a failure: rc $(cat "$ST_ROOT/par-fail.rc"), output $(tr '\n' '/' < "$ST_ROOT/par-fail.out")"; fi
    if ! grep -q '^start quick-' "$ST_ROOT/par-fail.events" && grep -qxF 'end fail-slower' "$ST_ROOT/par-fail.events" \
        && grep -qF '2 self-test(s) of script self-tests (par) not started after the failure' "$ST_ROOT/par-fail.out"; then
        st_ok "parallel self-tests: after a failure none starts, the running one ends, the ones not started are counted"
    else st_bad "parallel self-tests after a failure: events $(tr '\n' '/' < "$ST_ROOT/par-fail.events"), output $(tr '\n' '/' < "$ST_ROOT/par-fail.out")"; fi
    if grep -qE '^  FAIL  fail-slow +[0-9]+s  .*/01-fail-slow\.log$' "$ST_ROOT/par-fail.out" \
        && grep -qE '^  FAIL  fail-slower +[0-9]+s  .*/02-fail-slower\.log$' "$ST_ROOT/par-fail.out" \
        && grep -qxF '      !! FAILED fail-slower' "$ST_ROOT/par-fail.out" \
        && ! grep -qE '^  ok ' "$ST_ROOT/par-fail.out"; then
        st_ok "parallel self-tests: each failed one prints its FAIL line, its log and its failure block, and no summary line"
    else st_bad "parallel self-tests, the failure blocks: $(tr '\n' '/' < "$ST_ROOT/par-fail.out")"; fi

    # 2b. The test-only class (D6 of docs/epics/gate-speed-and-live-activity-flake.md): one sequence for each kind of
    # test-only diff, the tasks and packages it passes, the steps it skips with their reason, and its pass records.
    local bs ts_kotlin ts_ios ts_both st_missing
    bs='swiftlint version|swiftlint|fake swiftlint self-test|'
    ts_kotlin="$a$bs"'android lint|detekt|unit tests (test-only)|coverage verify|room schema export fresh|'
    ts_ios="$a$bs"'detekt|KMP XCFramework (test-only variant)|iOS package tests|iOS package coverage|coverage verify|room schema export fresh|'
    ts_both="$a$bs"'android lint|detekt|unit tests (test-only)|KMP XCFramework (test-only variant)|iOS package tests|iOS package coverage|coverage verify|room schema export fresh|'
    # st_skip <name> <step>...: the steps that have no `skip` line in $ST_ROOT/<name>.out, or nothing.
    st_skip() {
        local run="$1" step missing=""
        shift
        for step in "$@"; do
            grep -qF -- "$(printf '  skip  %-40s' "$step")" "$ST_ROOT/$run.out" || missing="$missing [$step]"
        done
        printf '%s' "$missing"
    }
    st_run full test-only false false false - to-android ":androidApp:feature-route:test"
    if [ "$(st_steps to-android)" = "$ts_kotlin" ]; then st_ok "Android test-only runs (a), SwiftLint, Android lint, detekt, its tests, coverage verify, the schema check"
    else st_bad "Android test-only ran: $(st_steps to-android)"; fi
    if grep -qxF 'unit tests (test-only): ./gradlew :androidApp:feature-route:test --console=plain' "$ST_ROOT/to-android.args"; then
        st_ok "Android test-only runs only that module's test task"
    else st_bad "Android test-only, the unit test command: $(grep '^unit tests' "$ST_ROOT/to-android.args")"; fi
    st_missing="$(st_skip to-android "KMP XCFramework (test-only variant)" "iOS package tests" "iOS package coverage" "coverage report" \
        "assembleDebug" "no analytics (android)" "KMP XCFramework" "production framework check" "swift api dump" "iOS build" "no analytics (ios)" \
        "iOS secrets config" "ui emulator free")"
    if [ -z "$st_missing" ]; then st_ok "Android test-only prints a skip line for every step it skips"
    else st_bad "Android test-only has no skip line for:$st_missing"; fi
    if [ "$(grep -cxF '    skipped: test-only diff (scripts/classify-changes.sh --test-scope): no UI suite runs' "$ST_ROOT/to-android.out")" = 2 ]; then
        st_ok "test-only skips both UI suites and says why"
    else st_bad "test-only, the UI suites: $(grep -A1 '==> .* UI tests' "$ST_ROOT/to-android.out" | tr '\n' '/')"; fi

    st_run full test-only false false false - to-kmp ":domain:allTests :domain:testAndroidHostTest"
    if [ "$(st_steps to-kmp)" = "$ts_kotlin" ]; then st_ok "KMP test-only runs the Kotlin sequence (Android lint included, O2)"
    else st_bad "KMP test-only ran: $(st_steps to-kmp)"; fi
    if grep -qxF 'unit tests (test-only): ./gradlew :domain:allTests :domain:testAndroidHostTest --console=plain' "$ST_ROOT/to-kmp.args"; then
        st_ok "KMP test-only runs only that module's test tasks"
    else st_bad "KMP test-only, the unit test command: $(grep '^unit tests' "$ST_ROOT/to-kmp.args")"; fi

    st_run full test-only false false false - to-ios "" "Route"
    if [ "$(st_steps to-ios)" = "$ts_ios" ]; then st_ok "iOS test-only runs (a), SwiftLint, detekt, the test-only variant, the package tests, coverage verify, the schema check"
    else st_bad "iOS test-only ran: $(st_steps to-ios)"; fi
    if grep -qxF 'KMP XCFramework (test-only variant): scripts/build-kmp-framework.sh --variant uitest' "$ST_ROOT/to-ios.args" \
        && grep -q 'ios-package-tests .*/ios-coverage Route$' "$ST_ROOT/to-ios.args" \
        && grep -qE '^iOS package coverage: scripts/check-ios-coverage.sh --results .*/ios-coverage Route$' "$ST_ROOT/to-ios.args"; then
        st_ok "iOS test-only builds the test-only variant (O10), tests only the named package and checks only its coverage"
    else st_bad "iOS test-only, the commands: $(grep -E '^KMP|ios-package-tests|^iOS package coverage' "$ST_ROOT/to-ios.args" | tr '\n' '/')"; fi
    st_missing="$(st_skip to-ios "android lint" "unit tests" "coverage report" "assembleDebug" "no analytics (android)" \
        "KMP XCFramework" "production framework check" "swift api dump" "iOS build" "no analytics (ios)" "iOS secrets config" "ui emulator free")"
    if [ -z "$st_missing" ]; then st_ok "iOS test-only prints a skip line for every step it skips"
    else st_bad "iOS test-only has no skip line for:$st_missing"; fi
    if [ "$(cat "$ST_ROOT/to-ios.rc")" = 0 ] && [ "$(st_last to-ios)" = "GATE_EXIT 0 HEAD $st_sha" ] \
        && [ -e "$st_repo/.git/.pre-push-check-passed" ] && grep -qx "$st_sha" "$st_repo/.git/.gate-passed-heads" 2>/dev/null; then
        st_ok "an ordinary test-only pass writes the push marker and records the pass, as a full pass does"
    else st_bad "an ordinary test-only pass: rc $(cat "$ST_ROOT/to-ios.rc"), last line '$(st_last to-ios)', or a record missing"; fi

    st_run full test-only false false false - to-both ":androidApp:feature-history:test" "History"
    if [ "$(st_steps to-both)" = "$ts_both" ]; then st_ok "a Kotlin and iOS test-only diff runs both test sequences in the decided order"
    else st_bad "Kotlin and iOS test-only ran: $(st_steps to-both)"; fi
    st_run full test-only false false false "unit tests (test-only)" to-stop ":domain:allTests"
    if [ "$(st_steps to-stop)" = "$a$bs"'android lint|detekt|unit tests (test-only)|' ] && [ "$(cat "$ST_ROOT/to-stop.rc")" = 1 ] \
        && [ ! -e "$st_repo/.git/.pre-push-check-passed" ] && [ ! -e "$st_repo/.git/.gate-passed-heads" ]; then
        st_ok "a failed test-only step stops the gate and records nothing"
    else st_bad "a failed test-only step: $(st_steps to-stop), rc $(cat "$ST_ROOT/to-stop.rc")"; fi

    # The narrowed pass of an epic subtask: recorded for merge-subtask.sh, no push marker (one from an earlier run is
    # removed), and still GATE_EXIT 0, which subtask-merge.md step 6 reads.
    st_run full test-only false false false - narrowed "" "Route" true
    if [ "$(cat "$ST_ROOT/narrowed.rc")" = 0 ] && [ "$(st_last narrowed)" = "GATE_EXIT 0 HEAD $st_sha" ] \
        && grep -qx "$st_sha" "$st_repo/.git/.gate-passed-heads" 2>/dev/null; then
        st_ok "a narrowed subtask pass ends with GATE_EXIT 0 and is recorded in .gate-passed-heads"
    else st_bad "a narrowed subtask pass: rc $(cat "$ST_ROOT/narrowed.rc"), last line '$(st_last narrowed)', or not recorded"; fi
    if [ ! -e "$st_repo/.git/.pre-push-check-passed" ] && grep -qF 'no push marker written' "$ST_ROOT/narrowed.out" \
        && ! grep -qF 'Safe to commit/push' "$ST_ROOT/narrowed.out"; then
        st_ok "a narrowed subtask pass leaves no push marker (an earlier one is removed) and says so"
    else st_bad "a narrowed subtask pass left a push marker or did not say so: $(tail -n 4 "$ST_ROOT/narrowed.out" | tr '\n' '/')"; fi

    # Reading the classifier's test-scope answer: only a well-formed test-only answer is test-only (fail safe).
    local ts_in ts_got
    for ts_in in "full"$'\n'"x  (in no test-only rule)" "test-only" "test-only"$'\n'"gradle: :a;rm -rf x" \
        "test-only"$'\n'"ios: ../Route" "Test-only"$'\n'"ios: Route" ""; do
        if (gate_read_test_scope "$ts_in"); then st_bad "a malformed or full test-scope answer was read as test-only: $(printf '%s' "$ts_in" | tr '\n' '/')"
        else st_ok "not test-only: '$(printf '%s' "$ts_in" | tr '\n' '/')'"; fi
    done
    ts_got="$(gate_read_test_scope "test-only"$'\n'"gradle: :domain:allTests"$'\n'"gradle: test"$'\n'"ios: Route"$'\n'"domain/src/commonTest/A.kt  (x)" \
        && echo "$TEST_GRADLE_TASKS|$TEST_IOS_PACKAGES")"
    if [ "$ts_got" = ":domain:allTests test|Route" ]; then st_ok "a test-only answer gives its tasks and packages"
    else st_bad "a test-only answer was read as '$ts_got'"; fi

    # 2c. The epic-subtask detection (O1, R3), in a scratch repository: the base of the test-only class is the
    # integration tip only when all three conditions hold; any that fails keeps the merge-base (here: main's commit).
    local ep="$ST_ROOT/epic" ep_base ep_tip
    st_git() { git -C "$ep" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
    if git init -q "$ep" && st_git commit -q --allow-empty -m base && st_git branch -M main \
        && st_git switch -q -c feature/epic/demo && st_git commit -q --allow-empty -m e1; then
        ep_base="$(st_git rev-parse main)"; ep_tip="$(st_git rev-parse feature/epic/demo)"
        # st_detect <branch to check out, or --detach>: prints `<rc>|<detection output>|<test-scope base>`
        st_detect() {
            if [ "$1" = --detach ]; then st_git switch -q --detach feature/epic/demo; else st_git switch -q "$1"; fi
            (
                REPO_ROOT="$ep"; BASE_REF="$ep_base"
                out="$(gate_epic_subtask_tip)"; rc=$?
                gate_test_scope_base
                echo "$rc|$out|$TEST_SCOPE_BASE"
            )
        }
        st_git switch -q -c chore/demo-s1 feature/epic/demo && st_git commit -q --allow-empty -m s1
        st_git switch -q -c chore/other-s1 main && st_git commit -q --allow-empty -m o1
        st_git switch -q -c chore/demo-s3 main && st_git commit -q --allow-empty -m s3
        st_git branch feature/epic/demo-two feature/epic/demo
        st_git switch -q -c chore/demo-two-s2 feature/epic/demo && st_git commit -q --allow-empty -m s2
        st_git branch -D -q feature/epic/demo-two
        st_git switch -q chore/demo-s1
        # One match, the tip an ancestor: the tip is the base.
        if [ "$(st_detect chore/demo-s1)" = "0|$ep_tip feature/epic/demo|$ep_tip" ]; then st_ok "an epic subtask is classified for test-only from the integration tip"
        else st_bad "an epic subtask: $(st_detect chore/demo-s1)"; fi
        case "$(st_detect chore/other-s1)" in
            "1|no local feature/epic/<slug> matches branch chore/other-s1|$ep_base") st_ok "no matching feature/epic/ branch: the main-based classification" ;;
            *) st_bad "no match: $(st_detect chore/other-s1)" ;;
        esac
        st_git branch feature/epic/demo-two feature/epic/demo
        case "$(st_detect chore/demo-two-s2)" in
            "1|2 local feature/epic/<slug> branches match branch chore/demo-two-s2|$ep_base") st_ok "two matching feature/epic/ branches: the main-based classification" ;;
            *) st_bad "two matches: $(st_detect chore/demo-two-s2)" ;;
        esac
        st_git branch -D -q feature/epic/demo-two
        case "$(st_detect chore/demo-s3)" in
            "1|the tip of feature/epic/demo (${ep_tip:0:12}) is not an ancestor of HEAD|$ep_base") st_ok "the integration tip not an ancestor of HEAD: the main-based classification" ;;
            *) st_bad "tip not an ancestor: $(st_detect chore/demo-s3)" ;;
        esac
        case "$(st_detect feature/epic/demo)" in
            "1|branch feature/epic/demo is not <type>/<slug>-<subtask>|$ep_base") st_ok "the integration branch itself is not a subtask" ;;
            *) st_bad "the integration branch: $(st_detect feature/epic/demo)" ;;
        esac
        case "$(st_detect --detach)" in
            "1|HEAD is not on a branch|$ep_base") st_ok "a detached HEAD is not a subtask" ;;
            *) st_bad "a detached HEAD: $(st_detect --detach)" ;;
        esac
    else
        st_bad "no scratch repository for the epic-subtask detection"
    fi

    # 2d. The iOS UI selection of an epic subtask (D7, O1's detection): gate_ui_select with a fixed classifier answer,
    # then the sequence with what it decided. A subtask with a selection runs only the selected classes and its pass is
    # narrowed (recorded, no push marker); an ordinary branch with the same diff runs the full suite and writes the
    # marker; any answer that is not a well-formed selection is the full suite; the Android suite is never narrowed.
    local us_answer us_classes us_got us_in
    us_answer="select"$'\n'"class: TrailMetricsUITests/AccessibilityAuditUITests"$'\n'"class: TrailMetricsUITests/LaunchUITests"$'\n'"class: TrailMetricsUITests/RouteGenerateTwiceUITests"$'\n'"iosApp/Packages/Route/Sources/Route/A.swift  (Route: the classes in iosApp/TrailMetricsUITests/Route/)"
    us_classes="TrailMetricsUITests/AccessibilityAuditUITests TrailMetricsUITests/LaunchUITests TrailMetricsUITests/RouteGenerateTwiceUITests"
    # st_select <subtask label or ""> <run iOS UI: true|false> <classifier answer> [<classifier exit>]: prints
    # `<IOS_UI_CLASSES>|<GATE_NARROWED>|<GATE_NARROWED_KIND>|<base the classifier got, or nothing>`.
    st_select() {
        rm -f "$ST_ROOT/select.base"
        (
            GATE_SUBTASK_LABEL="$1"; RUN_IOS_UI="$2"; ST_ANSWER="$3"; ST_ANSWER_RC="${4:-0}"
            TEST_SCOPE_BASE=0123456789abcdef; GATE_NARROWED=false; GATE_NARROWED_KIND="test-only class"
            gate_classify_ui_select() { echo "$1" > "$ST_ROOT/select.base"; printf '%s\n' "$ST_ANSWER"; return "$ST_ANSWER_RC"; }
            gate_ui_select
            echo "$IOS_UI_CLASSES|$GATE_NARROWED|$GATE_NARROWED_KIND|$(cat "$ST_ROOT/select.base" 2>/dev/null)"
        )
    }
    us_got="$(st_select "chore/demo-s1 of feature/epic/demo (tip 0123456789ab)" true "$us_answer")"
    if [ "$us_got" = "$us_classes|true|iOS UI selection|0123456789abcdef" ]; then
        st_ok "an epic subtask whose iOS UI suite runs gets the selection, taken from the integration tip, and a narrowed pass"
    else st_bad "an epic subtask with a selection: $us_got"; fi
    us_got="$(st_select "" true "$us_answer")"
    if [ "$us_got" = "|false|test-only class|" ]; then st_ok "an ordinary branch with the same diff: the full iOS UI suite, the classifier is not asked"
    else st_bad "an ordinary branch with the same diff: $us_got"; fi
    us_got="$(st_select "chore/demo-s1 of feature/epic/demo (tip 0123456789ab)" false "$us_answer")"
    if [ "$us_got" = "|false|test-only class|" ]; then st_ok "no iOS UI suite: no selection is made"
    else st_bad "no iOS UI suite: $us_got"; fi
    for us_in in "full"$'\n'"iosApp/TrailMetrics/A.swift  (no map entry: the full suite)" "select" \
        "select"$'\n'"class: TrailMetricsUITests/LaunchUITests"$'\n'"class: TrailMetricsUITests/RouteGenerateTwiceUITests" \
        "select"$'\n'"class: TrailMetricsUITests/AccessibilityAuditUITests"$'\n'"class: TrailMetricsUITests/LaunchUITests"$'\n'"class: TrailMetricsUITests/A;rm -rf x" \
        "select"$'\n'"class: TrailMetricsUITests/AccessibilityAuditUITests"$'\n'"class: TrailMetricsUITests/LaunchUITests"$'\n'"class: TrailMetricsUITests/LaunchPerformanceTests" \
        "select"$'\n'"class: TrailMetricsUITests/AccessibilityAuditUITests"$'\n'"class: TrailMetricsUITests/LaunchUITests"$'\n'"class: OtherTarget/RouteGenerateTwiceUITests" \
        "Select"$'\n'"class: TrailMetricsUITests/AccessibilityAuditUITests"$'\n'"class: TrailMetricsUITests/LaunchUITests" ""; do
        us_got="$(st_select "chore/demo-s1 of feature/epic/demo (tip 0123456789ab)" true "$us_in")"
        case "$us_got" in
            "|false|test-only class|0123456789abcdef") st_ok "not a selection, the full suite: '$(printf '%s' "$us_in" | tr '\n' '/')'" ;;
            *) st_bad "a full or malformed --ui-select answer gave: $us_got for '$(printf '%s' "$us_in" | tr '\n' '/')'" ;;
        esac
    done
    us_got="$(st_select "chore/demo-s1 of feature/epic/demo (tip 0123456789ab)" true "$us_answer" 1)"
    if [ "$us_got" = "|false|test-only class|0123456789abcdef" ]; then st_ok "a classifier error is the full suite, whatever it printed"
    else st_bad "a classifier error: $us_got"; fi

    # The sequence with a selection: the same steps, the iOS UI step names each class once, the Android one is unchanged,
    # and the pass is narrowed: GATE_EXIT 0, recorded in .gate-passed-heads, no push marker (an earlier one removed).
    st_run full full true true true - ui-select "" "" true "$us_classes" "iOS UI selection"
    if [ "$(st_steps ui-select)" = "$full" ]; then st_ok "a subtask with a selection runs the full gate's steps in the decided order"
    else st_bad "a subtask with a selection ran: $(st_steps ui-select)"; fi
    if grep -qxF "iOS UI tests: ui_tests_step iOS UI tests ios 1 scripts/ios-ui-tests.sh --tests TrailMetricsUITests/AccessibilityAuditUITests --tests TrailMetricsUITests/LaunchUITests --tests TrailMetricsUITests/RouteGenerateTwiceUITests" "$ST_ROOT/ui-select.args" \
        && grep -qxF "Android UI tests: ui_tests_step Android UI tests android 1 scripts/android-ui-tests.sh" "$ST_ROOT/ui-select.args"; then
        st_ok "the iOS UI step runs only the selected classes in one run; the Android UI step is not narrowed"
    else st_bad "the UI steps with a selection: $(grep 'UI tests:' "$ST_ROOT/ui-select.args" | tr '\n' '/')"; fi
    if [ "$(cat "$ST_ROOT/ui-select.rc")" = 0 ] && [ "$(st_last ui-select)" = "GATE_EXIT 0 HEAD $st_sha" ] \
        && grep -qx "$st_sha" "$st_repo/.git/.gate-passed-heads" 2>/dev/null && [ ! -e "$st_repo/.git/.pre-push-check-passed" ] \
        && grep -qF 'All required checks of the iOS UI selection passed for epic subtask' "$ST_ROOT/ui-select.out" \
        && grep -qF 'no push marker written' "$ST_ROOT/ui-select.out" && ! grep -qF 'Safe to commit/push' "$ST_ROOT/ui-select.out"; then
        st_ok "a pass with an iOS UI selection is recorded for merge-subtask.sh and writes no push marker (an earlier one is removed)"
    else st_bad "a pass with an iOS UI selection: rc $(cat "$ST_ROOT/ui-select.rc"), last line '$(st_last ui-select)', marker or record wrong: $(tail -n 4 "$ST_ROOT/ui-select.out" | tr '\n' '/')"; fi
    # The ordinary branch with the same diff: what gate_ui_select decided for it (no classes, not narrowed).
    st_run full full true true true - ui-ordinary "" "" false ""
    if grep -qxF "iOS UI tests: ui_tests_step iOS UI tests ios 1 scripts/ios-ui-tests.sh" "$ST_ROOT/ui-ordinary.args" \
        && [ -e "$st_repo/.git/.pre-push-check-passed" ] && grep -qx "$st_sha" "$st_repo/.git/.gate-passed-heads" 2>/dev/null; then
        st_ok "an ordinary branch with the same diff runs the full iOS UI suite and writes the push marker"
    else st_bad "an ordinary branch with the same diff: $(grep 'iOS UI tests:' "$ST_ROOT/ui-ordinary.args"), marker $([ -e "$st_repo/.git/.pre-push-check-passed" ] && echo present || echo absent)"; fi
    st_run full full true true true "iOS UI tests" ui-select-fail "" "" true "$us_classes" "iOS UI selection"
    if [ "$(cat "$ST_ROOT/ui-select-fail.rc")" = 1 ] && [ "$(st_last ui-select-fail)" = "GATE_EXIT 1 HEAD $st_sha" ] \
        && [ ! -e "$st_repo/.git/.gate-passed-heads" ] && ! grep -qF 'All required checks' "$ST_ROOT/ui-select-fail.out"; then
        st_ok "a failed selected iOS UI step stops the gate and records no pass"
    else st_bad "a failed selected iOS UI step: rc $(cat "$ST_ROOT/ui-select-fail.rc")"; fi

    # 2a-2. The static pass (W3): st_run's scratch repository, a --static run and then a full one. st_pair runs both, with
    # a command between them, and prints `reused` when the full run skipped (a) and (b), else `ran`.
    local sp_steps
    st_git_repo() { git -C "$st_repo" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
    st_pair() { # st_pair <name> <command between> [<decision> <ios steps> of the full run]
        st_run static full true true true - "$1-static"
        eval "$2"
        st_run full "${3:-full}" "${4:-true}" true true - "$1"
        sp_steps="$(st_steps "$1")"
        case "$sp_steps" in 'board check|'*) echo ran ;; *) echo reused ;; esac
    }
    local sp_note="$st_repo/.git/.static-passed" sp_got sp_name sp_between
    st_sp_logs() { cut -d' ' -f4 "$sp_note"; } # the log folder the note names
    rm -f "$sp_note"
    sp_got="$(st_pair sp-same :)"
    if [ "$sp_got" = reused ] && [ "$(st_steps sp-same)" = "${full#"$a$b"}" ] && [ "$(st_last sp-same)" = "GATE_EXIT 0 HEAD $st_sha" ] \
        && [ -e "$st_repo/.git/.pre-push-check-passed" ] && grep -q '^    skipped: --static passed for this commit and scope at ' "$ST_ROOT/sp-same.out"; then
        st_ok "after a --static pass of the same commit and scope the full gate starts at the long steps, says so and records its pass"
    else st_bad "after a --static pass: $sp_got, $(st_steps sp-same), $(st_last sp-same)"; fi
    mkdir -p "$st_repo/data/build/intermediates/room/schemas" && echo 'build/' > "$st_repo/.git/info/exclude"
    sp_got="$(st_pair sp-room :)"
    if [ "$sp_got" = reused ] && [ ! -e "$st_repo/data/build/intermediates/room/schemas" ]; then st_ok "the skip still clears Room's stale schema output"
    else st_bad "Room's schema output after the skip: $sp_got"; fi
    while IFS='=' read -r sp_name sp_between; do
        sp_got="$(st_pair "sp-$sp_name" "$sp_between")"
        if [ "$sp_got" = ran ] && [ "$(st_steps "sp-$sp_name")" = "$full" ]; then st_ok "the full gate runs every check: $sp_name"
        else st_bad "the full gate should run every check ($sp_name): $sp_got"; fi
        st_git_repo reset -q --hard "$st_sha"; st_git_repo clean -qfd
    done <<'CASES'
no-note=rm -f "$sp_note"
untracked-file=: > "$st_repo/new-file"
another-commit=sed -i.bak "s/^$st_sha/1111111111111111111111111111111111111111/" "$sp_note"; rm -f "$sp_note.bak"
another-base=sed -i.bak "s/ $st_sha:/ 1111111111111111111111111111111111111111:/" "$sp_note"; rm -f "$sp_note.bak"
head-moved=st_git_repo commit -q --allow-empty -m moved
malformed-note=echo "$st_sha" > "$sp_note"
two-lines=cat "$sp_note" "$sp_note" > "$sp_note.2" && mv "$sp_note.2" "$sp_note"
no-log-directory=printf '%s\n' "$(cut -d' ' -f1-3 "$sp_note")" > "$sp_note"
log-folder-missing=rm -rf "$(st_sp_logs)"
log-line-missing-no-file=rm -f "$(st_sp_logs)/static-exit.log"
log-line-missing-empty-file=: > "$(st_sp_logs)/static-exit.log"
log-line-not-last=echo more >> "$(st_sp_logs)/static-exit.log"
log-line-of-another-commit=echo "STATIC_EXIT 0 HEAD 1111111111111111111111111111111111111111" > "$(st_sp_logs)/static-exit.log"
log-line-of-a-red-run=echo "STATIC_EXIT 1 HEAD $st_sha" > "$(st_sp_logs)/static-exit.log"
CASES
    if [ "$(st_pair sp-scope : full false)" = ran ]; then st_ok "another iOS scope: the full gate runs every check"
    else st_bad "another iOS scope was taken as the same"; fi
    if [ "$(st_pair sp-light : light true)" = ran ]; then st_ok "another decision: the full gate runs every check"
    else st_bad "another decision was taken as the same"; fi
    if [ "$(tail -n 1 "$ST_ROOT/static.logs/static-exit.log" 2>/dev/null)" = "STATIC_EXIT 0 HEAD $st_sha" ] \
        && [ "$(tail -n 1 "$ST_ROOT/static-stop.logs/static-exit.log" 2>/dev/null)" = "STATIC_EXIT 1 HEAD $st_sha" ] \
        && [ ! -e "$ST_ROOT/order.logs/static-exit.log" ]; then
        st_ok "a --static run keeps its last line in its log folder, green or red, and a full run writes none"
    else st_bad "static-exit.log: pass '$(cat "$ST_ROOT/static.logs/static-exit.log" 2>&1)', stop '$(cat "$ST_ROOT/static-stop.logs/static-exit.log" 2>&1)'"; fi
    st_run static full true true true - sp-first
    st_run static full true true true detekt sp-failed
    if [ ! -e "$sp_note" ]; then st_ok "a failed --static leaves no note, also after an earlier pass"
    else st_bad "a failed --static left a note"; fi
    : > "$st_repo/new-file"; st_run static full true true true - sp-dirty
    if [ ! -e "$sp_note" ] && grep -q '^Not noted' "$ST_ROOT/sp-dirty.out" && [ "$(st_last sp-dirty)" = "STATIC_EXIT 0 HEAD $st_sha" ]; then
        st_ok "a --static pass on a tree that is not clean is not noted"
    else st_bad "a --static pass on a dirty tree was noted"; fi
    rm -f "$st_repo/new-file" "$sp_note"

    # 2a-3. The running note (W4): there from the first long step to the end of a full gate, also of one that fails; never
    # before the cheap checks have passed, and never for a narrowed pass, a light diff or --static.
    local rn_note="$st_repo/.git/.gate-running" rn_got
    st_running() { # st_running <name> <st_run arguments...>: the first step during which the note named this commit
        local name="$1"; shift
        rm -f "$rn_note" "$ST_ROOT/$name.during"
        ST_RUNNING_LOG="$ST_ROOT/$name.during" st_run "$@"
        if [ -f "$ST_ROOT/$name.during" ]; then head -n 1 "$ST_ROOT/$name.during"; else echo never; fi
    }
    rn_got="$(st_running rn-full full full true true true - rn-full)"
    if [ "$rn_got" = "unit tests" ] && [ ! -e "$rn_note" ]; then st_ok "the running note is there from the first long step and gone after a pass"
    else st_bad "the running note of a pass: first seen at '$rn_got', left: $(cat "$rn_note" 2>/dev/null)"; fi
    rn_got="$(st_running rn-red full full true true true assembleDebug rn-red)"
    if [ "$rn_got" = "unit tests" ] && [ ! -e "$rn_note" ]; then st_ok "a red gate removes its running note"
    else st_bad "the running note of a red gate: '$rn_got', left: $(cat "$rn_note" 2>/dev/null)"; fi
    if [ "$(ST_WIRING=scripts/x.sh st_running rn-wiring full full true true true - rn-wiring)" = "unit tests" ] \
        && [ "$(ST_WIRING=scripts/x.sh st_running rn-wiring-red full full true true true "gate wiring" rn-wiring-red)" = never ]; then
        st_ok "gate wiring runs before the running note is written, and a failed one never writes it"
    else st_bad "the running note was there during gate wiring, or after a failed one"; fi
    if [ "$(st_running rn-cheap full full true true true detekt rn-cheap)" = never ]; then st_ok "a gate that fails a cheap check never writes a running note"
    else st_bad "a gate that failed detekt wrote a running note"; fi
    if [ "$(st_running rn-narrowed full full true false false - rn-narrowed "" "" true "" "gate without the UI suites")" = never ] \
        && [ "$(st_running rn-light full light false false false - rn-light)" = never ] \
        && [ "$(st_running rn-static static full true true true - rn-static)" = never ]; then
        st_ok "a narrowed pass, a light diff and --static write no running note"
    else st_bad "a narrowed pass, a light diff or --static wrote a running note"; fi
    rm -f "$st_repo/.git/.static-passed"

    # 2d-2. The UI risk of an epic subtask (W1 of docs/epics/workflow-speed-and-rules.md), with the real detection in a
    # scratch repository that holds a plan: only `ui_risk: none`, for the subtask and for its gate_with, turns both UI
    # suites off and narrows the pass. Everything unclear, the integration branch and an ordinary branch keep them.
    local rk="$ST_ROOT/risk" rk_got
    rk_git() { git -C "$rk" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
    # rk_decide <branch>: `<run Android UI>|<run iOS UI>|<narrowed>|<note>`
    rk_decide() {
        rk_git switch -q "$1" || return 1
        (
            REPO_ROOT="$rk"; BASE_REF="$(rk_git rev-parse main)"
            RUN_ANDROID_UI=true; RUN_IOS_UI=true; GATE_NARROWED=false; GATE_NARROWED_KIND="test-only class"
            DECISION=full; TOUCHES_IOS_OR_SHARED=false
            gate_test_scope_base
            gate_ios_steps_then_ui_risk
            echo "$RUN_ANDROID_UI|$RUN_IOS_UI|$GATE_NARROWED|$UI_RISK_NOTE"
            echo "$RUN_IOS_STEPS" > "$ST_ROOT/risk.ios-steps"
        )
    }
    if git init -q "$rk" && rk_git commit -q --allow-empty -m base && rk_git branch -M main \
        && rk_git switch -q -c feature/epic/demo && mkdir -p "$rk/docs/epics" \
        && printf '%s\n' '# Epic: demo' '```yaml' \
            '- id: S1' '  branch: chore/demo-s1' '  gate_with: []   # alone' '  ui_risk: none   # no screen changes' \
            '- id: S2' '  branch: chore/demo-s2' '  ui_risk: the app start changes' \
            '- id: S3' '  branch: chore/demo-s3' \
            '- id: S4' '  branch: chore/demo-s4' '  gate_with: [S2]' '  ui_risk: none' \
            '- id: S5' '  branch: chore/demo-s5' '  gate_with: [S1]' '  ui_risk: none' \
            '- id: S6' '  branch: chore/demo-s6' '  ui_risk:' \
            '- id: S7' '  branch: chore/demo-s7' '  gate_with: [S9]' '  ui_risk: none' '```' \
            '  branch: chore/demo-prose' '  ui_risk: none' > "$rk/docs/epics/demo.md" \
        && rk_git add -A && rk_git commit -q -m plan; then
        local rk_branch rk_want
        for rk_branch in s1 s2 s3 s4 s5 s6 s7 s8 prose; do rk_git branch "chore/demo-$rk_branch" feature/epic/demo; done
        rk_git branch chore/plain main
        for rk_branch in s1 s5; do
            rk_got="$(rk_decide "chore/demo-$rk_branch")"
            case "$rk_got" in
                'false|false|true|no UI suite runs: '*) st_ok "ui_risk: none ($rk_branch): no UI suite, a narrowed pass" ;;
                *) st_bad "ui_risk: none ($rk_branch): $rk_got" ;;
            esac
        done
        rk_got="$(rk_decide chore/demo-s1)"
        if [ "$(cat "$ST_ROOT/risk.ios-steps")" = true ]; then st_ok "without the UI suites the iOS build steps still run for a file that needs the iOS UI suite"
        else st_bad "without the UI suites the iOS build steps were skipped: $rk_got"; fi
        while IFS='=' read -r rk_branch rk_want; do
            rk_got="$(rk_decide "chore/demo-$rk_branch")"
            if [ "$rk_got" = "true|true|false|the UI tests run: $rk_want" ]; then st_ok "the UI tests run ($rk_branch): $rk_want"
            else st_bad "the UI tests should run ($rk_branch, $rk_want): $rk_got"; fi
        done <<'CASES'
s2=S2 is marked: the app start changes
s3=S3 has no single ui_risk line
s4=S2 is marked: the app start changes
s6=S6 is marked: (empty)
s7=gate_with names S9, which the plan does not have
s8=the plan has 0 subtasks with the branch chore/demo-s8
prose=the plan has 0 subtasks with the branch chore/demo-prose
CASES
        for rk_branch in feature/epic/demo chore/plain; do
            rk_got="$(rk_decide "$rk_branch")"
            if [ "$rk_got" = "true|true|false|" ]; then st_ok "$rk_branch is no subtask: its UI suites run"
            else st_bad "$rk_branch is no subtask: $rk_got"; fi
        done
        # The mark is read from the integration tip: a subtask that edits or deletes the plan changes nothing.
        rk_git switch -q chore/demo-s2 && sed 's/  ui_risk: the app start changes/  ui_risk: none/' "$rk/docs/epics/demo.md" > "$rk/plan.new" \
            && mv "$rk/plan.new" "$rk/docs/epics/demo.md" && rk_git commit -q -a -m "own mark"
        rk_got="$(rk_decide chore/demo-s2)"
        if [ "$rk_got" = "true|true|false|the UI tests run: S2 is marked: the app start changes" ]; then st_ok "a subtask that takes its own mark away still runs the UI tests"
        else st_bad "a subtask took its own mark away: $rk_got"; fi
        rk_git switch -q -c feature/epic/bare main && rk_git switch -q -c chore/bare-s1
        mkdir -p "$rk/docs/epics" && printf '%s\n' '```yaml' '- id: S1' '  branch: chore/bare-s1' '  ui_risk: none' '```' > "$rk/docs/epics/bare.md"
        rk_git add -A && rk_git commit -q -m "own plan"
        rk_got="$(rk_decide chore/bare-s1)"
        if [ "$rk_got" = "true|true|false|the UI tests run: no plan at docs/epics/bare.md on the integration tip" ]; then st_ok "without a plan on the integration tip the UI tests run, also when the subtask brings one"
        else st_bad "without a plan on the integration tip: $rk_got"; fi
    else
        st_bad "no scratch repository for the UI risk"
    fi
    # 2d-3. The scope of an epic subtask (W2): from its integration tip, so a sibling's merged iOS file does not bring the
    # iOS steps into an Android subtask. An ordinary branch, the integration branch, a decision that is not full and an
    # iOS scope problem keep what the merge-base gave.
    local sc="$ST_ROOT/scope" sc_tip sc_base sc_got
    sc_git() { git -C "$sc" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
    eval "$(grep -E '^IOS_PATHS(_EXCLUDED)?=' "${BASH_SOURCE[0]}")"
    # sc_scope <branch> [<decision> [<iOS scope problem>]]: `<base of the scope>|<iOS steps needed>`
    sc_scope() {
        sc_git switch -q "$1" || return 1
        (
            REPO_ROOT="$sc"; BASE_REF="$sc_base"; DECISION="${2:-full}"; IOS_SCOPE_PROBLEM="${3:-}"
            TOUCHES_IOS_OR_SHARED=true # what the diff to main says: it holds the sibling's iOS file
            gate_test_scope_base
            gate_subtask_scope
            echo "$UI_SCOPE_BASE|$TOUCHES_IOS_OR_SHARED"
        )
    }
    # sc_commit <path>: one commit that adds the file
    sc_commit() { mkdir -p "$sc/$(dirname "$1")" && echo x > "$sc/$1" && sc_git add -A && sc_git commit -q -m "$1"; }
    if git init -q "$sc" && sc_git commit -q --allow-empty -m base && sc_git branch -M main \
        && sc_git switch -q -c feature/epic/demo && sc_commit iosApp/Packages/Route/Sibling.swift \
        && sc_git switch -q -c chore/demo-android && sc_commit androidApp/app/A.kt \
        && sc_git switch -q -c chore/demo-ios feature/epic/demo && sc_commit iosApp/B.swift \
        && sc_git switch -q -c chore/demo-floor feature/epic/demo && sc_commit config/ios-package-coverage-floors.properties \
        && sc_git switch -q -c chore/demo-md feature/epic/demo && sc_commit iosApp/README.md \
        && sc_git switch -q -c chore/plain feature/epic/demo && sc_commit androidApp/app/C.kt; then
        sc_base="$(sc_git rev-parse main)"; sc_tip="$(sc_git rev-parse feature/epic/demo)"
        sc_expect() { # sc_expect <why> <want> <sc_scope arguments>
            local why="$1" want="$2"; shift 2
            sc_got="$(sc_scope "$@")"
            if [ "$sc_got" = "$want" ]; then st_ok "$why"; else st_bad "$why: got $sc_got, want $want"; fi
        }
        sc_expect "an Android subtask after a merged iOS sibling needs no iOS steps" "$sc_tip|false" chore/demo-android
        sc_expect "an iOS subtask needs the iOS steps" "$sc_tip|true" chore/demo-ios
        sc_expect "a raised iOS coverage floor needs the iOS steps" "$sc_tip|true" chore/demo-floor
        sc_expect "a Markdown file under iosApp/ needs no iOS steps" "$sc_tip|false" chore/demo-md
        sc_expect "an ordinary branch keeps the merge-base" "$sc_base|true" chore/plain
        sc_expect "the integration branch keeps the merge-base" "$sc_base|true" feature/epic/demo
        sc_expect "a light decision is not scoped again" "$sc_base|true" chore/demo-android light
        sc_expect "a file list that could not be read keeps the iOS steps" "$sc_tip|true" chore/demo-android full "git diff failed"
        if [ "$(REPO_ROOT="$sc"; gate_touches_ios no-such-ref)" = true ]; then st_ok "a base that cannot be read needs the iOS steps"
        else st_bad "a base that cannot be read was read as no iOS change"; fi
        # 2f. When gate wiring runs (gate_diff_has with GATE_WIRING_PATHS), on the same repository.
        # gw_due <branch> [<base>] [<decision>]: `due|<why>` or `skip|<why>`
        gw_due() {
            sc_git switch -q "$1" || return 1
            (
                REPO_ROOT="$sc"; BASE_REF="${2:-$sc_base}"; DECISION="${3:-full}"
                if gate_diff_has "${GATE_WIRING_PATHS[@]}"; then echo "due|$GATE_DIFF_WHY"; else echo "skip|$GATE_DIFF_WHY"; fi
            )
        }
        gw_expect() { # gw_expect <why> <want> <gw_due arguments>
            local why="$1" want="$2"; shift 2
            sc_got="$(gw_due "$@")"
            if [ "$sc_got" = "$want" ]; then st_ok "gate wiring: $why"; else st_bad "gate wiring: $why: got $sc_got, want $want"; fi
        }
        # gw_branch <name> <from> <path>...: a branch with one commit per path
        gw_branch() { local p; sc_git switch -q -c "$1" "$2" || return 1; shift 2; for p in "$@"; do sc_commit "$p" || return 1; done; }
        local gw_path gw_n=0 gw_main="since the merge-base with origin/main" gw_tip="since the tip of feature/epic/wired"
        for gw_path in scripts/new.sh scripts/queue/deep/notes.txt config/workflow/project.json config/detekt/detekt.yml \
            .swiftlint.yml iosApp/.swiftlint.yml config/swiftlint.pin build.gradle.kts settings.gradle.kts \
            androidApp/app/build.gradle.kts data/build.gradle gradle.properties androidApp/gradle.properties gradle/libs.versions.toml; do
            gw_n=$((gw_n + 1))
            gw_branch "chore/trigger-$gw_n" main androidApp/app/First.kt "$gw_path" || st_bad "no scratch branch for $gw_path"
            gw_expect "a change of $gw_path runs it" "due|$gw_path changed $gw_main" "chore/trigger-$gw_n"
        done
        gw_branch chore/app-only main androidApp/app/A.kt iosApp/Packages/Route/B.swift domain/src/C.kt docs/a.md \
            docs/scripts/a.sh config/kover-floors.properties config/workflows/a.json androidApp/app/build.gradle.kts.md iosApp/x.swiftlint.yml \
            || st_bad "no scratch branch for an app-only diff"
        gw_expect "an app-only diff skips it" "skip|no changed file $gw_main can disconnect a check" chore/app-only
        sc_git switch -q -c chore/script-gone chore/trigger-1 && sc_git rm -q scripts/new.sh && sc_git commit -q -m gone
        gw_expect "a deleted script runs it" "due|scripts/new.sh changed $gw_main" \
            chore/script-gone "$(sc_git rev-parse chore/trigger-1)"
        sc_git switch -q -c chore/script-moved chore/trigger-1 && sc_git mv scripts/new.sh docs.sh && sc_git commit -q -m moved
        gw_expect "a script that moved out of its folder runs it" "due|scripts/new.sh changed $gw_main" \
            chore/script-moved "$(sc_git rev-parse chore/trigger-1)"
        gw_expect "a base that cannot be read runs it" "due|the diff cannot be read: git diff from no-such-ref failed" chore/app-only no-such-ref
        gw_expect "no merge-base runs it" "due|the diff cannot be read: no merge-base with origin/main" chore/app-only HEAD~1
        sc_got="$(mktemp() { return 1; }; gw_due chore/app-only)"
        if [ "$sc_got" = "due|the diff cannot be read: no temporary file" ]; then st_ok "gate wiring: no temporary file runs it"
        else st_bad "gate wiring: no temporary file: $sc_got"; fi
        # An epic subtask by its own diff: a sibling's merged script does not count, its own does, whatever the decision is.
        gw_branch feature/epic/wired main scripts/sibling.sh && gw_branch chore/wired-app feature/epic/wired androidApp/app/W.kt \
            && gw_branch chore/wired-light feature/epic/wired docs/w.md && gw_branch chore/wired-script feature/epic/wired scripts/own.sh \
            && gw_branch chore/unwired feature/epic/wired docs/u.md || st_bad "no scratch epic for gate wiring"
        gw_expect "an epic subtask that changes the app only skips it" "skip|no changed file $gw_tip can disconnect a check" chore/wired-app
        gw_expect "a light epic subtask is judged by its own diff too" "skip|no changed file $gw_tip can disconnect a check" chore/wired-light "$sc_base" light
        gw_expect "an epic subtask that changes a script runs it" "due|scripts/own.sh changed $gw_tip" chore/wired-script
        gw_expect "an ordinary branch with the same commits runs it" "due|scripts/sibling.sh changed $gw_main" chore/unwired
        gw_expect "the integration branch is judged by the diff to main" "due|scripts/sibling.sh changed $gw_main" feature/epic/wired
    else
        st_bad "no scratch repository for the subtask scope"
    fi
    # The sequence of a pass without the UI suites: every step but the two UI ones, recorded, no push marker.
    st_run full full true false false - ui-risk "" "" true "" "gate without the UI suites"
    if [ "$(st_steps ui-risk)" = "$(printf '%s' "$full" | sed 's/ui emulator free|//; s/Android UI tests|iOS UI tests|//')" ] \
        && [ "$(st_last ui-risk)" = "GATE_EXIT 0 HEAD $st_sha" ] && [ ! -e "$st_repo/.git/.pre-push-check-passed" ] \
        && grep -qx "$st_sha" "$st_repo/.git/.gate-passed-heads" 2>/dev/null \
        && grep -qF 'All required checks of the gate without the UI suites passed for epic subtask' "$ST_ROOT/ui-risk.out"; then
        st_ok "a subtask pass without the UI suites runs every other step, is recorded and writes no push marker"
    else st_bad "a subtask pass without the UI suites: $(st_steps ui-risk), $(st_last ui-risk)"; fi

    # 2e. The record of a UI-test run: an iOS run with a selection is recorded with --selected, a full run without it,
    # and an Android run never with it (scripts/ui-flake.sh: a selected pass is never the pass of a flake).
    local rec_out
    rec_out="$(
        run_limited() { return 0; }
        gate_ui_flake_record() { echo "record: $*"; }
        GATE_STEP_LOG="$ST_ROOT/rec-step.log"
        IOS_UI_CLASSES="TrailMetricsUITests/LaunchUITests TrailMetricsUITests/AccessibilityAuditUITests"
        echo "sel-ios $(ui_tests_step "iOS UI tests" ios 1 true | grep '^record:')"
        echo "sel-android $(ui_tests_step "Android UI tests" android 1 true | grep '^record:')"
        IOS_UI_CLASSES=""
        echo "full-ios $(ui_tests_step "iOS UI tests" ios 1 true | grep '^record:')"
    )"
    if printf '%s\n' "$rec_out" | grep -qx 'sel-ios record: --platform ios --result pass --log .* --context gate --selected'; then
        st_ok "an iOS run with a selection is recorded with --selected"
    else st_bad "an iOS run with a selection: $(printf '%s' "$rec_out" | grep '^sel-ios')"; fi
    if printf '%s\n' "$rec_out" | grep -qx 'sel-android record: --platform android --result pass --log .* --context gate'; then
        st_ok "an Android run is never recorded with --selected"
    else st_bad "an Android run during a selection: $(printf '%s' "$rec_out" | grep '^sel-android')"; fi
    if printf '%s\n' "$rec_out" | grep -qx 'full-ios record: --platform ios --result pass --log .* --context gate'; then
        st_ok "a full iOS run is recorded without --selected"
    else st_bad "a full iOS run: $(printf '%s' "$rec_out" | grep '^full-ios')"; fi

    # 2c. The review precondition (gate_review_precondition): a full run needs the recorded verdict of HEAD, APPROVE or
    # ESCALATE_TO_HUMAN; a verdict of an older commit, CHANGES, none or a malformed file refuse; --static never asks.
    local rv_repo rv_old rv_head rv_out rv_rc
    rv_repo="$ST_ROOT/review"
    git init -q "$rv_repo" \
        && git -C "$rv_repo" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m old \
        && rv_old="$(git -C "$rv_repo" rev-parse HEAD)" \
        && git -C "$rv_repo" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m head \
        && rv_head="$(git -C "$rv_repo" rev-parse HEAD)" \
        || { st_bad "no scratch repository for the review precondition"; rv_head=""; }
    # st_review <name> <mode> <verdict file content or -none-> <expected rc> [<reviewed shas for gate_review_allowed>]
    st_review() {
        rm -f "$rv_repo/.git/.review-verdict"
        [ "$3" = -none- ] || printf '%s\n' "$3" > "$rv_repo/.git/.review-verdict"
        rv_out="$(
            REPO_ROOT="$rv_repo"; ST_REVIEWED="${5:-}"
            gate_review_allowed() { case " $ST_REVIEWED " in *" $1 "*) return 0 ;; esac; return 1; }
            gate_review_precondition "$2"
        )"; rv_rc=$?
        if [ "$rv_rc" = "$4" ]; then st_ok "review precondition: $1"
        else st_bad "review precondition: $1 returned $rv_rc, not $4: $rv_out"; fi
    }
    if [ -n "$rv_head" ]; then
        st_review "APPROVE for HEAD runs" full "$rv_head APPROVE" 0
        st_review "ESCALATE_TO_HUMAN for HEAD runs" full "$rv_head ESCALATE_TO_HUMAN" 0
        st_review "a verdict for an older commit refuses" full "$rv_old APPROVE" 1
        case "$rv_out" in *"not for HEAD ${rv_head:0:12}"*) st_ok "the refusal names the older commit and HEAD" ;;
            *) st_bad "the older-commit refusal says: $rv_out" ;; esac
        st_review "CHANGES for HEAD refuses" full "$rv_head CHANGES" 1
        case "$rv_out" in *"is CHANGES"*) st_ok "the refusal says CHANGES" ;; *) st_bad "the CHANGES refusal says: $rv_out" ;; esac
        st_review "no verdict refuses" full -none- 1
        case "$rv_out" in *"no local-review verdict is recorded"*"Gate stopped before any step. Do not push.") st_ok "the refusal says why and stops" ;;
            *) st_bad "the no-verdict refusal says: $rv_out" ;; esac
        st_review "a malformed verdict file refuses" full "$rv_head LGTM" 1
        st_review "--static runs with no verdict" static -none- 0
        st_review "--static runs with CHANGES" static "$rv_head CHANGES" 0
        # The combination of an epic integration unit (gate_with): a merge of two subtask heads, each reviewed on its own.
        local rv_p1 rv_p2
        g() { git -C "$rv_repo" -c user.name=t -c user.email=t@example.com "$@"; }
        g branch feature/epic/demo \
            && g switch -q -c chore/demo-p2 && g commit -q --allow-empty -m p2 && rv_p2="$(g rev-parse HEAD)" \
            && g switch -q feature/epic/demo && g switch -q -c chore/demo-p1 && g commit -q --allow-empty -m p1 \
            && rv_p1="$(g rev-parse HEAD)" && g merge -q --no-ff --no-edit chore/demo-p2 >/dev/null \
            || st_bad "no scratch combination"
        st_review "a combination whose halves are both reviewed runs" full -none- 0 "$rv_p1 $rv_p2"
        st_review "a combination with one half unreviewed refuses" full -none- 1 "$rv_p1"
        st_review "a combination whose own verdict is CHANGES refuses, its halves reviewed or not" full "$(g rev-parse HEAD) CHANGES" 1 "$rv_p1 $rv_p2"
        g switch -q feature/epic/demo && g commit -q --allow-empty -m s1 \
            && g switch -q chore/demo-p2 && g merge -q --no-ff --no-edit feature/epic/demo >/dev/null \
            || st_bad "no scratch bring-up merge"
        st_review "a subtask brought up to the tip is no combination, even when reviewed before" full -none- 1 "$rv_p2"
    fi

    # 3. The arguments: --static takes no other argument, and nothing else is accepted.
    local args rc
    for args in "--static --self-test" "--static extra" "--fast" "--self-test --static"; do
        # shellcheck disable=SC2086
        bash "$REPO_ROOT/scripts/pre-push-check.sh" $args >/dev/null 2>&1; rc=$?
        if [ "$rc" = 2 ]; then st_ok "'$args' is a usage error"; else st_bad "'$args' exited $rc, not 2"; fi
    done

    echo "pre-push-check self-test: $ST_FAIL failed"
    [ "$ST_FAIL" -eq 0 ]
}

GATE_MODE=full
GATE_USAGE="usage: scripts/pre-push-check.sh [--static | --self-test]"
case "$#:${1:-}" in
    0:) ;;
    1:--static) GATE_MODE=static ;;
    1:--self-test) gate_self_test; exit $? ;;
    *) GATE_MODE=usage ;;
esac

# The commit this run gates. The last line of the output is `GATE_EXIT <n> HEAD <sha>` (gate_set_exit_trap): the
# gate's own result, the one to read. The exit code of a wrapper around the gate (a `( ... ; echo ... )` group, a
# background task) is not the gate's, and a wrapper's own line has no HEAD field: scripts/gate-result.sh reads only
# this one. On a pass the commit is also appended to `.gate-passed-heads` in the git dir (the commits that passed,
# newest last), which scripts/epic/merge-subtask.sh reads; a run during which HEAD moved records nothing. A --static
# run ends with `STATIC_EXIT <n> HEAD <sha>` instead and records no pass: no push marker and no `.gate-passed-heads`
# line. It only notes its own pass for the full gate of the same commit (gate_static_note).
GATE_HEAD="$(git -C "$REPO_ROOT" rev-parse HEAD 2>/dev/null || echo unknown)"
gate_set_exit_trap
if [ "$GATE_MODE" = usage ]; then
    echo "$GATE_USAGE" >&2
    exit 2
fi

# The local review comes before the full gate (gate_review_precondition); --static needs no verdict. Before the
# heavy-run lock, so a refused run does not wait for another one.
gate_review_precondition "$GATE_MODE" || exit 1

# One heavy run (Gradle, xcodebuild, this gate) at a time on this machine: start again under
# scripts/heavy-run.sh, which waits while another heavy run is going. Inside it TM_HEAVY_RUN_HELD
# names the live holder and the gate goes on; the Gradle and xcodebuild steps below are covered by it.
# --static goes through the same lock.
if ! { [ -n "${TM_HEAVY_RUN_HELD:-}" ] && kill -0 "$TM_HEAVY_RUN_HELD" 2>/dev/null; }; then
    exec "$REPO_ROOT/scripts/heavy-run.sh" "$REPO_ROOT/scripts/pre-push-check.sh" "$@"
fi

# Remove secret-looking variables (deny list in scripts/scrub-env.sh) from the gate's own
# environment before any step runs: xcodebuild logs the environment of the framework script's
# pre-action and Run Script phase, and no step needs a token. Fail closed: if the file cannot be
# sourced or a matching variable cannot be removed, the gate stops.
if ! source "$REPO_ROOT/scripts/scrub-env.sh" || ! scrub_secret_env; then
    echo "!!  could not remove secret-looking variables from the environment (scripts/scrub-env.sh)"
    echo "Gate stopped before any step. Do not push."
    exit 1
fi

# A shallow clone has no merge-base with origin/main and no history before its boundary, so every base-compared
# step below would be wrong: stop before any of them. Passes in CI (GITHUB_ACTIONS=true), whose checkout is shallow.
if ! scripts/check-full-clone.sh; then
    echo "Gate stopped before any step. Do not push."
    exit 1
fi

GATE_LOG_ROOT="${TM_GATE_LOG_DIR:-$HOME/agent-workspace/gate-logs}"
GATE_LOG_DIR="$GATE_LOG_ROOT/$(date +%Y%m%d-%H%M%S)-$$"
if ! mkdir -p "$GATE_LOG_DIR" 2>/dev/null; then
    echo "!!  cannot create the log directory $GATE_LOG_DIR"
    echo "Gate stopped before any step. Do not push."
    exit 1
fi
# Runs older than 3 days go (only run directories of this root: see prune_gate_logs).
prune_gate_logs "$GATE_LOG_ROOT"

ANDROID_UI_LIMIT="$(ui_test_limit ANDROID_UI_LIMIT)" || exit 1
IOS_UI_LIMIT="$(ui_test_limit IOS_UI_LIMIT)" || exit 1

# >>> iOS scope: BASE_REF, CHANGED_FILES, TOUCHES_IOS_OR_SHARED (begin) >>>
# --- Decide scope: did this branch touch iOS, shared/domain/data/core or the framework's build? ---
# The iOS steps run for a changed file under iosApp/, domain/, data/, core/, shared/ or
# shared-uitest/ (the test-only variant of the framework, ADR-002) that is not markdown, for the
# root Gradle files that configure the shared framework's build, for the Gradle
# wrapper and daemon JVM files that run it (gradlew, gradle/wrapper/gradle-wrapper.jar and
# .properties, gradle/gradle-daemon-jvm.properties), for scripts/build-kmp-framework.sh, the
# iOS steps' own framework build, and for config/ios-package-coverage-floors.properties, which the
# iOS package tests are measured against. Not for gradlew.bat (Windows only, nothing here runs it),
# this script (CI's macOS iOS jobs run in full for it) or scripts/check-variant-api.sh (only
# `--variant uitest` runs it; deliberately NOT part of the UI scope below, and its self-test
# runs in every gate run). Exact paths and an exact `.md` suffix, as in scripts/classify-changes.sh:
# `data/README.md.kt` counts, `androidApp/app/build.gradle.kts` does not.
IOS_PATHS='^(iosApp/|domain/|data/|core/|shared/|shared-uitest/)|^(build\.gradle\.kts|settings\.gradle\.kts|gradle\.properties|gradle/libs\.versions\.toml|gradle/wrapper/gradle-wrapper\.properties|gradle/wrapper/gradle-wrapper\.jar|gradle/gradle-daemon-jvm\.properties|gradlew|scripts/build-kmp-framework\.sh|config/ios-package-coverage-floors\.properties)$'
IOS_PATHS_EXCLUDED='\.md$'
# The list is `git diff --no-renames -z`, as in scripts/classify-changes.sh: a move lists both
# its paths, and no path is quoted (non-ASCII) or split (a newline in a name). Each path is
# matched as one string with bash's =~, never line by line. Fail-safe: when the branch's list
# cannot be read exactly (no merge-base with origin/main, so the HEAD~1 fallback is not this
# branch's diff; git diff fails; no temp dir), TOUCHES_IOS_OR_SHARED is true and a warning says
# why, with the first line of git's error. An empty list read without an error stays false.
IOS_SCOPE_NL=$'\n'
IOS_SCOPE_PROBLEM=""
IOS_SCOPE_TMP="$(mktemp -d 2>/dev/null)" || IOS_SCOPE_TMP=""
IOS_SCOPE_ERR=/dev/null
[ -n "$IOS_SCOPE_TMP" ] && IOS_SCOPE_ERR="$IOS_SCOPE_TMP/err"
BASE_REF="$(git merge-base HEAD origin/main 2>"$IOS_SCOPE_ERR")" || BASE_REF=""
if [ -z "$BASE_REF" ]; then
    echo "Warning: could not find merge-base with origin/main; checking all changes vs HEAD~1"
    IOS_SCOPE_GIT_ERR="$(head -n 1 "$IOS_SCOPE_ERR" 2>/dev/null)"
    IOS_SCOPE_PROBLEM="no merge-base with origin/main (${IOS_SCOPE_GIT_ERR:-no common ancestor}), so the HEAD~1 list is not this branch's diff"
    BASE_REF="HEAD~1"
fi
CHANGED_FILES=""
TOUCHES_IOS_OR_SHARED=false
if [ -z "$IOS_SCOPE_TMP" ]; then
    IOS_SCOPE_PROBLEM="${IOS_SCOPE_PROBLEM:+$IOS_SCOPE_PROBLEM; }mktemp failed, so no file list"
elif ! git diff --no-ext-diff --no-renames --name-only -z --end-of-options "$BASE_REF" HEAD \
        >"$IOS_SCOPE_TMP/list" 2>"$IOS_SCOPE_ERR"; then
    IOS_SCOPE_GIT_ERR="$(head -n 1 "$IOS_SCOPE_ERR" 2>/dev/null)"
    IOS_SCOPE_PROBLEM="${IOS_SCOPE_PROBLEM:+$IOS_SCOPE_PROBLEM; }git diff $BASE_REF HEAD failed: ${IOS_SCOPE_GIT_ERR:-no error message}"
else
    while IFS= read -r -d '' IOS_SCOPE_PATH; do
        CHANGED_FILES="${CHANGED_FILES:+$CHANGED_FILES$IOS_SCOPE_NL}$IOS_SCOPE_PATH"
        if [[ "$IOS_SCOPE_PATH" =~ $IOS_PATHS ]] && [[ ! "$IOS_SCOPE_PATH" =~ $IOS_PATHS_EXCLUDED ]]; then
            TOUCHES_IOS_OR_SHARED=true
        fi
    done <"$IOS_SCOPE_TMP/list"
fi
[ -n "$IOS_SCOPE_TMP" ] && rm -rf "$IOS_SCOPE_TMP"
if [ -n "$IOS_SCOPE_PROBLEM" ]; then
    TOUCHES_IOS_OR_SHARED=true
    echo "Warning: the changed-file list for the iOS scope is not exact: $IOS_SCOPE_PROBLEM"
    echo "         iOS/shared checks required: true (fail-safe)"
fi
# <<< iOS scope: BASE_REF, CHANGED_FILES, TOUCHES_IOS_OR_SHARED (end) <<<

# --- Decide scope: may the heavy steps be skipped? ---
# scripts/classify-changes.sh decides it, the same script as CI. "light" (no changed file can affect
# the Android or iOS build or tests: its allowlist, minus its heavy scripts) skips the Android/KMP steps and the iOS steps; anything else,
# including a missing merge-base or an error from the script, is "full".
DECISION=full
if [ "$BASE_REF" = HEAD~1 ]; then
    CLASSIFICATION="$(printf 'full\n(no file list: no merge-base with origin/main)')"
else
    CLASSIFICATION="$(scripts/classify-changes.sh --base "$BASE_REF" 2>&1)"
    if [ $? -eq 0 ] && [ "${CLASSIFICATION%%$'\n'*}" = light ]; then
        DECISION=light
    fi
fi

# --- Decide scope: is every changed file a test source (test-only)? ---
# Only when the decision is full: light stays light. scripts/classify-changes.sh --test-scope decides, from the
# integration tip for an epic subtask and from the merge-base with origin/main otherwise (gate_test_scope_base), as the
# iOS steps and the UI scope are (gate_subtask_scope); every base-compared check keeps BASE_REF. Fail-safe: no merge-base, an error of the
# classifier or an answer gate_read_test_scope does not accept leaves the decision full.
TEST_GRADLE_TASKS=""
TEST_IOS_PACKAGES=""
TEST_SCOPE_OUT=""
TEST_SCOPE_BASE="$BASE_REF"
GATE_SUBTASK_LABEL=""
GATE_SUBTASK_NOTE=""
GATE_NARROWED=false
if [ "$DECISION" = full ] && [ "$BASE_REF" != HEAD~1 ]; then
    gate_test_scope_base
    if TEST_SCOPE_OUT="$(scripts/classify-changes.sh --test-scope --base "$TEST_SCOPE_BASE" 2>&1)" \
        && gate_read_test_scope "$TEST_SCOPE_OUT"; then
        DECISION=test-only
        if [ -n "$GATE_SUBTASK_LABEL" ]; then
            GATE_NARROWED=true
        fi
    fi
fi

# Which platform's UI tests this branch needs: the classifier decides (`--ui-scope`: androidApp only Android;
# iosApp and shared-uitest only iOS; domain, data, core, shared and the root Gradle and catalog files both; docs,
# skills, tooling scripts and workflow files none; anything else both). The full suite of each runs, never a single test. Fail-safe:
# no merge-base, an error or an answer that is not one of the four values is `both`.
# An epic subtask is compared with its integration tip, every other branch with the merge-base (gate_subtask_scope).
gate_subtask_scope
UI_SCOPE=both
if [ "$BASE_REF" != HEAD~1 ] && UI_SCOPE_OUT="$(scripts/classify-changes.sh --ui-scope --base "$UI_SCOPE_BASE" 2>&1)"; then
    case "${UI_SCOPE_OUT%%$'\n'*}" in
        'ui-scope: android') UI_SCOPE=android ;;
        'ui-scope: ios') UI_SCOPE=ios ;;
        'ui-scope: none') UI_SCOPE=none ;;
    esac
fi
RUN_ANDROID_UI=false
RUN_IOS_UI=false
if [ "$DECISION" = full ]; then
    case "$UI_SCOPE" in
        android) RUN_ANDROID_UI=true ;;
        ios) RUN_IOS_UI=true ;;
        both) RUN_ANDROID_UI=true; RUN_IOS_UI=true ;;
    esac
fi

# One flag for both the secrets config check and the iOS steps below, so the iOS steps never run
# without that check having run first. The iOS UI tests need the same builds, so they set it too.
GATE_NARROWED_KIND="test-only class"
gate_ios_steps_then_ui_risk

# The iOS UI selection of an epic subtask (gate_ui_select): only when the iOS UI suite runs; the full suite otherwise.
IOS_UI_CLASSES=""
UI_SELECT_OUT=""
UI_SELECT_NOTE=""
gate_ui_select


echo "Changed files since $BASE_REF:"
echo "$CHANGED_FILES" | sed 's/^/  /'
echo "iOS/shared checks required: $TOUCHES_IOS_OR_SHARED"
echo "UI tests required: $UI_SCOPE (Android: $RUN_ANDROID_UI, iOS: $RUN_IOS_UI), compared with ${UI_SCOPE_BASE:0:12}"
[ "$GATE_MODE" = static ] && echo "Mode: --static (repo checks, self-tests and static checks only; not a gate pass)"
echo

# Report only: how the classifier sees this branch's diff. Never stops the gate.
echo "==> protected-path classification of this branch (report only, never fails the gate)"
scripts/check-protected-paths.sh --base "$BASE_REF" 2>&1 | sed 's/^/    /' || true

# Report only: the performance measurements this branch calls for (docs/performance/README.md, "When to measure"). The
# gate never measures and never fails on it.
echo "==> performance measurements this branch calls for (report only, never fails the gate)"
scripts/perf/measure-scope.sh --base "$BASE_REF" 2>&1 | sed 's/^/    /' || true

# Report only: the change classification above and the files behind it. Never stops the gate.
echo "==> change classification of this branch (report only, never fails the gate): $DECISION"
echo "$CLASSIFICATION" | tail -n +2 | sed 's/^/    /'
if [ "$DECISION" = light ]; then
    echo "    no changed file can affect the Android or iOS build or tests: Android/KMP and iOS steps skipped"
fi
if [ -n "$GATE_SUBTASK_NOTE" ]; then
    echo "==> test-only classification (report only): ${TEST_SCOPE_OUT%%$'\n'*}, base $TEST_SCOPE_BASE"
    echo "    $GATE_SUBTASK_NOTE"
    echo "$TEST_SCOPE_OUT" | tail -n +2 | sed 's/^/    /'
fi
if [ "$DECISION" = test-only ]; then
    echo "    decision test-only: tests ${TEST_GRADLE_TASKS:-(no Gradle task)}; iOS packages ${TEST_IOS_PACKAGES:-(none)};"
    echo "    skipped: the full unit tests, the coverage report, assembleDebug, the production framework, the iOS build, both UI suites"
    if [ "$GATE_NARROWED" = true ]; then
        # No script path in this block: scripts/check-heavy-scripts.sh reads the gate's DECISION blocks.
        echo "    narrowed subtask pass: recorded for the epic merge step, no push marker"
    fi
fi
if [ -n "$UI_RISK_NOTE" ]; then
    echo "==> UI suites of this epic subtask (docs/epics plan, ui_risk)"
    echo "    $UI_RISK_NOTE"
fi
# Report only: the iOS UI selection and the paths behind it (gate_ui_select), whenever the iOS UI suite runs.
if [ -n "$UI_SELECT_NOTE" ]; then
    if [ -n "$IOS_UI_CLASSES" ]; then
        echo "==> iOS UI selection (report only): select, base $TEST_SCOPE_BASE"
    else
        echo "==> iOS UI selection (report only): the full suite"
    fi
    echo "    $UI_SELECT_NOTE"
    if [ -n "$UI_SELECT_OUT" ]; then
        echo "$UI_SELECT_OUT" | tail -n +2 | sed 's/^/    /'
    fi
fi

gate_run_sequence
