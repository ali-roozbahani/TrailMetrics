#!/usr/bin/env bash
# Runs the iOS UI tests (scheme TrailMetricsUITests, the full suite unless --tests names a part) once, on a
# dedicated simulator of this script's own. The full suite leaves out LaunchPerformanceTests (a launch-time
# measurement that asserts no timing, run on request: docs/performance/ios-cold-start.md; owner decision of
# 2026-11-26), so the gate and the full run on main never run it; --tests can still name it. --tests may be given
# more than once: the named classes or tests run in one xcodebuild run (one boot, one `-only-testing:` each), as the
# gate does for an iOS UI selection (scripts/classify-changes.sh --ui-select).
# The full suite also leaves out ReleaseSmokeUITests, the Release-configuration smoke test (the analogue of Android's
# MinifiedAppSmokeTest; owner decision of 2026-12-08): `--release-smoke` runs it alone, on the app built in Release,
# which links the release Kotlin framework and has no UI-test seam. It runs in the full UI run of main and in its
# release step (scripts/main-ui-run.sh, --auto, --run and --release), not in the per-PR gate. It builds into its own
# derived data (RELEASE_SMOKE_DATA), whose build folder is emptied first, as a release starts: in the shared derived data
# Xcode once kept a package's old resource bundle inside the app (2026-12-13: no color assets, a crash at launch) although
# it had just built the new one.
#
#   scripts/ios-ui-tests.sh [--tests <TrailMetricsUITests/Class[/method]>]... [--sim-log <file>]
#   scripts/ios-ui-tests.sh --release-smoke [--sim-log <file>]
#   scripts/ios-ui-tests.sh --self-test     the capture's start, bound, verified stop and delete-on-pass rule, with fakes; the timestamps;
#                                           the xcodebuild arguments for one, several or no --tests, and for --release-smoke
#
# The pins, printed at the start of every run so a gate log says on what it ran: the device type and the
# runtime below, and the Xcode that `xcodebuild -version` names. The simulator is called TrailMetrics_UITest
# and is created here when it is missing (or recreated when a device of that name has another type or
# runtime). Any other simulator on the machine is never booted, erased or used. It is shut down and erased
# before each run, so no test depends on the state of an earlier one, and shut down again at the end.
# The test-only framework variant is built first (scripts/build-kmp-framework.sh --variant uitest), the
# xcodebuild output goes through scripts/filter-xcode-log.sh (the local secrets config holds a real Maps key),
# and there is no retry: red is red (docs/epics/ios-ui-tests.md, D6).
# The simulator's unified log is captured while the tests run, when a file is given: `--sim-log <file>`, or, when
# TM_UI_STEP_LOG names the step's log (the gate sets it), `<that log without .log>-simulator.log` next to it. Only the
# lines of the app, its widget extension and the system's Live Activity, ActivityKit and App Intents logging, and of every
# tap (below), are kept (SIM_LOG_PREDICATE). A run that passed deletes the capture and prints its size; any other end keeps it (a failure,
# a build error, the time limit), so the evidence of a failure is there without a re-run (CI_FLAKES.md,
# `ios-ui-live-activity-background-stop-not-ended`). The stream's life is bounded: `log stream --timeout` (the iOS UI
# step's limit) ends it inside the simulator by itself, and the stop ends it (SIGTERM, then SIGKILL after 5 s) and
# checks that no `log stream` is left under the simulator's launchd_sim, because killing `simctl spawn` with SIGKILL
# can leave the stream running there. The capture never changes the run's result: a capture that cannot start, or a
# stream that does not end, is a warning.
# Each phase before the first test prints its start time (`ios-ui-tests: [HH:MM:SS.mmm] ...`), xcodebuild's own phases
# included, so the step's log alone says where that time goes; xcodebuild's lines pass unchanged (stamp_stream).
# Exit status: xcodebuild's (65 for a failed test); 2 for an environment problem (the runtime is not installed,
# the simulator could not be created or booted). A time limit is the caller's (the gate's `run_limited`).
set -uo pipefail

# --- the simulator log capture ---
XCRUN="${TM_XCRUN:-xcrun}"   # the capture's xcrun; the self-test gives a fake one
# The lines kept, one group per part of the Live Activity's Stop (measured on a passing run of
# LiveActivityStopUITests: the whole of them is about 1,000 lines a test, the unfiltered log 77 MB):
#   the app (TrailMetrics): App Intents (`Invoking StopTrackingIntent.perform()`, `... perform() finished`) and
#     ActivityKit (`Ending activity`), and its own subsystem;
#   liveactivitiesd: the system's Live Activity state (`Ending activity`, `Stopping activity`, dismissals);
#   chronod and WidgetRenderer_Activities: the tap on the Live Activity's button and the intent's run;
#   the widget extension (TrackingWidgetExtension) and BackgroundShortcutRunner, which runs the intent: their
#     App Intents and ActivityKit lines, the runner's errors;
#   SpringBoard: ActivityKit (`Activity Content update`), the TrailMetrics processes' task state (running,
#     suspended), and what the UI test's queries found on the Notification Center (`Checking '<label>'`,
#     `Found remote element ...`, the Live Activity's view).
#   - both ends of a tap, for a tap that has no effect (CI_FLAKES.md, `ios-ui-details-failed-delete-row-not-found`): the
#     simulator's `contact <n> presence: touching` and `none` (backboardd), and the app's `Sending UIEvent ... to window`
#     (UIKit). A contact without the app's line was lost before the app; with it, the app got the tap and did nothing.
SIM_LOG_PREDICATE='(process == "TrailMetrics" AND (subsystem BEGINSWITH "com.apple.activitykit"'\
' OR subsystem BEGINSWITH "com.apple.appintents" OR subsystem BEGINSWITH "dev.roozbahani"))'\
' OR process == "liveactivitiesd"'\
' OR (process == "chronod" AND (subsystem BEGINSWITH "com.apple.activitykit" OR category == "interactions"'\
' OR category == "activityRendererServer" OR category == "VoiceShortcutClient"))'\
' OR (process == "WidgetRenderer_Activities" AND category == "activityRendererClient")'\
' OR (process == "TrackingWidgetExtension" AND (subsystem BEGINSWITH "com.apple.activitykit"'\
' OR subsystem BEGINSWITH "com.apple.appintents"))'\
' OR (process == "TrailMetrics" AND subsystem == "com.apple.UIKit" AND category == "EventDispatch"'\
' AND composedMessage BEGINSWITH "Sending UIEvent")'\
' OR (process == "backboardd" AND category == "TouchEvents" AND composedMessage CONTAINS " presence: ")'\
' OR (process == "BackgroundShortcutRunner" AND (category == "XPCRunner" OR messageType == error OR messageType == fault))'\
' OR (process == "SpringBoard" AND (subsystem BEGINSWITH "com.apple.activitykit"'\
' OR (category == "Process" AND composedMessage CONTAINS "TrailMetrics")'\
' OR (subsystem == "com.apple.dt.xctest" AND (composedMessage BEGINSWITH "Checking '"'"'"'\
' OR composedMessage CONTAINS "remote element" OR composedMessage BEGINSWITH "Found main window"))))'
SIM_LOG_FILE=""
SIM_LOG_PID=""        # the host's `xcrun simctl spawn` process
SIM_LOG_LAUNCHD=""    # the simulator's launchd_sim: the stream inside the simulator is its child, not ours
# The longest the stream may live, in seconds: the iOS UI step's limit (config/ui-test-limits.properties). `log stream
# --timeout` ends it inside the simulator by itself, so a stream whose stop never came (the step killed at its limit:
# SIGKILL ends `simctl spawn` but not the stream it started) does not outlive the step for long.
SIM_LOG_TIMEOUT_DEFAULT=1080

sim_log_timeout() {
    local value
    value="$(sed -n 's/^IOS_UI_LIMIT=\([0-9][0-9]*\)$/\1/p' "${ROOT:-.}/config/ui-test-limits.properties" 2>/dev/null)"
    printf '%s' "${value:-$SIM_LOG_TIMEOUT_DEFAULT}"
}

# sim_launchd_pid <udid>: the pid of the booted simulator's launchd_sim, or nothing.
sim_launchd_pid() {
    pgrep -f "Devices/$1/data/var/run/launchd_bootstrap.plist" 2>/dev/null | head -1
}

# The pids of the `log stream` processes inside the simulator (children of its launchd_sim).
sim_log_streams() {
    [ -n "$SIM_LOG_LAUNCHD" ] || return 0
    ps -axo pid=,ppid=,command= 2>/dev/null \
        | awk -v p="$SIM_LOG_LAUNCHD" '$2 == p { pid = $1; $1 = ""; $2 = ""; if ($0 ~ /(^|[ \/])log stream( |$)/) print pid }'
}

# sim_log_start <udid> <file>: starts the capture in the background. Never fails the run.
sim_log_start() {
    local udid="$1" file="$2"
    if ! ( : > "$file" ) 2>/dev/null; then
        echo "ios-ui-tests: warning: cannot write the simulator log $file: no capture"
        return 0
    fi
    SIM_LOG_LAUNCHD="$(sim_launchd_pid "$udid")"
    "$XCRUN" simctl spawn "$udid" log stream --timeout "$(sim_log_timeout)" --style compact --level info \
        --predicate "$SIM_LOG_PREDICATE" >>"$file" 2>&1 &
    SIM_LOG_PID=$!
    SIM_LOG_FILE="$file"
    echo "ios-ui-tests: capturing the simulator log to $file"
}

# sim_log_end_streams: ends `simctl spawn` and the stream inside the simulator, and checks that both are gone. A
# SIGTERM to `simctl spawn` ends the stream too; anything still there after 5 s (a stream that ignored it) gets
# SIGKILL. Prints the pids of what is left, if anything.
sim_log_end_streams() {
    local n=0 left
    kill -TERM "$SIM_LOG_PID" 2>/dev/null || true
    while [ $n -lt 50 ]; do
        left="$(sim_log_streams)"
        if [ -z "$left" ] && ! kill -0 "$SIM_LOG_PID" 2>/dev/null; then break; fi
        sleep 0.1; n=$((n + 1))
    done
    left="$(sim_log_streams)"
    if [ -n "$left" ] || kill -0 "$SIM_LOG_PID" 2>/dev/null; then
        # shellcheck disable=SC2086 # one pid a word
        kill -KILL "$SIM_LOG_PID" $left 2>/dev/null || true
        n=0
        while [ $n -lt 20 ] && [ -n "$(sim_log_streams)" ]; do sleep 0.1; n=$((n + 1)); done
    fi
    wait "$SIM_LOG_PID" 2>/dev/null || true
    left="$(sim_log_streams)"
    kill -0 "$SIM_LOG_PID" 2>/dev/null && left="$SIM_LOG_PID $left"
    printf '%s' "$left"
}

# sim_log_stop <status>: ends the capture and checks it ended; deletes the file when <status> is 0 (the run passed),
# else keeps it.
sim_log_stop() {
    local status="$1" size left
    [ -n "$SIM_LOG_PID" ] || return 0
    left="$(sim_log_end_streams)"
    SIM_LOG_PID=""
    if [ -n "$left" ]; then
        echo "ios-ui-tests: warning: the simulator log stream did not end (pid ${left% }); it ends by itself at its timeout"
    else
        echo "ios-ui-tests: the simulator log stream ended"
    fi
    size="$(wc -c < "$SIM_LOG_FILE" 2>/dev/null | tr -d ' ')"
    if [ "$status" = 0 ]; then
        rm -f -- "$SIM_LOG_FILE"
        echo "ios-ui-tests: the run passed: simulator log deleted (${size:-0} bytes)"
    else
        echo "ios-ui-tests: the run did not pass (status $status): simulator log kept: $SIM_LOG_FILE (${size:-0} bytes)"
    fi
}

sim_log_self_test() {
    local tmp fails=0 out launchd_pid real_streams p
    tmp="$(mktemp -d)" || { echo "ios-ui-tests self-test: no temp dir"; return 1; }
    # The fakes model the real processes: the stream inside the simulator is a child of the simulator's launchd
    # (here a fake one), not of `simctl spawn`; it ignores the first SIGTERM (the worst case of a stream that
    # outlives its stop). The fake xcrun asks the fake launchd for a stream, records its arguments, and prints a
    # line a second until it is ended.
    cat > "$tmp/log" <<FAKE
#!/usr/bin/env bash
seen=0
trap 'seen=\$((seen + 1)); [ \$seen -ge 2 ] && exit 0' TERM
echo \$\$ >> "$tmp/streams.pids"
while :; do sleep 0.1; done
FAKE
    cat > "$tmp/launchd" <<FAKE
#!/usr/bin/env bash
trap 'exit 0' TERM
while :; do
    if [ -e "$tmp/request" ]; then rm -f "$tmp/request"; "$tmp/log" stream & fi
    sleep 0.05
done
FAKE
    cat > "$tmp/xcrun" <<FAKE
#!/usr/bin/env bash
[ "\$1 \$2" = "simctl spawn" ] && [ "\$4 \$5" = "log stream" ] || exit 9
echo "\$*" > "$tmp/args"
touch "$tmp/request"
trap 'exit 0' TERM
echo "predicate: \$*"
while :; do echo "line from \$3"; sleep 1; done
FAKE
    chmod +x "$tmp/log" "$tmp/launchd" "$tmp/xcrun"
    # Its output goes nowhere, so a stream left behind by a failing case cannot hold the caller's pipe open.
    "$tmp/launchd" >/dev/null 2>&1 & launchd_pid=$!
    sim_launchd_pid() { printf '%s' "$launchd_pid"; }
    ok() { echo "ok   $1"; }
    bad() { echo "FAIL $1"; fails=$((fails + 1)); }
    wait_for() { local n=0; while [ $n -lt 50 ] && ! eval "$1"; do sleep 0.1; n=$((n + 1)); done; }
    any_alive() { local p; for p in $(cat "$tmp/streams.pids" 2>/dev/null); do kill -0 "$p" 2>/dev/null && return 0; done; return 1; }
    XCRUN="$tmp/xcrun"

    # A passing run. Started in this shell (a $(...) subshell would leave its stream behind), output in a file.
    sim_log_start SIM-A "$tmp/pass-simulator.log" > "$tmp/start.out"
    out="$(cat "$tmp/start.out")"
    case "$out" in *"capturing the simulator log to $tmp/pass-simulator.log"*) ok "start says where it captures" ;; *) bad "start printed: $out" ;; esac
    wait_for 'grep -q "line from" "$tmp/pass-simulator.log" 2>/dev/null && [ -s "$tmp/streams.pids" ]'
    if grep -q "line from SIM-A" "$tmp/pass-simulator.log"; then ok "the capture streams the given simulator's log"; else bad "nothing captured"; fi
    if grep -q -- "--timeout $(sim_log_timeout) " "$tmp/args" && [ "$(sim_log_timeout)" -gt 0 ]; then
        ok "the stream is bounded by --timeout $(sim_log_timeout) s (the iOS UI step's limit)"
    else bad "no --timeout bound: $(cat "$tmp/args")"; fi
    if grep -q 'process == "TrailMetrics"' "$tmp/pass-simulator.log" && grep -q 'process == "liveactivitiesd"' "$tmp/pass-simulator.log" \
        && grep -q 'com.apple.activitykit' "$tmp/pass-simulator.log" && grep -q 'com.apple.appintents' "$tmp/pass-simulator.log" \
        && grep -q 'process == "SpringBoard"' "$tmp/pass-simulator.log"; then
        ok "the filter names the app, liveactivitiesd, ActivityKit, App Intents and SpringBoard"
    else bad "the filter misses the app, liveactivitiesd, ActivityKit, App Intents or SpringBoard"; fi
    if grep -q 'category == "EventDispatch"' "$tmp/pass-simulator.log" && grep -q 'process == "backboardd"' "$tmp/pass-simulator.log"; then
        ok "the filter names both ends of a tap: backboardd's contact and the app's event"
    else bad "the filter misses an end of a tap (backboardd or UIKit's EventDispatch)"; fi
    if [ -n "$(sim_log_streams)" ]; then ok "the stream inside the simulator is found as the simulator launchd's child"; else bad "the stream is not found"; fi
    sim_log_stop 0 > "$tmp/stop.out"
    out="$(cat "$tmp/stop.out")"
    if any_alive; then bad "a stream that ignored the first SIGTERM still runs after stop"; else ok "stop ends a stream that ignores the first SIGTERM"; fi
    case "$out" in *"simulator log stream ended"*) ok "stop checks and says the stream ended" ;; *) bad "stop 0 printed: $out" ;; esac
    if [ ! -e "$tmp/pass-simulator.log" ]; then ok "a passing run deletes the capture"; else bad "a passing run kept the capture"; fi
    case "$out" in *"simulator log deleted ("*" bytes)"*) ok "the deletion prints the size" ;; *) bad "stop 0 printed: $out" ;; esac

    # A failing run keeps it, with its size.
    : > "$tmp/streams.pids"
    sim_log_start SIM-B "$tmp/fail-simulator.log" > /dev/null
    wait_for 'grep -q "line from" "$tmp/fail-simulator.log" 2>/dev/null && [ -s "$tmp/streams.pids" ]'
    sim_log_stop 65 > "$tmp/stop.out"
    out="$(cat "$tmp/stop.out")"
    if any_alive; then bad "the stream of a failed run still runs"; else ok "stop ends the stream of a failed run"; fi
    if grep -q "line from SIM-B" "$tmp/fail-simulator.log" 2>/dev/null; then ok "a failed run keeps the capture"; else bad "a failed run lost the capture"; fi
    case "$out" in *"simulator log kept: $tmp/fail-simulator.log ("*" bytes)"*) ok "the kept capture is named with its size" ;; *) bad "stop 65 printed: $out" ;; esac

    # A stream that cannot be ended is named, and the run's result is not touched.
    : > "$tmp/streams.pids"
    sim_log_start SIM-C "$tmp/stuck-simulator.log" > /dev/null
    wait_for '[ -s "$tmp/streams.pids" ]'
    real_streams="$(declare -f sim_log_streams)"
    sim_log_streams() { echo 424242; }
    if sim_log_stop 0 > "$tmp/stop.out"; then
        case "$(cat "$tmp/stop.out")" in *"did not end (pid 424242)"*"ends by itself at its timeout"*) ok "a stream that outlives its stop is named in a warning" ;; *) bad "stuck stream printed: $(cat "$tmp/stop.out")" ;; esac
    else bad "a stuck stream failed the stop"; fi
    eval "$real_streams"
    for p in $(cat "$tmp/streams.pids"); do kill -KILL "$p" 2>/dev/null; done

    # Stop without a start, and a file that cannot be written: nothing fails, no stream starts.
    if out="$(sim_log_stop 0)" && [ -z "$out" ]; then ok "stop without a capture does nothing"; else bad "stop without a capture printed: $out"; fi
    rm -f "$tmp/args"
    if sim_log_start SIM-D "$tmp/no-such-dir/x-simulator.log" > "$tmp/start.out"; then
        case "$(cat "$tmp/start.out")" in *"warning: cannot write"*) ok "an unwritable file is a warning, not a failure" ;; *) bad "unwritable file printed: $(cat "$tmp/start.out")" ;; esac
    else bad "an unwritable file failed the start"; fi
    if [ -e "$tmp/args" ]; then bad "a capture started without a file"; else ok "no stream starts without a file"; fi

    # Where the capture goes: --sim-log, else next to TM_UI_STEP_LOG, else none.
    [ "$(sim_log_path "" "/g/87-iOS-UI-tests.log")" = "/g/87-iOS-UI-tests-simulator.log" ] && ok "next to the gate's step log" || bad "path from TM_UI_STEP_LOG: $(sim_log_path "" "/g/87-iOS-UI-tests.log")"
    [ "$(sim_log_path "/x/a.log" "/g/87-iOS-UI-tests.log")" = "/x/a.log" ] && ok "--sim-log wins" || bad "--sim-log path"
    [ -z "$(sim_log_path "" "")" ] && ok "no file given: no capture" || bad "a capture without a file"

    # The timestamps: xcodebuild's lines pass byte for byte, the added lines have the time format and stop at the
    # first test, a silence is named with the time of the line before it, and a failing filter changes nothing.
    local ts_re='^ios-ui-tests: \[[0-9][0-9]:[0-9][0-9]:[0-9][0-9]\.[0-9][0-9][0-9]\] '
    printf '%s\n' 'Command line invocation:' 'Resolve Package Graph' '    export X\=y' 'PruneExplicitPrecompiledModules /x' \
        'ComputeTargetDependencyGraph' "Test Suite 'Selected tests' started at 2026-12-05 16:33:33.730." \
        "Test Case '-[TrailMetricsUITests.A test_a]' started." '    t =     0.05s Launch dev.roozbahani.TrailMetrics' \
        "/x/A.swift:1: error: -[TrailMetricsUITests.A test_a] : boom" "Test Case '-[TrailMetricsUITests.A test_a]' failed (1.0 seconds)." \
        "Test Case '-[TrailMetricsUITests.B test_b]' started." '** TEST FAILED **' > "$tmp/xc.in"
    # The silence is measured where the filter reads, so it starts only once the filter has passed line 6 (polled, at most
    # 10 s): a filter that starts late (CI run 47691802985: 0.23 s) would otherwise shorten the 0.4 s below STAMP_GAP.
    local st_wait=0
    { head -n 6 "$tmp/xc.in"
        until grep -qF "Test Suite 'Selected tests' started" "$tmp/xc.out" 2>/dev/null || [ "$st_wait" -ge 100 ]; do
            sleep 0.1; st_wait=$((st_wait + 1))
        done
        sleep 0.4; tail -n +7 "$tmp/xc.in"; } | STAMP_GAP=0.2 stamp_stream > "$tmp/xc.out"
    if grep -v '^ios-ui-tests: \[' "$tmp/xc.out" | cmp -s - "$tmp/xc.in"; then ok "xcodebuild's lines pass byte for byte, in order"; else bad "the stream changed xcodebuild's lines"; fi
    if grep '^ios-ui-tests: \[' "$tmp/xc.out" | grep -qv "$ts_re"; then bad "an added line without the time format: $(grep '^ios-ui-tests: \[' "$tmp/xc.out" | grep -v "$ts_re" | head -1)"
    else ok "every added line has the [HH:MM:SS.mmm] time"; fi
    if grep -qE "${ts_re}xcodebuild: first output$" "$tmp/xc.out" && grep -qE "${ts_re}xcodebuild: package graph resolution$" "$tmp/xc.out" \
        && grep -qE "${ts_re}xcodebuild: build start" "$tmp/xc.out" && grep -qE "${ts_re}xcodebuild: build: last steps" "$tmp/xc.out" \
        && grep -qE "${ts_re}xcodebuild: first test suite started$" "$tmp/xc.out"; then
        ok "the first output and xcodebuild's named steps are timed"
    else bad "a named step has no time: $(grep '^ios-ui-tests' "$tmp/xc.out")"; fi
    if grep -B1 "^Test Case '-\[TrailMetricsUITests.A test_a\]' started" "$tmp/xc.out" | grep -qE "${ts_re}xcodebuild: first test started$" \
        && grep -qE "${ts_re}xcodebuild: output again after [0-9]+\.[0-9]{3} s without any \(the line before it at [0-9:]{8}\.[0-9]{3}\)$" "$tmp/xc.out"; then
        ok "the first test and the silence before it are timed"
    else bad "first test or silence not timed: $(grep '^ios-ui-tests' "$tmp/xc.out")"; fi
    if [ "$(sed -n "/^Test Case '-\[TrailMetricsUITests.A test_a\]' started/,\$p" "$tmp/xc.out" | grep -c '^ios-ui-tests: \[')" = 1 ] \
        && tail -n 1 "$tmp/xc.out" | grep -qE "${ts_re}xcodebuild: output ended \(12 lines\)$"; then
        ok "after the first test only the end of the output is added"
    else bad "lines added after the first test: $(sed -n "/A test_a\]' started/,\$p" "$tmp/xc.out" | grep '^ios-ui-tests')"; fi
    printf '%s\n' "11:05:01 /x/A.swift:16: error: -[TrailMetricsUITests.DetailsUITests test_x] : Failed to launch" > "$tmp/sig.in"
    if [ "$(stamp_stream < "$tmp/sig.in" | sed -n 's/.*error: -\[TrailMetricsUITests\.\([A-Za-z0-9_]*\) \([A-Za-z0-9_]*\)\] : \(.*\)$/\1.\2: \3/p')" = "DetailsUITests.test_x: Failed to launch" ]; then
        ok "the failure signature that scripts/ui-flake.sh reads is unchanged"
    else bad "the failure signature changed"; fi
    # A filter that fails: every line still arrives, and the producer's status is its own (not cut off by SIGPIPE).
    local real_perl="$STAMP_PERL" rcs
    STAMP_PERL='exit 3;'
    rcs="$( { seq 1 20000; exit 65; } | stamp_stream > "$tmp/fail.out"; echo "${PIPESTATUS[0]} ${PIPESTATUS[1]}")"
    STAMP_PERL="$real_perl"
    if [ "$rcs" = "65 0" ] && [ "$(wc -l < "$tmp/fail.out" | tr -d ' ')" = 20000 ]; then ok "a failing filter passes every line and keeps the producer's status"
    else bad "a failing filter: statuses $rcs, $(wc -l < "$tmp/fail.out" | tr -d ' ') lines"; fi
    if stamp "a phase start" | grep -qE "${ts_re}a phase start$"; then ok "a phase start prints its time"; else bad "stamp printed: $(stamp "a phase start")"; fi

    # The xcodebuild arguments for one, several or no --tests.
    local args_out
    args_out="$(ui_test_args_self_test)" || fails=$((fails + $?))
    printf '%s\n' "$args_out"

    # Nothing of the fakes is left.
    kill -TERM "$launchd_pid" 2>/dev/null; wait "$launchd_pid" 2>/dev/null
    if any_alive || kill -0 "$launchd_pid" 2>/dev/null; then bad "a fake process is left running"; else ok "no stream is left running"; fi
    rm -rf -- "$tmp"
    if [ $fails -eq 0 ]; then echo "ios-ui-tests self-test: all passed"; return 0; fi
    echo "ios-ui-tests self-test: $fails failed"; return 1
}

# sim_log_path <--sim-log value> <TM_UI_STEP_LOG value>: the capture's file, or nothing (no capture).
sim_log_path() {
    if [ -n "$1" ]; then printf '%s' "$1"; return; fi
    [ -n "$2" ] && printf '%s-simulator.log' "${2%.log}"
}

# --- the timestamps (where the time before the first test goes) ---
# The script's own phases print `ios-ui-tests: [HH:MM:SS.mmm] <phase> start` (stamp). xcodebuild's output passes
# through stamp_stream, one long-lived perl process: every line passes byte for byte, so whatever reads the step's log
# (scripts/ui-flake.sh's failure signature) reads the same lines. Until the first `Test Case '...' started` line it adds
# its own lines, `ios-ui-tests: [HH:MM:SS.mmm] xcodebuild: <what>`, before the line they time: the first output, the
# steps xcodebuild names (package graph, pre-actions, the build's start, its last steps, the result lines, install or
# launch lines, the runner's `Running tests...`, the first suite) and every line that comes after STAMP_GAP seconds
# or more without output, with the time of the line before it (the end of the build-for-testing is the line before
# the silence that ends with `Running tests...`). After the first test it adds nothing but the end of the output. The
# time is the line's arrival at the filter. The timestamps never change the run: a perl that is missing or fails hands
# the rest of the stream to `cat`, so xcodebuild is never cut off by a closed pipe, and its exit status is still
# ${PIPESTATUS[0]}.
STAMP_GAP="${TM_STAMP_GAP:-1}"
# shellcheck disable=SC2016 # perl code, expanded by perl
STAMP_PERL='
use strict; use warnings; use Time::HiRes qw(time);
$| = 1;
my $gap = $ENV{STAMP_GAP} || 1;
sub ts { my $t = shift; my @l = localtime($t); sprintf("%02d:%02d:%02d.%03d", $l[2], $l[1], $l[0], int(($t - int($t)) * 1000)); }
my ($last, $n, $tested, %once) = (0, 0, 0);
my $line;
while (defined($line = <STDIN>)) {
    if (!$tested) {
        my $now = time; my $s = ts($now); my $what;
        if ($n == 0) { print "ios-ui-tests: [$s] xcodebuild: first output\n"; }
        elsif ($now - $last >= $gap) {
            printf "ios-ui-tests: [%s] xcodebuild: output again after %.3f s without any (the line before it at %s)\n", $s, $now - $last, ts($last);
        }
        if ($line =~ /Test Case \x27.*\x27 started/) { $what = "first test started"; $tested = 1; }
        elsif ($line =~ /^Resolve Package Graph/) { $what = "package graph resolution"; }
        elsif ($line =~ /^Run pre-actions/) { $what = "scheme pre-actions"; }
        elsif ($line =~ /^ComputeTargetDependencyGraph/) { $what = "build start (target dependency graph)"; }
        elsif ($line =~ /^PruneExplicitPrecompiledModules/ && !$once{prune}++) { $what = "build: last steps (PruneExplicitPrecompiledModules)"; }
        elsif ($line =~ /^note: Removed stale file/ && !$once{stale}++) { $what = "build: removing stale files"; }
        elsif ($line =~ /^\*\* .+ \*\*\s*$/) { $what = "result line"; }
        elsif ($line =~ /\b(?:install(?:ed|ing)?|launch(?:ed|ing)?)\b/i) { $what = "install or launch line"; }
        elsif ($line =~ /Running tests\.\.\./) { $what = "the test runner is running tests"; }
        elsif ($line =~ /^Test Suite \x27.*\x27 started/ && !$once{suite}++) { $what = "first test suite started"; }
        print "ios-ui-tests: [$s] xcodebuild: $what\n" if defined $what;
        $last = $now;
    }
    $n++;
    print $line;
}
print "\n" if defined($line) && $line !~ /\n\z/;
printf "ios-ui-tests: [%s] xcodebuild: output ended (%d lines)\n", ts(time), $n;
'

# stamp_stream: copies standard input to standard output with the timestamp lines above. Never fails: whatever perl
# did not read (perl missing, or failing) goes through cat.
stamp_stream() {
    STAMP_GAP="$STAMP_GAP" perl -e "$STAMP_PERL" 2>/dev/null || cat
}

# stamp <phase>: prints `ios-ui-tests: [HH:MM:SS.mmm] <phase>`. Never fails: without perl, the time has whole seconds.
stamp() {
    local t
    t="$(perl -MTime::HiRes=time -e 'my $t = time; my @l = localtime($t); printf("%02d:%02d:%02d.%03d", $l[2], $l[1], $l[0], int(($t - int($t)) * 1000))' 2>/dev/null)" \
        || t="$(date +%H:%M:%S).???"
    echo "ios-ui-tests: [$t] $*"
}

SIM_NAME="TrailMetrics_UITest"
DEVICE_TYPE="com.apple.CoreSimulator.SimDeviceType.iPhone-17"
DEVICE_TYPE_NAME="iPhone 17"
RUNTIME="com.apple.CoreSimulator.SimRuntime.iOS-26-5"
RUNTIME_NAME="iOS 26.5"

# ui_test_args <simulator id> [<test>...]: sets the array `args`, the arguments of the one xcodebuild run: one
# `-only-testing:` per named test (a class or a method), in the order given; with none, the full suite without
# LaunchPerformanceTests and ReleaseSmokeUITests. With `release_smoke=1`, the Release configuration and
# ReleaseSmokeUITests alone.
ui_test_args() {
    local sim="$1" t
    shift
    args=(
        test
        -project TrailMetrics.xcodeproj
        -scheme TrailMetricsUITests
        -destination "platform=iOS Simulator,id=$sim"
        -test-timeouts-enabled YES
        -maximum-test-execution-time-allowance 90
        -skipMacroValidation
    )
    if [ "${release_smoke:-0}" = 1 ]; then
        args+=(-configuration Release -derivedDataPath "$RELEASE_SMOKE_DATA" -only-testing:TrailMetricsUITests/ReleaseSmokeUITests)
    elif [ $# -gt 0 ]; then
        for t in "$@"; do args+=(-only-testing:"$t"); done
    else
        args+=(-skip-testing:TrailMetricsUITests/LaunchPerformanceTests -skip-testing:TrailMetricsUITests/ReleaseSmokeUITests)
    fi
    args+=(CODE_SIGNING_ALLOWED=NO ARCHS=arm64 EXCLUDED_ARCHS=x86_64 ONLY_ACTIVE_ARCH=NO)
}

# empty_smoke_build <derived data>: the Release smoke test's build output goes, the fetched packages stay.
empty_smoke_build() { rm -rf "$1/Build" && [ ! -e "$1/Build" ]; }

# The self-test of ui_test_args: one test keeps the arguments of a single --tests run, several give one
# -only-testing: each in one run, none the full suite.
ui_test_args_self_test() {
    local fails=0 got
    local base='test -project TrailMetrics.xcodeproj -scheme TrailMetricsUITests -destination platform=iOS Simulator,id=SIM -test-timeouts-enabled YES -maximum-test-execution-time-allowance 90 -skipMacroValidation'
    local tail='CODE_SIGNING_ALLOWED=NO ARCHS=arm64 EXCLUDED_ARCHS=x86_64 ONLY_ACTIVE_ARCH=NO'
    ui_test_args SIM TrailMetricsUITests/LaunchUITests; got="${args[*]}"
    if [ "$got" = "$base -only-testing:TrailMetricsUITests/LaunchUITests $tail" ] && [ ${#args[@]} = 17 ]; then echo "ok   one class: one -only-testing:, as before"
    else echo "FAIL one class: $got"; fails=$((fails + 1)); fi
    ui_test_args SIM TrailMetricsUITests/AccessibilityAuditUITests TrailMetricsUITests/LaunchUITests TrailMetricsUITests/RouteGenerateTwiceUITests/test_a; got="${args[*]}"
    if [ "$got" = "$base -only-testing:TrailMetricsUITests/AccessibilityAuditUITests -only-testing:TrailMetricsUITests/LaunchUITests -only-testing:TrailMetricsUITests/RouteGenerateTwiceUITests/test_a $tail" ]; then
        echo "ok   several classes: one xcodebuild run with one -only-testing: each, in order, no -skip-testing:"
    else echo "FAIL several classes: $got"; fails=$((fails + 1)); fi
    ui_test_args SIM; got="${args[*]}"
    if [ "$got" = "$base -skip-testing:TrailMetricsUITests/LaunchPerformanceTests -skip-testing:TrailMetricsUITests/ReleaseSmokeUITests $tail" ]; then
        echo "ok   no --tests: the full suite without LaunchPerformanceTests and ReleaseSmokeUITests"
    else echo "FAIL no --tests: $got"; fails=$((fails + 1)); fi
    release_smoke=1 ui_test_args SIM; got="${args[*]}"
    if [ "$got" = "$base -configuration Release -derivedDataPath $RELEASE_SMOKE_DATA -only-testing:TrailMetricsUITests/ReleaseSmokeUITests $tail" ]; then
        echo "ok   --release-smoke: the Release configuration, its own derived data and ReleaseSmokeUITests alone"
    else echo "FAIL --release-smoke: $got"; fails=$((fails + 1)); fi
    local data; data="$(mktemp -d)"
    mkdir -p "$data/Build/Products/Release-iphonesimulator/TrailMetrics.app/Old.bundle" "$data/SourcePackages/checkouts"
    if empty_smoke_build "$data" && [ ! -e "$data/Build" ] && [ -d "$data/SourcePackages/checkouts" ] && empty_smoke_build "$data"; then
        echo "ok   the Release smoke test's old build is emptied, its packages stay, and an empty folder is fine"
    else echo "FAIL the Release smoke test's old build is still there: $(cd "$data" && find . -name '*.bundle')"; fails=$((fails + 1)); fi
    rm -rf "$data"
    return $fails
}

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RELEASE_SMOKE_DATA="$ROOT/build/release-smoke-derived-data"   # the fetched packages in it stay between runs
only=()
sim_log=""
release_smoke=0
while [ $# -gt 0 ]; do
    case "$1" in
        --tests) only+=("${2:?--tests needs TrailMetricsUITests/Class[/method]}"); shift 2 ;;
        --release-smoke) release_smoke=1; shift ;;
        --sim-log) sim_log="${2:?--sim-log needs a file}"; shift 2 ;;
        --self-test) sim_log_self_test; exit $? ;;
        -h|--help) sed -n '2,39p' "$0"; exit 0 ;;
        *) echo "ios-ui-tests: unknown argument: $1" >&2; exit 2 ;;
    esac
done

fail_env() { echo "ios-ui-tests: $*" >&2; exit 2; }
stamp "step start: checks and the simulator's lookup"

filter="$ROOT/scripts/filter-xcode-log.sh"
[ -x "$filter" ] || fail_env "scripts/filter-xcode-log.sh is missing or not executable: xcodebuild not run"
command -v xcrun >/dev/null 2>&1 || fail_env "xcrun not found"
command -v python3 >/dev/null 2>&1 || fail_env "python3 not found"
xcrun simctl list runtimes available | grep -qF "$RUNTIME" \
    || fail_env "the pinned runtime $RUNTIME_NAME ($RUNTIME) is not installed (see LEARNINGS.md: xcodebuild -downloadPlatform iOS)"

# The simulator named $SIM_NAME with the pinned type and runtime: its UDID, or nothing. Another device of that
# name (an older pin) is ours too: it is deleted so that the pin is exact.
find_sim() {
    xcrun simctl list devices -j | python3 -I -c '
import json, sys
name, dtype, runtime, mode = sys.argv[1:5]
data = json.load(sys.stdin)["devices"]
for rt, devices in data.items():
    for d in devices:
        if d.get("name") != name:
            continue
        ok = rt == runtime and d.get("deviceTypeIdentifier") == dtype and d.get("isAvailable", False)
        if mode == "stale" and not ok:
            print(d["udid"])
        if mode == "good" and ok:
            print(d["udid"])
' "$SIM_NAME" "$DEVICE_TYPE" "$RUNTIME" "$1"
}

for stale in $(find_sim stale); do
    xcrun simctl shutdown "$stale" >/dev/null 2>&1 || true
    xcrun simctl delete "$stale" || fail_env "could not delete the stale simulator $stale"
done
SIM_ID="$(find_sim good | head -1)"
if [ -z "$SIM_ID" ]; then
    SIM_ID="$(xcrun simctl create "$SIM_NAME" "$DEVICE_TYPE" "$RUNTIME")" || fail_env "could not create the simulator"
fi

# A capture still running here (an environment stop, an interrupted run) is ended and kept.
cleanup() { sim_log_stop 1 >/dev/null; xcrun simctl shutdown "$SIM_ID" >/dev/null 2>&1 || true; }
trap cleanup EXIT

stamp "simulator shutdown start"
xcrun simctl shutdown "$SIM_ID" >/dev/null 2>&1 || true
stamp "simulator erase start"
xcrun simctl erase "$SIM_ID" || fail_env "could not erase the simulator $SIM_ID"
stamp "simulator boot start"
xcrun simctl boot "$SIM_ID" || fail_env "could not boot the simulator $SIM_ID"
stamp "simulator bootstatus start"
xcrun simctl bootstatus "$SIM_ID" -b >/dev/null 2>&1 || fail_env "the simulator $SIM_ID did not finish booting"

stamp "pins start (runtime build, xcodebuild -version)"
runtime_build="$(xcrun simctl list runtimes | grep -F "$RUNTIME" | sed -n 's/.*(\([0-9.]*\) - \([A-Za-z0-9]*\)).*/\1 \2/p' | head -1)"
xcode="$(xcodebuild -version 2>/dev/null | tr '\n' ' ')"
echo "ios-ui-tests: simulator $SIM_NAME $SIM_ID, $DEVICE_TYPE_NAME, $RUNTIME_NAME (${runtime_build:-unknown}), $xcode"
sim_log="$(sim_log_path "$sim_log" "${TM_UI_STEP_LOG:-}")"
stamp "simulator log capture start"
[ -z "$sim_log" ] || sim_log_start "$SIM_ID" "$sim_log"

cd "$ROOT" || fail_env "cannot enter $ROOT"
if [ "$release_smoke" = 1 ]; then
    [ ${#only[@]} -eq 0 ] || fail_env "--release-smoke runs ReleaseSmokeUITests alone: no --tests with it"
    # Built here, before xcodebuild, as the uitest variant is below; the scheme's pre-action and the app's build phase
    # (CONFIGURATION=Release) then find it up to date. The release variant has no UI-test seam.
    stamp "framework build start (scripts/build-kmp-framework.sh --variant release)"
    scripts/build-kmp-framework.sh --variant release || { status=$?; sim_log_stop "$status"; exit 1; }
    empty_smoke_build "$RELEASE_SMOKE_DATA" || fail_env "could not empty $RELEASE_SMOKE_DATA/Build: a smoke test on an old build proves nothing"
else
    stamp "framework build start (scripts/build-kmp-framework.sh --variant uitest)"
    scripts/build-kmp-framework.sh --variant uitest || { status=$?; sim_log_stop "$status"; exit 1; }
fi
cd iosApp || fail_env "no iosApp directory"
args=()
ui_test_args "$SIM_ID" ${only[@]+"${only[@]}"}
set -o pipefail
if [ "$release_smoke" = 1 ]; then
    echo "ios-ui-tests: tests: ReleaseSmokeUITests on the Release build (no UI-test seam)"
elif [ ${#only[@]} -gt 0 ]; then
    echo "ios-ui-tests: tests: ${#only[@]} named (${only[*]})"
else
    echo "ios-ui-tests: tests: the full suite (without LaunchPerformanceTests and ReleaseSmokeUITests)"
fi
stamp "xcodebuild start"
# The status is xcodebuild's, whatever the filters after it do (stamp_stream never closes the pipe early).
xcodebuild "${args[@]}" 2>&1 | "$filter" | stamp_stream
status=${PIPESTATUS[0]}
stamp "xcodebuild end (status $status)"
sim_log_stop "$status"
stamp "step end"
exit "$status"
