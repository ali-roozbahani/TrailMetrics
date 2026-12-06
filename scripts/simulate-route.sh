#!/usr/bin/env bash
#
# simulate-route.sh — walk/run an iOS Simulator through a closed-loop GPS
# route at a natural pace, for testing location-driven features (Tracking,
# History, and future location-dependent work) without a physical device.
#
# `xcrun simctl location <device> set <lat>,<lon>` only teleports to a single
# point instantly. This script repeatedly calls it with linearly-interpolated
# intermediate points between each waypoint, paced to a configurable average
# speed, and loops back from the last waypoint to the first indefinitely —
# so a short list of waypoints becomes continuous, repeatable lap traffic.
#
# (There is also a built-in `xcrun simctl location <device> start
# --speed=<m/s> <lat1>,<lon1> ...` that interpolates a single waypoint list
# in the background — but it doesn't loop back to the first waypoint on its
# own and gives no progress feedback while running, which is the actual gap
# this script fills.)
#
# USAGE
#   scripts/simulate-route.sh [options]
#
# OPTIONS
#   -r, --route <file>     Path to a waypoint CSV file (default:
#                           scripts/routes/sample-loop.csv, next to this
#                           script).
#   -d, --device <id>      Simulator UDID or name (default: booted). Use
#                           `xcrun simctl list devices booted` if you have
#                           more than one simulator running and need to pick.
#   -s, --speed <km/h>     Average pace to simulate (default: 5, a walking
#                           pace). Use e.g. 10-12 for running, 20+ for
#                           cycling.
#   -i, --interval <sec>   Seconds between each `simctl location set` call
#                           (default: 1). Smaller = smoother but noisier.
#   -h, --help             Show this help and exit.
#   --self-test            Run the script under test ($SIMULATE_ROUTE_SCRIPT, or
#                           this file) against a fake `xcrun` and a fake
#                           `sleep` first on PATH, with the routes in
#                           scripts/simulate-route-fixtures/, under /bin/bash
#                           and the first bash on PATH: the interpolated
#                           points of two laps' start (compared with
#                           triangle.expected-calls), the pace (one sleep of
#                           --interval between points), the loop back to the
#                           first waypoint (the fake ends the run with TERM,
#                           and the trap clears the location), and the errors
#                           for a missing or malformed route, a bad --speed and
#                           an unknown argument. Exit 0 when every case passed.
#
# EDITING WAYPOINTS
#   Waypoints live in a plain CSV file, one "latitude,longitude" pair per
#   line (see scripts/routes/sample-loop.csv for the format and an example
#   loop). Add/remove/reorder lines to change the route; the script always
#   closes the loop by returning from the last waypoint to the first, so
#   don't repeat the first waypoint at the end of the file. Point --route at
#   a different file to keep multiple routes around for different tests.
#
# STOPPING
#   Ctrl+C. The script traps it, calls `simctl location <device> clear` so
#   the simulator doesn't stay stuck simulating a location, and exits.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

DEVICE="booted"
ROUTE_FILE="$SCRIPT_DIR/routes/sample-loop.csv"
SPEED_KMH="15"
INTERVAL="1"

usage() {
    sed -n '2,/^set -euo pipefail/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'
}

positive_number() {
    case "$1" in
        ''|*[!0-9.]*) return 1 ;;
    esac
    awk -v n="$1" 'BEGIN { exit !(n > 0) }'
}

trim() {
    local value="$1"
    value="${value%$'\r'}"
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    printf '%s' "$value"
}

# --- self-test ---------------------------------------------------------------------------------

# The fake xcrun appends its arguments to $ST_CALLS and, at the ST_STOP_AFTER-th `set`, sends TERM to
# the script (its parent), as Ctrl+C would; past ST_STOP_AFTER + 5 calls of any kind it kills it, so a
# broken trap cannot loop forever. The fake sleep appends its argument to $ST_SLEEPS and returns at once.
st_fakes() {
    local bin="$1"
    mkdir -p "$bin"
    cat >"$bin/xcrun" <<'FAKE'
#!/usr/bin/env bash
echo "$*" >>"$ST_CALLS"
sets=$(grep -c ' set ' "$ST_CALLS")
if [ "$(wc -l <"$ST_CALLS")" -gt $((ST_STOP_AFTER + 5)) ]; then
    kill -KILL "$PPID"
elif [ "$4" = set ] && [ "$sets" -eq "$ST_STOP_AFTER" ]; then
    kill -TERM "$PPID"
fi
FAKE
    # shellcheck disable=SC2016 # expanded by the fake sleep when it runs
    printf '#!/bin/sh\necho "$1" >>"$ST_SLEEPS"\n' >"$bin/sleep"
    chmod +x "$bin/xcrun" "$bin/sleep"
}

# st_run <bash> <args>...: runs the script under test; sets st_exit, st_out (stdout and stderr).
st_run() {
    local shell="$1"
    shift
    : >"$ST_CALLS"
    : >"$ST_SLEEPS"
    st_out="$(PATH="$ST_BIN:$PATH" "$shell" "$ST_UNDER_TEST" "$@" 2>&1)" && st_exit=0 || st_exit=$?
}

# st_case <name> <problem, empty when the case passed>
st_case() {
    st_total=$((st_total + 1))
    if [[ -n "$2" ]]; then
        st_failed=$((st_failed + 1))
        echo "    FAIL $1: $2"
        printf '%s\n' "$st_out" | tail -n 15 | sed 's/^/         | /'
    else
        echo "    ok   $1"
    fi
}

# st_expect <want exit> <text the output contains>: the problem with the last st_run, or nothing.
st_expect() {
    local problem=""
    [[ "$st_exit" == "$1" ]] || problem="exit $st_exit, expected $1"
    [[ "$st_out" == *"$2"* ]] || problem="${problem:+$problem; }output lacks '$2'"
    printf '%s' "$problem"
}

self_test() {
    local fixtures="$SCRIPT_DIR/simulate-route-fixtures" scratch shells="" candidate shell problem sets sleeps
    ST_UNDER_TEST="${SIMULATE_ROUTE_SCRIPT:-$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")}"
    st_total=0
    st_failed=0
    scratch="$(mktemp -d)" || { echo "simulate-route self-test: mktemp failed"; return 1; }
    # shellcheck disable=SC2064 # expanded now: scratch is local
    trap "rm -rf '$scratch'" EXIT
    export ST_CALLS="$scratch/calls" ST_SLEEPS="$scratch/sleeps" ST_STOP_AFTER=22
    ST_BIN="$scratch/bin"
    st_fakes "$ST_BIN"
    # Every line ends in CRLF here: git can drop a committed CR (core.autocrlf), and the parser's CR handling is under test.
    awk '{ sub(/\r$/, ""); printf "%s\r\n", $0 }' "$fixtures/triangle.csv" >"$scratch/triangle-crlf.csv"
    for candidate in /bin/bash "$(command -v bash)"; do
        [[ -n "$candidate" && -x "$candidate" && " $shells " != *" $candidate "* ]] && shells="${shells:+$shells }$candidate"
    done
    echo "simulate-route self-test of $ST_UNDER_TEST"
    for shell in $shells; do
        # shellcheck disable=SC2016 # expanded by the shell under test
        echo "--- $shell (bash $("$shell" -c 'echo "$BASH_VERSION"'))"
        st_run "$shell" --route "$scratch/triangle-crlf.csv" --device SELFTEST-DEVICE --speed 36 --interval 2
        problem="$(st_expect 0 'Lap 2')"
        st_case "the walk runs until the fake stops it, and exits 0" "$problem"
        problem=""
        diff -u "$fixtures/triangle.expected-calls" "$ST_CALLS" >"$scratch/diff" \
            || problem="xcrun calls differ from triangle.expected-calls: $(tail -n +3 "$scratch/diff" | grep '^[-+]' | head -n 6 | tr '\n' ' ')"
        st_case "interpolated points (6, 6 and 8 steps), the loop back to the first waypoint, the clear on TERM" "$problem"
        sets=$(grep -c ' set ' "$ST_CALLS")
        sleeps="$(sort -u "$ST_SLEEPS" | tr '\n' ' ')"
        problem=""
        [[ "$(wc -l <"$ST_SLEEPS" | tr -d ' ')" -eq $((sets - 1)) && "$sleeps" == "2 " ]] \
            || problem="sleeps '$sleeps' ($(wc -l <"$ST_SLEEPS" | tr -d ' ') of them) for $sets points, expected one sleep of 2 after each point but the last"
        st_case "the pace: one --interval sleep after each point" "$problem"
        st_run "$shell" --route "$scratch/no-such.csv"
        st_case "a missing route file exits 1" "$(st_expect 1 "Route file not found: $scratch/no-such.csv")"
        st_run "$shell" --route "$fixtures/one-waypoint.csv"
        problem="$(st_expect 1 'Route must have at least 2 waypoints (found 1')"
        [[ "$st_out" == *"Skipping malformed waypoint line: 0.001000"* && "$st_out" == *"Skipping malformed waypoint line: ,0.002000"* ]] \
            || problem="${problem:+$problem; }the two malformed lines are not both reported"
        [[ ! -s "$ST_CALLS" ]] || problem="${problem:+$problem; }xcrun ran: $(head -n 1 "$ST_CALLS")"
        st_case "a malformed route reports each bad line and exits 1 without xcrun" "$problem"
        st_run "$shell" --route "$fixtures/triangle.csv" --speed fast
        st_case "a non-numeric --speed exits 1" "$(st_expect 1 'Invalid --speed (must be a positive number): fast')"
        st_run "$shell" --bogus
        st_case "an unknown argument exits 1" "$(st_expect 1 'Unknown argument: --bogus')"
    done
    echo "simulate-route self-test: $((st_total - st_failed))/$st_total cases passed"
    [[ "$st_total" -gt 0 && "$st_failed" -eq 0 ]]
}

if [[ "${1:-}" == "--self-test" ]]; then
    self_test
    exit $?
fi

while [[ $# -gt 0 ]]; do
    case "$1" in
        -r|--route) ROUTE_FILE="$2"; shift 2 ;;
        -d|--device) DEVICE="$2"; shift 2 ;;
        -s|--speed) SPEED_KMH="$2"; shift 2 ;;
        -i|--interval) INTERVAL="$2"; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *)
            echo "Unknown argument: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

if [[ ! -f "$ROUTE_FILE" ]]; then
    echo "Route file not found: $ROUTE_FILE" >&2
    exit 1
fi

if ! positive_number "$SPEED_KMH"; then
    echo "Invalid --speed (must be a positive number): $SPEED_KMH" >&2
    exit 1
fi

if ! positive_number "$INTERVAL"; then
    echo "Invalid --interval (must be a positive number): $INTERVAL" >&2
    exit 1
fi

waypoints=()
while IFS= read -r raw_line || [[ -n "$raw_line" ]]; do
    line="$(trim "${raw_line%%#*}")"
    [[ -z "$line" ]] && continue

    IFS=',' read -r lat lon <<< "$line"
    lat="$(trim "${lat:-}")"
    lon="$(trim "${lon:-}")"

    if [[ -z "$lat" || -z "$lon" ]]; then
        echo "Skipping malformed waypoint line: $raw_line" >&2
        continue
    fi

    waypoints+=("$lat,$lon")
done < "$ROUTE_FILE"

waypoint_count=${#waypoints[@]}
if (( waypoint_count < 2 )); then
    echo "Route must have at least 2 waypoints (found $waypoint_count in $ROUTE_FILE)" >&2
    exit 1
fi

echo "Route:    $ROUTE_FILE ($waypoint_count waypoints, closed loop)"
echo "Device:   $DEVICE"
echo "Speed:    ${SPEED_KMH} km/h"
echo "Interval: ${INTERVAL}s between updates"
echo "Press Ctrl+C to stop."
echo

cleanup() {
    echo
    echo "Stopping — clearing simulated location on $DEVICE."
    xcrun simctl location "$DEVICE" clear >/dev/null 2>&1 || true
    exit 0
}
trap cleanup INT TERM

lap=1

while true; do
    echo "--- Lap $lap ---"

    for (( i = 0; i < waypoint_count; i++ )); do
        from="${waypoints[$i]}"
        to="${waypoints[$(( (i + 1) % waypoint_count ))]}"

        IFS=',' read -r from_lat from_lon <<< "$from"
        IFS=',' read -r to_lat to_lon <<< "$to"

        # One awk call computes the great-circle segment distance (haversine)
        # and, from that plus the requested speed/interval, how many
        # intermediate `simctl location set` calls this segment needs.
        read -r segment_meters steps <<< "$(awk \
            -v lat1="$from_lat" -v lon1="$from_lon" \
            -v lat2="$to_lat" -v lon2="$to_lon" \
            -v speed_kmh="$SPEED_KMH" -v interval="$INTERVAL" '
            BEGIN {
                pi = atan2(0, -1)
                rad = pi / 180
                earth_radius_m = 6371000
                dlat = (lat2 - lat1) * rad
                dlon = (lon2 - lon1) * rad
                a = sin(dlat / 2) ^ 2 + cos(lat1 * rad) * cos(lat2 * rad) * sin(dlon / 2) ^ 2
                c = 2 * atan2(sqrt(a), sqrt(1 - a))
                distance_m = earth_radius_m * c

                speed_ms = speed_kmh * 1000 / 3600
                duration_s = distance_m / speed_ms
                steps = int(duration_s / interval + 0.5)
                if (steps < 1) steps = 1

                printf "%.3f %d", distance_m, steps
            }')"

        for (( step = 1; step <= steps; step++ )); do
            read -r cur_lat cur_lon <<< "$(awk \
                -v lat1="$from_lat" -v lon1="$from_lon" \
                -v lat2="$to_lat" -v lon2="$to_lon" \
                -v step="$step" -v steps="$steps" '
                BEGIN {
                    fraction = step / steps
                    printf "%.6f %.6f", lat1 + (lat2 - lat1) * fraction, lon1 + (lon2 - lon1) * fraction
                }')"

            xcrun simctl location "$DEVICE" set "$cur_lat,$cur_lon"
            printf 'Lap %-3d  waypoint %d -> %d  step %d/%d  (%.0fm segment)  now at %s,%s\n' \
                "$lap" "$((i + 1))" "$((( (i + 1) % waypoint_count ) + 1))" "$step" "$steps" \
                "$segment_meters" "$cur_lat" "$cur_lon"

            sleep "$INTERVAL"
        done
    done

    lap=$((lap + 1))
done
