#!/usr/bin/env bash
# The full UI run on main: every platform's whole UI suites on the current `origin/main`, outside any PR. The
# gate runs the suites of the platforms a branch touches; this run catches what a merge of several PRs, or a
# change the gate's scope map missed, can break. It is decided by this script, not by memory:
#
#   scripts/main-ui-run.sh --auto           run when due, else print why not (the form the agent loop calls)
#   scripts/main-ui-run.sh --due            exit 0 and `DUE <reason>`, exit 3 and `NOT_DUE <reason>`
#   scripts/main-ui-run.sh --status         the last full run and whether one is due for origin/main, from any
#                                           branch (never fails the caller)
#   scripts/main-ui-run.sh --state-file     print the path of the state file
#   scripts/main-ui-run.sh --run            run now, due or not ("What is not run again" below holds here too)
#   scripts/main-ui-run.sh --release        before a release: run when due, then exit 0 only when the full run
#                                           of the current main is green
#   scripts/main-ui-run.sh --self-test
#
# When it is due (owner decision of 2026-11-15, step 3):
#   - the queue has become empty and main has code changes since the last full run, or no run is recorded;
#     `--auto` is what agent-loop (section 9) runs at the queue's `DONE`, and `--status` is a line of the
#     start of every task, so a run that was due when a session ended is not forgotten;
#   - before every release (`--release`; nothing in this repository releases yet, so a release step has to call it).
# "Code changes" is the classifier's answer (`scripts/classify-changes.sh --ui-scope --base <last SHA>`): anything
# but `none` (docs, skills, tooling scripts and workflow files) is due. The SHA of the last full run, its result and the result of
# each platform are kept in ${WF_MAIN_UI_STATE:-<state_dir>/keep-main-ui-last-run}, one line, red runs included (the
# `keep-` prefix is what scripts/dev/clean-agent-workspace.sh does not delete): main
# at a red run's SHA is not run again (it is the queue's entry now), and the next merge makes a run due. The line is
# `<sha> <green|red> <time>` and one `<platform id>=<pass|fail|none>` per platform; `none` is a platform without a suite.
#
# The project is the repository of the current directory. Its settings (config/workflow/project.json, read with
# scripts/lib/project-config.sh) give the platforms and their suites (`ui_suites`: label, command, limit key, log suffix),
# `state_dir`, and `workspace`, where the logs go.
#
# What is not run again (owner decision of 2026-12-25): the first suite of a platform, when the gate of the last merged pull
# request ran the whole of it and passed, and main's files are identical to the files it tested. The script decides it from
# the gate's own records, and every one of these must hold, or the suite runs:
#   - the last record of the suite (`scripts/ui-flake.sh --last`) is a pass of the gate, of the full suite, not of a selection;
#   - the tree in that record is the tree of main's commit, and of the commit the record names;
#   - that commit contains main's previous commit, so it is the last merged change and not an older one with the same files;
#   - the whole gate passed on that commit (`.gate-passed-heads` in the git dir, which scripts/pre-push-check.sh writes).
# A platform's later suites (the Release smoke test) are not in the gate, so they always run. It holds for every option that
# runs. A suite that is not run again counts as pass; the output says so, and so does the last field of the state line,
# `by-gate=<platform id>[,<platform id>]@<short sha>`, which is there only then.
#
# A red suite says why (entry 427): `fail (test failure)`, `fail (time limit after all <n> tests passed)` or `fail (time
# limit, tests still running or not known)`, in its own line, in the run's last line and in the queue entry. All three are
# red. The flake record names the suite (scripts/ui-flake.sh `--suite`), so a pass is compared with the same suite only.
#
# A run needs the clone on a clean `main` that equals `origin/main` (the git-ignored secrets files live in this clone),
# fetches first, runs every suite of the settings (but what is not run again) in their order (a suite can be one that runs here and not in the per-PR
# gate: the Release-configuration smoke test of an app, owner decision of 2026-12-08)
# under heavy-run and the gate's time limits (config/ui-test-limits.properties, the line of the suite's limit key), runs all of them even when one is red, and has no retry: red is red
# (the project's testing skill, project-profile). A platform's result is pass only when all its suites passed. A red run
# keeps its logs (<workspace>/keep-main-ui-<sha>-<log suffix>.log) and adds the entry
# `main-ui-red-<sha>` (bugfix/ branch, agent) to the queue, where it is the first entry because the queue is empty
# when the run happens; it says what failed and that a flake is logged in CI_FLAKES.md, not retried.
#
# A red first suite of a platform also asks scripts/ui-selection-misses.sh whether a pull request merged since the last green
# full run had left the failed test out of its gate (owner decision of 2026-12-23). Its answer, "missed by the selection" with
# the pull request, is printed and is part of the queue entry. The commit of the last green run is in `<state file>.green`.
#
# A project without any UI suite never has a run due: `--due` and `--auto` say NOT_DUE with that reason, `--release` says
# that there is no UI run to wait for (exit 0), `--run` runs nothing and exits 2, and no state is written.
#
# Settings that cannot be read: every option exits 2 and names the file (`UNKNOWN <reason>` where a decision is asked
# for), so nothing is NOT_DUE, green or released; only --status, which never fails its caller, says UNKNOWN and exits 0.
#
# Exit: 0 (green, or not due for --auto), 1 (red, or --release without a green run), 2 (the clone is not on a
# clean, synced main, unreadable settings, or an environment problem), 3 (--due: not due).
# Bash 3.2 compatible.
set -uo pipefail

SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(dirname "$SELF")"
READER="$SCRIPT_DIR/lib/project-config.sh"
STATE="${WF_MAIN_UI_STATE:-}"
LOG_DIR="${WF_MAIN_UI_LOG_DIR:-}"
# Set by read_settings:
ROOT=""                # the project
LIMITS=""              # the gate's limits, their one source of truth
PLATFORMS=""           # one per line: <id><TAB><label><TAB><build job>
SUITES=""              # one per line, in the order of the settings: <id><TAB><label><TAB><limit key><TAB><log suffix><TAB><command word>...
SETTINGS_PROBLEM=""    # why the settings cannot be used

die() { echo "main-ui-run: $*" >&2; exit 2; }

# read_settings: returns 1 with SETTINGS_PROBLEM set when the project's settings cannot be used.
read_settings() {
    local why state workspace
    # shellcheck source=/dev/null
    if ! { [ -f "$READER" ] && . "$READER" && project_config_load && state="$(project_config_get state_dir)" \
        && workspace="$(project_config_get workspace)" && PLATFORMS="$(project_config_platforms)" \
        && SUITES="$(project_config_list ui_suites)"; } 2>/dev/null; then
        why="${PROJECT_CONFIG_REASON:-$READER cannot be read}"
        SETTINGS_PROBLEM="the project's settings (config/workflow/project.json) cannot be used: ${why#config/workflow/project.json: }"
        return 1
    fi
    ROOT="$PROJECT_CONFIG_ROOT"
    LIMITS="$ROOT/config/ui-test-limits.properties"
    STATE="${STATE:-$state/keep-main-ui-last-run}"
    LOG_DIR="${LOG_DIR:-$workspace}"
}

# Prints the integer limit NAME of $LIMITS, or nothing when it is missing or not an integer.
ui_test_limit() { sed -n "s/^$1=\([0-9][0-9]*\)\$/\1/p" "$LIMITS" 2>/dev/null; }

short() { printf '%s' "${1:0:8}"; }

# Prints a reason and returns 1 unless the clone is on a clean main that equals origin/main (after a fetch).
require_synced_main() {
    local branch
    git -C "$ROOT" fetch -q origin main 2>/dev/null || { SYNC_PROBLEM="git fetch origin main failed"; return 1; }
    branch="$(git -C "$ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null)"
    [ "$branch" = main ] || { SYNC_PROBLEM="the clone is on '$branch', not on main"; return 1; }
    [ -z "$(git -C "$ROOT" status --porcelain 2>/dev/null)" ] || { SYNC_PROBLEM="the working tree is not clean"; return 1; }
    [ "$(git -C "$ROOT" rev-parse HEAD)" = "$(git -C "$ROOT" rev-parse origin/main)" ] \
        || { SYNC_PROBLEM="main is not at origin/main (git pull --ff-only)"; return 1; }
    return 0
}

read_state() { # sets LAST_SHA, LAST_RESULT, LAST_TIME, LAST_PLATFORMS (empty when there is no state)
    LAST_SHA=""; LAST_RESULT=""; LAST_TIME=""; LAST_PLATFORMS=""
    [ -f "$STATE" ] || return 0
    read -r LAST_SHA LAST_RESULT LAST_TIME LAST_PLATFORMS < "$STATE" || true
}

# Decides whether a run is due. Prints `DUE <reason>` or `NOT_DUE <reason>`; returns 0, 3, or 2. Without an argument it
# needs a synced main and judges HEAD (what --auto, --due and --release then run). With `--origin` (what --status uses)
# it fetches and judges origin/main itself, whatever branch the clone is on and however its tree is, so the line of a
# report written on a task's branch can be read (entry 462).
decide() {
    local head scope line
    local -a changed
    if [ -n "$SETTINGS_PROBLEM" ]; then echo "UNKNOWN $SETTINGS_PROBLEM"; return 2; fi
    if [ -z "$SUITES" ]; then echo "NOT_DUE the project's settings have no UI suite"; return 3; fi
    if [ "${1:-}" = --origin ]; then
        git -C "$ROOT" fetch -q origin main 2>/dev/null || { echo "UNKNOWN git fetch origin main failed"; return 2; }
        head="$(git -C "$ROOT" rev-parse --verify -q origin/main)" || { echo "UNKNOWN origin/main cannot be read"; return 2; }
    else
        require_synced_main || { echo "UNKNOWN $SYNC_PROBLEM"; return 2; }
        head="$(git -C "$ROOT" rev-parse HEAD)"
    fi
    read_state
    if [ -z "$LAST_SHA" ]; then echo "DUE no full run is recorded"; return 0; fi
    if [ "$LAST_SHA" = "$head" ]; then
        echo "NOT_DUE main is at the last full run ($(short "$head"), $LAST_RESULT)"
        return 3
    fi
    if ! git -C "$ROOT" cat-file -e "$LAST_SHA^{commit}" 2>/dev/null; then
        echo "DUE the last full run's commit $(short "$LAST_SHA") is not in this clone"
        return 0
    fi
    if [ "${1:-}" = --origin ]; then
        # The files from the last run to origin/main, as --base would list them up to HEAD.
        changed=()
        while IFS= read -r line; do changed+=("$line"); done \
            < <(git -C "$ROOT" diff --name-only --no-renames "$LAST_SHA" "$head" 2>/dev/null)
        scope="$("$SCRIPT_DIR/classify-changes.sh" --root "$ROOT" --ui-scope --files ${changed[@]+"${changed[@]}"} 2>/dev/null | head -n 1)"
    else
        scope="$("$SCRIPT_DIR/classify-changes.sh" --root "$ROOT" --ui-scope --base "$LAST_SHA" 2>/dev/null | head -n 1)"
    fi
    case "$scope" in
        'ui-scope: none')
            echo "NOT_DUE only docs, skills, tooling scripts and workflow files changed since the last full run ($(short "$LAST_SHA"), $LAST_RESULT)"
            return 3 ;;
        'ui-scope: '*)
            echo "DUE code changed since the last full run ($(short "$LAST_SHA"), $LAST_RESULT): $scope"
            return 0 ;;
        *)
            echo "DUE the classifier gave no ui-scope since $(short "$LAST_SHA")"
            return 0 ;;
    esac
}

# failure_kind <status> <log>: why a suite is red (entry 427). 124 is run-limited.sh's time limit; whether every test
# had passed by then is read from the log's summary of the whole run, XCTest's `Test Suite 'All tests' passed` (or
# 'Selected tests') and the `Executed <n> tests, with 0 failures` line under it; a class's own summary line does not count.
# A log without that summary (the Android suite prints none of the whole run) is "still running or not known". Every
# kind is a failure: red stays red.
failure_kind() {
    local n=""
    if [ "$1" != 124 ]; then echo "test failure"; return 0; fi
    n="$(awk '/^Test Suite .(All tests|Selected tests). passed/ { whole = 1; next }
        whole && match($0, /Executed [0-9]+ tests?, with 0 failures/) { split(substr($0, RSTART, RLENGTH), w, " "); print w[2]; exit }' "$2" 2>/dev/null)"
    if [ -n "$n" ]; then echo "time limit after all $n tests passed"; else echo "time limit, tests still running or not known"; fi
}

# gate_covers <platform id>: 0 with COVERED_SHA set when the gate's recorded pass covers the platform's first suite on main's
# HEAD (the conditions are in the header). Anything missing, unreadable or different is a no.
gate_covers() {
    local line sha platform result context scope suite tree passed _
    COVERED_SHA=""
    line="$(cd "$ROOT" && "$SCRIPT_DIR/ui-flake.sh" --last --platform "$1" 2>/dev/null)" && [ -n "$line" ] || return 1
    IFS=$'\t' read -r _ sha platform result context _ scope suite tree <<< "$line"
    [ "$platform $result $context $scope $suite" = "$1 pass gate full -" ] || return 1
    [[ "$sha" =~ ^[0-9a-f]{40}$ && "$tree" =~ ^[0-9a-f]{40}$ ]] || return 1
    [ "$(git -C "$ROOT" rev-parse --verify -q 'HEAD^{tree}')" = "$tree" ] || return 1
    [ "$(git -C "$ROOT" rev-parse --verify -q "$sha^{tree}" 2>/dev/null)" = "$tree" ] || return 1
    git -C "$ROOT" merge-base --is-ancestor 'HEAD^1' "$sha" 2>/dev/null || return 1
    passed="$(git -C "$ROOT" rev-parse --path-format=absolute --git-path .gate-passed-heads 2>/dev/null)" || return 1
    grep -qxF -- "$sha" "$passed" 2>/dev/null || return 1
    COVERED_SHA="$sha"
}

run_suite() { # <platform id> <label> <limit> <logfile> <suite name, or - for the platform's first> <command> [<argument>...]: prints pass or fail (<kind>)
    local platform="$1" label="$2" limit="$3" log="$4" suite="$5" command="$6" status kind
    shift 6
    echo "main-ui-run: $label ..." >&2
    "$SCRIPT_DIR/heavy-run.sh" "$SCRIPT_DIR/run-limited.sh" "$limit" "$ROOT/$command" "$@" >"$log" 2>&1
    status=$?
    # Recorded by scripts/ui-flake.sh, per suite: a red that goes green later with no related change is a local flake.
    if [ -x "$SCRIPT_DIR/ui-flake.sh" ]; then
        "$SCRIPT_DIR/ui-flake.sh" --record --platform "$platform" --suite "$suite" \
            --result "$([ "$status" -eq 0 ] && echo pass || echo fail)" --log "$log" --context main >&2 || true
    fi
    if [ "$status" -eq 0 ]; then echo pass; return 0; fi
    kind="$(failure_kind "$status" "$log")"
    echo "fail ($kind)"
    echo "main-ui-run: $label failed: $kind (status $status), log $log" >&2
    return 0
}

# selection_misses <platform id> <log>: what the selection of the per-PR gate missed, as scripts/ui-selection-misses.sh says it.
selection_misses() {
    local since=""
    [ -x "$SCRIPT_DIR/ui-selection-misses.sh" ] || return 0
    [ ! -f "$STATE.green" ] || read -r since < "$STATE.green" || true
    (cd "$ROOT" && "$SCRIPT_DIR/ui-selection-misses.sh" --record --platform "$1" --log "$2" --since "$since" 2>&1) || true
}

add_red_entry() { # <sha> <failed suites, joined with ", "> <every suite with its result, the same> <logs of the failed ones, each after a space> <what the selection missed>
    local sha="$1" failing="$2" results="$3" logs="$4" missed="$5" slug task
    slug="main-ui-red-$(short "$sha" | cut -c1-7)"
    task="$LOG_DIR/task-$slug.md"
    # Each failed suite is named with its own log (a red run keeps all of them; the text points at the failed ones).
    {
        echo "The full UI run on main at $sha is red: $failing ($results)."
        echo
        echo "A suite stopped by its time limit is red like a failing test, whether its tests had all passed by then or"
        echo "not (the kind is in the parentheses above): read its log for why it ran that long before anything else."
        echo
        echo "Logs of the failed suites (kept):$logs."
        echo "Find the cause with the logs and the commits since the previous full run, then fix it, or, when no change of"
        echo "ours explains it, log the failure in CI_FLAKES.md (pr-workflow, \"Flake log\"). No retry of the run to make"
        echo "it green: the rule is the project's testing skill's (project-profile), red is red. A fix is a bugfix/ PR through the gate like any other; its"
        echo "gate runs the UI tests of the platform it touches."
        if [ -n "$missed" ]; then
            echo
            echo "The UI selection of the per-PR gate (scripts/ui-selection-misses.sh):"
            printf '%s\n' "$missed"
            echo "Say it in the report. A missed class joins the list of the feature that broke it, in the fix's PR."
        fi
    } > "$task"
    if "$SCRIPT_DIR/queue/queue.sh" add "$slug" --branch "bugfix/$slug" --kind agent --task "$task" >&2; then
        echo "main-ui-run: queue entry $slug added (the first entry: the queue is empty when this run happens)" >&2
    else
        echo "main-ui-run: could NOT add the queue entry $slug (see above): report the red run and add it by hand" >&2
    fi
}

# The limit keys of the suites, each once, as a message names them: `A`, `A and B`, `A, B and C`. Prints nothing when every
# one has an integer in $LIMITS.
missing_limits() {
    local id label key rest keys="" last="" missing=0
    while IFS=$'\t' read -r id label key rest; do
        [ -n "$(ui_test_limit "$key")" ] || missing=1
        case ", $keys, $last, " in *", $key, "*) continue ;; esac
        keys="$keys${last:+${keys:+, }$last}"
        last="$key"
    done <<< "$SUITES"
    [ "$missing" = 0 ] || echo "${keys:+$keys and }$last"
}

do_run() {
    local sha started result tmpstate keys row id label rest prefix state_line="" said=""
    local covered="" covered_sha="" note
    local missed="" failing="" results="" failed_logs="" kinds="" seen=" " suite passed one i n=0
    local -a suites words ids outcomes logs
    [ -z "$SETTINGS_PROBLEM" ] || die "$SETTINGS_PROBLEM: no run"
    [ -n "$SUITES" ] || die "the project's settings have no UI suite: nothing to run"
    require_synced_main || die "$SYNC_PROBLEM: no run"
    keys="$(missing_limits)"
    [ -z "$keys" ] || die "no integer $keys in $LIMITS: no run"
    sha="$(git -C "$ROOT" rev-parse HEAD)"
    mkdir -p "$LOG_DIR" || die "cannot create $LOG_DIR"
    started="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    prefix="$LOG_DIR/keep-main-ui-$(short "$sha")"
    echo "main-ui-run: full UI run on main at $sha ($started)"
    result=green
    while IFS= read -r row; do suites[n]="$row"; n=$((n + 1)); done <<< "$SUITES"
    for ((i = 0; i < n; i++)); do
        # <id> <label> <limit key> <log suffix> <command word>...; no field is ever empty.
        IFS=$'\t' read -r -a words <<< "${suites[i]}"
        ids[i]="${words[0]}"
        label="${words[1]}"
        logs[i]="$prefix-${words[3]}.log"
        # The platform's first suite is `-` for the flake history (the gate runs it); a later one is named by its log suffix.
        case "$seen" in *" ${words[0]} "*) suite="${words[3]}" ;; *) suite=-; seen="$seen${words[0]} " ;; esac
        note=""
        if [ "$suite" = - ] && gate_covers "${words[0]}"; then
            outcomes[i]=pass
            covered="$covered${covered:+,}${words[0]}"
            covered_sha="$COVERED_SHA"
            note=" (in the gate of $(short "$covered_sha"), same files)"
            echo "main-ui-run: $label: not run again, the whole suite passed in the gate of $(short "$covered_sha") on the same files"
        else
            outcomes[i]="$(run_suite "${words[0]}" "$label" "$(ui_test_limit "${words[2]}")" "${logs[i]}" "$suite" "${words[@]:4}")"
        fi
        results="$results, $label: ${outcomes[i]}$note"
        if [ "${outcomes[i]}" != pass ]; then
            result=red
            failing="$failing, $label"
            failed_logs="$failed_logs ${logs[i]}"
            kinds="$kinds, $label: ${outcomes[i]#fail (}"; kinds="${kinds%)}"
            [ "$suite" != - ] || missed="$missed${missed:+$'\n'}$(selection_misses "${ids[i]}" "${logs[i]}")"
        fi
    done
    # One result per platform: pass only when every suite of it passed, none when it has no suite.
    while IFS=$'\t' read -r id label rest; do
        passed=none
        for ((i = 0; i < n; i++)); do
            [ "${ids[i]}" = "$id" ] || continue
            one="${outcomes[i]}"
            if [ "$one" != pass ]; then passed=fail; elif [ "$passed" = none ]; then passed=pass; fi
        done
        state_line="$state_line $id=$passed"
        said="$said, $label $passed"
    done <<< "$PLATFORMS"
    [ -z "$covered" ] || state_line="$state_line by-gate=$covered@$(short "$covered_sha")"
    mkdir -p "$(dirname "$STATE")" && tmpstate="$STATE.tmp.$$" \
        && printf '%s %s %s%s\n' "$sha" "$result" "$started" "$state_line" > "$tmpstate" \
        && mv "$tmpstate" "$STATE" || die "cannot write the state file $STATE"
    echo "main-ui-run: ${said#, }: $result at $(short "$sha")${kinds:+ (${kinds#, })}${covered:+; not run again, passed in the gate on the same files: $covered}"
    if [ "$result" = green ]; then
        rm -f "${logs[@]}"
        echo "$sha" > "$STATE.green" || die "cannot write $STATE.green"
        return 0
    fi
    [ -z "$missed" ] || printf 'main-ui-run: %s\n' "$missed"
    add_red_entry "$sha" "${failing#, }" "${results#, }" "$failed_logs" "$missed"
    return 1
}

cmd_auto() {
    local out rc
    out="$(decide)"; rc=$?
    echo "$out"
    case "$rc" in
        0) do_run ;;
        3) return 0 ;;
        *) return 2 ;;
    esac
}

cmd_release() {
    local out rc
    out="$(decide)"; rc=$?
    echo "$out"
    case "$rc" in
        0) do_run || { echo "main-ui-run: no release: the full UI run is red"; return 1; } ;;
        3) ;;
        *) return 2 ;;
    esac
    if [ -z "$SUITES" ]; then
        echo "main-ui-run: the project has no UI suite, so there is no UI run for a release to wait for"
        return 0
    fi
    read_state
    if [ "$LAST_RESULT" = green ]; then
        echo "main-ui-run: release allowed: the last full UI run ($(short "$LAST_SHA")) is green and nothing that needs one changed since"
        return 0
    fi
    echo "main-ui-run: no release: the last full UI run ($(short "$LAST_SHA")) is ${LAST_RESULT:-missing}"
    return 1
}

cmd_status() {
    if [ -n "$SETTINGS_PROBLEM" ]; then
        echo "last full UI run on main: not known"
        decide || true
        return 0
    fi
    read_state
    if [ -n "$LAST_SHA" ]; then echo "last full UI run on main: $(short "$LAST_SHA") $LAST_RESULT at $LAST_TIME ($LAST_PLATFORMS)"
    else echo "last full UI run on main: none recorded"; fi
    decide --origin || true
    if [ -x "$SCRIPT_DIR/ui-flake.sh" ]; then
        local pending
        pending="$("$SCRIPT_DIR/ui-flake.sh" --pending-count 2>/dev/null)"
        [ "${pending:-0}" = 0 ] || echo "local UI flakes not yet logged in CI_FLAKES.md: $pending (scripts/ui-flake.sh --pending)"
    fi
    return 0
}

# The self-test's cases of what is not run again. They use self_test's `clone`, `run`, `tmp`, `t`, `commit`, `ran` and `fails`.
gate_covers_cases() {
    local passed="$clone/.git/.gate-passed-heads" history="$WF_UI_FLAKE_DIR/history.tsv" n=0 gated="" red_task
    # pull_request <what the gate did on it>...: a branch from main with one code change; each argument is
    # `<platform>:<pass|fail>[:selected]`, recorded as the gate records it, or `gate-passed`. `gated` is its commit.
    pull_request() {
        local arg selected
        n=$((n + 1))
        git -C "$clone" switch -q -c "pr$n" && echo "$n" > "$clone/androidApp/Covered.kt"
        git -C "$clone" add -A && git -C "$clone" commit -q -m "pr$n"
        gated="$(git -C "$clone" rev-parse HEAD)"
        [ -z "${DIRTY:-}" ] || echo dirty > "$clone/untracked.txt"
        for arg in "$@"; do
            if [ "$arg" = gate-passed ]; then echo "$gated" >> "$passed"; continue; fi
            selected=""
            case "$arg" in *:selected) selected=--selected; arg="${arg%:selected}" ;; esac
            "$clone/scripts/ui-flake.sh" --record --platform "${arg%%:*}" --result "${arg#*:}" --log /dev/null \
                --context gate ${selected:+"$selected"} >/dev/null
        done
        rm -f "$clone/untracked.txt"
        git -C "$clone" switch -q main
    }
    squash() {
        git -C "$clone" merge -q --squash "pr$n" >/dev/null 2>&1 && git -C "$clone" commit -q -m "pr$n (#$n)" \
            && git -C "$clone" push -q origin main 2>/dev/null
    }
    # covered_run <name> <the suites that must run, as the stubs write them> [<option>]
    covered_run() {
        local want="$2" got before
        before="$(ran)"
        t "$1" 0 "" "$run" "${3:---run}"
        got="$(tail -n +"$((before + 1))" "$WF_TEST_RAN" | sed 's/^ran //; s/ *$//' | paste -sd, -)"
        if [ "$got" = "$want" ]; then echo "ok   $1: ran '$want'"
        else echo "FAIL $1: wanted '$want' to run, got '$got'"; fails=$((fails + 1)); fi
    }
    local smoke="ios --release-smoke"
    local all="android,ios,$smoke"

    pull_request android:pass ios:pass gate-passed; squash
    t "covered: a run is still due after the merge" 0 "DUE" "$run" --due
    covered_run "covered: both whole suites passed in the gate, --auto runs the smoke test only" "$smoke" --auto
    grep -q " android=pass ios=pass by-gate=android,ios@${gated:0:8}$" "$WF_MAIN_UI_STATE" && echo "ok   covered: the state names the gate's commit" \
        || { echo "FAIL covered: the state is $(cat "$WF_MAIN_UI_STATE")"; fails=$((fails + 1)); }
    t "covered: the output says what did not run" 0 "iOS UI tests: not run again, the whole suite passed in the gate of ${gated:0:8} on the same files" "$run" --run
    t "covered: a red smoke test is still red" 1 "Android pass, iOS fail: red" env WF_TEST_FAIL=smoke "$run" --run
    red_task="$tmp/logs/task-main-ui-red-$(git -C "$clone" rev-parse HEAD | cut -c1-7).md"
    t "covered: its queue entry says where the other suites passed" 0 "iOS UI tests: pass (in the gate of ${gated:0:8}, same files), iOS Release smoke test: fail" cat "$red_task"
    pull_request android:pass ios:pass gate-passed; squash
    covered_run "covered: --release runs the smoke test" "$smoke" --release

    pull_request android:pass gate-passed; squash
    covered_run "a platform the gate did not run: its suite runs" "ios,$smoke"
    pull_request android:pass ios:pass:selected gate-passed; squash
    covered_run "a selection is not the whole suite: the suite runs" "ios,$smoke"
    pull_request android:pass ios:pass ios:fail gate-passed; squash
    covered_run "a later failure of the suite: the suite runs" "ios,$smoke"
    pull_request android:pass ios:pass; squash
    covered_run "the whole gate has no pass on the commit: all run" "$all"
    DIRTY=1; pull_request android:pass ios:pass gate-passed; DIRTY=""; squash
    covered_run "the gate ran with an uncommitted file: all run" "$all"
    pull_request android:pass ios:pass gate-passed; commit docs/between.md "merged in between"; squash
    covered_run "main has one file more than the gate tested, a doc: all run" "$all"
    # The merge commit itself has another change: main's previous commit is in the tested one, only the files differ.
    pull_request android:pass ios:pass gate-passed
    git -C "$clone" merge -q --squash "pr$n" >/dev/null 2>&1; commit docs/in-the-merge.md "changed in the merge"
    covered_run "the merge commit has a file the gate did not test: all run" "$all"
    pull_request android:pass ios:pass gate-passed; squash
    printf 'cut line\n' >> "$history"
    covered_run "a history line that cannot be read: all run" "$all"
    pull_request android:pass ios:pass gate-passed; squash
    mv "$history" "$history.away"
    covered_run "no history: all run" "$all"
    mv "$history.away" "$history"
    pull_request android:pass ios:pass gate-passed; squash
    mv "$passed" "$passed.away"
    covered_run "no record of passed gates: all run" "$all"
    mv "$passed.away" "$passed"
    # The files are back at a tested state after two more commits: the older gate's change is not the last merged one.
    pull_request android:pass ios:pass gate-passed; squash
    commit androidApp/Later.kt later
    git -C "$clone" rm -q androidApp/Later.kt && git -C "$clone" commit -q -m "back again" && git -C "$clone" push -q origin main 2>/dev/null
    covered_run "the same files as an older merged change: all run" "$all"
}

# The self-test's cases in another project: the platform `web` with two suites (one with an argument of two words), `desk` with none, state and
# logs where its settings say, and this script run from a folder outside it. They use self_test's `tmp`, `here`, `t` and `fails`.
other_project_cases() {
    local repo="$tmp/shop" home="$tmp/home" settings sha kind
    settings="$repo/config/workflow/project.json"
    local method="$tmp/method/scripts"
    export HOME="$home"
    unset WF_MAIN_UI_STATE WF_MAIN_UI_LOG_DIR WF_UI_FLAKE_DIR WF_TEST_FAIL
    mkdir -p "$method/lib" "$method/queue" "$repo/scripts" "$repo/config/workflow" "$repo/app" "$repo/docs" "$home"
    cp "$SELF" "$here/scripts/classify-changes.sh" "$here/scripts/run-limited.sh" "$here/scripts/ui-flake.sh" "$method/"
    cp "$here/scripts/lib/project-config.sh" "$method/lib/"
    printf '#!/usr/bin/env bash\nexec "$@"\n' > "$method/heavy-run.sh"
    printf '#!/usr/bin/env bash\necho "$@" >> "$WF_TEST_QUEUE"\n' > "$method/queue/queue.sh"
    printf '#!/usr/bin/env bash\necho "ran web $# $*" >> "$WF_TEST_RAN"\n[ "${WF_TEST_FAIL:-}" != "web$#" ]\n' > "$repo/scripts/web-ui.sh"
    chmod +x "$method"/*.sh "$method"/queue/*.sh "$repo/scripts/web-ui.sh"
    put_settings() { sed -e 's#"/srv/demo-state"#"~/demo-state"#' "$here/scripts/check-workflow-config-fixtures/project/project.json" > "$settings"; }
    put_settings
    cp "$here/scripts/classify-changes-fixtures/rules/one-platform/scope.json" "$repo/config/workflow/scope.json"
    echo 'WEB_UI_LIMIT=60' > "$repo/config/ui-test-limits.properties"
    git init -q --bare -b main "$tmp/shop.git"; git init -q -b main "$repo"
    git -C "$repo" config user.email t@example.invalid; git -C "$repo" config user.name t
    git -C "$repo" remote add origin "$tmp/shop.git"
    save() { git -C "$repo" add -A && git -C "$repo" commit -q -m "$1" && git -C "$repo" push -q origin main 2>/dev/null; }
    save base
    cd "$repo" || return 1
    : > "$WF_TEST_RAN"; : > "$WF_TEST_QUEUE"
    local go="$method/main-ui-run.sh"

    t "another project: the state file is in its state folder" 0 "$home/demo-state/keep-main-ui-last-run" "$go" --state-file
    t "another project: its suites run, a platform without one is none" 0 "main-ui-run: Web pass, Desk none: green at " "$go" --auto
    t "another project: both suites ran in order, the two words of an argument kept together" 0 "same" \
        sh -c "printf 'ran web 0 \nran web 2 --only smoke test\n' | cmp -s - '$WF_TEST_RAN' && echo same"
    t "another project: the state line has its ids" 0 " web=pass desk=none" cat "$home/demo-state/keep-main-ui-last-run"
    t "another project: --status prints them" 0 "(web=pass desk=none)" "$go" --status
    echo x > "$repo/app/a.ts"; save code
    export WF_TEST_FAIL=web2
    t "another project: one red suite of two makes the platform red" 1 "Web fail, Desk none: red" "$go" --auto
    unset WF_TEST_FAIL
    sha="$(git -C "$repo" rev-parse HEAD)"
    t "another project: the log is in its workspace" 0 "" test -e "$home/work/keep-main-ui-${sha:0:8}-web-smoke.log"
    t "another project: the entry's text names its suites" 0 "is red: Web smoke test (Web UI tests: pass, Web smoke test: fail (test failure))" cat "$home/work/task-main-ui-red-${sha:0:7}.md"
    t "another project: the home folder has its own two folders only" 0 "demo-state work " sh -c "ls '$home' | tr '\n' ' '"
    echo 'WEB_LIMIT=60' > "$repo/config/ui-test-limits.properties"; save "no limit"
    t "another project: a missing limit is named once" 2 "no integer WEB_UI_LIMIT in " "$go" --run

    # No suite at all: never due, nothing to run, nothing written; a red run from before does not hold a release.
    python3 -I -c 'import json, sys
data = json.load(open(sys.argv[1]))
for platform in data["platforms"]: platform["ui_suites"] = []
json.dump(data, open(sys.argv[1], "w"))' "$settings"
    cp "$home/demo-state/keep-main-ui-last-run" "$tmp/state-before"; : > "$WF_TEST_RAN"
    t "no suite: --due" 3 "NOT_DUE the project's settings have no UI suite" "$go" --due
    t "no suite: --auto" 0 "NOT_DUE the project's settings have no UI suite" "$go" --auto
    t "no suite: --run runs nothing and is not green" 2 "nothing to run" "$go" --run
    t "no suite: --release has nothing to wait for" 0 "there is no UI run for a release to wait for" "$go" --release
    t "no suite: nothing ran and no state was written" 0 "" sh -c "[ ! -s '$WF_TEST_RAN' ] && cmp -s '$tmp/state-before' '$home/demo-state/keep-main-ui-last-run'"

    # Settings that cannot be read: exit 2 with the file's name, never NOT_DUE, green or allowed, although the last run was green.
    put_settings
    printf '%s green 2026-01-01T00:00:00Z web=pass desk=none\n' "$(git -C "$repo" rev-parse HEAD)" > "$home/demo-state/keep-main-ui-last-run"
    for kind in missing empty malformed; do
        case "$kind" in missing) rm -f "$settings" ;; empty) : > "$settings" ;; malformed) echo '{' > "$settings" ;; esac
        for s in --due --auto --release; do
            t "settings $kind: $s" 2 "UNKNOWN the project's settings (config/workflow/project.json) cannot be used: " "$go" "$s"
        done
        t "settings $kind: --run" 2 "(config/workflow/project.json) cannot be used: " "$go" --run
        t "settings $kind: --state-file" 2 "(config/workflow/project.json) cannot be used: " "$go" --state-file
        t "settings $kind: --status says that it is not known" 0 "UNKNOWN the project's settings (config/workflow/project.json)" "$go" --status
    done
    t "settings: nothing ran without them" 0 "" test ! -s "$WF_TEST_RAN"
}

self_test() {
    local tmp fails=0 out rc s
    tmp="$(mktemp -d)" || return 1
    trap 'rm -rf "$tmp"' RETURN
    local origin="$tmp/origin.git" clone="$tmp/clone" here back="$PWD"
    here="$(cd "$SCRIPT_DIR/.." && pwd)"   # the checkout of this script: what the scratch projects are made from
    unset GIT_DIR GIT_WORK_TREE
    git init -q --bare -b main "$origin"
    git clone -q "$origin" "$clone" 2>/dev/null
    git -C "$clone" config user.email t@example.invalid; git -C "$clone" config user.name t
    mkdir -p "$clone/scripts/queue" "$clone/androidApp" "$clone/docs" "$clone/config"
    cp "$SELF" "$clone/scripts/main-ui-run.sh"
    cp "$here/config/ui-test-limits.properties" "$clone/config/ui-test-limits.properties"
    cp "$here/scripts/classify-changes.sh" "$clone/scripts/classify-changes.sh"
    # What this script and the classifier read: the project's settings, its rules and their reader.
    mkdir -p "$clone/scripts/lib" "$clone/config/workflow"
    cp "$here/scripts/lib/project-config.sh" "$clone/scripts/lib/project-config.sh"
    cp "$here/config/workflow/project.json" "$here/config/workflow/scope.json" "$clone/config/workflow/"
    cp "$here/scripts/run-limited.sh" "$clone/scripts/run-limited.sh"
    cp "$here/scripts/ui-flake.sh" "$clone/scripts/ui-flake.sh"
    printf '#!/usr/bin/env bash\nexec "$@"\n' > "$clone/scripts/heavy-run.sh"
    for s in android ios; do
        printf '#!/usr/bin/env bash\necho "ran %s $*" >> "$WF_TEST_RAN"\n[ "${WF_TEST_FAIL:-}" = %s ] && [ "$1" != --release-smoke ] && exit 1\n[ "${WF_TEST_FAIL:-}" = smoke ] && [ "$1" = --release-smoke ] && exit 1\n' "$s" "$s" > "$clone/scripts/$s-ui-tests.sh"
        # The two time-limit kinds (status 124, as run-limited.sh gives it): the whole run's summary says every test
        # passed, or only a class's own summary is there (the run was cut while tests still ran).
        cat >> "$clone/scripts/$s-ui-tests.sh" <<STUB
if [ "\${WF_TEST_TIMEOUT:-}" = $s-passed ] && [ "\$1" != --release-smoke ]; then
    printf "Test Suite 'Selected tests' passed at now.\\n\\t Executed 23 tests, with 0 failures (0 unexpected) in 1.0 (1.0) seconds\\n"; exit 124
fi
if [ "\${WF_TEST_TIMEOUT:-}" = $s-running ] && [ "\$1" != --release-smoke ]; then
    printf "Test Suite 'RouteMapTapUITests' passed at now.\\n\\t Executed 4 tests, with 0 failures (0 unexpected) in 1.0 (1.0) seconds\\n"; exit 124
fi
exit 0
STUB
    done
    printf '#!/usr/bin/env bash\necho "$@" >> "$WF_TEST_QUEUE"\nexit 0\n' > "$clone/scripts/queue/queue.sh"
    chmod +x "$clone"/scripts/*.sh "$clone"/scripts/queue/queue.sh
    echo base > "$clone/README.md"
    git -C "$clone" add -A && git -C "$clone" commit -q -m base && git -C "$clone" push -q origin main 2>/dev/null
    local run="$clone/scripts/main-ui-run.sh"
    cd "$clone" || return 1
    export WF_MAIN_UI_STATE="$tmp/state" WF_MAIN_UI_LOG_DIR="$tmp/logs" WF_TEST_RAN="$tmp/ran" WF_TEST_QUEUE="$tmp/queue" WF_UI_FLAKE_DIR="$tmp/flakes"
    : > "$WF_TEST_RAN"; : > "$WF_TEST_QUEUE"

    t() { # name wanted-exit wanted-fragment command...
        local name="$1" want="$2" frag="$3"
        shift 3
        out="$("$@" 2>&1)"; rc=$?
        if [ "$rc" -eq "$want" ] && { [ -z "$frag" ] || printf '%s' "$out" | grep -qF -- "$frag"; }; then
            echo "ok   $name (exit $rc)"
        else
            echo "FAIL $name: wanted exit $want${frag:+ and \"$frag\"}, got $rc: $out"; fails=$((fails + 1))
        fi
    }
    commit() { printf '%s\n' "$2" >> "$clone/$1"; git -C "$clone" add -A && git -C "$clone" commit -q -m "$1" && git -C "$clone" push -q origin main 2>/dev/null; }
    ran() { wc -l < "$WF_TEST_RAN" | tr -d ' '; }

    t "no run recorded: due" 0 "DUE no full run is recorded" "$run" --due
    t "--auto runs both suites when due" 0 "Android pass, iOS pass: green" "$run" --auto
    [ "$(ran)" = 3 ] && echo "ok   both suites and the iOS Release smoke test ran (3)" || { echo "FAIL suites ran: $(ran), wanted 3"; fails=$((fails + 1)); }
    grep -qx "ran ios --release-smoke" "$WF_TEST_RAN" && echo "ok   the iOS Release smoke test ran with --release-smoke" \
        || { echo "FAIL no --release-smoke run: $(cat "$WF_TEST_RAN")"; fails=$((fails + 1)); }
    grep -q "^$(git -C "$clone" rev-parse HEAD) green " "$WF_MAIN_UI_STATE" && echo "ok   the state names HEAD and green" || { echo "FAIL state: $(cat "$WF_MAIN_UI_STATE" 2>&1)"; fails=$((fails + 1)); }
    t "a green run leaves no kept logs" 0 "" sh -c "! ls '$tmp/logs'/keep-main-ui-* >/dev/null 2>&1"
    t "main at the last run: not due" 3 "NOT_DUE main is at the last full run" "$run" --due
    commit docs/a.md "docs only"
    t "only docs since the run: not due" 3 "NOT_DUE only docs, skills, tooling scripts and workflow files" "$run" --due
    t "--auto when not due runs nothing" 0 "NOT_DUE" "$run" --auto
    [ "$(ran)" = 3 ] && echo "ok   nothing ran for a docs-only change" || { echo "FAIL ran $(ran)"; fails=$((fails + 1)); }
    mkdir -p "$clone/.github/workflows"; commit .github/workflows/ci.yml "name: CI"
    t "only a workflow file since the run: not due" 3 "NOT_DUE only docs, skills, tooling scripts and workflow files" "$run" --due
    commit androidApp/X.kt "code"
    t "a code change since the run: due" 0 "DUE code changed since the last full run" "$run" --due
    t "--release runs the due run first and allows a green one" 0 "release allowed" "$run" --release
    [ "$(ran)" = 6 ] && echo "ok   --release ran both suites and the smoke test (6 in all)" || { echo "FAIL ran $(ran), wanted 6"; fails=$((fails + 1)); }
    commit androidApp/Y.kt "more code"
    export WF_TEST_FAIL=android
    t "a red Android suite: exit 1, both suites ran" 1 "Android fail, iOS pass: red" "$run" --auto
    [ "$(ran)" = 9 ] && echo "ok   the iOS suite and the smoke test ran after the red Android one" || { echo "FAIL ran $(ran), wanted 9"; fails=$((fails + 1)); }
    grep -q "^$(git -C "$clone" rev-parse HEAD) red " "$WF_MAIN_UI_STATE" && echo "ok   the state names HEAD and red" || { echo "FAIL state: $(cat "$WF_MAIN_UI_STATE")"; fails=$((fails + 1)); }
    local sha7; sha7="$(git -C "$clone" rev-parse HEAD | cut -c1-7)"
    grep -q "add main-ui-red-$sha7 --branch bugfix/main-ui-red-$sha7 --kind agent" "$WF_TEST_QUEUE" \
        && echo "ok   the red run added the queue entry main-ui-red-$sha7" || { echo "FAIL queue calls: $(cat "$WF_TEST_QUEUE")"; fails=$((fails + 1)); }
    t "a red run keeps its logs" 0 "" sh -c "ls '$tmp/logs'/keep-main-ui-*-android.log >/dev/null"
    commit androidApp/Z.kt "code for the smoke case"
    export WF_TEST_FAIL=smoke
    t "a red iOS Release smoke test makes the iOS result and the run red" 1 "Android pass, iOS fail: red" "$run" --auto
    t "a red smoke test keeps its log" 0 "" sh -c "ls '$tmp/logs'/keep-main-ui-*-ios-release-smoke.log >/dev/null"
    sha7="$(git -C "$clone" rev-parse HEAD | cut -c1-7)"
    local smoke_task="$tmp/logs/task-main-ui-red-$sha7.md"
    if grep -q "is red: iOS Release smoke test (Android UI tests: pass, iOS UI tests: pass, iOS Release smoke test: fail (test failure))" "$smoke_task" \
        && grep -q -- "-ios-release-smoke.log\.$" "$smoke_task" \
        && ! grep -q -- "-ios\.log\|-android\.log" "$smoke_task"; then
        echo "ok   a red smoke test's queue entry names the smoke test and its own log, not the suites' logs"
    else
        echo "FAIL the red smoke test's task text: $(cat "$smoke_task" 2>&1)"; fails=$((fails + 1))
    fi
    unset WF_TEST_FAIL
    # The three failure kinds (entry 427), each red, each named in the last line and in the queue entry.
    # What the per-PR selection missed: a fake that prints its arguments, asked with the commit of the last green run.
    # Kept out of the clone's commits: the script is in the UI scope, so its change would explain the smoke test's later pass.
    echo /scripts/ui-selection-misses.sh >> "$clone/.git/info/exclude"
    local green_sha run_sha
    printf '#!/usr/bin/env bash\necho "missed by the selection: T/C, left out by #7 ($*)"\n' > "$clone/scripts/ui-selection-misses.sh"
    chmod +x "$clone/scripts/ui-selection-misses.sh"
    commit androidApp/M.kt "code before the miss"
    t "a green run before the miss" 0 "green" "$run" --run
    green_sha="$(git -C "$clone" rev-parse HEAD)"
    [ "$(cat "$WF_MAIN_UI_STATE.green")" = "$green_sha" ] && echo "ok   a green run keeps its commit" \
        || { echo "FAIL the last green commit: $(cat "$WF_MAIN_UI_STATE.green" 2>&1)"; fails=$((fails + 1)); }
    commit androidApp/N.kt "code with the miss"
    run_sha="$(git -C "$clone" rev-parse HEAD)"
    t "a red run says what the selection missed" 1 "left out by #7 (--record --platform ios --log $tmp/logs/keep-main-ui-${run_sha:0:8}-ios.log --since $green_sha)" env WF_TEST_FAIL=ios "$run" --run
    grep -qF "missed by the selection: T/C, left out by #7" "$tmp/logs/task-main-ui-red-${run_sha:0:7}.md" && echo "ok   the queue entry says it too" \
        || { echo "FAIL the queue entry has no miss: $(cat "$tmp/logs/task-main-ui-red-${run_sha:0:7}.md" 2>&1)"; fails=$((fails + 1)); }
    rm -f "$clone/scripts/ui-selection-misses.sh"
    commit docs/m.md "the fake is gone"
    local kind_task
    for kind in "test failure|WF_TEST_FAIL=ios" "time limit after all 23 tests passed|WF_TEST_TIMEOUT=ios-passed" \
        "time limit, tests still running or not known|WF_TEST_TIMEOUT=ios-running"; do
        commit androidApp/K.kt "code for the kind ${kind%%|*}"
        sha7="$(git -C "$clone" rev-parse HEAD | cut -c1-7)"
        t "a run with an iOS ${kind%%|*} is red and says which" 1 "Android pass, iOS fail: red at $(git -C "$clone" rev-parse HEAD | cut -c1-8) (iOS UI tests: ${kind%%|*})" env "${kind#*|}" "$run" --run
        grep -q "^$(git -C "$clone" rev-parse HEAD) red .* ios=fail" "$WF_MAIN_UI_STATE" && echo "ok   the state of the ${kind%%|*} run is red, iOS fail" \
            || { echo "FAIL the state of the ${kind%%|*} run: $(cat "$WF_MAIN_UI_STATE")"; fails=$((fails + 1)); }
        kind_task="$tmp/logs/task-main-ui-red-$sha7.md"
        grep -qF "iOS UI tests: fail (${kind%%|*})" "$kind_task" && echo "ok   the queue entry of the ${kind%%|*} run names it" \
            || { echo "FAIL the queue entry of the ${kind%%|*} run: $(cat "$kind_task" 2>&1)"; fails=$((fails + 1)); }
    done
    t "main at a red run's SHA is not run again" 3 "(" "$run" --due
    t "--release refuses while the last run is red" 1 "no release" "$run" --release
    commit docs/c.md "docs only after the red run"
    t "a green run after a red one with no related change is a local flake" 0 "FLAKE" "$run" --run
    # Two: the iOS UI tests' and, per suite since entry 427, the smoke test's own (it failed, only Android code changed,
    # then it passed); before, the smoke test's pass was compared with the UI tests' failure.
    t "--status reports the pending local flakes" 0 "local UI flakes not yet logged in CI_FLAKES.md: 2" "$run" --status
    gate_covers_cases
    git -C "$clone" switch -q -c topic
    t "not on main: exit 2" 2 "not on main" "$run" --run
    # --status judges origin/main from a branch (entry 462): not UNKNOWN, and the branch's own code and tree do not count.
    t "--status on a branch reads origin/main" 0 "NOT_DUE main is at the last full run" "$run" --status
    commit androidApp/T.kt "code on the branch only"
    echo dirty >> "$clone/README.md"
    t "--status on a branch with its own code and a dirty tree still judges origin/main" 0 "NOT_DUE main is at the last full run" "$run" --status
    git -C "$clone" checkout -q -- README.md
    git -C "$clone" push -q origin topic:main 2>/dev/null
    t "--status on a branch: code merged on origin/main since the run is due" 0 "DUE code changed since the last full run" "$run" --status
    git -C "$clone" switch -q main && git -C "$clone" merge -q --ff-only origin/main
    echo dirty >> "$clone/README.md"
    t "a dirty tree: exit 2" 2 "not clean" "$run" --run
    git -C "$clone" checkout -q -- README.md
    sed -i.bak '/^IOS_UI_LIMIT=/d' "$clone/config/ui-test-limits.properties" && rm -f "$clone/config/ui-test-limits.properties.bak"
    git -C "$clone" commit -q -am "no iOS limit" && git -C "$clone" push -q origin main 2>/dev/null
    t "a limits file without the iOS limit: exit 2, nothing runs" 2 "no integer ANDROID_UI_LIMIT and IOS_UI_LIMIT" "$run" --run
    t "--status never fails" 0 "last full UI run on main" "$run" --status
    t "an unknown option is a usage error" 2 "usage" "$run" --nonsense
    # The workspace cleaner deletes a loose file of the workspace after 3 days unless its name starts with keep-.
    out="$(env -u WF_MAIN_UI_STATE "$run" --state-file)"
    case "$(basename "$out")" in keep-*) echo "ok   the default state file name starts with keep-";; *) echo "FAIL the default state file is $out: the cleaner would delete it"; fails=$((fails + 1));; esac
    other_project_cases
    cd "$back" || return 1
    if [ "$fails" -eq 0 ]; then echo "main-ui-run self-test: all cases passed"; return 0; fi
    echo "main-ui-run self-test: $fails case(s) failed" >&2
    return 1
}

usage() { sed -n '2,12p' "$SELF" >&2; echo "usage: scripts/main-ui-run.sh --auto | --due | --status | --state-file | --run | --release | --self-test" >&2; exit 2; }

case "${1:-}" in --auto | --due | --status | --state-file | --run | --release) read_settings || true ;; esac
case "${1:-}" in
    --auto) cmd_auto ;;
    --due) out="$(decide)"; rc=$?; echo "$out"; exit "$rc" ;;
    --status) cmd_status ;;
    --state-file) [ -z "$SETTINGS_PROBLEM" ] || die "$SETTINGS_PROBLEM"; echo "$STATE" ;;
    --run) do_run ;;
    --release) cmd_release ;;
    --self-test) self_test ;;
    *) usage ;;
esac
