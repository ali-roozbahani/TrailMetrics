#!/usr/bin/env bash
# Is the dedicated UI-test emulator already attached? The gate runs this before its long steps when the branch's UI
# scope includes Android, so a run that cannot start its Android UI tests stops in seconds instead of after the builds.
#
#   scripts/check-ui-emulator-free.sh                       reads `adb devices`
#   scripts/check-ui-emulator-free.sh --devices-file <f>    reads a saved `adb devices` output instead
#   scripts/check-ui-emulator-free.sh --self-test
#
# The one condition it checks, and no broader one: the serial of scripts/android-ui-tests.sh's own emulator
# (emulator-5560, its PORT) is listed by adb, in any state. That runner refuses to reuse it ("is already attached; it is
# not started by this run"), which is how gate run 9 of the session-ended epic failed: another subtask's emulator was
# still attached. Any other device (the developer's own emulator on its usual port, a phone) is not this condition and
# passes. It never ends, stops or touches an emulator: it prints which device is in the way and exits 1. No adb found
# is exit 0 with a note: then nothing is known to be in the way, and the Android UI step reports the missing SDK itself.
#
# Exit codes: 0 = the serial is not attached (or adb is missing), 1 = it is attached, 2 = usage.
set -uo pipefail

SERIAL="emulator-5560"   # scripts/android-ui-tests.sh: PORT=5560, SERIAL="emulator-${PORT}" (the self-test compares them)
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# check_devices <adb devices output on stdin>: prints the verdict, exit 0 or 1.
check_devices() {
    local line
    line="$(awk -v s="$SERIAL" 'NR > 1 && $1 == s' | head -n 1)"
    if [ -z "$line" ]; then
        echo "ui emulator free: $SERIAL is not attached"
        return 0
    fi
    echo "!!  $SERIAL is already attached (adb devices: $(printf '%s' "$line" | tr '\t' ' '))."
    echo "    It is the dedicated emulator of scripts/android-ui-tests.sh, started by another run (another subtask's or"
    echo "    session's UI tests, or a run with --keep-emulator), and the Android UI tests refuse to reuse it."
    echo "    Wait for that run to end, or stop it yourself once you know whose it is (adb -s $SERIAL emu kill)."
    echo "    The gate never ends an emulator."
    return 1
}

self_test() {
    local fails=0 tmp out rc
    tmp="$(mktemp -d)" || { echo "check-ui-emulator-free self-test: no temp dir"; return 1; }
    trap 'rm -rf "$tmp"' RETURN
    t() { # t <description> <want exit> <devices text>
        printf '%b' "$3" > "$tmp/devices"
        out="$(bash "${BASH_SOURCE[0]}" --devices-file "$tmp/devices" 2>&1)"; rc=$?
        if [ "$rc" = "$2" ]; then echo "ok   $1"; else echo "FAIL $1: exit $rc, wanted $2: $out"; fails=$((fails + 1)); fi
    }
    # Run 9 (2026-12-02, gate-S45-3): another subtask's emulator-5560 still attached.
    t "the run-9 shape: emulator-5560 attached" 1 'List of devices attached\nemulator-5560\tdevice\n\n'
    t "emulator-5560 offline is still in the way" 1 'List of devices attached\nemulator-5560\toffline\n\n'
    t "emulator-5560 next to the developer's emulator" 1 'List of devices attached\nemulator-5554\tdevice\nemulator-5560\tdevice\n\n'
    t "an empty device list" 0 'List of devices attached\n\n'
    t "the developer's always-on emulator alone" 0 'List of devices attached\nemulator-5554\tdevice\n\n'
    t "a phone and another port" 0 'List of devices attached\nR58N12345\tdevice\nemulator-5562\tdevice\n\n'
    t "a serial that only contains it" 0 'List of devices attached\nemulator-55600\tdevice\n\n'
    out="$(bash "${BASH_SOURCE[0]}" --devices-file "$tmp/none" 2>&1)"; rc=$?
    if [ "$rc" = 2 ]; then echo "ok   a devices file that is not there is a usage error"; else echo "FAIL missing devices file: exit $rc"; fails=$((fails + 1)); fi
    printf 'List of devices attached\nemulator-5560\tdevice\n' > "$tmp/devices"
    out="$(bash "${BASH_SOURCE[0]}" --devices-file "$tmp/devices" 2>&1)"
    if printf '%s' "$out" | grep -q 'emulator-5560 device' && printf '%s' "$out" | grep -q 'never ends an emulator'; then
        echo "ok   the message names the device in the way"
    else echo "FAIL the message does not name the device: $out"; fails=$((fails + 1)); fi
    # The serial here is the runner's: a change of the runner's port must change it here too.
    if grep -qx 'PORT=5560' "$ROOT/scripts/android-ui-tests.sh" && grep -qx 'SERIAL="emulator-${PORT}"' "$ROOT/scripts/android-ui-tests.sh"; then
        echo "ok   the serial is scripts/android-ui-tests.sh's"
    else echo "FAIL scripts/android-ui-tests.sh no longer has PORT=5560 / SERIAL=\"emulator-\${PORT}\": update SERIAL here"; fails=$((fails + 1)); fi
    echo "check-ui-emulator-free self-test: $fails failed"
    [ "$fails" -eq 0 ]
}

case "${1:-}" in
    --self-test)
        [ $# -eq 1 ] || { echo "usage: scripts/check-ui-emulator-free.sh [--devices-file <file> | --self-test]" >&2; exit 2; }
        self_test; exit $? ;;
    --devices-file)
        [ $# -eq 2 ] && [ -f "$2" ] || { echo "usage: scripts/check-ui-emulator-free.sh --devices-file <file> (the file must exist)" >&2; exit 2; }
        check_devices < "$2"; exit $? ;;
    "")
        SDK="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
        ADB="$SDK/platform-tools/adb"
        if [ ! -x "$ADB" ]; then
            echo "ui emulator free: no adb at $ADB, nothing checked (the Android UI step reports the SDK itself)"
            exit 0
        fi
        devices="$("$ADB" devices 2>&1)" || { echo "ui emulator free: adb devices failed, nothing checked: $devices"; exit 0; }
        printf '%s\n' "$devices" | check_devices; exit $? ;;
    *) echo "usage: scripts/check-ui-emulator-free.sh [--devices-file <file> | --self-test]" >&2; exit 2 ;;
esac
