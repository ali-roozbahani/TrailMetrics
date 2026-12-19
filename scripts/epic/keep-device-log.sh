#!/usr/bin/env bash
# Keeps the device state of a verification run that did not end as expected, in the run record of the epic
# (running-an-epic.md, "The run record"), before anything clears it. In the first run one locked-screen run never ended
# its session; the next run cleared the log (`logcat -c`) and the one log of the failure was gone, while 24 runs after
# it passed. One log of a failure is worth more than the passes.
#
#   scripts/epic/keep-device-log.sh <epic slug> <label> [--serial <adb serial>]
#   scripts/epic/keep-device-log.sh --self-test
#
# Writes `<state_dir>/epics/<slug>/keep-failed-<label>-<UTC time>.log` (the `keep-` prefix keeps the workspace
# cleaner off it; `state_dir` is in the settings of the project of the current directory, config/workflow/project.json, read
# with scripts/lib/project-config.sh; TM_EPIC_DIR replaces `<state_dir>/epics`): the whole of `adb logcat -d`, then
# `dumpsys notification` and `dumpsys activity services` of the device, each under a header line. Run it as the first
# command after the run that failed, before the next run, before `logcat -c`, before an app is force-stopped. It never
# overwrites a file (the name has the time to the second; an existing name gets a numeric suffix) and prints the path and the
# size. <label> is lowercase letters, digits and `-`.
#
# It never hangs (entry 435: on 2026-12-17 `adb logcat -d` hung 7 minutes on an offline emulator). Every adb call runs under
# scripts/run-limited.sh (perl, so the bound needs no GNU `timeout`: it works on macOS and on the Linux CI runner as they
# are): `adb get-state` first, at most KEEP_DEVICE_LOG_STATE_LIMIT seconds (10); a device whose state is not `device`
# (offline, unauthorized, gone, or no answer) is not read further, and the file keeps its state and adb's error. Then each
# of the three reads, at most KEEP_DEVICE_LOG_LIMIT seconds each (60; a full logcat buffer reads in seconds): a read that
# hits the bound keeps what it wrote and the line `== timed out after <n> s`, and the next read still runs. The worst case
# ends in about three minutes.
#
# Exit: 0 the whole state is kept; 3 a partial file is kept (the device was not available, or a read timed out): the file
# says why, and the failed run it belongs to stays a failed run; 1 nothing is kept (no run record, settings that cannot
# be read, or a device that answered and gave no log); 2 usage error. Bash 3.2 compatible.
set -u
ADB="${ADB:-adb}"
SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
READER="$(dirname "$SELF")/../lib/project-config.sh"
RUN_LIMITED="$(dirname "$SELF")/../run-limited.sh"
USAGE="usage: scripts/epic/keep-device-log.sh <epic slug> <label> [--serial <adb serial>] | --self-test"

keep() {
    local slug="$1" label="$2" serial="${3:-}" root dir file n=1 base tmp why
    [[ "$slug" =~ ^[a-z0-9][a-z0-9-]*$ ]] && [[ "$label" =~ ^[a-z0-9][a-z0-9-]*$ ]] || { echo "$USAGE" >&2; return 2; }
    root="${TM_EPIC_DIR:-}"
    if [ -z "$root" ]; then
        # shellcheck source=/dev/null
        if ! { [ -f "$READER" ] && . "$READER" && project_config_load && root="$(project_config_get state_dir)"; } 2>/dev/null; then
            why="${PROJECT_CONFIG_REASON:-$READER cannot be read}"
            echo "keep-device-log: the project's settings (config/workflow/project.json) cannot be used: ${why#config/workflow/project.json: }: nothing kept (TM_EPIC_DIR names the folder without them)" >&2
            return 1
        fi
        root="$root/epics"
    fi
    dir="$root/$slug"
    [ -d "$dir" ] || { echo "keep-device-log: no run record at $dir" >&2; return 1; }
    base="$dir/keep-failed-$label-$(date -u +%Y%m%dT%H%M%SZ)"; file="$base.log"
    while [ -e "$file" ]; do n=$((n + 1)); file="$base-$n.log"; done
    tmp="$(mktemp)" || return 1
    local limit="${KEEP_DEVICE_LOG_LIMIT:-60}" state_limit="${KEEP_DEVICE_LOG_STATE_LIMIT:-10}" state rc partial=""
    # adb_ <seconds> <adb args...>: one adb call under the bound; its status is adb's, or 124 when the bound was hit.
    adb_() {
        local seconds="$1"; shift
        if [ -n "$serial" ]; then bash "$RUN_LIMITED" "$seconds" "$ADB" -s "$serial" "$@"; else bash "$RUN_LIMITED" "$seconds" "$ADB" "$@"; fi
    }
    # read_part <header> <adb args...>: one section of the file; a read cut by the bound says so and the next one runs.
    read_part() {
        local header="$1" rc; shift
        echo "== $header"
        adb_ "$limit" "$@" 2>&1 && rc=0 || rc=$?
        if [ "$rc" = 124 ]; then echo "== timed out after $limit s"; partial="${partial:+$partial, }$header timed out after $limit s"; fi
        return 0
    }
    state="$(adb_ "$state_limit" get-state 2>&1)" && rc=0 || rc=$?
    if [ "$rc" != 0 ] || [ "$state" != device ]; then
        [ "$rc" != 124 ] || state="${state:+$state; }no answer within $state_limit s"
        {
            echo "== adb get-state (exit $rc)"; printf '%s\n' "$state"
            echo "== the device is not available, so nothing else was read"
        } > "$tmp"
        mv -- "$tmp" "$file"
        echo "kept $file ($(wc -c < "$file" | tr -d ' ') bytes): partial, the device is not available (adb get-state: exit $rc)"
        return 3
    fi
    {
        read_part "adb logcat -d" logcat -d
        read_part "dumpsys notification" shell dumpsys notification --noredact
        read_part "dumpsys activity services" shell dumpsys activity services
    } > "$tmp"
    # A device that answers with nothing yields the headers and nothing between them: not a log. A read that timed out
    # is kept whatever it wrote, because it says why it is short.
    if [ -z "$partial" ] && [ "$(grep -vc '^==' "$tmp")" -le 0 ]; then rm -f "$tmp"; echo "keep-device-log: adb gave no log (device not connected?): nothing kept" >&2; return 1; fi
    mv -- "$tmp" "$file"
    if [ -n "$partial" ]; then
        echo "kept $file ($(wc -c < "$file" | tr -d ' ') bytes): partial, $partial"
        return 3
    fi
    echo "kept $file ($(wc -c < "$file" | tr -d ' ') bytes)"
}

self_test() {
    local tmp fails=0 out rc
    tmp="$(mktemp -d)"; trap 'rm -rf -- "$tmp"' EXIT
    mkdir -p "$tmp/epics/demo"
    printf '#!/bin/sh\nfor a in "$@"; do [ "$a" = get-state ] && { echo device; exit 0; }; [ "$a" = logcat ] && { echo line1; echo line2; echo line3; exit 0; }; done\necho dumpsys-output\n' > "$tmp/adb-ok"
    printf '#!/bin/sh\nexit 1\n' > "$tmp/adb-fail"
    # A device that answers get-state and then hangs in logcat (the 2026-12-17 case), one that is offline, one that never
    # answers at all, and one that answers and gives nothing.
    printf '#!/bin/sh\nfor a in "$@"; do [ "$a" = get-state ] && { echo device; exit 0; }; [ "$a" = logcat ] && { echo partial-line; sleep 300; exit 0; }; done\necho dumpsys-output\n' > "$tmp/adb-hang"
    printf '#!/bin/sh\necho "error: device offline" >&2\nexit 1\n' > "$tmp/adb-offline"
    printf '#!/bin/sh\nsleep 300\n' > "$tmp/adb-silent"
    printf '#!/bin/sh\nfor a in "$@"; do [ "$a" = get-state ] && { echo device; exit 0; }; done\nexit 0\n' > "$tmp/adb-empty"
    chmod +x "$tmp/adb-ok" "$tmp/adb-fail" "$tmp/adb-hang" "$tmp/adb-offline" "$tmp/adb-silent" "$tmp/adb-empty"
    t() { # t <description> <expected substring> <expected exit> <adb> <args...>
        local d="$1" want="$2" wantrc="$3" adb="$4"; shift 4
        out="$(ADB="$adb" TM_EPIC_DIR="$tmp/epics" bash "$0" "$@" 2>&1)" && rc=0 || rc=$?
        if [ "$rc" = "$wantrc" ] && printf '%s' "$out" | grep -qF -- "$want"; then echo "ok   $d"
        else echo "FAIL $d: expected exit $wantrc and '$want', got exit $rc: $out" >&2; fails=$((fails + 1)); fi
    }
    t "the log is kept in the run record" "kept $tmp/epics/demo/keep-failed-locked-" 0 "$tmp/adb-ok" demo locked
    t "a second keep in the same second does not overwrite" "kept $tmp/epics/demo/keep-failed-locked-" 0 "$tmp/adb-ok" demo locked --serial emulator-5554
    n="$(ls "$tmp/epics/demo" | grep -c '^keep-failed-locked-')"
    if [ "$n" = 2 ]; then echo "ok   two keeps are two files"; else echo "FAIL two keeps are $n files" >&2; fails=$((fails + 1)); fi
    if grep -q line2 "$tmp/epics/demo"/keep-failed-locked-*.log; then echo "ok   the kept file has the logcat"; else echo "FAIL the kept file has no logcat" >&2; fails=$((fails + 1)); fi
    t "an adb that fails is a device that is not available: a partial file, exit 3" "partial, the device is not available (adb get-state: exit 1)" 3 "$tmp/adb-fail" demo other
    t "an offline device: a partial file with adb's error, exit 3" "partial, the device is not available" 3 "$tmp/adb-offline" demo offline
    if grep -q 'error: device offline' "$tmp/epics/demo"/keep-failed-offline-*.log; then echo "ok   the file of an offline device has adb's error"; else echo "FAIL the file of an offline device has no adb error" >&2; fails=$((fails + 1)); fi
    t "a device that answers and gives nothing keeps nothing" "nothing kept" 1 "$tmp/adb-empty" demo empty
    # The bounds, on this machine's OS as it is (macOS here, Linux in CI): a hung read and a silent device end in time.
    local started
    started=$SECONDS
    KEEP_DEVICE_LOG_LIMIT=1 t "a read that hangs is cut by its bound: a partial file, exit 3" "partial, adb logcat -d timed out after 1 s" 3 "$tmp/adb-hang" demo hang
    if [ $((SECONDS - started)) -lt 60 ]; then echo "ok   the hung read ended within its bound ($((SECONDS - started)) s)"; else echo "FAIL the hung read took $((SECONDS - started)) s" >&2; fails=$((fails + 1)); fi
    if grep -q 'partial-line' "$tmp/epics/demo"/keep-failed-hang-*.log && grep -q '^== timed out after 1 s' "$tmp/epics/demo"/keep-failed-hang-*.log \
        && grep -q 'dumpsys-output' "$tmp/epics/demo"/keep-failed-hang-*.log; then echo "ok   the cut read keeps its part and the timeout line, and the next reads still run"
    else echo "FAIL the file of a cut read lacks its part, the timeout line or the next reads" >&2; fails=$((fails + 1)); fi
    started=$SECONDS
    KEEP_DEVICE_LOG_STATE_LIMIT=1 t "a device that never answers get-state: a partial file, exit 3" "partial, the device is not available (adb get-state: exit 124)" 3 "$tmp/adb-silent" demo silent
    if grep -q 'no answer within 1 s' "$tmp/epics/demo"/keep-failed-silent-*.log; then echo "ok   the file of a silent device says it gave no answer"; else echo "FAIL the file of a silent device does not say it gave no answer" >&2; fails=$((fails + 1)); fi
    if [ $((SECONDS - started)) -lt 60 ]; then echo "ok   the silent device ended within its bound ($((SECONDS - started)) s)"; else echo "FAIL the silent device took $((SECONDS - started)) s" >&2; fails=$((fails + 1)); fi
    t "a missing run record is refused" "no run record" 1 "$tmp/adb-ok" nodir x
    t "a bad label is a usage error" "usage:" 2 "$tmp/adb-ok" demo "Bad Label"
    # Without TM_EPIC_DIR: the state folder of the settings (another project's), or nothing when they cannot be read.
    local repo="$tmp/repo" settings
    settings="$repo/config/workflow/project.json"
    unset GIT_DIR GIT_WORK_TREE
    git init -q "$repo" && mkdir -p "$(dirname "$settings")" "$tmp/home/demo-state/epics/demo"
    sed 's#"/srv/demo-state"#"~/demo-state"#' "$(dirname "$SELF")/../check-workflow-config-fixtures/project/project.json" > "$settings"
    s() { # s <description> <expected substring> <expected exit>
        out="$(cd "$repo" && env -u TM_EPIC_DIR HOME="$tmp/home" ADB="$tmp/adb-ok" bash "$SELF" demo locked 2>&1)" && rc=0 || rc=$?
        if [ "$rc" = "$3" ] && printf '%s' "$out" | grep -qF -- "$2"; then echo "ok   $1"
        else echo "FAIL $1: expected exit $3 and '$2', got exit $rc: $out" >&2; fails=$((fails + 1)); fi
    }
    s "the run record is in the settings' state folder" "kept $tmp/home/demo-state/epics/demo/keep-failed-locked-" 0
    echo '{' > "$settings"; s "settings that cannot be read keep nothing" "(config/workflow/project.json) cannot be used: malformed JSON" 1
    rm "$settings"; s "missing settings keep nothing" "(config/workflow/project.json) cannot be used: is missing" 1
    if [ "$fails" = 0 ]; then echo "keep-device-log.sh self-test: all passed"; else echo "keep-device-log.sh self-test: $fails failed" >&2; fi
    [ "$fails" = 0 ]; exit $?
}

case "${1:-}" in
    --self-test) [ "$#" = 1 ] || { echo "$USAGE" >&2; exit 2; }; self_test ;;
    "" | -*) echo "$USAGE" >&2; exit 2 ;;
    *)
        [ "$#" = 2 ] || { [ "$#" = 4 ] && [ "$3" = --serial ]; } || { echo "$USAGE" >&2; exit 2; }
        keep "$1" "$2" "${4:-}"; exit $? ;;
esac
