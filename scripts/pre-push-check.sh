#!/usr/bin/env bash
# Local quality gate — must pass before an agent (or a human) pushes a branch.
# Mirrors ci.yml's jobs so CI is a confirmation, not a discovery step.
#
#   scripts/pre-push-check.sh               the gate: every step its scope needs, last line `GATE_EXIT <n> HEAD <sha>`.
#                                           It starts only after the local review: it refuses (exit 1, before any step)
#                                           unless the verdict recorded for HEAD is APPROVE or ESCALATE_TO_HUMAN
#                                           (gate_review_precondition; the order and why: agent-loop, section 5)
#   scripts/pre-push-check.sh --static      only the repo checks, the self-tests and the static checks (groups a and b
#                                           below), same commands, same lock; last line `STATIC_EXIT <n> HEAD <sha>`.
#                                           NOT a gate pass: no push hook, gate-result.sh or merge-subtask.sh accepts
#                                           it. A pass on a clean tree is noted in `.static-passed` in the git dir, so
#                                           that the full gate of the same commit and scope does not repeat it ("Static
#                                           pass" below). The implementer may run it in its worktree.
#   scripts/pre-push-check.sh --self-test   the self-test of the log prune, the order of this project's steps, the static pass,
#                                           the stop at the first failure, --static, when group (w) runs, the review
#                                           precondition, the epic-subtask detection, the UI risk, the narrowed pass, the
#                                           step file's own cases (gate_project_self_test), and the engine with the step
#                                           file of another project, whole and broken, also started from a method folder
#                                           outside it, outside any git work tree and in a second checkout of it (no real
#                                           step runs; exit 0 = all ok)
#
# Exit codes: 0 = all required checks passed. Non-zero = do not push (2: usage).
#
# Two files. This one is the engine: the arguments, the review precondition, the lock, the base and the changed files, the
# decision and its narrowing, the order of the groups, the stop at the first failure, the static pass, the notes and the
# records. Which steps a group has, and what else this project decides, is in config/workflow/gate-steps.sh ("The step
# file"); the platforms and the folder of the logs are in config/workflow/project.json, read through
# scripts/lib/project-config.sh. So this file names no tool, path or platform of the project (its self-test looks).
#
# Stop at the first failure. When a step fails, no later step runs: the gate prints the step's failure block, then
# `Gate stopped after "<step>". Fix it and run the gate again. Do not push.` and exits 1. That holds for the quiet
# self-test steps too. Why: a failed run cost about 20 minutes whatever failed, and in the session-ended epic five of
# twelve red runs were found by a check of a few seconds only after the builds and the UI tests had run.
#
# Order of the groups: by cost, cheapest first, a step never before one it depends on:
#   (a) gate_repo_checks: the repo checks and the script self-tests (no build)
#   (b) gate_static_checks: the static checks of every platform
#   A stop in (a) or (b), and any --static run, is not a fix attempt of the retry budget (pr-workflow, retry-budget.md).
#       -- end of --static; then gate_pre_long_checks, what would make the long steps fail for a reason of the machine --
#   (w) gate_diff_checks: checks that only a change of certain files calls for (gate_diff_has), whatever the decision is: in
#       a light gate too, and also when (a) and (b) were left out for a noted --static pass. Otherwise a `skip` line says
#       why. A diff that cannot be read runs them. Never in --static.
#   (c) gate_unit_tests
#   (d) gate_builds
#   (e) gate_ui_tests
#
# The step file, config/workflow/gate-steps.sh, has one function for each group above, with the steps as calls of run_step,
# pre_long_check and gate_run_self_tests, the name in double quotes, and these functions, all required:
#   gate_project_start                 before anything is decided: what the steps need (limits); non-zero ends the gate
#   gate_project_scope                 the project's own scope, from CHANGED_PATHS and GATE_CHANGES_PROBLEM (gate_read_changes)
#   gate_project_subtask_scope <base>  the same for an epic subtask, from its own diff since <base>
#   gate_project_conditions            the project's conditions, once DECISION and the due UI suites (gate_ui_due) are known
#   gate_static_conditions             prints what else decides which checks of (a) and (b) run, as one word
#   gate_read_test_scope <answer>      0 and the project's test-only variables for a usable answer of the classifier, else 1
#   gate_static_taken_over             what has to happen although a noted --static pass replaces (a) and (b)
#   gate_scope_report, gate_branch_reports, gate_test_only_report    lines of the report before the first step
#   gate_ui_tests                      also runs what gate_ui_basic_tests <platform> prints, when it prints something, and fails
#                                      when one of those tests did not run
#   gate_read_ui_select <answer>       0 and GATE_UI_CLASSES for a usable selection, else 1; only with GATE_UI_SELECT_PLATFORM
# and this data, all optional: GATE_EMPTY_GROUPS (the groups without a step, by their function's name), GATE_UI_SELECT_PLATFORM,
# GATE_LIGHT_TEXT, GATE_FAILURE_LINES, GATE_FAILURE_BLOCK_START and GATE_FAILURE_BLOCK_END (gate_failure_excerpt).
# Fail closed (gate_load_project), before any step and before the lock: a step file that is missing, a link, unreadable or
# not valid Bash, that fails, ends the shell or prints something when it is sourced, that lacks a function, that replaces
# a function of this file, or that has a group without a step which GATE_EMPTY_GROUPS does not name (or names one that has a step, or that is no group). A group is searched for its steps as text, with the
# functions it calls: a group whose steps are only skipped by a decision is not empty. During the run a group that returns
# non-zero without a failed step stops the gate, and so does a run that ends with 0 before its end (gate_exit).
#
# Settings (owner decision D6 of docs/epics/neutral-workflow.md): settings that cannot be read (config/workflow/project.json
# missing, empty, malformed or lacking a key) and a reader (scripts/lib/project-config.sh) that cannot be read or does not
# source to its end are no refusal at load. The step of the project that checks them reports them: the run goes on up to it
# and stops there red. The reader is sourced only in a subshell (gate_settings_probe), so a reader that ends its shell does
# not end the gate. Until then the engine takes fail-safe values: the logs go to WF_GATE_LOG_DIR or to gate-logs in this
# checkout's git dir (gate_log_root), and every platform counts (GATE_ALL_PLATFORMS: every UI suite and every platform's
# step is due). In every path, also when no step caught them, gate_settings_usable then ends the run red with their reason:
# after (a) and (b), or the noted --static pass that replaces them, before any later step and before any note or record.
#
# Static pass (owner decision of 2026-12-12, W3 of docs/epics/workflow-speed-and-rules.md): the full gate leaves (a) and
# (b) out when `.static-passed` of this checkout says that --static passed for exactly this commit, base, decision and
# scope, and the tree is clean (gate_static_reusable). It prints the skip with the time and the logs of that run. A note
# that is missing, malformed or for anything else runs them. gate_static_taken_over then does what still has to happen.
# The note is not taken on its own word: the log folder it names must hold that run's own last line, `STATIC_EXIT 0 HEAD <commit>`,
# as the last line of `static-exit.log`, which the run writes when it ends (gate_static_exit).
# Running note (owner decision of 2026-12-12, W4 of docs/epics/workflow-speed-and-rules.md): a full gate that is not
# narrowed writes `<head> <pid>` to `.gate-running` in the git dir once (a) and (b) have passed or were skipped for a
# noted --static pass, and (w) has passed or was skipped, and removes it when it ends. While that process lives, the push hook lets an epic's integration
# branch be pushed and its PR be opened as a draft, so CI runs next to the long steps. It is not a pass.
# The light/test-only/full decision, the scopes, the limits and the pins decide which steps run, not their
# order.
#
# test-only (scripts/classify-changes.sh --test-scope: every changed file is a test source, owner decision D6 of
# docs/epics/gate-speed-and-live-activity-flake.md): the named tests and the checks that the step file keeps on for them.
# What it leaves out gets a `skip` line that says why (a skipped step is not a pass).
# An epic subtask (gate_epic_subtask_tip: the branch is `<type>/<slug>-<subtask>`, exactly one local
# `feature/epic/<slug>` matches it and its tip is an ancestor of HEAD) is classified for test-only, for the UI scope and
# for the project's own scope from that tip, not from the merge-base with origin/main, and so is (w), in a light gate too;
# every base-compared check keeps the merge-base. Such a narrowed
# pass is recorded in `.gate-passed-heads` (scripts/epic/merge-subtask.sh) but writes no push marker, and removes a
# marker an earlier run left: no push can rest on it.
# UI risk (owner decision of 2026-12-12, W1 of docs/epics/workflow-speed-and-rules.md): an epic subtask found the same
# way runs no UI suite when its plan says `ui_risk: none` for it and for every subtask of its `gate_with`; the epic's
# final gate runs both. Any other answer (a reason, no line, no plan, no matching block, something unreadable) runs the
# suites its UI scope names (gate_ui_risk). A pass without them is a narrowed pass as above: recorded, no push marker.
# UI selection (owner decision D7 of docs/epics/gate-speed-and-live-activity-flake.md for an epic subtask, owner decision of
# 2026-12-23 for an ordinary branch): when the UI suite of the platform GATE_UI_SELECT_PLATFORM runs anyway,
# scripts/classify-changes.sh --ui-select maps the changed paths (of a subtask since that tip, of an ordinary branch since
# the merge-base with origin/main) to UI-test classes, and that platform's UI step runs only those; it fails when one of
# them did not run (the step file's part). The gate prints the selection, the classes it left out and the paths behind it.
# Any other path, a mixed diff, an error, an answer gate_read_ui_select does not accept or a selection that is switched off
# (scripts/ui-selection-misses.sh) is the full suite; an epic's integration branch gets no selection, and no other platform's
# suite is ever narrowed. A subtask's pass with a selection is a narrowed pass as above: recorded, no push marker. An ordinary
# branch's pass is a full one and writes the push marker.
# Basic UI tests (owner decision of 2026-12-23): on an ordinary branch whose UI scope is every platform,
# scripts/classify-changes.sh --ui-basic says whether the diff has only the gate's own scripts, tooling and settings. Then
# each platform's UI step runs the few tests that answer names, and the step fails unless each of them ran and passed (the
# step file's part). The pass is a full one: it writes the push marker. An epic subtask, an epic's integration branch, any
# other diff, an error, or an answer without a test for every platform keeps the full suites (gate_ui_basic).
# CI's order is its own (ci.yml); this order is local only. The self-test pins the order: a change of it changes
# the step file's expected list (gate_expected_steps) in the same diff.
set -uo pipefail

# The project and the method (owner decision D12 of docs/epics/neutral-workflow.md): the project is the git work tree of the
# current directory (REPO_ROOT: its step file, its settings, its records), and the method's scripts are the ones in this
# file's own folder (GATE_SCRIPTS_DIR: the lock, the classifier, the settings reader and the other sibling scripts). So a
# method folder outside the project gates the project it is started in; in a clone that holds both they are the same. The
# records stay in the git dir of the project's checkout, so a record of another checkout is never read. Fail closed: outside
# a git work tree the gate stops before any step, takes no lock and writes nothing.
GATE_SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)" || GATE_SCRIPTS_DIR=""
if [ -z "$GATE_SCRIPTS_DIR" ] || ! REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || [ -z "$REPO_ROOT" ] \
    || ! cd "$REPO_ROOT" 2>/dev/null; then
    echo "!!  $PWD is in no git work tree: the gate checks the project of the current directory; start it in that project."
    echo "Gate stopped before any step. Do not push."
    case "$#:${1:-}" in
        1:--static) echo "STATIC_EXIT 1 HEAD unknown" ;;
        1:--self-test) ;;
        *) echo "GATE_EXIT 1 HEAD unknown" ;;
    esac
    exit 1
fi

# The step file and what it must have (header, "The step file"). The order of the groups is the order they run in
# (gate_run_sequence); the project's checks that read the gate as text take it from here.
readonly GATE_STEPS_FILE="config/workflow/gate-steps.sh"
readonly GATE_GROUPS="gate_repo_checks gate_static_checks gate_pre_long_checks gate_diff_checks gate_unit_tests gate_builds gate_ui_tests"
readonly GATE_PROJECT_FUNCTIONS="gate_project_start gate_project_scope gate_project_subtask_scope gate_project_conditions gate_static_conditions gate_read_test_scope gate_static_taken_over gate_scope_report gate_branch_reports gate_test_only_report"
# What the step file's self-test part has (only gate_self_test calls them), and the selection's reader.
readonly GATE_OTHER_PROJECT_FUNCTIONS="gate_read_ui_select gate_expected_steps gate_self_test_conditions gate_project_self_test"
GATE_UI_PLATFORMS=""   # the ids of the platforms whose UI suite is due, separated by spaces (gate_ui_due)
# The settings and their reader (header, "Settings"), the engine's check of them, and the one word that stands for every
# platform when the settings cannot be read (gate_ui_due takes any id for it).
readonly GATE_SETTINGS_FILE="config/workflow/project.json"
readonly GATE_SETTINGS_READER="scripts/lib/project-config.sh"
readonly GATE_SETTINGS_CHECK="settings check"
readonly GATE_ALL_PLATFORMS="(every-platform)"
GATE_SETTINGS_PROBLEM=""

# prune_gate_logs <root>: removes the run directories of the gate's logs that are older than 3 days, and only those:
# a directory directly under <root> whose whole name is YYYYMMDD-HHMMSS-<pid>, the name the gate gives its own run
# (GATE_LOG_DIR below). Any other directory under <root> stays, whatever its age, because <root> may be set with
# WF_GATE_LOG_DIR to a directory that holds other things.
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
GATE_STEP_LOG=""   # the log of the step that runs now (run_step); a UI step keeps its device's log next to it

# gate_failure_excerpt <log>: what a failed step shows. The block of the log from a line that matches
# GATE_FAILURE_BLOCK_START up to one that matches GATE_FAILURE_BLOCK_END (at most 20 lines; no start, no block), then the
# first 40 lines that match GATE_FAILURE_LINES: the step file names the three patterns for the project's tools.
# A log with neither shows its last 40 lines, so a failure is never printed empty.
gate_failure_excerpt() {
    local log="$1" went="" errors
    if [ -n "$GATE_FAILURE_BLOCK_START" ]; then
        went="$(GATE_FROM="$GATE_FAILURE_BLOCK_START" GATE_TO="$GATE_FAILURE_BLOCK_END" \
            awk '$0 ~ ENVIRON["GATE_FROM"] {f=1} ENVIRON["GATE_TO"] != "" && $0 ~ ENVIRON["GATE_TO"] {f=0} f' "$log" | head -n 20)"
    fi
    errors="$(grep -E -- "$GATE_FAILURE_LINES" "$log" | head -n 40)"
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
# call for (gate_diff_has). It is not a pass, and it starts nothing (no gate_exec), so the self-test's step lists do
# not hold it.
gate_skip() {
    printf '  skip  %-40s        %s\n' "$1" "$2"
}

# gate_self_test_list <group>...: the self-tests of the groups, one `<name>\t<script>` line each
# (scripts/checks/self-tests.sh). Its own function so the self-test of this script can give a fixed list.
gate_self_test_list() {
    "$GATE_SCRIPTS_DIR/checks/self-tests.sh" --list "$@"
}

# gate_run_self_tests <summary label> <group>...: one quiet gate step per self-test of the groups, each with its own
# log (numbered like run_step's), up to WF_GATE_SELF_TEST_JOBS at once (default 8; 1 runs them one after another).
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
# WF_GATE_SELF_TEST_RUNS=<file> (the self-test sets it): each worker appends one line per self-test it starts (index,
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
    jobs="${WF_GATE_SELF_TEST_JOBS:-8}"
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
                [ -z "${WF_GATE_SELF_TEST_RUNS:-}" ] \
                    || echo "run $i (${names[$i]}) worker $w pid ${BASHPID:-$$} at ${SECONDS}s" >>"$WF_GATE_SELF_TEST_RUNS"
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

# gate_weaker_lines <log>...: the WEAKER lines of scripts/check-workflow-config.sh in the gate's own output. A log that is not
# there has none (the step itself passed or failed on its own).
gate_weaker_lines() {
    grep -h '^WEAKER ' "$@" 2>/dev/null | sed 's/^/        /'
    return 0
}

# pre_long_check <name> <command...>: a check of the machine, not of the branch, that stops the gate before the long
# steps when they could not run anyway. Its output is printed either way, so a pass that checked nothing (a tool that is
# not installed) says so.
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

# gate_diff_has <what such a file does> <pattern>...: for the checks of group (w). 0 when the branch's own diff has a file that
# matches a pattern (of a `case`: `*` also matches `/`), and when the diff cannot be read (fail safe); 1 when it has none.
# GATE_DIFF_WHY says why; its last words are the first argument ("... can disconnect a check"). An epic subtask's own diff starts
# at its integration tip (gate_epic_subtask_tip, asked here because a light decision has not asked it), any other branch's at the
# merge-base with origin/main. A renamed file counts with both its paths.
gate_diff_has() {
    local purpose="$1" base="$BASE_REF" from="the merge-base with origin/main" out list path pattern found=""
    shift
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
    GATE_DIFF_WHY="no changed file since $from $purpose"
    return 1
}

# gate_ui_due <platform id>: does the UI suite of this platform run? Decided before the first step: the UI scope, the
# decision and, on an epic subtask, the plan's ui_risk. GATE_ALL_PLATFORMS in the list (settings that cannot be read) is any id.
gate_ui_due() {
    case " $GATE_UI_PLATFORMS " in *" $1 "* | *" $GATE_ALL_PLATFORMS "*) return 0 ;; esac
    return 1
}

# gate_group <function>: one group of the step file. A failed step has stopped the gate already; a function that returns
# non-zero without one (a command outside the steps that failed) stops it too.
gate_group() {
    local rc
    "$1"
    rc=$?
    [ "$rc" -eq 0 ] && return 0
    echo "!!  $GATE_STEPS_FILE: $1 returned $rc although no step failed"
    gate_stop "$1"
}

# gate_refuse <reason>: the two lines of a run that stops before its first step. Returns 1.
gate_refuse() {
    echo "!!  $1"
    echo "Gate stopped before any step. Do not push."
    return 1
}

# gate_decide <function> [<argument>]: a function of the step file that decides or reports something before the first step.
gate_decide() {
    "$@" && return 0
    gate_refuse "$GATE_STEPS_FILE: $1 failed"
    exit 1
}

# gate_forget_steps: a function that the step file has to bring never comes from anywhere else (the environment can hold
# functions).
gate_forget_steps() {
    local name
    for name in $GATE_GROUPS $GATE_PROJECT_FUNCTIONS $GATE_OTHER_PROJECT_FUNCTIONS; do unset -f "$name"; done
}

# gate_source_steps: sources the step file. What it may leave out gets its default here.
gate_source_steps() {
    gate_forget_steps
    GATE_EMPTY_GROUPS=""
    GATE_UI_SELECT_PLATFORM=""
    GATE_LIGHT_TEXT="no changed file can affect a build or its tests: the build and test steps are skipped"
    GATE_FAILURE_BLOCK_START=""
    GATE_FAILURE_BLOCK_END=""
    GATE_FAILURE_LINES='[Ee]rror:|FAILED|Exception|^!! '
    # shellcheck disable=SC1090 # the project's own file
    . "$REPO_ROOT/$GATE_STEPS_FILE" </dev/null
}

# gate_function_names: the functions there are, one per line.
gate_function_names() {
    declare -F | sed 's/^declare -[a-zA-Z]* //'
}

# gate_has_step <function> <functions to look into>: is there a call of a step in the function, or in a function of the list
# that it calls, at any depth? By their text (a comment is no part of it), so a step in a branch that is not taken counts.
gate_has_step() {
    local todo="$1" seen=" " name text other
    while [ -n "$todo" ]; do
        name="${todo%% *}"
        case "$todo" in *' '*) todo="${todo#* }" ;; *) todo="" ;; esac
        case "$seen" in *" $name "*) continue ;; esac
        seen="$seen$name "
        text="$(declare -f "$name")"
        if grep -qE '(^|[[:space:];&|({!])(run_step|pre_long_check|gate_run_self_tests) +"' <<< "$text"; then return 0; fi
        for other in $2; do
            if grep -qwF -- "$other" <<< "$text"; then todo="$todo${todo:+ }$other"; fi
        done
    done
    return 1
}

# gate_check_steps: what is wrong with the step file, as one line, or nothing. Run in a subshell of its own: it sources
# the file, so a file that replaces a function of the gate does it only there.
gate_check_steps() {
    local engine name before own="" group
    gate_forget_steps
    engine="$(gate_function_names)"
    # shellcheck disable=SC2086 # one word per function
    before="$(declare -f $engine)"
    gate_source_steps >/dev/null 2>&1 || { echo "fails when it is sourced"; return; }
    # shellcheck disable=SC2086
    if [ "$(declare -f $engine)" != "$before" ]; then
        for name in $engine; do
            # The text of one function: the part of `before` that a lone `declare -f` of it would print.
            case "$before"$'\n' in *"$(declare -f "$name")"$'\n'*) [ "$(type -t "$name")" = function ] && continue ;; esac
            echo "replaces the function $name of the gate"
            return
        done
        echo "replaces a function of the gate"
        return
    fi
    for name in $GATE_GROUPS $GATE_PROJECT_FUNCTIONS; do
        [ "$(type -t "$name")" = function ] || { echo "has no function $name"; return; }
    done
    if [ -n "$GATE_UI_SELECT_PLATFORM" ]; then
        # With settings that cannot be read the platforms are not known: gate_settings_usable ends that run anyway.
        case " $GATE_PLATFORMS " in
            *" $GATE_UI_SELECT_PLATFORM "* | " $GATE_ALL_PLATFORMS ") ;;
            *) echo "GATE_UI_SELECT_PLATFORM names $GATE_UI_SELECT_PLATFORM, which is no platform of the settings"; return ;;
        esac
        [ "$(type -t gate_read_ui_select)" = function ] || { echo "has no function gate_read_ui_select"; return; }
    fi
    for name in $(gate_function_names); do
        case $'\n'"$engine"$'\n' in *$'\n'"$name"$'\n'*) ;; *) own="$own $name" ;; esac
    done
    for group in $GATE_EMPTY_GROUPS; do
        case " $GATE_GROUPS " in *" $group "*) ;; *) echo "GATE_EMPTY_GROUPS names $group, which is no group"; return ;; esac
    done
    for group in $GATE_GROUPS; do
        case " $GATE_EMPTY_GROUPS " in
            *" $group "*) if gate_has_step "$group" "$own"; then echo "GATE_EMPTY_GROUPS names $group, which has a step"; return; fi ;;
            *) if ! gate_has_step "$group" "$own"; then echo "$group has no step, and GATE_EMPTY_GROUPS does not name it"; return; fi ;;
        esac
    done
}

# gate_platform_label <platform id>: its name for people, from the settings.
gate_platform_label() {
    local id label rest
    if [ "$1" = "$GATE_ALL_PLATFORMS" ]; then echo "every platform, the settings cannot be read"; return 0; fi
    while IFS=$'\t' read -r id label rest; do
        if [ "$id" = "$1" ]; then printf '%s\n' "$label"; return 0; fi
    done <<< "$GATE_PLATFORM_ROWS"
    return 1
}

# gate_settings_reader: the path of the settings reader, a script of the method: in this file's own folder (GATE_SCRIPTS_DIR),
# under the name GATE_SETTINGS_READER has below scripts/. The settings it reads are the project's (REPO_ROOT).
gate_settings_reader() {
    echo "$GATE_SCRIPTS_DIR/${GATE_SETTINGS_READER#scripts/}"
}

# gate_settings_probe: in a subshell of its own (the caller's $( )), sources the settings reader with its output thrown
# away and reads what the engine needs. Prints `ok`, the state folder and the platform rows; `bad` and the reader's reason;
# `fails` when sourcing it returns non-zero; nothing when the reader ends the subshell while it is sourced (an `exit`).
gate_settings_probe() {
    # shellcheck disable=SC1090 # the settings reader
    . "$(gate_settings_reader)" </dev/null >/dev/null 2>&1 || { echo fails; return 0; }
    local state rows
    if project_config_load "$REPO_ROOT" </dev/null >/dev/null 2>&1 && state="$(project_config_get state_dir 2>/dev/null)" \
        && rows="$(project_config_platforms 2>/dev/null)"; then
        printf 'ok\n%s\n%s\n' "$state" "$rows"
    else
        printf 'bad\n%s\n' "${PROJECT_CONFIG_REASON:-$GATE_SETTINGS_FILE: cannot be read}"
    fi
}

# gate_load_settings: GATE_STATE_DIR, GATE_PLATFORM_ROWS and GATE_PLATFORMS from the settings (header, "Settings"). The reader
# is never sourced in the gate's own shell: only gate_settings_probe's subshell sources it, so a reader that ends its shell
# ends only that one. Settings that cannot be used set GATE_SETTINGS_PROBLEM, with the reason, and the fail-safe values:
# no state folder (gate_log_root) and every platform (GATE_ALL_PLATFORMS, gate_ui_due).
gate_load_settings() {
    local out id rest
    GATE_SETTINGS_PROBLEM=""
    GATE_STATE_DIR=""
    GATE_PLATFORM_ROWS=""
    GATE_PLATFORMS=""
    if [ ! -f "$(gate_settings_reader)" ] || [ ! -r "$(gate_settings_reader)" ]; then
        GATE_SETTINGS_PROBLEM="$GATE_SETTINGS_READER: cannot be read"
    else
        out="$(gate_settings_probe)"
        case "$out" in
            ok$'\n'*)
                out="${out#ok$'\n'}"
                GATE_STATE_DIR="${out%%$'\n'*}"
                case "$out" in *$'\n'*) GATE_PLATFORM_ROWS="${out#*$'\n'}" ;; esac
                [ -n "$GATE_STATE_DIR" ] || GATE_SETTINGS_PROBLEM="$GATE_SETTINGS_FILE: no state_dir"
                ;;
            bad$'\n'*) out="${out#bad$'\n'}"; GATE_SETTINGS_PROBLEM="${out%%$'\n'*}" ;;
            fails) GATE_SETTINGS_PROBLEM="$GATE_SETTINGS_READER: fails when it is sourced" ;;
            *) GATE_SETTINGS_PROBLEM="$GATE_SETTINGS_READER: is not sourced to its end (it ends the shell that sources it)" ;;
        esac
    fi
    if [ -n "$GATE_SETTINGS_PROBLEM" ]; then
        GATE_STATE_DIR=""
        GATE_PLATFORM_ROWS=""
        GATE_PLATFORMS="$GATE_ALL_PLATFORMS"
        return 0
    fi
    while IFS=$'\t' read -r id rest; do
        [ -z "$id" ] || GATE_PLATFORMS="$GATE_PLATFORMS${GATE_PLATFORMS:+ }$id"
    done <<< "$GATE_PLATFORM_ROWS"
}

# gate_log_root: the folder of the logs. WF_GATE_LOG_DIR when it is set, else the state folder of the settings; when they
# cannot be read, a folder that does not depend on them: gate-logs in this checkout's own git dir (never part of the tree).
gate_log_root() {
    local dir
    if [ -n "${WF_GATE_LOG_DIR:-}" ]; then echo "$WF_GATE_LOG_DIR"
    elif [ -z "$GATE_SETTINGS_PROBLEM" ]; then echo "$GATE_STATE_DIR/gate-logs"
    elif dir="$(git -C "$REPO_ROOT" rev-parse --path-format=absolute --git-path gate-logs 2>/dev/null)" && [ -n "$dir" ]; then echo "$dir"
    else echo "${TMPDIR:-/tmp}/gate-logs-$(id -u)"
    fi
}

# gate_settings_usable: the engine's own check of the settings (header, "Settings"). Settings that could not be read when the
# gate started end it here, red, with their reason: after (a) and (b) or their noted pass, before every later step and
# before any note or record, whatever the decision, the narrowing or the mode, also when no step of the project caught them.
gate_settings_usable() {
    [ -n "${GATE_SETTINGS_PROBLEM:-}" ] || return 0
    GATE_CURRENT_STEP="$GATE_SETTINGS_CHECK"
    printf '  FAIL  %-40s        the settings could not be read when the gate started\n' "$GATE_SETTINGS_CHECK"
    echo "      !!  $GATE_SETTINGS_PROBLEM"
    gate_stop "$GATE_SETTINGS_CHECK"
}

# gate_load_project: reads the settings (gate_load_settings: unusable ones are no refusal, the run ends at their step or at
# gate_settings_usable) and the step file, fail closed (header, "The step file"). Returns 1 after the two lines of
# gate_refuse.
gate_load_project() {
    local file="$REPO_ROOT/$GATE_STEPS_FILE" why="" out
    gate_load_settings

    if [ -L "$file" ]; then why="is a link, not a file"
    elif [ ! -e "$file" ]; then why="is missing"
    elif [ ! -f "$file" ]; then why="is not a regular file"
    elif [ ! -r "$file" ]; then why="cannot be read"
    elif ! out="$("$BASH" -n "$file" 2>&1)"; then out="${out%%$'\n'*}"; why="is not valid Bash: ${out#"$file: "}"
    else
        # The last word is only there when the file was sourced to its end, so an `exit` in it is a failure too.
        out="$(gate_source_steps 2>&1 && echo "sourced to its end")"
        case "$out" in
            "sourced to its end") why="$(gate_check_steps)" ;;
            *"sourced to its end") why="prints something when it is sourced: ${out%%$'\n'*}" ;;
            *) why="fails when it is sourced${out:+: ${out%%$'\n'*}}" ;;
        esac
    fi
    if [ -n "$why" ]; then gate_refuse "$GATE_STEPS_FILE: $why"; return 1; fi
    gate_source_steps || { gate_refuse "$GATE_STEPS_FILE: fails when it is sourced"; return 1; }
    GATE_UI_SELECT_LABEL=""
    [ -z "$GATE_UI_SELECT_PLATFORM" ] || GATE_UI_SELECT_LABEL="$(gate_platform_label "$GATE_UI_SELECT_PLATFORM")" \
        || GATE_UI_SELECT_LABEL="$GATE_UI_SELECT_PLATFORM"
}

# The review verdict (report only): the pr-reviewer subagent's verdict, recorded by the session as one line
# `<full sha> <VERDICT>` (pr-review skill), in the git dir like the pass marker. It never stops the gate, never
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
# `scripts/pre-push-check.sh --static`, the local review, then the full gate; the reason is in agent-loop, section 5.
# gate_review_allowed <sha>: does the local review of exactly <sha> allow a push (scripts/local-review-gate.sh check)?
# Its own function so the self-test can give fixed answers.
gate_review_allowed() {
    "$GATE_SCRIPTS_DIR/local-review-gate.sh" check "$1" >/dev/null 2>&1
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
    echo "    Order: scripts/pre-push-check.sh --static, then the local review (agent-loop, section 4; its verdict is"
    echo "    recorded by scripts/local-review-record-verdict.sh), then this gate. Why: agent-loop, section 5."
    echo "Gate stopped before any step. Do not push."
    return 1
}

# Report only: the local UI flakes that were detected (a UI step that failed and then passed with no related change)
# and are not yet in CI_FLAKES.md, and the review verdict. Never stops the gate.
gate_end_reports() {
    echo "==> local UI flakes not yet logged (report only, never fails the gate)"
    "$GATE_SCRIPTS_DIR/ui-flake.sh" --pending 2>&1 | sed 's/^/    /' || true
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

# gate_static_scope: what decides which checks (a) and (b) run and against what, as one word: the base, the decision and
# the project's own conditions (gate_static_conditions).
gate_static_scope() {
    echo "$(git -C "$REPO_ROOT" rev-parse --verify --quiet "$BASE_REF^{commit}" 2>/dev/null || echo no-base):$DECISION:$(gate_static_conditions)"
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
    GATE_FINISHED=true
    exit 0
}

# The end of a full gate run: every step that ran passed (a failed one stopped the gate).
gate_finish_full() {
    local marker passed
    echo
    echo "Logs of every step: $GATE_LOG_DIR"
    # --git-path resolves to this checkout's own git dir: .git/ in the main checkout,
    # .git/worktrees/<name>/ in a linked worktree (where .git is a file, not a directory).
    # block-git-push.sh resolves the marker the same way. The marker holds the commit this run checked (GATE_HEAD), one
    # line, and block-git-push.sh allows a push only of that commit. It is written only when HEAD is still GATE_HEAD: a run
    # during which HEAD moved writes nothing and removes a marker an earlier run left (fail closed: one that cannot be
    # removed fails the run as well).
    marker="$(git -C "$REPO_ROOT" rev-parse --path-format=absolute --git-path .pre-push-check-passed)" \
        || { echo "!!  could not locate the pass marker; the push hook will block. Re-run once fixed."; exit 1; }
    if [ "$(git -C "$REPO_ROOT" rev-parse HEAD 2>/dev/null)" != "$GATE_HEAD" ]; then
        rm -f "$marker" || echo "!!  could not remove the pass marker of an earlier run."
        echo "!!  HEAD moved during the run: the pass is for $GATE_HEAD, which is no longer HEAD; run the gate again."
        exit 1
    fi
    if [ "$GATE_NARROWED" = true ]; then
        # A narrowed pass of an epic subtask (test-only, or a UI selection, classified from the integration tip):
        # recorded below for scripts/epic/merge-subtask.sh, but no push marker, and a marker an earlier run left is
        # removed, so no push rests on this run. Fail closed: a marker that cannot be removed fails the run.
        echo "All required checks of the ${GATE_NARROWED_KIND:-test-only class} passed for epic subtask $GATE_SUBTASK_LABEL."
        echo "Narrowed subtask pass: recorded for scripts/epic/merge-subtask.sh; no push marker written. A push needs a full gate."
        rm -f "$marker" \
            || { echo "!!  could not remove the push marker of an earlier run; this narrowed pass records nothing."; exit 1; }
    else
        echo "All required checks passed. Safe to commit/push."
        printf '%s\n' "$GATE_HEAD" > "$marker" \
            || { echo "!!  could not write the pass marker; the push hook will block. Re-run once fixed."; exit 1; }
    fi
    passed="$(git -C "$REPO_ROOT" rev-parse --path-format=absolute --git-path .gate-passed-heads)" \
        && echo "$GATE_HEAD" >> "$passed" \
        || { echo "!!  could not record the gated commit; the epic merge step will refuse it."; exit 1; }
    GATE_FINISHED=true
    exit 0
}

# The whole run, in the order of the header. --static ends after (b); a full run after a noted --static starts after (b).
gate_run_sequence() {
    if [ "$GATE_MODE" = static ]; then
        gate_static_begin
        gate_group gate_repo_checks
        gate_group gate_static_checks
        gate_settings_usable
        gate_finish_static
    fi
    if gate_static_reusable; then
        echo "==> repo checks, self-tests and static checks"
        echo "    skipped: --static passed for this commit and scope at $GATE_STATIC_FROM"
        gate_group gate_static_taken_over
    else
        gate_group gate_repo_checks
        gate_group gate_static_checks
    fi
    gate_settings_usable
    gate_group gate_pre_long_checks
    gate_group gate_diff_checks
    gate_running_begin
    gate_group gate_unit_tests
    gate_group gate_builds
    gate_group gate_ui_tests
    gate_end_reports
    gate_finish_full
}

# The last line of every run, the early refusals included, with the exit code the process really has. A --static run
# says STATIC_EXIT: it is not a gate result and scripts/gate-result.sh never reads it. Only gate_finish_static and
# gate_finish_full end a run with 0: one that ends with 0 anywhere else (an `exit 0` in the step file) is made a failure.
gate_set_exit_trap() {
    GATE_FINISHED=false
    trap 'gate_exit "$?"' EXIT
}
gate_exit() {
    local rc="$1"
    if [ "$rc" = 0 ] && [ "$GATE_FINISHED" != true ]; then
        echo "!!  the run ended before the gate did. Do not push."
        rc=1
    fi
    if [ "$GATE_MODE" = static ]; then
        gate_static_exit "$rc"
    else
        gate_running_end
        echo "GATE_EXIT $rc HEAD $GATE_HEAD"
    fi
    [ "$rc" = "$1" ] || exit "$rc"
}

# gate_epic_subtask_tip: is HEAD an epic subtask (O1 of docs/epics/gate-speed-and-live-activity-flake.md, accepted by
# the owner)? Yes when all three hold: HEAD's branch is `<type>/<slug>-<subtask>` (type feature, bugfix or chore, no
# further `/`); exactly one local branch `feature/epic/<slug>` matches it (its slug followed by `-` and at least one
# character); and that branch's tip is an ancestor of HEAD (the subtask was brought up to it, subtask-merge.md, step 2).
# Then it prints `<tip sha> <integration branch>` and returns 0; otherwise it prints why not and returns 1. Any error
# is a no: the caller then keeps the merge-base with origin/main, the stricter base. No argument, so the hooks that
# match the gate's command text are not affected; the UI selection of an epic subtask takes its base the same way.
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
# never the subtask's own, so a subtask cannot take its own mark away. When the plan says `none`, every suite
# is off and the pass is narrowed; UI_RISK_NOTE says what was decided and why, for the report.
gate_ui_risk() {
    local out branch why plan plan_path
    UI_RISK_NOTE=""
    UI_RISK_SKIP=false
    [ -n "$GATE_UI_PLATFORMS" ] || return 0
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
        GATE_UI_PLATFORMS=""
        UI_RISK_SKIP=true
        GATE_NARROWED=true
        GATE_NARROWED_KIND="gate without the UI suites"
        UI_RISK_NOTE="no UI suite runs: the plan says ui_risk: none. The epic's final gate runs both; this is not a UI pass"
    else
        UI_RISK_NOTE="the UI tests run: $why"
    fi
}

# gate_subtask_scope: an epic subtask is scoped by its own diff, from the integration tip (TEST_SCOPE_BASE), not by the
# diff to main, which also holds every subtask merged before it (owner decision of 2026-12-12, W2 of
# docs/epics/workflow-speed-and-rules.md). Sets UI_SCOPE_BASE and, for a subtask, the project's own scope.
gate_subtask_scope() {
    UI_SCOPE_BASE="$BASE_REF"
    [ "$DECISION" = full ] && [ -n "${GATE_SUBTASK_LABEL:-}" ] || return 0
    UI_SCOPE_BASE="$TEST_SCOPE_BASE"
    gate_decide gate_project_subtask_scope "$UI_SCOPE_BASE"
}

# gate_conditions_then_ui_risk: the project's conditions, then the plan's ui_risk, which can turn the UI suites off. In this
# order: the build steps that a UI suite needs are due because of the changed files, so an epic subtask without the UI
# suites still runs them.
gate_conditions_then_ui_risk() {
    gate_decide gate_project_conditions
    gate_ui_risk
}

# gate_classify_ui_select <base>: the classifier's --ui-select answer for the diff from <base> to HEAD. Its own function
# so the self-test can give a fixed answer.
gate_classify_ui_select() {
    "$GATE_SCRIPTS_DIR/classify-changes.sh" --ui-select --base "$1" 2>&1
}

# gate_ui_selection_allowed: 0 when the selection is on; it is off after two misses in 30 days, until the owner decides
# (scripts/ui-selection-misses.sh), and when that cannot be read. Its own function so the self-test can give an answer.
gate_ui_selection_allowed() {
    "$GATE_SCRIPTS_DIR/ui-selection-misses.sh" --allowed 2>&1
}

# gate_ui_select: the UI selection (header). Only when the UI suite of GATE_UI_SELECT_PLATFORM runs, on an epic subtask
# (GATE_SUBTASK_LABEL, set by gate_test_scope_base from gate_epic_subtask_tip, so the diff is taken from the integration
# tip, TEST_SCOPE_BASE) or on an ordinary branch (the diff to main, BASE_REF); never on a branch under feature/epic/. A
# well-formed `select` answer sets GATE_UI_CLASSES. The pass of a subtask is then narrowed (GATE_NARROWED, no push marker),
# the pass of an ordinary branch is a full one; anything else leaves the full suite. UI_SELECT_BASE is the base of the diff,
# UI_SELECT_OUT keeps the answer and UI_SELECT_NOTE says what was decided and why, for the report.
gate_ui_select() {
    local branch who allowed
    GATE_UI_CLASSES=""
    UI_SELECT_OUT=""
    UI_SELECT_NOTE=""
    UI_SELECT_BASE=""
    [ -n "$GATE_UI_SELECT_PLATFORM" ] && gate_ui_due "$GATE_UI_SELECT_PLATFORM" || return 0
    if [ -n "${GATE_SUBTASK_LABEL:-}" ]; then
        who="epic subtask $GATE_SUBTASK_LABEL"
        UI_SELECT_BASE="$TEST_SCOPE_BASE"
    else
        branch="$(git -C "$REPO_ROOT" symbolic-ref --quiet --short HEAD 2>/dev/null)" || branch=""
        case "$branch" in
            "" | feature/epic/*)
                UI_SELECT_NOTE="${branch:-no branch}: the full $GATE_UI_SELECT_LABEL UI suite runs"
                return 0 ;;
        esac
        if [ "$DECISION" != full ] || [ -n "$GATE_SETTINGS_PROBLEM" ] || [ "$BASE_REF" = HEAD~1 ]; then
            UI_SELECT_NOTE="the diff or the settings cannot be read: the full $GATE_UI_SELECT_LABEL UI suite runs"
            return 0
        fi
        who="branch $branch"
        UI_SELECT_BASE="$BASE_REF"
    fi
    if ! allowed="$(gate_ui_selection_allowed)"; then
        UI_SELECT_NOTE="$who: the selection is not allowed ($allowed), the full $GATE_UI_SELECT_LABEL UI suite runs"
        return 0
    fi
    if UI_SELECT_OUT="$(gate_classify_ui_select "$UI_SELECT_BASE")" && gate_read_ui_select "$UI_SELECT_OUT"; then
        if [ -n "${GATE_SUBTASK_LABEL:-}" ]; then
            GATE_NARROWED=true
            GATE_NARROWED_KIND="$GATE_UI_SELECT_LABEL UI selection"
            UI_SELECT_NOTE="$who: the $GATE_UI_SELECT_LABEL UI step runs the selected classes only; a narrowed pass, no push marker"
        else
            UI_SELECT_NOTE="$who: the $GATE_UI_SELECT_LABEL UI step runs the selected classes only and fails when one of them did not run; name the classes left out in the PR"
        fi
    else
        GATE_UI_CLASSES=""
        UI_SELECT_NOTE="$who: no selection, the full $GATE_UI_SELECT_LABEL UI suite runs"
    fi
}

# gate_classify_ui_basic <base>: the classifier's --ui-basic answer for the diff from <base> to HEAD. Its own function so the
# self-test can give a fixed answer.
gate_classify_ui_basic() {
    "$GATE_SCRIPTS_DIR/classify-changes.sh" --ui-basic --base "$1" 2>&1
}

# gate_ui_basic: do the UI steps run a few basic tests only (header, "Basic UI tests")? Sets GATE_UI_BASIC, one line
# `<platform id>: <test>` per test, or leaves it empty: the full suites. Only when the decision is full, every platform's
# suite is due, and HEAD is on a branch that is neither an epic subtask nor under feature/epic/. A usable answer has the
# first line `basic`, only well formed tests of known platforms, and at least one for every platform. UI_BASIC_OUT keeps
# the answer and UI_BASIC_NOTE says what was decided, for the report.
gate_ui_basic() {
    local platform branch line test found="" out
    GATE_UI_BASIC=""
    UI_BASIC_OUT=""
    UI_BASIC_NOTE=""
    [ "$DECISION" = full ] && [ "$UI_SCOPE" = both ] && [ -z "${GATE_SUBTASK_LABEL:-}" ] && [ -z "$GATE_SETTINGS_PROBLEM" ] \
        && [ "$BASE_REF" != HEAD~1 ] && [ -n "$GATE_PLATFORMS" ] || return 0
    branch="$(git -C "$REPO_ROOT" symbolic-ref --quiet --short HEAD 2>/dev/null)" || return 0
    case "$branch" in feature/epic/*) return 0 ;; esac
    for platform in $GATE_PLATFORMS; do gate_ui_due "$platform" || return 0; done
    out="$(gate_classify_ui_basic "$BASE_REF")" && [ "${out%%$'\n'*}" = basic ] || return 0
    while IFS= read -r line; do
        for platform in $GATE_PLATFORMS; do
            case "$line" in
                "$platform: "*)
                    test="${line#"$platform: "}"
                    [[ "$test" =~ ^[A-Za-z0-9_][A-Za-z0-9_./-]*$ ]] || return 0
                    found="$found${found:+$'\n'}$platform: $test"
                    ;;
            esac
        done
    done <<< "$out"
    GATE_UI_BASIC="$found"
    for platform in $GATE_PLATFORMS; do
        [ -n "$(gate_ui_basic_tests "$platform")" ] || { GATE_UI_BASIC=""; return 0; }
    done
    UI_BASIC_OUT="$out"
    UI_SELECT_NOTE="" # it says that the full suite runs
    UI_BASIC_NOTE="only the gate's own scripts, tooling and settings changed: each UI step runs the basic tests below, not the full suite, and fails when one of them did not run"
}

# gate_ui_basic_tests <platform id>: the basic tests of that platform in this run, one per line; nothing when it runs its
# full suite.
gate_ui_basic_tests() {
    local line
    while IFS= read -r line; do
        case "$line" in "$1: "*) printf '%s\n' "${line#"$1: "}" ;; esac
    done <<< "${GATE_UI_BASIC:-}"
}

# >>> changed files: BASE_REF, CHANGED_FILES, CHANGED_PATHS, GATE_CHANGES_PROBLEM (begin) >>>
# gate_read_changes: the base every check of the branch is compared with, and the branch's changed files: BASE_REF (the
# merge-base with origin/main), CHANGED_PATHS (an array, one path each) and CHANGED_FILES (the same, one per line, for the
# report). The list is `git diff --no-renames -z`, as in scripts/classify-changes.sh: a move lists both
# its paths, and no path is quoted (non-ASCII) or split (a newline in a name). Fail-safe: when the branch's list
# cannot be read exactly (no merge-base with origin/main, so the HEAD~1 fallback is not this
# branch's diff; git diff fails; no temp dir), GATE_CHANGES_PROBLEM says why, with the first line of git's error, and a
# scope that rests on the list is then the full one (gate_project_scope). An empty list read without an error is no problem.
# A project's own test of its scope can run this block, with the project's scope after it, in scratch repositories.
gate_read_changes() {
    local nl=$'\n' tmp err=/dev/null git_err path
    CHANGED_FILES=""
    CHANGED_PATHS=()
    GATE_CHANGES_PROBLEM=""
    tmp="$(mktemp -d 2>/dev/null)" || tmp=""
    [ -z "$tmp" ] || err="$tmp/err"
    BASE_REF="$(git merge-base HEAD origin/main 2>"$err")" || BASE_REF=""
    if [ -z "$BASE_REF" ]; then
        echo "Warning: could not find merge-base with origin/main; checking all changes vs HEAD~1"
        git_err="$(head -n 1 "$err" 2>/dev/null)"
        GATE_CHANGES_PROBLEM="no merge-base with origin/main (${git_err:-no common ancestor}), so the HEAD~1 list is not this branch's diff"
        BASE_REF="HEAD~1"
    fi
    if [ -z "$tmp" ]; then
        GATE_CHANGES_PROBLEM="${GATE_CHANGES_PROBLEM:+$GATE_CHANGES_PROBLEM; }mktemp failed, so no file list"
    elif ! git diff --no-ext-diff --no-renames --name-only -z --end-of-options "$BASE_REF" HEAD >"$tmp/list" 2>"$err"; then
        git_err="$(head -n 1 "$err" 2>/dev/null)"
        GATE_CHANGES_PROBLEM="${GATE_CHANGES_PROBLEM:+$GATE_CHANGES_PROBLEM; }git diff $BASE_REF HEAD failed: ${git_err:-no error message}"
    else
        while IFS= read -r -d '' path; do
            CHANGED_PATHS+=("$path")
            CHANGED_FILES="${CHANGED_FILES:+$CHANGED_FILES$nl}$path"
        done <"$tmp/list"
    fi
    if [ -n "$tmp" ]; then rm -rf "$tmp"; fi
}
# <<< changed files: BASE_REF, CHANGED_FILES, CHANGED_PATHS, GATE_CHANGES_PROBLEM (end) <<<

# gate_other_project_self_test: a part of the self-test (its helpers and $ST_ROOT). A scratch project with a step file of its
# own (other step names, one platform, one group declared empty), in which this whole script runs as its own process, its
# sibling scripts replaced by fakes: so a name of this project left in the engine is seen, and so is every way in which a
# step file or the settings can be unusable.
gate_other_project_self_test() {
    local root ot ot_git ot_sha ot_steps ot_name ot_want ot_edit ot_got
    root="$(cd "$ST_ROOT" && pwd -P)"
    ot="$root/other"
    ot_git="$ot/.git"
    mkdir -p "$ot/scripts/lib" "$ot/scripts/checks" "$ot/src" "$root/other-config"
    cp "$GATE_SCRIPTS_DIR/pre-push-check.sh" "$GATE_SCRIPTS_DIR/scrub-env.sh" "$GATE_SCRIPTS_DIR/check-full-clone.sh" "$ot/scripts/"
    # shellcheck disable=SC2016 # the fake scripts' own variables
    {
        printf '%s\n' '#!/bin/bash' 'echo asked >> "$OT_LOCK"' 'exit 99' > "$ot/scripts/heavy-run.sh"
        printf '%s\n' '#!/bin/bash' 'case "$*" in *--test-scope*) echo full ;; *--ui-scope*) echo "ui-scope: both" ;; *) echo "${OT_DECISION:-full}" ;; esac' > "$ot/scripts/classify-changes.sh"
        printf '%s\n' '#!/bin/bash' 'echo "$*" >> "$OT_STEPS"' '[ "$1" != "${OT_FAIL:-}" ]' > "$ot/scripts/step.sh"
        printf '%s\n' '#!/bin/bash' 'printf "word list self-test\tscripts/step.sh\n%b" "${OT_MORE_TESTS:-}"' > "$ot/scripts/checks/self-tests.sh"
        printf '%s\n' '#!/bin/bash' 'exit 0' | tee "$ot/scripts/check-protected-paths.sh" > "$ot/scripts/ui-flake.sh"
    }
    chmod +x "$ot"/scripts/*.sh "$ot"/scripts/checks/*.sh
    printf '%s\n' '{"name":"other","owner_login":"o","bot_login":"b","workspace":"/w","state_dir":"'"$root"'/other-state","reviewer_agent":"r","worker_agent":"w","required_checks":["c"],"platforms":[{"id":"web","label":"Web","ci_build_job":"Web build","ui_suites":[]}],"secret_files":[],"shared_daemons":[],"open_skill_folders":[],"not_yet_tracked_patterns":[],"classifier_checks":[],"worktree_leftover_dirs":[],"kept_processes":[],"self_test_groups":[]}' > "$root/other-config/project.json"
    cat > "$root/other-config/gate-steps.sh" <<'STEPS'
GATE_EMPTY_GROUPS="gate_builds"
gate_project_start() { :; }
gate_project_scope() { :; }
gate_project_subtask_scope() { :; }
gate_project_conditions() { :; }
gate_static_conditions() { echo all; }
gate_read_test_scope() { return 1; }
gate_static_taken_over() { :; }
gate_scope_report() { :; }
gate_branch_reports() { :; }
gate_test_only_report() { :; }
gate_repo_checks() {
    run_step "spelling" scripts/step.sh "spelling"
    gate_run_self_tests "word list self-tests" words
}
gate_static_checks() {
    if [ "$DECISION" = full ]; then run_step "types" scripts/step.sh "types"; fi
}
gate_pre_long_checks() {
    if [ "$DECISION" = full ]; then pre_long_check "disk space" scripts/step.sh "disk space"; fi
}
gate_diff_checks() {
    if gate_diff_has "changes the data format" 'format/*'; then
        run_step "old data" scripts/step.sh "old data"
    else
        gate_skip "old data" "$GATE_DIFF_WHY"
    fi
}
other_node_tests() { run_step "node tests" scripts/step.sh "node tests"; }
gate_unit_tests() {
    if [ "$DECISION" = full ]; then other_node_tests; fi
}
gate_builds() { :; }
gate_ui_tests() {
    if gate_ui_due web; then run_step "browser tests" scripts/step.sh "browser tests"; fi
}
STEPS
    # ot_restore: the settings, the step file and the reader as they are meant to be.
    ot_restore() {
        chmod -R u+rw "$ot/config" 2>/dev/null
        rm -rf "$ot/config" && mkdir -p "$ot/config" && cp -R "$root/other-config" "$ot/config/workflow" \
            && cp "$GATE_SCRIPTS_DIR/lib/project-config.sh" "$ot/scripts/lib/project-config.sh"
    }
    ot_repo() { git -C "$ot" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
    if ! { ot_restore && git init -q "$ot" && ot_repo add -A && ot_repo commit -q -m base && ot_repo update-ref refs/remotes/origin/main HEAD \
        && ot_repo checkout -q -b chore/change && echo x > "$ot/src/a.txt" && ot_repo add -A && ot_repo commit -q -m change; }; then
        st_bad "no scratch project with another step file"
        return
    fi
    ot_sha="$(ot_repo rev-parse HEAD)"
    echo "$ot_sha APPROVE" > "$ot_git/.review-verdict"
    # ot_run <name> [<argument>]: one run; output, steps and exit code as st_run's. OT_HELD: the holder of the lock it finds (empty: none,
    # so it asks for the lock, which leaves $ST_ROOT/<name>.lock). The gate is started in the project, the current directory it
    # takes the project from (D12); OT_CWD: another directory to start it in, OT_GATE: another copy of the gate (a method folder).
    # OT_KEEP=true: the records of earlier runs stay.
    ot_run() {
        local name="$1"
        shift
        [ "${OT_KEEP:-false}" = true ] || rm -f "$ot_git/.pre-push-check-passed" "$ot_git/.gate-passed-heads" "$ot_git/.static-passed" "$ot_git/.gate-running"
        rm -f "$ST_ROOT/$name.lock"
        : > "$ST_ROOT/$name.steps"
        (
            unset WF_GATE_LOG_DIR
            [ -z "${OT_LOG_DIR:-}" ] || export WF_GATE_LOG_DIR="$OT_LOG_DIR"
            export WF_HEAVY_RUN_HELD="${OT_HELD-$$}" OT_STEPS="$ST_ROOT/$name.steps" OT_LOCK="$ST_ROOT/$name.lock"
            cd "${OT_CWD:-$ot}" || exit 97
            "$BASH" "${OT_GATE:-$ot/scripts/pre-push-check.sh}" "$@"
        ) > "$ST_ROOT/$name.out" 2>&1 < /dev/null
        echo $? > "$ST_ROOT/$name.rc"
    }
    # ot_records: the records a run left, by name.
    ot_records() { (cd "$ot_git" && for ot_name in .pre-push-check-passed .gate-passed-heads .static-passed .gate-running; do [ ! -e "$ot_name" ] || printf '%s ' "$ot_name"; done); }

    ot_steps='spelling|--self-test|types|disk space|node tests|browser tests|'
    ot_run other-green
    if [ "$(st_steps other-green)" = "$ot_steps" ] && [ "$(cat "$ST_ROOT/other-green.rc")" = 0 ] && [ "$(st_last other-green)" = "GATE_EXIT 0 HEAD $ot_sha" ] \
        && [ "$(ot_records)" = '.pre-push-check-passed .gate-passed-heads ' ]; then
        st_ok "another project: its own steps run in the order of the groups, one group empty, and the pass is recorded"
    else st_bad "another project: $(st_steps other-green), records $(ot_records), output $(tail -n 6 "$ST_ROOT/other-green.out" | tr '\n' '/')"; fi
    if grep -qxF "UI tests required: both (Web: true), compared with $(ot_repo rev-parse origin/main | cut -c1-12)" "$ST_ROOT/other-green.out" \
        && grep -qE '^  skip  old data  .* no changed file since the merge-base with origin/main changes the data format$' "$ST_ROOT/other-green.out" \
        && ls "$root"/other-state/gate-logs/*/01-spelling.log >/dev/null 2>&1; then
        st_ok "another project: its platform's name, its reason of a skip and its folder of the logs"
    else st_bad "another project, the report: $(grep -E '^UI tests|skip|^Logs' "$ST_ROOT/other-green.out" | tr '\n' '/')"; fi
    OT_DECISION=light ot_run other-light
    if [ "$(st_steps other-light)" = 'spelling|--self-test|' ] && [ "$(st_last other-light)" = "GATE_EXIT 0 HEAD $ot_sha" ]; then st_ok "another project: a light gate"
    else st_bad "another project, light: $(st_steps other-light), $(st_last other-light)"; fi
    ot_run other-static --static
    if [ "$(st_steps other-static)" = 'spelling|--self-test|types|' ] && [ "$(st_last other-static)" = "STATIC_EXIT 0 HEAD $ot_sha" ] && [ "$(ot_records)" = '.static-passed ' ] \
        && grep -q ":full:all " "$ot_git/.static-passed"; then st_ok "another project: --static, and its own condition in the note"
    else st_bad "another project, --static: $(st_steps other-static), $(st_last other-static), records $(ot_records)"; fi
    OT_FAIL=types ot_run other-red
    if [ "$(st_steps other-red)" = 'spelling|--self-test|types|' ] && [ "$(st_last other-red)" = "GATE_EXIT 1 HEAD $ot_sha" ] && [ -z "$(ot_records)" ] \
        && grep -qxF 'Gate stopped after "types". Fix it and run the gate again. Do not push.' "$ST_ROOT/other-red.out"; then st_ok "another project: a failed step stops it"
    else st_bad "another project, a failed step: $(st_steps other-red), $(st_last other-red)"; fi
    if ot_got="$(cat "$ST_ROOT"/other-{green,light,static,red}.out | grep -wiE "${GATE_SELF_TEST_OWN_WORDS:-.}")"; then
        st_bad "the gate says a word of this project in another one: $(head -n 3 <<< "$ot_got" | tr '\n' '/')"
    else st_ok "another project: the gate says no word of this one"; fi

    # Fail closed: before any step and before the lock, two lines, exit 1 and no record. In a line: <case>=<reason>=<edit>, with
    # $f the step file and $s the settings.
    local f="$ot/config/workflow/gate-steps.sh" s="$ot/config/workflow/project.json"
    while IFS='=' read -r ot_name ot_want ot_edit; do
        case "$ot_want" in *'cannot be read by this user') [ "$(id -u)" != 0 ] || continue; ot_want="${ot_want% by this user}" ;; esac
        ot_restore
        (eval "$ot_edit"; OT_HELD="" ot_run other-broken)
        if [ "$(cat "$ST_ROOT/other-broken.rc")" = 1 ] && [ "$(grep -cF "!!  $ot_want" "$ST_ROOT/other-broken.out")" = 1 ] \
            && [ "$(grep -c '' "$ST_ROOT/other-broken.out")" = 3 ] && grep -qxF 'Gate stopped before any step. Do not push.' "$ST_ROOT/other-broken.out" \
            && [ "$(st_last other-broken)" = "GATE_EXIT 1 HEAD $ot_sha" ] && [ -z "$(st_steps other-broken)" ] \
            && [ ! -e "$ST_ROOT/other-broken.lock" ] && [ -z "$(ot_records)" ]; then st_ok "stops before any step and before the lock: $ot_name"
        else st_bad "$ot_name should stop with '$ot_want': rc $(cat "$ST_ROOT/other-broken.rc"), steps $(st_steps other-broken), records $(ot_records), $(head -n 5 "$ST_ROOT/other-broken.out" | tr '\n' '/')"; fi
    done <<'CASES'
no step file=config/workflow/gate-steps.sh: is missing=rm "$f"
a step file that is a link=config/workflow/gate-steps.sh: is a link, not a file=mv "$f" "$f.real"; ln -s gate-steps.sh.real "$f"
a step file that is a folder=config/workflow/gate-steps.sh: is not a regular file=rm "$f"; mkdir "$f"
a step file without the right to read it=config/workflow/gate-steps.sh: cannot be read by this user=chmod 000 "$f"
a step file that is not Bash=config/workflow/gate-steps.sh: is not valid Bash: =echo 'if' >> "$f"
a step file that fails=config/workflow/gate-steps.sh: fails when it is sourced=echo 'false' >> "$f"
a step file that reads an unknown variable=config/workflow/gate-steps.sh: fails when it is sourced: =echo 'x="$NO_SUCH_VARIABLE"' >> "$f"
a step file that exits with 0=config/workflow/gate-steps.sh: fails when it is sourced=echo 'exit 0' >> "$f"
a step file that prints=config/workflow/gate-steps.sh: prints something when it is sourced: hello=echo 'echo hello' >> "$f"
an empty step file=config/workflow/gate-steps.sh: has no function gate_repo_checks=: > "$f"
a group without its function=config/workflow/gate-steps.sh: has no function gate_unit_tests=echo 'unset -f gate_unit_tests' >> "$f"
a group whose function comes from the environment=config/workflow/gate-steps.sh: has no function gate_unit_tests=sed 's/^gate_unit_tests()/other_tests()/' "$f" > "$f.new"; mv "$f.new" "$f"; export -f gate_unit_tests
another missing function=config/workflow/gate-steps.sh: has no function gate_static_taken_over=echo 'unset -f gate_static_taken_over' >> "$f"
an empty group=config/workflow/gate-steps.sh: gate_unit_tests has no step, and GATE_EMPTY_GROUPS does not name it=echo 'gate_unit_tests() { :; }' >> "$f"
a group with its step in a comment or a text=config/workflow/gate-steps.sh: gate_ui_tests has no step, and GATE_EMPTY_GROUPS does not name it=printf '%s\n' 'gate_ui_tests() {' '    # run_step "browser tests" x' '    echo "no run_step here"' '}' >> "$f"
a group no longer declared empty=config/workflow/gate-steps.sh: gate_builds has no step, and GATE_EMPTY_GROUPS does not name it=echo 'GATE_EMPTY_GROUPS=""' >> "$f"
an unknown group declared empty=config/workflow/gate-steps.sh: GATE_EMPTY_GROUPS names gate_nothing, which is no group=echo 'GATE_EMPTY_GROUPS="gate_builds gate_nothing"' >> "$f"
a group with a step declared empty=config/workflow/gate-steps.sh: GATE_EMPTY_GROUPS names gate_unit_tests, which has a step=echo 'GATE_EMPTY_GROUPS="gate_builds gate_unit_tests"' >> "$f"
a step file that replaces gate_exec=config/workflow/gate-steps.sh: replaces the function gate_exec of the gate=echo 'gate_exec() { :; }' >> "$f"
a step file that replaces gate_stop=config/workflow/gate-steps.sh: replaces the function gate_stop of the gate=echo 'function gate_stop { return 0; }' >> "$f"
a step file that replaces run_step=config/workflow/gate-steps.sh: replaces the function run_step of the gate=echo 'run_step() { gate_exec true; }' >> "$f"
a step file that removes a function of the gate=config/workflow/gate-steps.sh: replaces the function gate_group of the gate=echo 'unset -f gate_group' >> "$f"
a step file that changes the list of the groups=config/workflow/gate-steps.sh: fails when it is sourced=echo 'GATE_GROUPS=gate_repo_checks' >> "$f"
a selection for an unknown platform=config/workflow/gate-steps.sh: GATE_UI_SELECT_PLATFORM names desk, which is no platform of the settings=echo 'GATE_UI_SELECT_PLATFORM=desk' >> "$f"
a selection that nobody reads=config/workflow/gate-steps.sh: has no function gate_read_ui_select=echo 'GATE_UI_SELECT_PLATFORM=web' >> "$f"
CASES
    ot_restore
    rm "$f"
    OT_HELD="" ot_run other-broken-static --static
    if [ "$(st_last other-broken-static)" = "STATIC_EXIT 1 HEAD $ot_sha" ] && [ -z "$(ot_records)" ] && [ ! -e "$ST_ROOT/other-broken-static.lock" ]; then
        st_ok "--static without a step file stops too and notes nothing"
    else st_bad "--static without a step file: $(st_last other-broken-static), records $(ot_records)"; fi
    ot_restore
    OT_HELD="" ot_run other-lock
    if [ "$(cat "$ST_ROOT/other-lock.rc")" = 99 ] && [ -e "$ST_ROOT/other-lock.lock" ]; then st_ok "with a usable step file the gate asks for the lock"
    else st_bad "the lock was not asked for: rc $(cat "$ST_ROOT/other-lock.rc")"; fi

    # Settings that cannot be read, and a settings reader that cannot be sourced to its end (D6 of docs/epics/neutral-workflow.md):
    # no refusal at load. The run goes on up to the step that checks them and stops there red; without such a step, the
    # settings check of the engine stops it after (a) and (b). In a line: <case>=<steps>=<stop>=<reason>=<edit>, with $r the
    # reader. ot_owner adds a step that reads the settings, as this project's workflow config step does; OT_MORE_TESTS adds the
    # reader's own self-test to the self-tests. ot_stub <code>: a reader that prints and ends its shell with <code>.
    local r="$ot/scripts/lib/project-config.sh" ot_stop ot_reason
    ot_owner() { printf '%s\n' 'gate_repo_checks() {' '    run_step "spelling" scripts/step.sh "spelling"' \
        '    run_step "settings" scripts/lib/project-config.sh --get name' '    gate_run_self_tests "word list self-tests" words' '}' >> "$f"; }
    ot_stub() { printf '%s\n' '#!/bin/bash' 'echo "!! planted self-test failure"' "exit $1" > "$r"; }
    while IFS='=' read -r ot_name ot_want ot_stop ot_reason ot_edit; do
        ot_restore
        (eval "$ot_edit"; ot_run other-settings)
        if [ "$(cat "$ST_ROOT/other-settings.rc")" = 1 ] && [ "$(st_last other-settings)" = "GATE_EXIT 1 HEAD $ot_sha" ] \
            && [ "$(st_steps other-settings)" = "$ot_want" ] && grep -qF "Settings: $ot_reason" "$ST_ROOT/other-settings.out" \
            && grep -qxF "Gate stopped after \"$ot_stop\". Fix it and run the gate again. Do not push." "$ST_ROOT/other-settings.out" \
            && ! grep -qF 'Gate stopped before any step' "$ST_ROOT/other-settings.out" && [ -z "$(ot_records)" ]; then
            st_ok "unusable settings stop at \"$ot_stop\", not at load: $ot_name"
        else st_bad "$ot_name should stop at \"$ot_stop\" ($ot_reason): rc $(cat "$ST_ROOT/other-settings.rc"), steps $(st_steps other-settings), records $(ot_records), $(grep -E '^Settings|stopped' "$ST_ROOT/other-settings.out" | tr '\n' '/')"; fi
    done <<'CASES'
no settings=spelling|--self-test|types|=settings check=config/workflow/project.json: is missing=rm "$s"
malformed settings=spelling|--self-test|types|=settings check=config/workflow/project.json: malformed JSON=echo x >> "$s"
no settings reader=spelling|--self-test|types|=settings check=scripts/lib/project-config.sh: cannot be read=rm "$r"
malformed settings, with a step that reads them=spelling|=settings=config/workflow/project.json: malformed JSON=ot_owner; echo x >> "$s"
no settings, with a step that reads them=spelling|=settings=config/workflow/project.json: is missing=ot_owner; rm "$s"
empty settings, with a step that reads them=spelling|=settings=config/workflow/project.json=ot_owner; : > "$s"
settings without a key, with a step that reads them=spelling|=settings=config/workflow/project.json=ot_owner; sed 's/"state_dir":"[^"]*",//' "$s" > "$s.new"; mv "$s.new" "$s"
no settings reader, with a step that reads the settings=spelling|=settings=scripts/lib/project-config.sh: cannot be read=ot_owner; rm "$r"
a reader that ends its shell, with its self-test=spelling|--self-test|=reader self-test=scripts/lib/project-config.sh: is not sourced to its end=ot_stub 1; export OT_MORE_TESTS='reader self-test\tscripts/lib/project-config.sh\n'
a reader that ends its shell, and a step before its self-test that reads the settings=spelling|=settings=scripts/lib/project-config.sh: is not sourced to its end=ot_owner; ot_stub 1; export OT_MORE_TESTS='reader self-test\tscripts/lib/project-config.sh\n'
a reader that ends its shell with 0, and no step for it=spelling|--self-test|types|=settings check=scripts/lib/project-config.sh: is not sourced to its end=ot_stub 0
a reader that fails when it is sourced=spelling|--self-test|types|=settings check=scripts/lib/project-config.sh: fails when it is sourced=echo 'return 3' > "$r"
every platform counts when the settings cannot be read=spelling|--self-test|types|=settings check=config/workflow/project.json: malformed JSON=echo x >> "$s"; echo 'gate_project_conditions() { gate_ui_due web && gate_ui_due desk; }' >> "$f"
CASES
    # The fail-safe values: the logs go to gate-logs in the git dir, or to WF_GATE_LOG_DIR, and every platform's UI suite is due.
    ot_restore
    rm -rf "$ot_git/gate-logs"
    (echo x >> "$s"; ot_run other-settings-logs)
    if ls "$ot_git"/gate-logs/*/01-spelling.log >/dev/null 2>&1 \
        && grep -qxF "UI tests required: both (every platform, the settings cannot be read: true), compared with $(ot_repo rev-parse origin/main | cut -c1-12)" "$ST_ROOT/other-settings-logs.out"; then
        st_ok "unusable settings: the logs go to gate-logs in the git dir, and every platform's UI suite is due"
    else st_bad "unusable settings, the fail-safe values: $(grep -E '^UI tests|^Logs' "$ST_ROOT/other-settings-logs.out" | tr '\n' '/')"; fi
    ot_restore
    (echo x >> "$s"; OT_LOG_DIR="$root/other-logs" ot_run other-settings-env)
    if ls "$root"/other-logs/*/01-spelling.log >/dev/null 2>&1; then st_ok "unusable settings: WF_GATE_LOG_DIR still wins"
    else st_bad "unusable settings: the logs are not in WF_GATE_LOG_DIR: $(grep '^Logs' "$ST_ROOT/other-settings-env.out")"; fi
    ot_restore
    (echo x >> "$s"; ot_run other-settings-static --static)
    if [ "$(st_steps other-settings-static)" = 'spelling|--self-test|types|' ] && [ "$(st_last other-settings-static)" = "STATIC_EXIT 1 HEAD $ot_sha" ] \
        && [ -z "$(ot_records)" ] && grep -qxF "Gate stopped after \"$GATE_SETTINGS_CHECK\". Fix it and run the gate again. Do not push." "$ST_ROOT/other-settings-static.out"; then
        st_ok "unusable settings: --static ends red at the settings check and notes nothing"
    else st_bad "unusable settings, --static: $(st_steps other-settings-static), $(st_last other-settings-static), records $(ot_records)"; fi
    ot_restore
    (echo x >> "$s"; OT_DECISION=light ot_run other-settings-light)
    if [ "$(st_steps other-settings-light)" = 'spelling|--self-test|' ] && [ "$(st_last other-settings-light)" = "GATE_EXIT 1 HEAD $ot_sha" ] && [ -z "$(ot_records)" ]; then
        st_ok "unusable settings: a light gate ends red at the settings check"
    else st_bad "unusable settings, light: $(st_steps other-settings-light), $(st_last other-settings-light), records $(ot_records)"; fi

    # During the run: <case>=<last step>=<line>=<edit>.
    local ot_last
    while IFS='=' read -r ot_name ot_last ot_want ot_edit; do
        ot_restore
        eval "$ot_edit"
        ot_run other-stop
        if [ "$(tail -n 1 "$ST_ROOT/other-stop.steps")" = "$ot_last" ] && grep -qxF -- "$ot_want" "$ST_ROOT/other-stop.out" \
            && [ "$(cat "$ST_ROOT/other-stop.rc")" = 1 ] && [ "$(st_last other-stop)" = "GATE_EXIT 1 HEAD $ot_sha" ] && [ -z "$(ot_records)" ]; then st_ok "stops the gate: $ot_name"
        else st_bad "$ot_name: rc $(cat "$ST_ROOT/other-stop.rc"), steps $(st_steps other-stop), records $(ot_records), $(tail -n 4 "$ST_ROOT/other-stop.out" | tr '\n' '/')"; fi
    done <<'CASES'
a group that returns non-zero without a failed step=node tests=Gate stopped after "gate_unit_tests". Fix it and run the gate again. Do not push.=echo 'gate_unit_tests() { other_node_tests; return 3; }' >> "$f"
a group that ends the run with 0=node tests=!!  the run ended before the gate did. Do not push.=echo 'gate_builds() { exit 0; }' >> "$f"
a decision of the project that fails==!!  config/workflow/gate-steps.sh: gate_project_conditions failed=echo 'gate_project_conditions() { return 1; }' >> "$f"
CASES

    # The project is the git work tree of the current directory, the method's scripts are the gate's own folder (D12 of
    # docs/epics/neutral-workflow.md). A method folder outside the project ($me: the gate, its sibling scripts and the fakes),
    # and a project that holds only its own files ($pj: its settings, its step file and the script of its steps).
    local me="$root/method" pj="$root/project" sc="$root/second" pj_sha sc_git ot_dir
    ot_restore
    pj_repo() { git -C "$pj" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
    # pj_records <git dir>: the records a run left there, by name. pj_clear: none in either checkout.
    pj_records() { (cd "$1" && for ot_name in .pre-push-check-passed .gate-passed-heads .static-passed .gate-running; do [ ! -e "$ot_name" ] || printf '%s ' "$ot_name"; done); }
    pj_clear() { for ot_dir in "$pj/.git" "${sc_git:-$pj/.git}"; do rm -f "$ot_dir/.pre-push-check-passed" "$ot_dir/.gate-passed-heads" "$ot_dir/.static-passed" "$ot_dir/.gate-running"; done; }
    if ! { mkdir -p "$me" "$pj/scripts" "$pj/src" && cp -R "$ot/scripts" "$me/scripts" && mv "$me/scripts/step.sh" "$pj/scripts/step.sh" \
        && cp -R "$ot/config" "$pj/config" && git init -q "$pj" && pj_repo add -A && pj_repo commit -q -m base \
        && pj_repo update-ref refs/remotes/origin/main HEAD && pj_repo checkout -q -b chore/change && echo x > "$pj/src/a.txt" \
        && pj_repo add -A && pj_repo commit -q -m change; }; then
        st_bad "no scratch project apart from its method folder"
        return
    fi
    pj_sha="$(pj_repo rev-parse HEAD)"
    echo "$pj_sha APPROVE" > "$pj/.git/.review-verdict"
    for ot_dir in "$pj" "$pj/src"; do
        OT_CWD="$ot_dir" OT_GATE="$me/scripts/pre-push-check.sh" ot_run method-green
        if [ "$(st_steps method-green)" = "$ot_steps" ] && [ "$(cat "$ST_ROOT/method-green.rc")" = 0 ] \
            && [ "$(st_last method-green)" = "GATE_EXIT 0 HEAD $pj_sha" ] && [ "$(pj_records "$pj/.git")" = '.pre-push-check-passed .gate-passed-heads ' ] \
            && [ -z "$(ot_records)" ] && [ -z "$(find "$me" -name '.pre-push-check-passed' -o -name '.gate-passed-heads' -o -name '.static-passed' -o -name '.gate-running')" ]; then
            st_ok "a method folder outside the project, started in ${ot_dir#"$root/"}: the project's steps run and the pass is recorded in the project only"
        else st_bad "a method folder outside the project, started in ${ot_dir#"$root/"}: $(st_steps method-green), records $(pj_records "$pj/.git"), output $(tail -n 4 "$ST_ROOT/method-green.out" | tr '\n' '/')"; fi
        pj_clear
    done

    # Fail closed outside a git work tree: the reason, the stop line, exit 1, no step, no lock and no record anywhere. The method
    # folder is in no git work tree (GIT_CEILING_DIRECTORIES keeps git from looking above the scratch folder).
    local nt_args nt_last
    while IFS='=' read -r nt_args nt_last; do
        # shellcheck disable=SC2086 # the arguments of the case, none or one
        GIT_CEILING_DIRECTORIES="$root" OT_HELD="" OT_CWD="$me" OT_GATE="$me/scripts/pre-push-check.sh" ot_run method-no-tree $nt_args
        if [ "$(cat "$ST_ROOT/method-no-tree.rc")" = 1 ] && grep -qF "!!  $me is in no git work tree: the gate checks the project of the current directory" "$ST_ROOT/method-no-tree.out" \
            && grep -qxF 'Gate stopped before any step. Do not push.' "$ST_ROOT/method-no-tree.out" && [ "$(st_last method-no-tree)" = "$nt_last" ] \
            && [ -z "$(st_steps method-no-tree)" ] && [ ! -e "$ST_ROOT/method-no-tree.lock" ] && [ -z "$(ot_records)" ] && [ -z "$(pj_records "$pj/.git")" ] \
            && [ -z "$(find "$me" -name '.pre-push-check-passed' -o -name '.gate-passed-heads' -o -name '.static-passed' -o -name '.gate-running' -o -name 'gate-logs')" ]; then
            st_ok "outside a git work tree the gate stops before any step and writes nothing: ${nt_args:-the full gate}"
        else st_bad "outside a git work tree (${nt_args:-the full gate}): rc $(cat "$ST_ROOT/method-no-tree.rc"), steps $(st_steps method-no-tree), $(tr '\n' '/' < "$ST_ROOT/method-no-tree.out" | cut -c1-300)"; fi
    done <<'CASES'
=GATE_EXIT 1 HEAD unknown
--static=STATIC_EXIT 1 HEAD unknown
--self-test=Gate stopped before any step. Do not push.
CASES

    # The records bind to the checkout: a second checkout of the same project at the same commit ($sc, a linked worktree) reads
    # its own git dir only. A --static pass noted in the first one is taken over there (the control), never in the second, which
    # runs every check; and the pass of the second is recorded in the second only.
    if ! { pj_repo worktree add -q -b chore/change-two "$sc" HEAD && sc_git="$(git -C "$sc" rev-parse --path-format=absolute --git-dir)" \
        && [ "$sc_git" != "$pj/.git" ] && echo "$pj_sha APPROVE" > "$sc_git/.review-verdict"; }; then
        st_bad "no second checkout of the scratch project"
        return
    fi
    pj_clear
    OT_CWD="$pj" OT_GATE="$me/scripts/pre-push-check.sh" ot_run method-static --static
    OT_KEEP=true OT_CWD="$pj" OT_GATE="$me/scripts/pre-push-check.sh" ot_run method-reused
    if [ "$(st_steps method-static)" = 'spelling|--self-test|types|' ] && [ "$(st_steps method-reused)" = 'disk space|node tests|browser tests|' ] \
        && [ "$(st_last method-reused)" = "GATE_EXIT 0 HEAD $pj_sha" ]; then
        st_ok "the records bind to the checkout: the --static pass of the same checkout is taken over (the control)"
    else st_bad "the control of the records: static $(st_steps method-static), then $(st_steps method-reused), $(st_last method-reused)"; fi
    pj_clear
    OT_CWD="$pj" OT_GATE="$me/scripts/pre-push-check.sh" ot_run method-static --static
    OT_KEEP=true OT_CWD="$sc" OT_GATE="$me/scripts/pre-push-check.sh" ot_run method-other-checkout
    if [ "$(pj_records "$pj/.git")" = '.static-passed ' ] && [ "$(st_steps method-other-checkout)" = "$ot_steps" ] \
        && ! grep -qF 'skipped: --static passed' "$ST_ROOT/method-other-checkout.out" && [ "$(st_last method-other-checkout)" = "GATE_EXIT 0 HEAD $pj_sha" ] \
        && [ "$(pj_records "$sc_git")" = '.pre-push-check-passed .gate-passed-heads ' ]; then
        st_ok "the records bind to the checkout: a --static pass noted in another checkout of the same commit is refused, and the pass is recorded in its own"
    else st_bad "a record of another checkout: steps $(st_steps method-other-checkout), records here $(pj_records "$sc_git"), there $(pj_records "$pj/.git")"; fi
    pj_clear
}

# The self-test, run before anything else (no heavy-run lock, no real step).
gate_self_test() {
    local ST_ROOT ST_FAIL=0 st_repo st_sha
    ST_ROOT="$(mktemp -d)" || { echo "pre-push-check self-test: FAILED, no temp dir"; return 1; }
    # shellcheck disable=SC2064 # expanded now: ST_ROOT is local and gone when the trap runs
    trap "rm -rf '$ST_ROOT'" EXIT
    st_ok() { echo "ok: $1"; }
    st_bad() { echo "FAIL: $1"; ST_FAIL=$((ST_FAIL + 1)); }

    # 0. This project's settings and steps can be loaded, its step file has the part that only this self-test uses, and no
    # word of the project is in this file (the step file names the words).
    local st_out st_name
    if ! gate_load_project > "$ST_ROOT/load.out" || [ -n "$GATE_SETTINGS_PROBLEM" ]; then
        st_bad "this project cannot be loaded: $(head -n 1 "$ST_ROOT/load.out")$GATE_SETTINGS_PROBLEM"
        echo "pre-push-check self-test: $ST_FAIL failed"
        return 1
    fi
    for st_name in gate_expected_steps gate_self_test_conditions gate_project_self_test; do
        if [ "$(type -t "$st_name")" != function ]; then
            st_bad "$GATE_STEPS_FILE has no function $st_name"
            echo "pre-push-check self-test: $ST_FAIL failed"
            return 1
        fi
    done
    if [ -z "${GATE_SELF_TEST_OWN_WORDS:-}" ]; then st_bad "$GATE_STEPS_FILE names no GATE_SELF_TEST_OWN_WORDS"
    elif st_out="$(grep -nwiE "$GATE_SELF_TEST_OWN_WORDS" "$GATE_SCRIPTS_DIR/pre-push-check.sh")"; then
        st_bad "the gate script names something of this project: $(head -n 5 <<< "$st_out" | cut -c1-120 | tr '\n' '/')"
    else st_ok "the gate script names no tool, path or platform of this project"; fi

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
    # .gate-passed-heads are written in a scratch repository. The groups are this project's own, from the step file.
    st_repo="$ST_ROOT/repo"
    git init -q "$st_repo" && git -C "$st_repo" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m base \
        || { st_bad "no scratch repository"; echo "pre-push-check self-test: $ST_FAIL failed"; return 1; }
    st_sha="$(git -C "$st_repo" rev-parse HEAD)"
    # st_run <mode> <decision> <c1> <c2> <c3> <failing step or -> <name> [<words 1> [<words 2>
    # [<narrowed: true|false> [<UI classes> [<narrowed kind>]]]]]: one run. <c1> to <c3> (true or false) and the words are
    # what the step file's gate_self_test_conditions takes; with all three true every step is due. Output in
    # $ST_ROOT/<name>.out, steps in $ST_ROOT/<name>.steps,
    # each step's command as `<step>: <command>` in $ST_ROOT/<name>.args, exit code in $ST_ROOT/<name>.rc. A narrowed run
    # starts with a push marker of an earlier run in place, to show that it is removed; so does a run with ST_OLD_MARKER set.
    st_run() {
        local name="$7"
        rm -f "$st_repo/.git/.pre-push-check-passed" "$st_repo/.git/.gate-passed-heads"
        if [ "${10:-false}" = true ] || [ -n "${ST_OLD_MARKER:-}" ]; then touch "$st_repo/.git/.pre-push-check-passed"; fi
        : > "$ST_ROOT/$name.steps"
        : > "$ST_ROOT/$name.args"
        (
            GATE_MODE="$1"; DECISION="$2"; ST_FAIL_STEP="$6"; GATE_NARROWED="${10:-false}"
            GATE_UI_BASIC="${ST_UI_BASIC:-}" # ST_UI_BASIC: the basic UI tests of the run, as gate_ui_basic sets them
            GATE_UI_CLASSES="${11:-}"; GATE_NARROWED_KIND="${12:-test-only class}"
            GATE_SUBTASK_LABEL="chore/demo-s1 of feature/epic/demo (tip 0123456789ab)"
            ST_STEPS="$ST_ROOT/$name.steps"; ST_ARGS="$ST_ROOT/$name.args"
            # ST_GATE_HEAD: the commit the run started on, when HEAD moved during it (HEAD stays $st_sha).
            REPO_ROOT="$st_repo"; GATE_HEAD="${ST_GATE_HEAD:-$st_sha}"; BASE_REF="$st_sha"; UI_SCOPE=both
            GATE_SETTINGS_PROBLEM="${ST_SETTINGS_PROBLEM:-}" # ST_SETTINGS_PROBLEM: settings that could not be read at load
            gate_self_test_conditions "$3" "$4" "$5" "${8:-}" "${9:-}"
            # One self-test at a time, so the step lists below are exact; the parallel run has its own cases (2a).
            WF_GATE_SELF_TEST_JOBS=1
            GATE_LOG_DIR="$ST_ROOT/$name.logs"; mkdir -p "$GATE_LOG_DIR"
            gate_exec() {
                echo "$GATE_CURRENT_STEP" >> "$ST_STEPS"
                echo "$GATE_CURRENT_STEP: $*" >> "$ST_ARGS"
                if [ "$GATE_CURRENT_STEP" = "workflow config" ] && [ -n "${ST_WEAKER:-}" ]; then printf 'settings checked\n%s\n' "$ST_WEAKER"; fi
                if [ -n "${ST_RUNNING_LOG:-}" ] && grep -q "^$st_sha " "$st_repo/.git/.gate-running" 2>/dev/null; then echo "$GATE_CURRENT_STEP" >> "$ST_RUNNING_LOG"; fi
                [ "$GATE_CURRENT_STEP" != "$ST_FAIL_STEP" ]
            }
            # Two for every call, named after all its groups: the step file's expected list pins them.
            gate_self_test_list() {
                local groups="$*"
                printf 'fake %s self-test 1\tscripts/x.sh\nfake %s self-test 2\tscripts/y.sh\n' "${groups// /+}" "${groups// /+}"
            }
            # ST_WIRING=<file>: the diff has this file. Without it the real gate_diff_has reads the scratch repository,
            # whose diff is empty (the trigger has its own cases, in the step file's part).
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
    # checks, the checks before the long steps, then (c) to (e). The list is the step file's gate_expected_steps, so a change
    # of the order changes that list in the same diff. The cases below take the steps they stop at from its parts.
    local a b machine long full first first_self static_2 static_last machine_last long_1 long_last
    a="$(gate_expected_steps repo)"
    b="$(gate_expected_steps static)"
    machine="$(gate_expected_steps machine)"
    long="$(gate_expected_steps long)"
    full="$a$b$machine$long"
    # st_word <list> <n>: the n-th step of a list, or its last one (`last`).
    st_word() { if [ "$2" = last ]; then printf '%s' "$1" | tr '|' '\n' | tail -n 1; else printf '%s' "$1" | cut -d'|' -f"$2"; fi; }
    first="$(st_word "$a" 1)"
    first_self="$(printf '%s' "$a" | tr '|' '\n' | grep -m 1 '^fake ')"
    static_2="$(st_word "$b" 2)"
    static_last="$(st_word "$b" last)"
    machine_last="$(st_word "$machine" last)"
    long_1="$(st_word "$long" 1)"
    long_last="$(st_word "$long" last)"
    st_run full full true true true - order
    if [ "$(st_steps order)" = "$full" ]; then st_ok "the full gate runs its steps in the decided order"
    else st_bad "the order changed: got $(st_steps order) wanted $full"; fi
    if [ "$(cat "$ST_ROOT/order.rc")" = 0 ] && [ "$(st_last order)" = "GATE_EXIT 0 HEAD $st_sha" ] \
        && [ -e "$st_repo/.git/.pre-push-check-passed" ] && grep -qx "$st_sha" "$st_repo/.git/.gate-passed-heads" 2>/dev/null; then
        st_ok "a full pass ends with GATE_EXIT 0 and records the pass"
    else st_bad "a full pass: rc $(cat "$ST_ROOT/order.rc"), last line '$(st_last order)', or no record"; fi
    # The pass marker holds the commit the run checked, one line, and nothing else (block-git-push.sh compares it with HEAD).
    if [ "$(wc -l < "$st_repo/.git/.pre-push-check-passed" 2>/dev/null | tr -d ' ')" = 1 ] \
        && [ "$(cat "$st_repo/.git/.pre-push-check-passed" 2>/dev/null)" = "$st_sha" ]; then
        st_ok "the pass marker holds the gated commit's SHA, one line"
    else st_bad "the pass marker holds '$(head -c 100 "$st_repo/.git/.pre-push-check-passed" 2>/dev/null)', not the line $st_sha"; fi
    # HEAD moved during the run (the run started on another commit): no marker for the new HEAD, an old one is removed,
    # no .gate-passed-heads line, exit 1.
    ST_GATE_HEAD="$(printf '%040d' 7)" ST_OLD_MARKER=1 st_run full full true true true - head-moved
    if [ "$(cat "$ST_ROOT/head-moved.rc")" = 1 ] && grep -qF 'HEAD moved during the run' "$ST_ROOT/head-moved.out" \
        && [ ! -e "$st_repo/.git/.pre-push-check-passed" ] && [ ! -e "$st_repo/.git/.gate-passed-heads" ]; then
        st_ok "HEAD moved during the run: no pass marker (the old one removed), no record, exit 1"
    else st_bad "HEAD moved during the run: rc $(cat "$ST_ROOT/head-moved.rc"), marker $([ -e "$st_repo/.git/.pre-push-check-passed" ] && echo present || echo absent), output: $(tail -n 3 "$ST_ROOT/head-moved.out" | tr '\n' '/')"; fi

    # A failing cheap step stops the gate: no later step runs, no later marker, the stop line, exit 1, no record.
    st_run full full true true true "$static_last" stop-static
    if [ "$(st_steps stop-static)" = "$a$b" ]; then st_ok "a failed '$static_last' is the last step that runs"
    else st_bad "after a failed '$static_last' the gate ran: $(st_steps stop-static)"; fi
    if grep -qxF "Gate stopped after \"$static_last\". Fix it and run the gate again. Do not push." "$ST_ROOT/stop-static.out" \
        && ! grep -qF "  ok    $long_1 " "$ST_ROOT/stop-static.out" && ! grep -qF "  ok    $long_last " "$ST_ROOT/stop-static.out" \
        && [ "$(cat "$ST_ROOT/stop-static.rc")" = 1 ] && [ "$(st_last stop-static)" = "GATE_EXIT 1 HEAD $st_sha" ] \
        && [ ! -e "$st_repo/.git/.pre-push-check-passed" ] && [ ! -e "$st_repo/.git/.gate-passed-heads" ]; then
        st_ok "a failed step prints the stop line, exits 1 with GATE_EXIT 1 and records nothing"
    else st_bad "a failed '$static_last': rc $(cat "$ST_ROOT/stop-static.rc"), output: $(tail -n 5 "$ST_ROOT/stop-static.out" | tr '\n' '/')"; fi
    st_run full full true true true "$first" stop-first
    if [ "$(st_steps stop-first)" = "$first|" ] && [ "$(cat "$ST_ROOT/stop-first.rc")" = 1 ]; then st_ok "a failed first step runs nothing after it"
    else st_bad "after a failed '$first' the gate ran: $(st_steps stop-first)"; fi
    st_run full full true true true "$first_self" stop-quiet
    if [ "$(st_steps stop-quiet)" = "${a%%"$first_self|"*}$first_self|" ] \
        && grep -qxF "Gate stopped after \"$first_self\". Fix it and run the gate again. Do not push." "$ST_ROOT/stop-quiet.out"; then
        st_ok "the first failing self-test (a quiet step) stops the gate"
    else st_bad "after a failed quiet self-test the gate ran: $(st_steps stop-quiet)"; fi
    st_run full full true true true "$machine_last" stop-machine
    if [ "$(st_steps stop-machine)" = "$a$b$machine" ] \
        && grep -qxF 'Gate stopped before the long steps. Do not push.' "$ST_ROOT/stop-machine.out" \
        && [ "$(st_last stop-machine)" = "GATE_EXIT 1 HEAD $st_sha" ]; then
        st_ok "a failed check of the machine ('$machine_last') stops the gate before the long steps"
    else st_bad "after a failed '$machine_last' the gate ran: $(st_steps stop-machine)"; fi
    if grep -qxF "==> $machine_last" "$ST_ROOT/order.out"; then st_ok "a passing check before the long steps prints its name and output"
    else st_bad "a passing check before the long steps printed nothing"; fi

    # --static: (a) and (b) only, the same steps, the first failure stops it, and it never records a pass.
    st_run static full true true true - static
    if [ "$(st_steps static)" = "$a$b" ]; then st_ok "--static runs exactly (a) and (b)"
    else st_bad "--static ran: $(st_steps static)"; fi
    if [ "$(cat "$ST_ROOT/static.rc")" = 0 ] && [ "$(st_last static)" = "STATIC_EXIT 0 HEAD $st_sha" ] \
        && ! grep -q '^GATE_EXIT' "$ST_ROOT/static.out" \
        && [ ! -e "$st_repo/.git/.pre-push-check-passed" ] && [ ! -e "$st_repo/.git/.gate-passed-heads" ]; then
        st_ok "a --static pass ends with STATIC_EXIT 0 and records no pass"
    else st_bad "a --static pass: rc $(cat "$ST_ROOT/static.rc"), last line '$(st_last static)', or a record was written"; fi
    if [ ! -x "$GATE_SCRIPTS_DIR/gate-result.sh" ]; then st_bad "scripts/gate-result.sh is missing or not executable"
    elif "$GATE_SCRIPTS_DIR/gate-result.sh" "$ST_ROOT/static.out" "$st_sha" >/dev/null 2>&1; then st_bad "gate-result.sh accepted a --static output"
    else st_ok "gate-result.sh does not accept a --static output"; fi
    st_run static full true true true "$static_2" static-stop
    if [ "$(st_steps static-stop)" = "$a$(st_word "$b" 1)|$static_2|" ] && [ "$(cat "$ST_ROOT/static-stop.rc")" = 1 ] \
        && [ "$(st_last static-stop)" = "STATIC_EXIT 1 HEAD $st_sha" ]; then
        st_ok "--static stops at its first failure"
    else st_bad "--static after a failed '$static_2' ran: $(st_steps static-stop), last line '$(st_last static-stop)'"; fi
    st_run static light false false false - static-light
    if [ "$(st_steps static-light)" = "$a" ]; then st_ok "--static on a light diff runs (a) only"
    else st_bad "--static, light: $(st_steps static-light)"; fi

    # Group (w), the gate wiring step: after the static checks and the checks of the machine, before every long step; in a
    # light gate and after a noted --static pass too; never in --static; a skip line when the diff does not call for it.
    # Every step of (w) is due with ST_WIRING: the step file's list of them is its `diff` part.
    local gw_full gw_got gw_steps
    rm -f "$st_repo/.git/.static-passed" # of the --static runs above
    gw_steps="$(gate_expected_steps diff)" || gw_steps="gate wiring|"
    gw_full="$a$b$machine$gw_steps$long"
    ST_WIRING=scripts/x.sh st_run full full true true true - wiring
    if [ "$(st_steps wiring)" = "$gw_full" ] && grep -qxF 'gate wiring: scripts/checks/gate-wiring.sh' "$ST_ROOT/wiring.args" \
        && grep -qxF '==> gate wiring: scripts/x.sh changed since the start' "$ST_ROOT/wiring.out" && [ "$(st_last wiring)" = "GATE_EXIT 0 HEAD $st_sha" ]; then
        st_ok "gate wiring runs after the static checks and before the long steps, and the gate says which file calls for it"
    else st_bad "gate wiring in a full gate: $(st_steps wiring), $(grep 'gate wiring' "$ST_ROOT/wiring.out" | tr '\n' '/')"; fi
    if grep -qE '^  skip  gate wiring  .* no changed file since the merge-base with origin/main can disconnect a check$' "$ST_ROOT/order.out"; then
        st_ok "a gate that does not need gate wiring prints a skip line with the reason"
    else st_bad "no skip line for gate wiring: $(grep 'gate wiring' "$ST_ROOT/order.out")"; fi
    ST_WIRING=scripts/x.sh st_run full light false false false - wiring-light
    if [ "$(st_steps wiring-light)" = "$a$gw_steps" ]; then st_ok "gate wiring runs in a light gate too"
    else st_bad "gate wiring in a light gate: $(st_steps wiring-light)"; fi
    ST_WIRING=scripts/x.sh st_run static full true true true - wiring-static
    if [ "$(st_steps wiring-static)" = "$a$b" ] && ! grep -q 'gate wiring' "$ST_ROOT/wiring-static.out"; then st_ok "--static never runs gate wiring and says nothing about it"
    else st_bad "gate wiring in --static: $(st_steps wiring-static)"; fi
    ST_WIRING=scripts/x.sh st_run full full true true true - wiring-reused
    if [ "$(st_steps wiring-reused)" = "${gw_full#"$a$b"}" ]; then st_ok "a static pass that is taken over does not leave gate wiring out"
    else st_bad "gate wiring after a noted --static pass: $(st_steps wiring-reused)"; fi
    rm -f "$st_repo/.git/.static-passed"
    ST_WIRING=scripts/x.sh st_run full full true true true "gate wiring" wiring-stop
    if [ "$(st_steps wiring-stop)" = "$a$b${machine}gate wiring|" ] && [ "$(st_last wiring-stop)" = "GATE_EXIT 1 HEAD $st_sha" ] \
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
            WF_GATE_SELF_TEST_RUNS="$ST_ROOT/$name.runs"
            ST_PAR_LIST="$(for st_n in "$@"; do printf '%s\tscripts/%s.sh\n' "$st_n" "$st_n"; done)"
            GATE_LOG_DIR="$ST_ROOT/$name.logs"; mkdir -p "$GATE_LOG_DIR"
            GATE_STEP_NO=0; GATE_QUIET_PASSED=0
            if [ -n "$jobs" ]; then WF_GATE_SELF_TEST_JOBS="$jobs"; else unset WF_GATE_SELF_TEST_JOBS; fi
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
    # The run record (WF_GATE_SELF_TEST_RUNS): one line per self-test, each naming its self-test, its worker and a pid.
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

    # 2b. The step file's own cases: the test-only class, the UI selection, the project's scope and the trigger of (w).
    gate_project_self_test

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

    # 2a-2. The static pass (W3): st_run's scratch repository, a --static run and then a full one. st_pair runs both, with
    # a command between them, and prints `reused` when the full run skipped (a) and (b), else `ran`.
    local sp_steps
    st_git_repo() { git -C "$st_repo" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
    st_pair() { # st_pair <name> <command between> [<decision> <c1> of the full run]
        st_run static full true true true - "$1-static"
        eval "$2"
        st_run full "${3:-full}" "${4:-true}" true true - "$1"
        sp_steps="$(st_steps "$1")"
        case "$sp_steps" in "$first|"*) echo ran ;; *) echo reused ;; esac
    }
    local sp_note="$st_repo/.git/.static-passed" sp_got sp_name sp_between
    st_sp_logs() { cut -d' ' -f4 "$sp_note"; } # the log folder the note names
    rm -f "$sp_note"
    sp_got="$(st_pair sp-same :)"
    if [ "$sp_got" = reused ] && [ "$(st_steps sp-same)" = "${full#"$a$b"}" ] && [ "$(st_last sp-same)" = "GATE_EXIT 0 HEAD $st_sha" ] \
        && [ -e "$st_repo/.git/.pre-push-check-passed" ] && grep -q '^    skipped: --static passed for this commit and scope at ' "$ST_ROOT/sp-same.out"; then
        st_ok "after a --static pass of the same commit and scope the full gate starts at the long steps, says so and records its pass"
    else st_bad "after a --static pass: $sp_got, $(st_steps sp-same), $(st_last sp-same)"; fi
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
    if [ "$(st_pair sp-scope : full false)" = ran ]; then st_ok "another condition of the project: the full gate runs every check"
    else st_bad "another condition of the project was taken as the same"; fi
    if [ "$(st_pair sp-light : light true)" = ran ]; then st_ok "another decision: the full gate runs every check"
    else st_bad "another decision was taken as the same"; fi
    if [ "$(tail -n 1 "$ST_ROOT/static.logs/static-exit.log" 2>/dev/null)" = "STATIC_EXIT 0 HEAD $st_sha" ] \
        && [ "$(tail -n 1 "$ST_ROOT/static-stop.logs/static-exit.log" 2>/dev/null)" = "STATIC_EXIT 1 HEAD $st_sha" ] \
        && [ ! -e "$ST_ROOT/order.logs/static-exit.log" ]; then
        st_ok "a --static run keeps its last line in its log folder, green or red, and a full run writes none"
    else st_bad "static-exit.log: pass '$(cat "$ST_ROOT/static.logs/static-exit.log" 2>&1)', stop '$(cat "$ST_ROOT/static-stop.logs/static-exit.log" 2>&1)'"; fi
    st_run static full true true true - sp-first
    st_run static full true true true "$static_last" sp-failed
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
    if [ "$rn_got" = "$long_1" ] && [ ! -e "$rn_note" ]; then st_ok "the running note is there from the first long step and gone after a pass"
    else st_bad "the running note of a pass: first seen at '$rn_got', left: $(cat "$rn_note" 2>/dev/null)"; fi
    rn_got="$(st_running rn-red full full true true true "$long_last" rn-red)"
    if [ "$rn_got" = "$long_1" ] && [ ! -e "$rn_note" ]; then st_ok "a red gate removes its running note"
    else st_bad "the running note of a red gate: '$rn_got', left: $(cat "$rn_note" 2>/dev/null)"; fi
    if [ "$(ST_WIRING=scripts/x.sh st_running rn-wiring full full true true true - rn-wiring)" = "$long_1" ] \
        && [ "$(ST_WIRING=scripts/x.sh st_running rn-wiring-red full full true true true "gate wiring" rn-wiring-red)" = never ]; then
        st_ok "gate wiring runs before the running note is written, and a failed one never writes it"
    else st_bad "the running note was there during gate wiring, or after a failed one"; fi
    if [ "$(st_running rn-cheap full full true true true "$static_last" rn-cheap)" = never ]; then st_ok "a gate that fails a cheap check never writes a running note"
    else st_bad "a gate that failed '$static_last' wrote a running note"; fi
    if [ "$(st_running rn-narrowed full full true false false - rn-narrowed "" "" true "" "gate without the UI suites")" = never ] \
        && [ "$(st_running rn-light full light false false false - rn-light)" = never ] \
        && [ "$(st_running rn-static static full true true true - rn-static)" = never ]; then
        st_ok "a narrowed pass, a light diff and --static write no running note"
    else st_bad "a narrowed pass, a light diff or --static wrote a running note"; fi
    rm -f "$st_repo/.git/.static-passed"

    # 2a-4. The settings check (D6 of docs/epics/neutral-workflow.md): settings that could not be read at load end every path
    # red with their reason after (a) and (b), or their noted pass, before any later step and before any note or record,
    # also when no step caught them (here every step passes, as a step that is skipped or does not check them would).
    local sx_reason="config/workflow/project.json: malformed JSON: planted"
    # sx_expect <name> <steps wanted> <last word: GATE_EXIT or STATIC_EXIT>: the run <name> ended at the settings check.
    sx_expect() {
        if [ "$(st_steps "$1")" = "$2" ] && [ "$(cat "$ST_ROOT/$1.rc")" = 1 ] && [ "$(st_last "$1")" = "$3 1 HEAD $st_sha" ] \
            && grep -qxF "      !!  $sx_reason" "$ST_ROOT/$1.out" \
            && grep -qxF "Gate stopped after \"$GATE_SETTINGS_CHECK\". Fix it and run the gate again. Do not push." "$ST_ROOT/$1.out" \
            && [ ! -e "$st_repo/.git/.gate-passed-heads" ] && [ ! -e "$rn_note" ] && ! grep -qF 'All required checks' "$ST_ROOT/$1.out"; then
            st_ok "settings that cannot be read end the run red at the settings check: $1"
        else st_bad "settings that cannot be read ($1): steps $(st_steps "$1"), rc $(cat "$ST_ROOT/$1.rc"), $(tail -n 4 "$ST_ROOT/$1.out" | tr '\n' '/')"; fi
    }
    if ! grep -qF "$GATE_SETTINGS_CHECK" "$ST_ROOT/order.out"; then st_ok "readable settings: no settings check line"
    else st_bad "readable settings, and still a settings check line: $(grep -F "$GATE_SETTINGS_CHECK" "$ST_ROOT/order.out")"; fi
    rm -f "$st_repo/.git/.static-passed" "$rn_note"
    ST_SETTINGS_PROBLEM="$sx_reason" st_run full full true true true - sx-full
    sx_expect sx-full "$a$b" GATE_EXIT
    ST_SETTINGS_PROBLEM="$sx_reason" ST_WIRING=scripts/x.sh st_run full full true true true - sx-full-wiring
    sx_expect sx-full-wiring "$a$b" GATE_EXIT
    ST_SETTINGS_PROBLEM="$sx_reason" st_run static full true true true - sx-static
    sx_expect sx-static "$a$b" STATIC_EXIT
    ST_SETTINGS_PROBLEM="$sx_reason" st_run full light false false false - sx-light
    sx_expect sx-light "$a" GATE_EXIT
    if [ ! -e "$st_repo/.git/.static-passed" ] && [ ! -e "$st_repo/.git/.pre-push-check-passed" ]; then
        st_ok "settings that cannot be read: no static note and no push marker"
    else st_bad "settings that cannot be read left a static note or a push marker"; fi
    # A narrowed run (it starts with the push marker of an earlier run in place): no .gate-passed-heads line.
    ST_SETTINGS_PROBLEM="$sx_reason" st_run full full true false false - sx-narrowed "" "" true "" "gate without the UI suites"
    sx_expect sx-narrowed "$a$b" GATE_EXIT
    # A full gate that takes a --static pass of the same commit over (that pass read the settings; they cannot be read now).
    st_run static full true true true - sx-reused-static
    ST_SETTINGS_PROBLEM="$sx_reason" st_run full full true true true - sx-reused
    sx_expect sx-reused "" GATE_EXIT
    if grep -q '^    skipped: --static passed for this commit and scope at ' "$ST_ROOT/sx-reused.out" && [ ! -e "$st_repo/.git/.pre-push-check-passed" ]; then
        st_ok "settings that cannot be read: a full gate that took the static pass over ends red too, with no push marker"
    else st_bad "settings that cannot be read, a static pass taken over: $(head -n 4 "$ST_ROOT/sx-reused.out" | tr '\n' '/')"; fi
    rm -f "$st_repo/.git/.static-passed" "$st_repo/.git/.pre-push-check-passed"

    # 2d-2. The UI risk of an epic subtask (W1 of docs/epics/workflow-speed-and-rules.md), with the real detection in a
    # scratch repository that holds a plan: only `ui_risk: none`, for the subtask and for its gate_with, turns both UI
    # suites off and narrows the pass. Everything unclear, the integration branch and an ordinary branch keep them.
    local rk="$ST_ROOT/risk" rk_got
    rk_git() { git -C "$rk" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
    # rk_decide <branch>: `<one's UI suite runs>|<two's UI suite runs>|<narrowed>|<note>`
    rk_decide() {
        rk_git switch -q "$1" || return 1
        (
            REPO_ROOT="$rk"; BASE_REF="$(rk_git rev-parse main)"
            GATE_UI_PLATFORMS="one two"; GATE_NARROWED=false; GATE_NARROWED_KIND="test-only class"; DECISION=full
            gate_project_conditions() { echo "$GATE_UI_PLATFORMS" > "$ST_ROOT/risk.conditions"; }
            gate_test_scope_base
            gate_conditions_then_ui_risk
            echo "$(gate_ui_due one && echo true || echo false)|$(gate_ui_due two && echo true || echo false)|$GATE_NARROWED|$UI_RISK_NOTE"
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
        if [ "$(cat "$ST_ROOT/risk.conditions")" = "one two" ]; then st_ok "without the UI suites the build steps that they need still run: the project decides before the plan turns the suites off"
        else st_bad "the project's conditions did not see the UI suites: $rk_got"; fi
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
        # The basic UI tests (gate_ui_basic). ub_decide <branch> <answer> [<exit> [<assignments>]]: `<GATE_UI_BASIC, one line>|
        # <the base the classifier got>`; the assignments change the good state.
        local ub_good ub_got ub_name ub_edit ub_answer
        ub_good='basic'$'\n''one: a.B'$'\n''one: a.C'$'\n''two: t/D'$'\n''x.sh  (basic)'
        ub_decide() {
            rk_git switch -q "$1" || return 1
            rm -f "$ST_ROOT/basic.base"
            (
                REPO_ROOT="$rk"; BASE_REF=0123456789abcdef; GATE_PLATFORMS="one two"; GATE_UI_PLATFORMS="one two"
                DECISION=full; UI_SCOPE=both; GATE_SUBTASK_LABEL=""; GATE_SETTINGS_PROBLEM=""
                ST_ANSWER="$2"; ST_ANSWER_RC="${3:-0}"
                eval "${4:-}"
                gate_classify_ui_basic() { echo "$1" > "$ST_ROOT/basic.base"; printf '%s\n' "$ST_ANSWER"; return "$ST_ANSWER_RC"; }
                gate_ui_basic
                echo "$(tr '\n' ',' <<< "$GATE_UI_BASIC")|$(cat "$ST_ROOT/basic.base" 2>/dev/null)|${UI_BASIC_NOTE:+note}|$(gate_ui_basic_tests one | tr '\n' ' ')"
            )
        }
        ub_got="$(ub_decide chore/plain "$ub_good")"
        if [ "$ub_got" = "one: a.B,one: a.C,two: t/D,|0123456789abcdef|note|a.B a.C " ]; then
            st_ok "basic UI tests: an ordinary branch with only the gate's own files gets the named tests of every platform"
        else st_bad "basic UI tests, a good answer: $ub_got"; fi
        ub_got="$(ub_decide feature/epic/demo "$ub_good")"
        if [ "$ub_got" = ",|||" ]; then st_ok "basic UI tests: an epic's integration branch runs the full suites"
        else st_bad "basic UI tests on an integration branch: $ub_got"; fi
        while IFS='=' read -r ub_name ub_edit; do
            ub_got="$(ub_decide chore/plain "$ub_good" 0 "${ub_edit//:=/=}")"
            if [ "$ub_got" = ",|||" ]; then st_ok "the full suites, the classifier is not asked: $ub_name"
            else st_bad "basic UI tests, $ub_name: $ub_got"; fi
        done <<'CASES'
an epic subtask=GATE_SUBTASK_LABEL:=x
one platform's scope=UI_SCOPE:=one
a suite that is not due=GATE_UI_PLATFORMS:=one
a light diff=DECISION:=light
settings that cannot be read=GATE_SETTINGS_PROBLEM:=x
no merge-base=BASE_REF:=HEAD~1
CASES
        for ub_answer in "full"$'\n'"x.sh  (full)" "basic" "" "Basic${ub_good#basic}" "basic"$'\n'"one: a.B" "basic"$'\n'"one: a.B"$'\n'"two: " \
            "basic"$'\n'"one: a.B;rm -rf x"$'\n'"two: t/D" "basic"$'\n'"one: a.B"$'\n'"two: -t/D" "basic"$'\n'"one: a.B"$'\n'"three: t/D"; do
            ub_got="$(ub_decide chore/plain "$ub_answer")"
            if [ "$ub_got" = ",|0123456789abcdef||" ]; then st_ok "not basic, the full suites: '$(tr '\n' '/' <<< "$ub_answer")'"
            else st_bad "a full or malformed --ui-basic answer '$(tr '\n' '/' <<< "$ub_answer")' gave: $ub_got"; fi
        done
        ub_got="$(ub_decide chore/plain "$ub_good" 1)"
        if [ "$ub_got" = ",|0123456789abcdef||" ]; then st_ok "a classifier error is the full suites, whatever it printed"
        else st_bad "basic UI tests, a classifier error: $ub_got"; fi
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
    # 2d-4. The engine with the step file of another project, whole and broken.
    gate_other_project_self_test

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
        bash "$GATE_SCRIPTS_DIR/pre-push-check.sh" $args >/dev/null 2>&1; rc=$?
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

# The project's settings and steps, before the lock too: a gate that cannot know its steps waits for nobody.
gate_load_project || exit 1

# One heavy run (a build tool, this gate) at a time on this machine: start again under
# scripts/heavy-run.sh, which waits while another heavy run is going. Inside it WF_HEAVY_RUN_HELD
# names the live holder and the gate goes on; the build steps below are covered by it.
# --static goes through the same lock.
if ! { [ -n "${WF_HEAVY_RUN_HELD:-}" ] && kill -0 "$WF_HEAVY_RUN_HELD" 2>/dev/null; }; then
    exec "$GATE_SCRIPTS_DIR/heavy-run.sh" "$GATE_SCRIPTS_DIR/pre-push-check.sh" "$@"
fi

# Remove secret-looking variables (deny list in scripts/scrub-env.sh) from the gate's own
# environment before any step runs: a build tool can log the environment of the scripts it starts,
# and no step needs a token. Fail closed: if the file cannot be
# sourced or a matching variable cannot be removed, the gate stops.
if ! source "$GATE_SCRIPTS_DIR/scrub-env.sh" || ! scrub_secret_env; then
    echo "!!  could not remove secret-looking variables from the environment (scripts/scrub-env.sh)"
    echo "Gate stopped before any step. Do not push."
    exit 1
fi

# A shallow clone has no merge-base with origin/main and no history before its boundary, so every base-compared
# step below would be wrong: stop before any of them. Passes in CI (GITHUB_ACTIONS=true), whose checkout is shallow.
if ! "$GATE_SCRIPTS_DIR/check-full-clone.sh"; then
    echo "Gate stopped before any step. Do not push."
    exit 1
fi

GATE_LOG_ROOT="$(gate_log_root)"
GATE_LOG_DIR="$GATE_LOG_ROOT/$(date +%Y%m%d-%H%M%S)-$$"
if ! mkdir -p "$GATE_LOG_DIR" 2>/dev/null; then
    echo "!!  cannot create the log directory $GATE_LOG_DIR"
    echo "Gate stopped before any step. Do not push."
    exit 1
fi
# Runs older than 3 days go (only run directories of this root: see prune_gate_logs).
prune_gate_logs "$GATE_LOG_ROOT"

# What the project's steps need; a function that fails has said why.
gate_project_start || exit 1

# The branch's changed files, and what they mean for the project's own scope.
gate_read_changes
gate_decide gate_project_scope

# --- Decide scope: may the heavy steps be skipped? ---
# scripts/classify-changes.sh decides it, the same script as CI. "light" (no changed file can affect
# a build or its tests: its allowlist, minus its heavy scripts) skips the build and test steps; anything else,
# including a missing merge-base or an error from the script, is "full".
DECISION=full
if [ "$BASE_REF" = HEAD~1 ]; then
    CLASSIFICATION="$(printf 'full\n(no file list: no merge-base with origin/main)')"
else
    CLASSIFICATION="$("$GATE_SCRIPTS_DIR/classify-changes.sh" --base "$BASE_REF" 2>&1)"
    if [ $? -eq 0 ] && [ "${CLASSIFICATION%%$'\n'*}" = light ]; then
        DECISION=light
    fi
fi

# --- Decide scope: is every changed file a test source (test-only)? ---
# Only when the decision is full: light stays light. scripts/classify-changes.sh --test-scope decides, from the
# integration tip for an epic subtask and from the merge-base with origin/main otherwise (gate_test_scope_base), as the
# project's scope and the UI scope are (gate_subtask_scope); every base-compared check keeps BASE_REF. Fail-safe: no merge-base, an error of the
# classifier or an answer gate_read_test_scope does not accept leaves the decision full.
TEST_SCOPE_OUT=""
TEST_SCOPE_BASE="$BASE_REF"
GATE_SUBTASK_LABEL=""
GATE_SUBTASK_NOTE=""
GATE_NARROWED=false
if [ "$DECISION" = full ] && [ "$BASE_REF" != HEAD~1 ]; then
    gate_test_scope_base
    if TEST_SCOPE_OUT="$("$GATE_SCRIPTS_DIR/classify-changes.sh" --test-scope --base "$TEST_SCOPE_BASE" 2>&1)" \
        && gate_read_test_scope "$TEST_SCOPE_OUT"; then
        DECISION=test-only
        if [ -n "$GATE_SUBTASK_LABEL" ]; then
            GATE_NARROWED=true
        fi
    fi
fi

# Which platform's UI tests this branch needs: the classifier decides (`--ui-scope`: the id of a platform of the settings,
# none, or both for every platform). The full suite of each runs, never a single test. Fail-safe:
# no merge-base, an error or an answer that is none of these is `both`, and so are settings that cannot be read.
# An epic subtask is compared with its integration tip, every other branch with the merge-base (gate_subtask_scope).
gate_subtask_scope
UI_SCOPE=both
if [ "$BASE_REF" != HEAD~1 ] && [ -z "$GATE_SETTINGS_PROBLEM" ] && UI_SCOPE_OUT="$("$GATE_SCRIPTS_DIR/classify-changes.sh" --ui-scope --base "$UI_SCOPE_BASE" 2>&1)"; then
    for platform in $GATE_PLATFORMS none; do
        if [ "${UI_SCOPE_OUT%%$'\n'*}" = "ui-scope: $platform" ]; then UI_SCOPE="$platform"; fi
    done
fi
GATE_UI_PLATFORMS=""
if [ "$DECISION" = full ]; then
    case "$UI_SCOPE" in
        both) GATE_UI_PLATFORMS="$GATE_PLATFORMS" ;;
        none) ;;
        *) GATE_UI_PLATFORMS="$UI_SCOPE" ;;
    esac
fi

# What else the project decides from this, and the plan's word on the UI suites of an epic subtask.
GATE_NARROWED_KIND="test-only class"
gate_conditions_then_ui_risk

# The UI selection (gate_ui_select): only when that UI suite runs; the full suite otherwise.
GATE_UI_CLASSES=""
UI_SELECT_BASE=""
UI_SELECT_OUT=""
UI_SELECT_NOTE=""
gate_ui_select

# The basic UI tests of a diff with only the gate's own files (gate_ui_basic); the full suites otherwise.
GATE_UI_BASIC=""
UI_BASIC_OUT=""
UI_BASIC_NOTE=""
gate_ui_basic

# Each platform and whether its UI suite runs, for the report.
UI_DUE_TEXT=""
for platform in $GATE_PLATFORMS; do
    if gate_ui_due "$platform"; then due=true; else due=false; fi
    UI_DUE_TEXT="$UI_DUE_TEXT${UI_DUE_TEXT:+, }$(gate_platform_label "$platform"): $due"
done

echo "Changed files since $BASE_REF:"
echo "$CHANGED_FILES" | sed 's/^/  /'
gate_decide gate_scope_report
echo "UI tests required: $UI_SCOPE (${UI_DUE_TEXT:-no platform}), compared with ${UI_SCOPE_BASE:0:12}"
[ "$GATE_MODE" = static ] && echo "Mode: --static (repo checks, self-tests and static checks only; not a gate pass)"
if [ -n "$GATE_SETTINGS_PROBLEM" ]; then
    echo "Settings: $GATE_SETTINGS_PROBLEM"
    echo "    every platform counts and the logs go to $GATE_LOG_ROOT; this run ends red at the step that checks the"
    echo "    settings, or at the $GATE_SETTINGS_CHECK after the static checks. Do not push."
fi
echo

# Report only: how the classifier sees this branch's diff. Never stops the gate.
echo "==> protected-path classification of this branch (report only, never fails the gate)"
"$GATE_SCRIPTS_DIR/check-protected-paths.sh" --base "$BASE_REF" 2>&1 | sed 's/^/    /' || true

# Report only: the project's own reports on this branch.
gate_decide gate_branch_reports

# Report only: the change classification above and the files behind it. Never stops the gate.
echo "==> change classification of this branch (report only, never fails the gate): $DECISION"
echo "$CLASSIFICATION" | tail -n +2 | sed 's/^/    /'
if [ "$DECISION" = light ]; then
    echo "    $GATE_LIGHT_TEXT"
fi
if [ -n "$GATE_SUBTASK_NOTE" ]; then
    echo "==> test-only classification (report only): ${TEST_SCOPE_OUT%%$'\n'*}, base $TEST_SCOPE_BASE"
    echo "    $GATE_SUBTASK_NOTE"
    echo "$TEST_SCOPE_OUT" | tail -n +2 | sed 's/^/    /'
fi
if [ "$DECISION" = test-only ]; then
    gate_decide gate_test_only_report
    if [ "$GATE_NARROWED" = true ]; then
        # No script path in this block: the project's checks that read the gate as text read its DECISION blocks.
        echo "    narrowed subtask pass: recorded for the epic merge step, no push marker"
    fi
fi
if [ -n "$UI_RISK_NOTE" ]; then
    echo "==> UI suites of this epic subtask (docs/epics plan, ui_risk)"
    echo "    $UI_RISK_NOTE"
fi
if [ -n "$UI_BASIC_NOTE" ]; then
    echo "==> basic UI tests, base $BASE_REF"
    echo "    $UI_BASIC_NOTE"
    echo "$UI_BASIC_OUT" | tail -n +2 | sed 's/^/    /'
fi
# Report only: the UI selection and the paths behind it (gate_ui_select), whenever that UI suite runs.
if [ -n "$UI_SELECT_NOTE" ]; then
    if [ -n "$GATE_UI_CLASSES" ]; then
        echo "==> $GATE_UI_SELECT_LABEL UI selection (report only): select, base $UI_SELECT_BASE"
    else
        echo "==> $GATE_UI_SELECT_LABEL UI selection (report only): the full suite"
    fi
    echo "    $UI_SELECT_NOTE"
    if [ -n "$UI_SELECT_OUT" ]; then
        echo "$UI_SELECT_OUT" | tail -n +2 | sed 's/^/    /'
    fi
fi

gate_run_sequence
