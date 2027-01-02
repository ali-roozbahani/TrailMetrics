#!/usr/bin/env bash
# Runs the Android instrumented tests (androidApp/app/src/androidTest) on a dedicated emulator.
#
#   scripts/android-ui-tests.sh [--tests <class-or-method>] [--keep-emulator] [--logcat <file>]
#   scripts/android-ui-tests.sh --self-test    the device log's keep rule, with a fake adb, the Maps key check, the emulator's start
#
# It stops before the emulator starts when MAPS_API_KEY in local.properties is empty or missing (owner decision of
# 2026-12-23): the app is then built without a Maps key, and the tests that need the map fail minutes later with nothing
# that names the cause. The check answers only "there is a value" or not; it never prints, logs or stores the value.
#
# The emulator is an AVD of this script's own, TrailMetrics_UITest, on its own console port. The
# developer's own AVDs (Pixel_10 and any other) are never started, wiped, copied or installed on:
#   - the AVD directory is written from the explicit config below, with no user data copied from another AVD;
#   - the emulator starts headless with -wipe-data on port $PORT, so its serial is $SERIAL;
#   - every adb and Gradle call is pinned with ANDROID_SERIAL=$SERIAL, so a second device that is attached
#     (the developer's emulator, a phone) is never a target;
#   - if $SERIAL is already attached, the script refuses instead of reusing it (it may not be ours).
# Right after the boot it switches the emulator's Play Store app off. The Play Store would update Google Play services
# during the tests, and Google's library then ends the app's process, which the run reports as "Process crashed"
# (CI_FLAKES.md, android-ui-process-death-phase2-crashed). A Play Store that cannot be switched off is a warning.
# It prints the pins the run used (emulator version, image, API level, ABI) so a gate log says on what it ran.
# The Gradle call goes through scripts/heavy-run.sh (one heavy run at a time on this Mac).
# Three runs on that one emulator, in order. First the normal instrumented tests through Gradle, which leave out the
# classes annotated @HostDrivenPhase. Then the host-driven block: the process-death test of the Route screen's plan
# (ProcessDeathPlanPhase1Test, ProcessDeathPlanPhase2Test). It installs the app and test APKs once (Gradle has
# uninstalled them), runs phase 1 with `adb shell am instrument`, force-stops the app from the host, and runs phase 2
# the same way; the state between them is the app's Room database, and phase 2 clears it. Phase 2 does not run after
# a failed phase 1. Third, the minified app's smoke test: androidApp/benchmark's MinifiedAppSmokeTest against the
# app's `benchmark` build type (release with R8 and its keep rules, debug-signed), a black box that fails when a keep
# rule the app needs is missing (docs/release/android-release-build.md); the module's ColdStartBenchmark does not run.
# `--tests <class-or-method>` filters the normal tests; a filter that names ProcessDeathPlan runs only the host-driven
# block, and one that names MinifiedAppSmokeTest only the smoke test.
# A run that does not pass keeps the device log: `adb logcat -d`, written right after the normal tests failed and right
# after a host-driven phase failed (before the next phase or the emulator's end), each under a header line, to
# `--logcat <file>` or, when TM_UI_STEP_LOG names the step's log (the gate sets it), `<that log without .log>-logcat.log`
# next to it. A passing run writes nothing. The buffers hold the whole run (a full passing run's `logcat -d` measured
# 15 MB, 107,510 lines, on 2026-12-04). The dump never changes the run's result: an adb that fails is a warning.
# A dump after a reboot holds nothing from before it, so with the same file the run also streams the device log from the
# emulator's start (`<file without .log>-stream.log`, attaching again after a reboot), and a run that does not pass also
# keeps the emulator's own log with the kernel's messages (`-emulator.log`) and the device's boot reason and crash records (`-boot.log`); a passing
# run deletes them ("The device log from the start of the run", below). None of it changes the result either.
# No retries: the emulator is started once and the tests run once. Exit status is the tests' (1 for a failure of
# either run), 2 for an environment problem (no Maps key, no SDK, the emulator did not boot).
set -euo pipefail

AVD_NAME="TrailMetrics_UITest"
PORT=5560
SERIAL="emulator-${PORT}"
SYSTEM_IMAGE="system-images/android-37.1/google_apis_playstore_ps16k/arm64-v8a/"
BOOT_TIMEOUT_S=240
SHUTDOWN_TIMEOUT_S=30

SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
EMULATOR="$SDK/emulator/emulator"
ADB="${TM_ADB:-$SDK/platform-tools/adb}"   # the self-test gives a fake one
AVD_HOME="${ANDROID_AVD_HOME:-$HOME/.android/avd}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# has_maps_key <properties file>: 0 when MAPS_API_KEY has a value there (the last line of that name counts, as in Gradle).
# The value stays inside awk: no output, no shell variable and no argument holds it, so a trace (bash -x) has nothing to show.
has_maps_key() {
    awk '/^[ \t\f]*MAPS_API_KEY[ \t\f]*([=:]|$)/ { sub(/^[ \t\f]*MAPS_API_KEY[ \t\f]*[=:]?/, ""); gsub(/[ \t\f\r]/, ""); found = ($0 != "") }
        END { exit !found }' "$1" 2>/dev/null
}

# logcat_path <--logcat value> <TM_UI_STEP_LOG value>: the device log's file, or nothing (no dump).
logcat_path() {
    if [ -n "$1" ]; then printf '%s' "$1"; return; fi
    [ -z "$2" ] || printf '%s-logcat.log' "${2%.log}"
}

# keep_logcat_if_failed <status> <what ran>: appends `adb logcat -d` to $LOGCAT_FILE when <status> is not 0. Never
# fails the run.
LOGCAT_FILE=""
keep_logcat_if_failed() {
    local status="$1" label="$2" size
    [ "$status" != 0 ] && [ -n "$LOGCAT_FILE" ] || return 0
    if { echo "== adb logcat -d, after $label failed ($(date -u +%Y-%m-%dT%H:%M:%SZ))"; "$ADB" -s "$SERIAL" logcat -d; } \
        >> "$LOGCAT_FILE" 2>&1; then
        size="$(wc -c < "$LOGCAT_FILE" | tr -d ' ')"
        echo "android-ui-tests: $label failed: device log kept: $LOGCAT_FILE ($size bytes)"
    else
        echo "android-ui-tests: warning: the device log after $label could not be kept (adb failed)"
    fi
    return 0
}

# The device log from the start of the run (owner entry android-ui-gate-keeps-device-log-from-start). The dump above is taken
# after a failure, and when the emulator has rebooted by then it holds nothing from before the reboot. So, next to the dump:
#   <dump without .log>-stream.log    `adb logcat -v threadtime -b all`, streamed from the emulator's start to the run's end;
#                                     when the device goes away (a reboot) the stream waits for it and attaches again, each
#                                     attach under its own header line, so the lines from before the reboot stay
#   <dump without .log>-emulator.log  on a failure only: the emulator's own log of this run, with the kernel's messages (-show-kernel)
#   <dump without .log>-boot.log      on a failure only: the device's state, its boot-reason properties, the kernel's crash
#                                     records (/sys/fs/pstore, readable or not), the dropbox entries of a boot, restart, kernel
#                                     message or crash, and the crash buffer; each read bounded by scripts/run-limited.sh
# A run that passes deletes all three. Nothing here changes the run's result: a capture that fails is a warning, and every
# read is bounded, so a device that does not answer costs seconds, not the step's time limit.
STREAM_PID=""
EVIDENCE_READ_LIMIT="${TM_EVIDENCE_READ_LIMIT:-15}"
evidence_path() { [ -n "$LOGCAT_FILE" ] && printf '%s-%s.log' "${LOGCAT_FILE%.log}" "$1"; }

# stream_device_log: runs in the background until stop_device_log_stream ends it.
stream_device_log() {
    local n=0
    while :; do
        "$ADB" -s "$SERIAL" wait-for-device >/dev/null 2>&1 || sleep 2
        n=$((n + 1))
        echo "== adb logcat -v threadtime -b all, attach $n ($(date -u +%Y-%m-%dT%H:%M:%SZ))"
        "$ADB" -s "$SERIAL" logcat -v threadtime -b all 2>&1 || true
        echo "== the log stream ended ($(date -u +%Y-%m-%dT%H:%M:%SZ)): the device went away or adb stopped"
        sleep 1
    done
}

# start_device_log_stream: starts the stream when there is a file to keep it in (as for the dump). Never fails the run.
start_device_log_stream() {
    local file
    file="$(evidence_path stream)" || return 0
    if : > "$file" 2>/dev/null; then
        stream_device_log >> "$file" 2>&1 &
        STREAM_PID=$!
    else
        echo "android-ui-tests: warning: the device log stream could not be started ($file cannot be written)"
    fi
    return 0
}

# stop_device_log_stream: ends the stream and the adb it runs (the adb first, so the loop does not attach again).
stop_device_log_stream() {
    [ -n "$STREAM_PID" ] || return 0
    kill -STOP "$STREAM_PID" 2>/dev/null || true
    pkill -P "$STREAM_PID" 2>/dev/null || true
    kill "$STREAM_PID" 2>/dev/null || true
    kill -CONT "$STREAM_PID" 2>/dev/null || true
    wait "$STREAM_PID" 2>/dev/null || true
    STREAM_PID=""
    return 0
}

# limited_adb <args>: one adb call, bounded.
limited_adb() { "$ROOT/scripts/run-limited.sh" "$EVIDENCE_READ_LIMIT" "$ADB" -s "$SERIAL" "$@"; }

# keep_boot_state <file>: the device's state, boot reason and crash records. Returns 1 when the device could not be read.
keep_boot_state() {
    local file="$1" state
    {
        echo "== the device after the failed run ($(date -u +%Y-%m-%dT%H:%M:%SZ))"
        state="$(limited_adb get-state 2>&1 | tr -d '\r')" || true
        echo "adb get-state: ${state:-no answer}"
        [ "$state" = device ] || { echo "== the device is not available, so nothing more is read; the stream holds what it saw"; return 1; }
        echo "== boot reason (getprop)"
        limited_adb shell getprop 2>&1 | grep -E 'boot\.reason|bootreason|sys\.boot_completed|ro\.runtime\.firstboot' || true
        echo "== kernel crash records (/sys/fs/pstore; an emulator image without root may refuse it)"
        limited_adb shell 'ls -l /sys/fs/pstore 2>&1; for f in /sys/fs/pstore/*; do [ -f "$f" ] && { echo "-- $f"; cat "$f" 2>&1; }; done' 2>&1 || true
        echo "== dropbox entries of a boot, a restart, a kernel message or a crash"
        limited_adb shell 'for t in SYSTEM_BOOT SYSTEM_RESTART SYSTEM_LAST_KMSG SYSTEM_TOMBSTONE system_server_crash system_server_watchdog system_app_crash; do echo "-- $t"; dumpsys dropbox --print "$t" 2>&1; done' 2>&1 || true
        echo "== the crash buffer (adb logcat -d -b crash)"
        limited_adb logcat -d -b crash 2>&1 || true
    } >> "$file" 2>&1
}

# finish_device_evidence <run status>: stops the stream; a passing run deletes the evidence, a failed one keeps it with the
# emulator's log and the device's boot state, and names each kept file. Never fails and never changes the status.
finish_device_evidence() {
    local status="$1" stream emu boot size
    stop_device_log_stream
    stream="$(evidence_path stream)" || return 0
    emu="$(evidence_path emulator)"; boot="$(evidence_path boot)"
    if [ "$status" = 0 ]; then
        rm -f -- "$stream" "$emu" "$boot" 2>/dev/null || true
        return 0
    fi
    if [ -s "$stream" ]; then
        size="$(wc -c < "$stream" | tr -d ' ')"
        echo "android-ui-tests: the run failed: the device log from the start of the run kept: $stream ($size bytes)"
    else
        echo "android-ui-tests: warning: the device log stream holds nothing (${stream})"
    fi
    if [ -n "${EMULATOR_LOG:-}" ] && [ -f "$EMULATOR_LOG" ] && cp -- "$EMULATOR_LOG" "$emu" 2>/dev/null; then
        echo "android-ui-tests: the emulator's own log kept: $emu"
    else
        echo "android-ui-tests: warning: the emulator's own log could not be kept (${EMULATOR_LOG:-no log})"
    fi
    if keep_boot_state "$boot"; then
        echo "android-ui-tests: the device's boot reason and crash records kept: $boot"
    else
        echo "android-ui-tests: warning: the device could not be read after the failure; what was seen is in $boot"
    fi
    return 0
}

# switch_off_play_store: `pm` exits 0 also for some failures, so the new state is read from what it prints. Never fails the run.
switch_off_play_store() {
    local out
    out="$("$ADB" -s "$SERIAL" shell pm disable-user --user 0 com.android.vending 2>&1 | tr -d '\r')" || true
    case "$out" in
        *"new state: disabled-user"*) echo "android-ui-tests: the emulator's Play Store is off (no update during the tests)" ;;
        *) echo "android-ui-tests: warning: the emulator's Play Store could not be switched off: $out" ;;
    esac
    return 0
}

logcat_self_test() {
    local tmp fails=0 out
    tmp="$(mktemp -d)" || { echo "android-ui-tests self-test: no temp dir"; return 1; }
    printf '#!/bin/sh
[ "$3" = logcat ] && [ "$4" = -d ] || exit 9
echo "12-04 12:00:00.000 E AndroidRuntime: FATAL EXCEPTION: main"
' > "$tmp/adb-ok"
    printf '#!/bin/sh
exit 1
' > "$tmp/adb-fail"
    chmod +x "$tmp/adb-ok" "$tmp/adb-fail"
    ok() { echo "ok   $1"; }
    bad() { echo "FAIL $1"; fails=$((fails + 1)); }

    ADB="$tmp/adb-ok"; LOGCAT_FILE="$tmp/run-logcat.log"
    out="$(keep_logcat_if_failed 0 "the normal tests")"
    if [ -z "$out" ] && [ ! -e "$LOGCAT_FILE" ]; then ok "a passing run keeps nothing"; else bad "a passing run kept: $out"; fi
    out="$(keep_logcat_if_failed 1 "the normal tests")"
    case "$out" in *"the normal tests failed: device log kept: $LOGCAT_FILE ("*" bytes)"*) ok "a failure keeps the device log and names it with its size" ;; *) bad "failure printed: $out" ;; esac
    if grep -q "== adb logcat -d, after the normal tests failed" "$LOGCAT_FILE" && grep -q "FATAL EXCEPTION" "$LOGCAT_FILE"; then
        ok "the kept file has the header and the log"
    else bad "the kept file misses the header or the log"; fi
    keep_logcat_if_failed 1 "phase ProcessDeathPlanPhase2Test" > /dev/null
    if [ "$(grep -c '^== adb logcat -d, after' "$LOGCAT_FILE")" = 2 ]; then ok "a failed phase adds its own dump to the same file"
    else bad "the phase dump is not added"; fi
    ADB="$tmp/adb-fail"
    if out="$(keep_logcat_if_failed 1 "the normal tests")"; then
        case "$out" in *"warning: the device log after the normal tests could not be kept"*) ok "an adb that fails is a warning, not a failure" ;; *) bad "adb failure printed: $out" ;; esac
    else bad "an adb that fails failed the run"; fi
    ADB="$tmp/adb-ok"; LOGCAT_FILE=""
    if [ -z "$(keep_logcat_if_failed 1 "the normal tests")" ]; then ok "no file given: no dump"; else bad "a dump without a file"; fi
    [ "$(logcat_path "" "/g/87-Android-UI-tests.log")" = "/g/87-Android-UI-tests-logcat.log" ] && ok "next to the gate's step log" || bad "path from TM_UI_STEP_LOG"
    [ "$(logcat_path "/x/a.log" "/g/87-Android-UI-tests.log")" = "/x/a.log" ] && ok "--logcat wins" || bad "--logcat path"
    [ -z "$(logcat_path "" "")" ] && ok "no file given: no path" || bad "a path without a file"

    printf '#!/bin/sh
[ "$*" = "-s %s shell pm disable-user --user 0 com.android.vending" ] || exit 9
echo "Package com.android.vending new state: disabled-user"
' "$SERIAL" > "$tmp/adb-pm"
    chmod +x "$tmp/adb-pm"
    ADB="$tmp/adb-pm"
    case "$(switch_off_play_store)" in *"Play Store is off"*) ok "the Play Store is switched off on this script's emulator" ;; *) bad "the Play Store is not switched off" ;; esac
    ADB="$tmp/adb-fail"
    if out="$(switch_off_play_store)"; then
        case "$out" in *"warning: the emulator's Play Store could not be switched off"*) ok "a Play Store that stays on is a warning" ;; *) bad "Play Store failure printed: $out" ;; esac
    else bad "a Play Store that stays on failed the run"; fi

    # The device log from the start of the run, with a fake adb that acts out a reboot: the first stream prints a line and
    # ends (the device went away), the next attach prints one and stays until it is stopped.
    printf '#!/bin/sh
shift 2
case "$1" in
    wait-for-device) exit 0 ;;
    get-state) echo device ;;
    logcat)
        if [ "$2" = -v ]; then
            n=$(cat "$TM_FAKE_ATTACH" 2>/dev/null || echo 0); n=$((n + 1)); echo "$n" > "$TM_FAKE_ATTACH"
            if [ "$n" = 1 ]; then echo "line before the reboot"; exit 1; fi
            echo "line after the reboot"; exec sleep 30
        fi
        [ "$2" = -d ] && [ "$3" = -b ] && { echo "crash buffer line"; exit 0; }
        echo "FATAL EXCEPTION"; exit 0 ;;
    shell)
        case "$2" in
            getprop) printf "[ro.boot.bootreason]: [kernel_panic]\\n[sys.boot.reason]: [watchdog]\\n" ;;
            *pstore*) echo "-- /sys/fs/pstore/console-ramoops-0"; echo "Kernel panic - not syncing" ;;
            *dropbox*) echo "-- SYSTEM_BOOT"; echo "boot entry" ;;
        esac ;;
esac
' > "$tmp/adb-reboot"
    chmod +x "$tmp/adb-reboot"
    echo "emulator line" > "$tmp/emulator.log"
    # run_stream <name>: a stream in $tmp/<name>, until it has attached again after the reboot (at most 10 s).
    run_stream() {
        ADB="$tmp/adb-reboot"; LOGCAT_FILE="$tmp/$1-logcat.log"; EMULATOR_LOG="$tmp/emulator.log"
        export TM_FAKE_ATTACH="$tmp/$1-attach"
        start_device_log_stream > /dev/null
        local i=0
        while [ "$i" -lt 20 ] && ! grep -q "line after the reboot" "$(evidence_path stream)" 2>/dev/null; do sleep 0.5; i=$((i + 1)); done
    }
    local pid child
    run_stream pass; pid="$STREAM_PID"; child="$(pgrep -P "$pid" | head -1)"
    if grep -q "line before the reboot" "$(evidence_path stream)" && grep -q "line after the reboot" "$(evidence_path stream)" \
        && grep -q "attach 2" "$(evidence_path stream)"; then ok "the stream keeps the lines from before a reboot and attaches again"
    else bad "the stream: $(cat "$(evidence_path stream)" 2>&1)"; fi
    out="$(finish_device_evidence 0)"
    if [ -z "$out" ] && [ ! -e "$(evidence_path stream)" ] && [ ! -e "$(evidence_path emulator)" ] && [ ! -e "$(evidence_path boot)" ]; then
        ok "a passing run deletes the stream and keeps nothing"
    else bad "a passing run kept: $out $(ls "$tmp")"; fi
    if ! kill -0 "$pid" 2>/dev/null && { [ -z "$child" ] || ! kill -0 "$child" 2>/dev/null; }; then ok "the stream and its adb are ended"
    else bad "the stream ($pid) or its adb ($child) is still running"; fi

    run_stream fail
    out="$(finish_device_evidence 1)"; local rc=$?
    case "$out" in *"device log from the start of the run kept: $(evidence_path stream)"*) ok "a failed run keeps the stream and names it" ;; *) bad "stream not named: $out" ;; esac
    grep -q "emulator line" "$(evidence_path emulator)" 2>/dev/null && ok "a failed run keeps the emulator's own log" || bad "no emulator log: $out"
    if grep -q "kernel_panic" "$(evidence_path boot)" && grep -q "Kernel panic - not syncing" "$(evidence_path boot)" \
        && grep -q "SYSTEM_BOOT" "$(evidence_path boot)" && grep -q "crash buffer line" "$(evidence_path boot)"; then
        ok "a failed run keeps the boot reason, the kernel crash records, the dropbox entries and the crash buffer"
    else bad "the boot file: $(cat "$(evidence_path boot)" 2>&1)"; fi
    [ "$rc" = 0 ] && ok "keeping the evidence never fails" || bad "finish_device_evidence returned $rc"

    ADB="$tmp/adb-fail"; LOGCAT_FILE="$tmp/broken-logcat.log"; EMULATOR_LOG="$tmp/no-such-emulator.log"
    start_device_log_stream > /dev/null; sleep 1
    out="$(finish_device_evidence 1)"; rc=$?
    case "$out" in *"warning: the device could not be read"*"warning"*|*"warning"*"warning: the device could not be read"*) ok "an adb that fails and a missing emulator log are warnings" ;; *) bad "failed captures printed: $out" ;; esac
    [ "$rc" = 0 ] && ok "a failed capture does not fail the run" || bad "a failed capture returned $rc"
    LOGCAT_FILE=""; STREAM_PID=""
    start_device_log_stream > /dev/null
    if [ -z "$STREAM_PID" ] && [ -z "$(finish_device_evidence 1)" ]; then ok "no file given: no stream and no evidence"; else bad "a stream without a file"; fi

    # The Maps key check, on a copy of this script in a tree of its own: with a key the run goes on to the next check, the
    # emulator, which this tree does not have. Each run is traced, and the made-up value must be in no output.
    local value=made-up-maps-value props="$tmp/tree/local.properties" no_key="no Maps key: MAPS_API_KEY"
    mkdir -p "$tmp/tree/scripts" && cp "${BASH_SOURCE[0]}" "$tmp/tree/scripts/android-ui-tests.sh"
    # key_run <name> <no-key|key> [<content of the properties file>]
    key_run() {
        local want="$no_key"
        [ "$2" = no-key ] || want="no emulator at $tmp/no-sdk/"
        rm -f "$props"
        [ $# -lt 3 ] || printf '%b' "$3" > "$props"
        out="$(ANDROID_HOME="$tmp/no-sdk" TM_UI_STEP_LOG="" bash -x "$tmp/tree/scripts/android-ui-tests.sh" 2>&1)" && rc=0 || rc=$?
        case "$out" in *"$value"*) bad "$1: the key's value is in the output"; return ;; esac
        if [ "$rc" = 2 ] && printf '%s\n' "$out" | grep -v '^+' | grep -qF "$want"; then ok "$1"
        else bad "$1: exit $rc, $(printf '%s\n' "$out" | grep -v '^+')"; fi
    }
    key_run "no properties file: the run stops" no-key
    key_run "a file without the key: the run stops" no-key "sdk.dir=/x\n"
    key_run "an empty key: the run stops" no-key "sdk.dir=/x\nMAPS_API_KEY=\n"
    key_run "a key of spaces: the run stops" no-key "MAPS_API_KEY =  \r\n"
    key_run "a key in a comment: the run stops" no-key "#MAPS_API_KEY=$value\n"
    key_run "a key of another name: the run stops" no-key "OLD_MAPS_API_KEY=$value\nMAPS_API_KEY_OLD=$value\n"
    key_run "an empty key after one with a value: the run stops" no-key "MAPS_API_KEY=$value\nMAPS_API_KEY=\n"
    key_run "a key: the run goes on" key "sdk.dir=/x\nMAPS_API_KEY=$value\n"
    key_run "a key with spaces around it: the run goes on" key " MAPS_API_KEY : $value"

    # How the emulator is started: a made-up SDK whose emulator writes its arguments and ends, so the run stops there.
    mkdir -p "$tmp/sdk/emulator" "$tmp/sdk/$SYSTEM_IMAGE" "$tmp/avd" "$tmp/run"
    printf '#!/bin/sh\necho "arguments: $*"\n' > "$tmp/sdk/emulator/emulator"
    printf '#!/bin/sh\nexit 0\n' > "$tmp/adb-quiet"
    chmod +x "$tmp/sdk/emulator/emulator" "$tmp/adb-quiet"
    printf 'MAPS_API_KEY=%s\n' "$value" > "$props"
    out="$(ANDROID_HOME="$tmp/sdk" ANDROID_AVD_HOME="$tmp/avd" TM_ADB="$tmp/adb-quiet" TMPDIR="$tmp/run" TM_UI_STEP_LOG="" \
        bash "$tmp/tree/scripts/android-ui-tests.sh" 2>&1)" && rc=0 || rc=$?
    if [ "$rc" = 2 ] && grep -q '^arguments: .*-avd TrailMetrics_UITest .*-show-kernel' "$tmp/run/android-ui-tests/emulator.log"; then
        ok "the emulator's own log gets the kernel's messages"
    else bad "the emulator's start: exit $rc, $out, $(cat "$tmp/run/android-ui-tests/emulator.log" 2>&1)"; fi
    rm -rf -- "$tmp"
    if [ $fails -eq 0 ]; then echo "android-ui-tests self-test: all passed"; return 0; fi
    echo "android-ui-tests self-test: $fails failed"; return 1
}

tests_filter=""
keep_emulator=0
logcat_arg=""
while [ $# -gt 0 ]; do
    case "$1" in
        --tests) tests_filter="${2:?--tests needs a class or method}"; shift 2 ;;
        --keep-emulator) keep_emulator=1; shift ;;
        --logcat) logcat_arg="${2:?--logcat needs a file}"; shift 2 ;;
        --self-test) logcat_self_test; exit $? ;;
        -h|--help) awk 'NR > 1 && /^#/ { print; next } NR > 1 { exit }' "$0"; exit 0 ;;
        *) echo "android-ui-tests: unknown argument: $1" >&2; exit 2 ;;
    esac
done

fail_env() { echo "android-ui-tests: $*" >&2; exit 2; }
has_maps_key "$ROOT/local.properties" \
    || fail_env "no Maps key: MAPS_API_KEY is empty or missing in $ROOT/local.properties, so the map would stay empty and its tests would fail. Set it (README, \"Android\") and run again."
LOGCAT_FILE="$(logcat_path "$logcat_arg" "${TM_UI_STEP_LOG:-}")"
[ -z "$LOGCAT_FILE" ] || rm -f -- "$LOGCAT_FILE" "$(evidence_path stream)" "$(evidence_path emulator)" "$(evidence_path boot)"

[ -x "$EMULATOR" ] || fail_env "no emulator at $EMULATOR (set ANDROID_HOME)"
[ -x "$ADB" ] || fail_env "no adb at $ADB (set ANDROID_HOME)"
[ -d "$SDK/$SYSTEM_IMAGE" ] || fail_env "system image $SYSTEM_IMAGE is not installed in $SDK"

create_avd() {
    local dir="$AVD_HOME/$AVD_NAME.avd"
    mkdir -p "$dir"
    cat > "$AVD_HOME/$AVD_NAME.ini" <<EOF
avd.ini.encoding=UTF-8
path=$dir
path.rel=avd/$AVD_NAME.avd
target=android-37.1
EOF
    cat > "$dir/config.ini" <<EOF
AvdId=$AVD_NAME
PlayStore.enabled=true
abi.type=arm64-v8a
avd.ini.displayname=TrailMetrics UI tests
avd.ini.encoding=UTF-8
disk.dataPartition.size=8G
hw.cpu.arch=arm64
hw.cpu.ncore=4
hw.device.manufacturer=Google
hw.device.name=pixel_10
hw.gps=yes
hw.keyboard=yes
hw.lcd.density=420
hw.lcd.height=2424
hw.lcd.width=1080
hw.mainKeys=no
hw.ramSize=4096
hw.sdCard=no
image.sysdir.1=$SYSTEM_IMAGE
tag.display=Google APIs PlayStore
tag.id=google_apis_playstore
target=android-37.1
EOF
}

if "$ADB" devices | awk 'NR>1 {print $1}' | grep -qx "$SERIAL"; then
    fail_env "$SERIAL is already attached; it is not started by this run, so it is not reused. Stop it first."
fi

create_avd

emulator_pid=""
EMULATOR_LOG=""
# cleanup <exit status>: the device evidence first (it reads the emulator), then the emulator's end; the run exits with
# the status it had, whatever a step here does.
cleanup() {
    local status="$1"
    set +e
    finish_device_evidence "$status"
    if [ "$keep_emulator" -eq 0 ] && [ -n "$emulator_pid" ]; then
        "$ADB" -s "$SERIAL" emu kill >/dev/null 2>&1 || true
        wait "$emulator_pid" 2>/dev/null || true
        # adb lists the serial for a moment after the process is gone; the next run refuses a listed serial.
        local gone_deadline=$(( $(date +%s) + SHUTDOWN_TIMEOUT_S ))
        while "$ADB" devices | awk 'NR>1 {print $1}' | grep -qx "$SERIAL" && [ "$(date +%s)" -lt "$gone_deadline" ]; do
            sleep 1
        done
    fi
    exit "$status"
}
trap 'cleanup $?' EXIT

LOG_DIR="${TMPDIR:-/tmp}/android-ui-tests"
mkdir -p "$LOG_DIR"
EMULATOR_LOG="$LOG_DIR/emulator.log"
"$EMULATOR" -avd "$AVD_NAME" -port "$PORT" -no-window -no-audio -no-snapshot -wipe-data -no-boot-anim -show-kernel \
    > "$EMULATOR_LOG" 2>&1 &
emulator_pid=$!
# The device log from its first line: the stream waits for the device and attaches as soon as adb sees it.
start_device_log_stream

deadline=$(( $(date +%s) + BOOT_TIMEOUT_S ))
until [ "$("$ADB" -s "$SERIAL" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; do
    kill -0 "$emulator_pid" 2>/dev/null || fail_env "the emulator exited before it booted (log: $LOG_DIR/emulator.log)"
    [ "$(date +%s)" -lt "$deadline" ] || fail_env "the emulator did not boot in ${BOOT_TIMEOUT_S}s (log: $LOG_DIR/emulator.log)"
    sleep 2
done

api="$("$ADB" -s "$SERIAL" shell getprop ro.build.version.sdk | tr -d '\r')"
abi="$("$ADB" -s "$SERIAL" shell getprop ro.product.cpu.abi | tr -d '\r')"
emu_version="$("$EMULATOR" -version 2>/dev/null | sed -n 's/.*emulator version \([0-9.]*\).*/\1/p' | head -1)"
echo "android-ui-tests: AVD $AVD_NAME on $SERIAL, image $SYSTEM_IMAGE, API $api, ABI $abi, emulator $emu_version"

switch_off_play_store

export ANDROID_SERIAL="$SERIAL"
APP_PACKAGE="dev.roozbahani.trailmetrics"
HOST_DRIVEN_ANNOTATION="$APP_PACKAGE.HostDrivenPhase"
cd "$ROOT"

run_normal_tests() {
    local gradle_args=(:androidApp:app:connectedDebugAndroidTest
        "-Pandroid.testInstrumentationRunnerArguments.notAnnotation=$HOST_DRIVEN_ANNOTATION")
    if [ -n "$tests_filter" ]; then
        gradle_args+=("-Pandroid.testInstrumentationRunnerArguments.class=$tests_filter")
    fi
    scripts/heavy-run.sh ./gradlew "${gradle_args[@]}"
}

# One phase. `am instrument` exits 0 whatever the result, so the result is read from its output.
run_phase() {
    local component="$1" class="$2" output
    echo "android-ui-tests: host-driven phase $class"
    output="$("$ADB" -s "$SERIAL" shell am instrument -w -e class "$APP_PACKAGE.$class" "$component" 2>&1)" || true
    echo "$output"
    echo "$output" | grep -q '^OK (1 test)'
}

run_host_driven() {
    scripts/heavy-run.sh ./gradlew :androidApp:app:assembleDebug :androidApp:app:assembleDebugAndroidTest || return 1
    local app_apk test_apk component result=0
    app_apk="$(ls androidApp/app/build/outputs/apk/debug/*-debug.apk 2>/dev/null | head -1)"
    test_apk="$(ls androidApp/app/build/outputs/apk/androidTest/debug/*-debug-androidTest.apk 2>/dev/null | head -1)"
    if [ -z "$app_apk" ] || [ -z "$test_apk" ]; then
        echo "android-ui-tests: the app or test APK was not built" >&2
        return 1
    fi
    "$ADB" -s "$SERIAL" install -r -t "$app_apk" >/dev/null || return 1
    "$ADB" -s "$SERIAL" install -r -t "$test_apk" >/dev/null || return 1
    component="$("$ADB" -s "$SERIAL" shell pm list instrumentation | tr -d '\r' \
        | sed -n "s|^instrumentation:\([^ ]*\) (target=$APP_PACKAGE)\$|\1|p" | head -1)"
    if [ -z "$component" ]; then
        echo "android-ui-tests: no instrumentation of $APP_PACKAGE is installed" >&2
        return 1
    fi
    if run_phase "$component" ProcessDeathPlanPhase1Test; then
        "$ADB" -s "$SERIAL" shell am force-stop "$APP_PACKAGE"
        if ! run_phase "$component" ProcessDeathPlanPhase2Test; then
            result=1
            keep_logcat_if_failed 1 "phase ProcessDeathPlanPhase2Test"
        fi
    else
        echo "android-ui-tests: phase 1 failed; phase 2 does not run" >&2
        result=1
        keep_logcat_if_failed 1 "phase ProcessDeathPlanPhase1Test"
    fi
    "$ADB" -s "$SERIAL" uninstall "$APP_PACKAGE" >/dev/null 2>&1 || true
    "$ADB" -s "$SERIAL" uninstall "${component%%/*}" >/dev/null 2>&1 || true
    return "$result"
}

# The smoke test of the minified app. Gradle installs the benchmark build and the test APK, and uninstalls both after.
run_minified_smoke() {
    local smoke=0
    scripts/heavy-run.sh ./gradlew :androidApp:benchmark:connectedBenchmarkAndroidTest \
        "-Pandroid.testInstrumentationRunnerArguments.class=$APP_PACKAGE.benchmark.MinifiedAppSmokeTest" || smoke=$?
    keep_logcat_if_failed "$smoke" "the minified app's smoke test"
    return "$smoke"
}

status=0
case "$tests_filter" in
    *ProcessDeathPlan*) run_host_driven || status=1 ;;
    *MinifiedAppSmokeTest*) run_minified_smoke || status=1 ;;
    *)
        run_normal_tests || status=$?
        keep_logcat_if_failed "$status" "the normal tests"
        if [ -z "$tests_filter" ]; then
            run_host_driven || status=1
            run_minified_smoke || status=1
        fi
        ;;
esac
exit "$status"
