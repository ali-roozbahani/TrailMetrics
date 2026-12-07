#!/usr/bin/env bash
# Runs the Android instrumented tests (androidApp/app/src/androidTest) on a dedicated emulator.
#
#   scripts/android-ui-tests.sh [--tests <class-or-method>] [--keep-emulator] [--logcat <file>]
#   scripts/android-ui-tests.sh --self-test    the device log's keep rule, with a fake adb
#
# The emulator is an AVD of this script's own, TrailMetrics_UITest, on its own console port. The
# developer's own AVDs (Pixel_10 and any other) are never started, wiped, copied or installed on:
#   - the AVD directory is written from the explicit config below, with no user data copied from another AVD;
#   - the emulator starts headless with -wipe-data on port $PORT, so its serial is $SERIAL;
#   - every adb and Gradle call is pinned with ANDROID_SERIAL=$SERIAL, so a second device that is attached
#     (the developer's emulator, a phone) is never a target;
#   - if $SERIAL is already attached, the script refuses instead of reusing it (it may not be ours).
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
# No retries: the emulator is started once and the tests run once. Exit status is the tests' (1 for a failure of
# either run), 2 for an environment problem (no SDK, the emulator did not boot).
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
        -h|--help) sed -n '2,35p' "$0"; exit 0 ;;
        *) echo "android-ui-tests: unknown argument: $1" >&2; exit 2 ;;
    esac
done

fail_env() { echo "android-ui-tests: $*" >&2; exit 2; }
LOGCAT_FILE="$(logcat_path "$logcat_arg" "${TM_UI_STEP_LOG:-}")"
[ -z "$LOGCAT_FILE" ] || rm -f -- "$LOGCAT_FILE"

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
cleanup() {
    if [ "$keep_emulator" -eq 0 ] && [ -n "$emulator_pid" ]; then
        "$ADB" -s "$SERIAL" emu kill >/dev/null 2>&1 || true
        wait "$emulator_pid" 2>/dev/null || true
        # adb lists the serial for a moment after the process is gone; the next run refuses a listed serial.
        local gone_deadline=$(( $(date +%s) + SHUTDOWN_TIMEOUT_S ))
        while "$ADB" devices | awk 'NR>1 {print $1}' | grep -qx "$SERIAL" && [ "$(date +%s)" -lt "$gone_deadline" ]; do
            sleep 1
        done
    fi
}
trap cleanup EXIT

LOG_DIR="${TMPDIR:-/tmp}/android-ui-tests"
mkdir -p "$LOG_DIR"
"$EMULATOR" -avd "$AVD_NAME" -port "$PORT" -no-window -no-audio -no-snapshot -wipe-data -no-boot-anim \
    > "$LOG_DIR/emulator.log" 2>&1 &
emulator_pid=$!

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
