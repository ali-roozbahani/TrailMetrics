#!/usr/bin/env bash
# The full UI run on main: both platforms' whole UI suites on the current `origin/main`, outside any PR. The
# gate runs the suites of the platforms a branch touches; this run catches what a merge of several PRs, or a
# change the gate's scope map missed, can break. It is decided by this script, not by memory:
#
#   scripts/main-ui-run.sh --auto           run when due, else print why not (the form the agent loop calls)
#   scripts/main-ui-run.sh --due            exit 0 and `DUE <reason>`, exit 3 and `NOT_DUE <reason>`
#   scripts/main-ui-run.sh --status         the last full run and whether one is due (never fails the caller)
#   scripts/main-ui-run.sh --state-file     print the path of the state file
#   scripts/main-ui-run.sh --run            run now, due or not
#   scripts/main-ui-run.sh --release        before a release: run when due, then exit 0 only when the full run
#                                           of the current main is green
#   scripts/main-ui-run.sh --self-test
#
# When it is due (owner decision of 2026-11-15, step 3):
#   - the queue has become empty and main has code changes since the last full run, or no run is recorded;
#     `--auto` is what tm-agent-loop (section 9) runs at the queue's `DONE`, and `--status` is a line of the
#     start of every task, so a run that was due when a session ended is not forgotten;
#   - before every release (`--release`; nothing in this repository releases yet, so a release step has to call it).
# "Code changes" is the classifier's answer (`scripts/classify-changes.sh --ui-scope --base <last SHA>`): anything
# but `none` (docs, skills, tooling scripts and workflow files) is due. The SHA of the last full run, its result and the result of
# each suite are kept in ${TM_MAIN_UI_STATE:-~/agent-workspace/keep-main-ui-last-run}, one line, red runs included (the
# `keep-` prefix is what scripts/dev/clean-agent-workspace.sh does not delete): main
# at a red run's SHA is not run again (it is the queue's entry now), and the next merge makes a run due.
#
# A run needs the clone on a clean `main` that equals `origin/main` (the iOS secrets config lives in this clone),
# fetches first, runs scripts/android-ui-tests.sh, scripts/ios-ui-tests.sh and scripts/ios-ui-tests.sh --release-smoke
# (the Release-configuration smoke test, owner decision of 2026-12-08; it runs here and not in the per-PR gate) in that
# order under heavy-run and the gate's time limits, runs all three even when one is red, and has no retry: red is red
# (tm-testing). The iOS result is pass only when the suite and the smoke test both passed. A red run
# keeps its logs (~/agent-workspace/keep-main-ui-<sha>-<suite>.log) and adds the entry
# `main-ui-red-<sha>` (bugfix/ branch, agent) to the queue, where it is the first entry because the queue is empty
# when the run happens; it says what failed and that a flake is logged in CI_FLAKES.md, not retried.
#
# Exit: 0 (green, or not due for --auto), 1 (red, or --release without a green run), 2 (the clone is not on a
# clean, synced main, or an environment problem), 3 (--due: not due).
# Bash 3.2 compatible.
set -uo pipefail

SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
ROOT="$(cd "$(dirname "$SELF")/.." && pwd)"
STATE="${TM_MAIN_UI_STATE:-$HOME/agent-workspace/keep-main-ui-last-run}"
LOG_DIR="${TM_MAIN_UI_LOG_DIR:-$HOME/agent-workspace}"
LIMITS="$ROOT/config/ui-test-limits.properties"   # the gate's limits, their one source of truth

die() { echo "main-ui-run: $*" >&2; exit 2; }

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

read_state() { # sets LAST_SHA, LAST_RESULT, LAST_TIME, LAST_ANDROID, LAST_IOS (empty when there is no state)
    LAST_SHA=""; LAST_RESULT=""; LAST_TIME=""; LAST_ANDROID=""; LAST_IOS=""
    [ -f "$STATE" ] || return 0
    read -r LAST_SHA LAST_RESULT LAST_TIME LAST_ANDROID LAST_IOS < "$STATE" || true
}

# Decides whether a run is due. Needs a synced main. Prints `DUE <reason>` or `NOT_DUE <reason>`; returns 0, 3, or 2.
decide() {
    local head scope
    require_synced_main || { echo "UNKNOWN $SYNC_PROBLEM"; return 2; }
    head="$(git -C "$ROOT" rev-parse HEAD)"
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
    scope="$("$ROOT/scripts/classify-changes.sh" --root "$ROOT" --ui-scope --base "$LAST_SHA" 2>/dev/null | head -n 1)"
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

run_suite() { # <label> <limit> <script> <logfile> [<script argument>...]: prints pass or fail
    local label="$1" limit="$2" script="$3" log="$4" status
    shift 4
    echo "main-ui-run: $label ..." >&2
    "$ROOT/scripts/heavy-run.sh" "$ROOT/scripts/run-limited.sh" "$limit" "$ROOT/scripts/$script" "$@" >"$log" 2>&1
    status=$?
    # Recorded by scripts/ui-flake.sh: a red that goes green later with no related change is a local flake.
    if [ -x "$ROOT/scripts/ui-flake.sh" ]; then
        "$ROOT/scripts/ui-flake.sh" --record --platform "$(case "$script" in android*) echo android ;; *) echo ios ;; esac)" \
            --result "$([ "$status" -eq 0 ] && echo pass || echo fail)" --log "$log" --context main >&2 || true
    fi
    if [ "$status" -eq 0 ]; then echo pass; else echo "fail"; echo "main-ui-run: $label failed (status $status), log $log" >&2; fi
    return 0
}

add_red_entry() { # <sha> <android> <ios suite> <ios release smoke test>
    local sha="$1" android="$2" ios="$3" smoke="$4" slug task failing logs="" prefix
    slug="main-ui-red-$(short "$sha" | cut -c1-7)"
    task="$LOG_DIR/task-$slug.md"
    prefix="$LOG_DIR/keep-main-ui-$(short "$sha")"
    failing=""
    # Each failed suite is named with its own log (a red run keeps all three; the text points at the failed ones).
    [ "$android" = pass ] || { failing="$failing, Android UI tests"; logs="$logs $prefix-android.log"; }
    [ "$ios" = pass ] || { failing="$failing, iOS UI tests"; logs="$logs $prefix-ios.log"; }
    [ "$smoke" = pass ] || { failing="$failing, iOS Release smoke test"; logs="$logs $prefix-ios-release-smoke.log"; }
    {
        echo "The full UI run on main at $sha is red: ${failing#, } (Android UI tests: $android, iOS UI tests: $ios, iOS Release smoke test: $smoke)."
        echo
        echo "Logs of the failed suites (kept):$logs."
        echo "Find the cause with the logs and the commits since the previous full run, then fix it, or, when no change of"
        echo "ours explains it, log the failure in CI_FLAKES.md (tm-pr-workflow, \"Flake log\"). No retry of the run to make"
        echo "it green: the rule is tm-testing's, red is red. A fix is a bugfix/ PR through the gate like any other; its"
        echo "gate runs the UI tests of the platform it touches."
    } > "$task"
    if "$ROOT/scripts/queue/queue.sh" add "$slug" --branch "bugfix/$slug" --kind agent --task "$task" >&2; then
        echo "main-ui-run: queue entry $slug added (the first entry: the queue is empty when this run happens)" >&2
    else
        echo "main-ui-run: could NOT add the queue entry $slug (see above): report the red run and add it by hand" >&2
    fi
}

do_run() {
    local sha started android ios ios_suite ios_smoke result tmpstate android_limit ios_limit
    require_synced_main || die "$SYNC_PROBLEM: no run"
    android_limit="$(ui_test_limit ANDROID_UI_LIMIT)"
    ios_limit="$(ui_test_limit IOS_UI_LIMIT)"
    [ -n "$android_limit" ] && [ -n "$ios_limit" ] \
        || die "no integer ANDROID_UI_LIMIT and IOS_UI_LIMIT in $LIMITS: no run"
    sha="$(git -C "$ROOT" rev-parse HEAD)"
    mkdir -p "$LOG_DIR" || die "cannot create $LOG_DIR"
    started="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "main-ui-run: full UI run on main at $sha ($started)"
    android="$(run_suite "Android UI tests" "$android_limit" android-ui-tests.sh "$LOG_DIR/keep-main-ui-$(short "$sha")-android.log")"
    ios="$(run_suite "iOS UI tests" "$ios_limit" ios-ui-tests.sh "$LOG_DIR/keep-main-ui-$(short "$sha")-ios.log")"
    ios_smoke="$(run_suite "iOS Release smoke test" "$ios_limit" ios-ui-tests.sh \
        "$LOG_DIR/keep-main-ui-$(short "$sha")-ios-release-smoke.log" --release-smoke)"
    ios_suite="$ios"
    [ "$ios_smoke" = pass ] || ios=fail
    result=green
    [ "$android" = pass ] && [ "$ios" = pass ] || result=red
    mkdir -p "$(dirname "$STATE")" && tmpstate="$STATE.tmp.$$" \
        && printf '%s %s %s android=%s ios=%s\n' "$sha" "$result" "$started" "$android" "$ios" > "$tmpstate" \
        && mv "$tmpstate" "$STATE" || die "cannot write the state file $STATE"
    echo "main-ui-run: Android $android, iOS $ios: $result at $(short "$sha")"
    if [ "$result" = green ]; then
        rm -f "$LOG_DIR/keep-main-ui-$(short "$sha")-android.log" "$LOG_DIR/keep-main-ui-$(short "$sha")-ios.log" \
            "$LOG_DIR/keep-main-ui-$(short "$sha")-ios-release-smoke.log"
        return 0
    fi
    add_red_entry "$sha" "$android" "$ios_suite" "$ios_smoke"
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
    read_state
    if [ "$LAST_RESULT" = green ]; then
        echo "main-ui-run: release allowed: the last full UI run ($(short "$LAST_SHA")) is green and nothing that needs one changed since"
        return 0
    fi
    echo "main-ui-run: no release: the last full UI run ($(short "$LAST_SHA")) is ${LAST_RESULT:-missing}"
    return 1
}

cmd_status() {
    read_state
    if [ -n "$LAST_SHA" ]; then echo "last full UI run on main: $(short "$LAST_SHA") $LAST_RESULT at $LAST_TIME ($LAST_ANDROID $LAST_IOS)"
    else echo "last full UI run on main: none recorded"; fi
    decide || true
    if [ -x "$ROOT/scripts/ui-flake.sh" ]; then
        local pending
        pending="$("$ROOT/scripts/ui-flake.sh" --pending-count 2>/dev/null)"
        [ "${pending:-0}" = 0 ] || echo "local UI flakes not yet logged in CI_FLAKES.md: $pending (scripts/ui-flake.sh --pending)"
    fi
    return 0
}

self_test() {
    local tmp fails=0 out rc
    tmp="$(mktemp -d)" || return 1
    trap 'rm -rf "$tmp"' RETURN
    local origin="$tmp/origin.git" clone="$tmp/clone"
    git init -q --bare -b main "$origin"
    git clone -q "$origin" "$clone" 2>/dev/null
    git -C "$clone" config user.email t@example.invalid; git -C "$clone" config user.name t
    mkdir -p "$clone/scripts/queue" "$clone/androidApp" "$clone/docs" "$clone/config"
    cp "$SELF" "$clone/scripts/main-ui-run.sh"
    cp "$LIMITS" "$clone/config/ui-test-limits.properties"
    cp "$ROOT/scripts/classify-changes.sh" "$clone/scripts/classify-changes.sh"
    # What the classifier reads: the project's settings, its rules and their reader.
    mkdir -p "$clone/scripts/lib" "$clone/config/workflow"
    cp "$ROOT/scripts/lib/project-config.sh" "$clone/scripts/lib/project-config.sh"
    cp "$ROOT/config/workflow/project.json" "$ROOT/config/workflow/scope.json" "$clone/config/workflow/"
    cp "$ROOT/scripts/run-limited.sh" "$clone/scripts/run-limited.sh"
    cp "$ROOT/scripts/ui-flake.sh" "$clone/scripts/ui-flake.sh"
    printf '#!/usr/bin/env bash\nexec "$@"\n' > "$clone/scripts/heavy-run.sh"
    for s in android ios; do
        printf '#!/usr/bin/env bash\necho "ran %s $*" >> "$TM_TEST_RAN"\n[ "${TM_TEST_FAIL:-}" = %s ] && [ "$1" != --release-smoke ] && exit 1\n[ "${TM_TEST_FAIL:-}" = smoke ] && [ "$1" = --release-smoke ] && exit 1\nexit 0\n' "$s" "$s" > "$clone/scripts/$s-ui-tests.sh"
    done
    printf '#!/usr/bin/env bash\necho "$@" >> "$TM_TEST_QUEUE"\nexit 0\n' > "$clone/scripts/queue/queue.sh"
    chmod +x "$clone"/scripts/*.sh "$clone"/scripts/queue/queue.sh
    echo base > "$clone/README.md"
    git -C "$clone" add -A && git -C "$clone" commit -q -m base && git -C "$clone" push -q origin main 2>/dev/null
    local run="$clone/scripts/main-ui-run.sh"
    export TM_MAIN_UI_STATE="$tmp/state" TM_MAIN_UI_LOG_DIR="$tmp/logs" TM_TEST_RAN="$tmp/ran" TM_TEST_QUEUE="$tmp/queue" TM_UI_FLAKE_DIR="$tmp/flakes"
    : > "$TM_TEST_RAN"; : > "$TM_TEST_QUEUE"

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
    ran() { wc -l < "$TM_TEST_RAN" | tr -d ' '; }

    t "no run recorded: due" 0 "DUE no full run is recorded" "$run" --due
    t "--auto runs both suites when due" 0 "Android pass, iOS pass: green" "$run" --auto
    [ "$(ran)" = 3 ] && echo "ok   both suites and the iOS Release smoke test ran (3)" || { echo "FAIL suites ran: $(ran), wanted 3"; fails=$((fails + 1)); }
    grep -qx "ran ios --release-smoke" "$TM_TEST_RAN" && echo "ok   the iOS Release smoke test ran with --release-smoke" \
        || { echo "FAIL no --release-smoke run: $(cat "$TM_TEST_RAN")"; fails=$((fails + 1)); }
    grep -q "^$(git -C "$clone" rev-parse HEAD) green " "$TM_MAIN_UI_STATE" && echo "ok   the state names HEAD and green" || { echo "FAIL state: $(cat "$TM_MAIN_UI_STATE" 2>&1)"; fails=$((fails + 1)); }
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
    export TM_TEST_FAIL=android
    t "a red Android suite: exit 1, both suites ran" 1 "Android fail, iOS pass: red" "$run" --auto
    [ "$(ran)" = 9 ] && echo "ok   the iOS suite and the smoke test ran after the red Android one" || { echo "FAIL ran $(ran), wanted 9"; fails=$((fails + 1)); }
    grep -q "^$(git -C "$clone" rev-parse HEAD) red " "$TM_MAIN_UI_STATE" && echo "ok   the state names HEAD and red" || { echo "FAIL state: $(cat "$TM_MAIN_UI_STATE")"; fails=$((fails + 1)); }
    local sha7; sha7="$(git -C "$clone" rev-parse HEAD | cut -c1-7)"
    grep -q "add main-ui-red-$sha7 --branch bugfix/main-ui-red-$sha7 --kind agent" "$TM_TEST_QUEUE" \
        && echo "ok   the red run added the queue entry main-ui-red-$sha7" || { echo "FAIL queue calls: $(cat "$TM_TEST_QUEUE")"; fails=$((fails + 1)); }
    t "a red run keeps its logs" 0 "" sh -c "ls '$tmp/logs'/keep-main-ui-*-android.log >/dev/null"
    commit androidApp/Z.kt "code for the smoke case"
    export TM_TEST_FAIL=smoke
    t "a red iOS Release smoke test makes the iOS result and the run red" 1 "Android pass, iOS fail: red" "$run" --auto
    t "a red smoke test keeps its log" 0 "" sh -c "ls '$tmp/logs'/keep-main-ui-*-ios-release-smoke.log >/dev/null"
    sha7="$(git -C "$clone" rev-parse HEAD | cut -c1-7)"
    local smoke_task="$tmp/logs/task-main-ui-red-$sha7.md"
    if grep -q "is red: iOS Release smoke test (Android UI tests: pass, iOS UI tests: pass, iOS Release smoke test: fail)" "$smoke_task" \
        && grep -q -- "-ios-release-smoke.log\.$" "$smoke_task" \
        && ! grep -q -- "-ios\.log\|-android\.log" "$smoke_task"; then
        echo "ok   a red smoke test's queue entry names the smoke test and its own log, not the suites' logs"
    else
        echo "FAIL the red smoke test's task text: $(cat "$smoke_task" 2>&1)"; fails=$((fails + 1))
    fi
    unset TM_TEST_FAIL
    t "main at a red run's SHA is not run again" 3 "(" "$run" --due
    t "--release refuses while the last run is red" 1 "no release" "$run" --release
    commit docs/c.md "docs only after the red run"
    t "a green run after a red one with no related change is a local flake" 0 "FLAKE" "$run" --run
    t "--status reports the pending local flake" 0 "local UI flakes not yet logged in CI_FLAKES.md: 1" "$run" --status
    git -C "$clone" switch -q -c topic
    t "not on main: exit 2" 2 "not on main" "$run" --run
    git -C "$clone" switch -q main
    echo dirty >> "$clone/README.md"
    t "a dirty tree: exit 2" 2 "not clean" "$run" --run
    git -C "$clone" checkout -q -- README.md
    sed -i.bak '/^IOS_UI_LIMIT=/d' "$clone/config/ui-test-limits.properties" && rm -f "$clone/config/ui-test-limits.properties.bak"
    git -C "$clone" commit -q -am "no iOS limit" && git -C "$clone" push -q origin main 2>/dev/null
    t "a limits file without the iOS limit: exit 2, nothing runs" 2 "no integer ANDROID_UI_LIMIT and IOS_UI_LIMIT" "$run" --run
    t "--status never fails" 0 "last full UI run on main" "$run" --status
    t "an unknown option is a usage error" 2 "usage" "$run" --nonsense
    # The workspace cleaner deletes a loose file of the workspace after 3 days unless its name starts with keep-.
    out="$(env -u TM_MAIN_UI_STATE "$run" --state-file)"
    case "$(basename "$out")" in keep-*) echo "ok   the default state file name starts with keep-";; *) echo "FAIL the default state file is $out: the cleaner would delete it"; fails=$((fails + 1));; esac
    if [ "$fails" -eq 0 ]; then echo "main-ui-run self-test: all cases passed"; return 0; fi
    echo "main-ui-run self-test: $fails case(s) failed" >&2
    return 1
}

usage() { sed -n '2,12p' "$SELF" >&2; echo "usage: scripts/main-ui-run.sh --auto | --due | --status | --state-file | --run | --release | --self-test" >&2; exit 2; }

case "${1:-}" in
    --auto) cmd_auto ;;
    --due) out="$(decide)"; rc=$?; echo "$out"; exit "$rc" ;;
    --status) cmd_status ;;
    --state-file) echo "$STATE" ;;
    --run) do_run ;;
    --release) cmd_release ;;
    --self-test) self_test ;;
    *) usage ;;
esac
