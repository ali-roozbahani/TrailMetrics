#!/usr/bin/env bash
# Compares the cold start of two commits by the documented method (docs/performance/android-cold-start.md and
# ios-cold-start.md), so that a comparison is one command and nobody runs the steps by hand (owner decision of 2026-12-12,
# W5 of docs/epics/workflow-speed-and-rules.md). Run on request, never by the gate.
#
#   scripts/perf/cold-start-compare.sh --before <commit> --after <commit> --platform android|ios
#                                      [--metric cold-start|first-map-frame] [--out <dir>]
#   scripts/perf/cold-start-compare.sh --evaluate <dir>    the result of the series files in <dir> again
#   scripts/perf/cold-start-compare.sh --self-test
#
# Run it from the main clone. It makes two worktrees of its own with scripts/subagent/worktree.sh (which links the
# git-ignored key files without reading them), builds both commits before the first measurement, measures, prints the
# result and removes the worktrees and their local branches. Everything runs under scripts/heavy-run.sh, so nothing else
# heavy shares the Mac. About 27 minutes for the Android cold start, 30 for the Android first map frame and 40 for iOS, builds aside.
#
# The method of Android (owner decisions: the cold start on 2026-12-23, after two pilots; the first map frame on 2026-12-24, after
# one, as a coarse check): both builds on every emulator start.
# 4 starts of a fresh, wiped emulator (the gate's AVD), each with 180 s of rest after the boot and then 4 blocks of 10
# launches: before, after, after, before on starts 1 and 3, after, before, before, after on starts 2 and 4. Every block
# installs its side's app anew. Starts 1+2 and 3+4 are the two pairs: the two orders of a pair cancel what the place of a
# block does to its time (the 4th block is mostly the slowest, whichever build runs). The Play Store is on in the first pair
# and off in the second, as in the pilots. Metric: timeToInitialDisplayMs, or first_map_frameFirstMs.
# Its rule, fixed before the second pilot: a start's change is the mean of ln(block median) of its two after blocks minus
# that of its two before blocks, a pair's change the mean of its two starts. SLOWER only when both pairs are above +5%. All
# four blocks count and a block needs all its 10 values. Its limits are in docs/performance/android-cold-start.md and, far wider,
# for the first map frame in docs/performance/android-first-map-frame.md (it missed a known delay of 200 ms).
#
# The method of iOS: 8 series of 20 launches in the order before, after, after, before, after, before, before, after, so a drift
# of the machine hits both sides alike. Series 1-2, 3-4, 5-6 and 7-8 are the four pairs, one series of each side in each.
# The gate's simulator, booted without an erase; before every series it has been quiet for 60 s and the app is
# uninstalled. Metrics: AppLaunch and FirstScreenAppear, because the first frame may be an empty one.
#
# --metric first-map-frame measures the launch until the Route map's first frame instead (docs/performance/
# android-first-map-frame.md, ios-first-map-frame.md), by the platform's method and rule. The map's tiles come over the network, and
# on Android its times vary far more than the cold start's.
#
# The rule of the series, fixed before any run: a metric is slower when the median of all launches after is more than 5% above the one
# before AND the after series is the slower one in at least 3 of the 4 pairs. One slower metric makes the result SLOWER.
# A small slowdown can stay below either rule; NOT_SLOWER does not say "equally fast".
#
# The last line is `SLOWER`, `NOT_SLOWER` or `NO_RESULT <why>`. Exit: 0 NOT_SLOWER, 1 SLOWER, 3 NO_RESULT (a build or a
# series failed, a device that does not come to rest, too few values), 2 usage. A failed series or emulator start is tried
# once more from its beginning; the logs of both tries are kept (`...-try<n>...`). <dir> (default: a new directory under
# ~/agent-workspace/perf) keeps the logs and `series<n>.tsv` or `start<n>-block<n>.tsv`, one line
# `<metric><tab><before|after><tab><value in ms>...` per metric. Bash 3.2 compatible.
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SELF="$ROOT/scripts/perf/$(basename "${BASH_SOURCE[0]}")"
USAGE="usage: scripts/perf/cold-start-compare.sh --before <commit> --after <commit> --platform android|ios [--metric cold-start|first-map-frame] [--out <dir>]
       scripts/perf/cold-start-compare.sh --evaluate <dir> | --self-test"
ORDER="before after after before after before before after"
STARTS=4
START_ORDERS="before after after before|after before before after"   # the odd starts, the even starts
BLOCK_LAUNCHES=10
LAUNCHES=20
MIN_VALUES=18
PORT=5560
AVD=TrailMetrics_UITest
BUNDLE=dev.roozbahani.TrailMetrics
TEST_PACKAGE=dev.roozbahani.trailmetrics.benchmark
APP_PACKAGE=dev.roozbahani.trailmetrics
METRIC=cold-start
BENCHMARKS=androidApp/benchmark/src/main/kotlin/dev/roozbahani/trailmetrics/benchmark

usage() { echo "$USAGE" >&2; exit 2; }
say() { echo "cold-start-compare: [$(date +%H:%M:%S)] $*"; }

# both_per_start: is this the comparison that runs both builds on every emulator start?
both_per_start() { [ "$PLATFORM" = android ]; }
order_of_start() { if [ $(($1 % 2)) = 1 ]; then echo "${START_ORDERS%%|*}"; else echo "${START_ORDERS#*|}"; fi; }

# evaluate <dir>: prints the tables and the result line of the files in <dir>; exit 0, 1 or 3 as in the header.
evaluate() {
    if ls "$1"/start[0-9]*-block[0-9]*.tsv >/dev/null 2>&1; then evaluate_starts "$1"; else evaluate_series "$1"; fi
}

evaluate_starts() {
    python3 -I - "$1" "$STARTS" "$START_ORDERS" "$BLOCK_LAUNCHES" <<'PY'
import math, os, statistics, sys
folder, starts, launches = sys.argv[1], int(sys.argv[2]), int(sys.argv[4])
orders = [o.split() for o in sys.argv[3].split("|")]


def no_result(why):
    print("NO_RESULT " + why)
    sys.exit(3)


changes, names, lines = [], set(), []
for start in range(1, starts + 1):
    medians = []
    order = orders[(start - 1) % 2]
    for block, side in enumerate(order, 1):
        where = "start %d block %d (%s)" % (start, block, side)
        path = os.path.join(folder, "start%d-block%d.tsv" % (start, block))
        if not os.path.isfile(path):
            no_result(where + " is missing")
        fields = open(path, encoding="utf-8").read().rstrip("\n").split("\t")
        if len(fields) < 3 or fields[1] != side:
            no_result(where + " is not readable")
        try:
            values = [float(v) for v in fields[2:]]
        except ValueError:
            no_result(where + " has a value that is no number")
        if len(values) != launches or not all(math.isfinite(v) and v > 0 for v in values):
            no_result("%s has %d values, %d usable ones are needed" % (where, len(values), launches))
        names.add(fields[0])
        medians.append(statistics.median(values))
    changes.append(sum((1 if o == "after" else -1) * math.log(m) for o, m in zip(order, medians)) / 2)
    lines.append("  start %d: %s ms" % (start, ", ".join("%s %.0f" % (o, m) for o, m in zip(order, medians))))
if len(names) != 1:
    no_result("the blocks do not have the same metric")
pairs = [math.exp((changes[i] + changes[i + 1]) / 2) for i in range(0, starts, 2)]
slower = all(p > 1.05 + 1e-9 for p in pairs)
print("%s: after against before: starts 1+2 %+.2f%%, starts 3+4 %+.2f%% (slower only when both are above +5%%): %s" % (
    names.pop(), 100 * (pairs[0] - 1), 100 * (pairs[1] - 1), "slower" if slower else "not slower"))
print("\n".join(lines))
print("SLOWER" if slower else "NOT_SLOWER")
sys.exit(1 if slower else 0)
PY
}

evaluate_series() {
    python3 -I - "$1" "$ORDER" "$MIN_VALUES" <<'PY'
import os, statistics, sys
folder, order, least = sys.argv[1], sys.argv[2].split(), int(sys.argv[3])


def no_result(why):
    print("NO_RESULT " + why)
    sys.exit(3)


series = []
for number, side in enumerate(order, 1):
    path = os.path.join(folder, "series%d.tsv" % number)
    if not os.path.isfile(path):
        no_result("series %d (%s) is missing" % (number, side))
    metrics = {}
    for line in open(path, encoding="utf-8"):
        fields = line.rstrip("\n").split("\t")
        if len(fields) < 3 or fields[1] != side or fields[0] in metrics:
            no_result("series %d is not readable as a series of %s" % (number, side))
        try:
            values = [float(v) for v in fields[2:]]
        except ValueError:
            no_result("series %d has a value that is no number" % number)
        if len(values) < least or min(values) <= 0:
            no_result("series %d has %d usable values of %s, at least %d are needed" % (number, len(values), fields[0], least))
        metrics[fields[0]] = values
    series.append(metrics)
names = sorted(series[0])
if not names or any(sorted(s) != names for s in series):
    no_result("the series do not have the same metrics")
slower_any = False
for name in names:
    medians = [statistics.median(s[name]) for s in series]
    pooled = {side: statistics.median([v for s, o in zip(series, order) if o == side for v in s[name]]) for side in ("before", "after")}
    pairs = []
    for i in range(0, len(order), 2):
        pair = dict(zip(order[i:i + 2], medians[i:i + 2]))
        pairs.append(pair["after"] - pair["before"])
    change = 100.0 * (pooled["after"] / pooled["before"] - 1)
    worse = sum(1 for p in pairs if p > 0)
    slower = pooled["after"] > 1.05 * pooled["before"] and worse >= 3
    slower_any = slower_any or slower
    print("%s: before %.0f ms, after %.0f ms (%+.1f%%), after slower in %d of %d pairs (%s ms): %s" % (
        name, pooled["before"], pooled["after"], change, worse, len(pairs), ", ".join("%+.0f" % p for p in pairs),
        "slower" if slower else "not slower"))
    print("  medians in order: " + ", ".join("%s %.0f" % (o, m) for o, m in zip(order, medians)))
print("SLOWER" if slower_any else "NOT_SLOWER")
sys.exit(1 if slower_any else 0)
PY
}

# --- the steps that touch a device or a build; the self-test replaces them ---------------------------------------------

worktree_of() { echo "$ROOT/.claude/worktrees/cold-$1"; }

# step_worktrees: the two worktrees, each on a local branch of its own at the commit to measure.
step_worktrees() {
    local side sha
    for side in before after; do
        sha="$BEFORE"; [ "$side" = after ] && sha="$AFTER"
        git -C "$ROOT" branch "chore/cold-start-$side" "$sha" || return 1
        (cd "$ROOT" && scripts/subagent/worktree.sh create "cold-$side" --from "chore/cold-start-$side" --allow docs/ --android --ios) || return 1
    done
}

step_clean_up() {
    local side
    if [ "$PLATFORM" = android ]; then stop_emulator; elif [ -n "${SIM_ID:-}" ]; then xcrun simctl shutdown "$SIM_ID" >/dev/null 2>&1; fi
    for side in before after; do
        [ ! -d "$(worktree_of "$side")" ] || (cd "$ROOT" && scripts/subagent/worktree.sh remove "cold-$side" --force) >/dev/null 2>&1
        git -C "$ROOT" branch -D "chore/cold-start-$side" >/dev/null 2>&1
    done
    return 0
}

PAUSE=10   # seconds between two emulators
EMULATOR_PID=""
adb_() { "${ANDROID_HOME:-$HOME/Library/Android/sdk}/platform-tools/adb" -s "emulator-$PORT" "$@"; }
stop_emulator() {
    [ -n "$EMULATOR_PID" ] || return 0
    adb_ emu kill >/dev/null 2>&1
    wait "$EMULATOR_PID" 2>/dev/null
    EMULATOR_PID=""
}
start_emulator() { # start_emulator <log>
    local i
    "${ANDROID_HOME:-$HOME/Library/Android/sdk}/emulator/emulator" -avd "$AVD" -port "$PORT" -no-window -no-audio -no-snapshot \
        -wipe-data -no-boot-anim >"$1" 2>&1 &
    EMULATOR_PID=$!
    for i in $(seq 1 120); do
        [ "$(adb_ shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && { sleep 180; return 0; }
        sleep 2
    done
    return 1
}

# What each metric runs and reads: the benchmark class and its JSON key, the UI test and its signpost intervals.
android_class() { if [ "$METRIC" = cold-start ]; then echo ColdStartBenchmark; else echo FirstMapFrameBenchmark; fi; }
android_key() { if [ "$METRIC" = cold-start ]; then echo timeToInitialDisplayMs; else echo first_map_frameFirstMs; fi; }
ios_test() {
    if [ "$METRIC" = cold-start ]; then echo test_coldLaunch_measuresFirstFrameAndStartupIntervals; else echo test_coldLaunch_measuresFirstMapFrame; fi
}
ios_intervals() { if [ "$METRIC" = cold-start ]; then echo AppLaunch,FirstScreenAppear; else echo FirstMapFrame; fi; }

ios_xcodebuild() { # ios_xcodebuild <build-for-testing|test-without-building> <side> <log>
    local tree
    tree="$(worktree_of "$2")"
    (cd "$tree/iosApp" && TEST_RUNNER_TM_LAUNCH_ITERATIONS=$LAUNCHES xcodebuild "$1" -project TrailMetrics.xcodeproj \
        -scheme TrailMetricsUITests -configuration Release -destination "platform=iOS Simulator,id=$SIM_ID" \
        -derivedDataPath "$tree/build/cold-derived-data" -skipMacroValidation -only-testing:"TrailMetricsUITests/LaunchPerformanceTests/$(ios_test)" \
        CODE_SIGNING_ALLOWED=NO ARCHS=arm64 EXCLUDED_ARCHS=x86_64 ONLY_ACTIVE_ARCH=NO -enableCodeCoverage NO 2>&1 \
        | ../scripts/filter-xcode-log.sh) >"$3"
    grep -qE '^\*\* TEST (BUILD |EXECUTE )?SUCCEEDED \*\*' "$3"
}

# ios_settle: no simulator process above 20% CPU and the 1-minute load under 3, for 60 s in a row; at most 20 minutes.
ios_settle() {
    local i quiet=0 busy
    for i in $(seq 1 120); do
        busy="$(ps -Ao pcpu,command | grep -E 'simruntime|CoreSimulator/Devices' | grep -v grep | awk '$1 > 20' | wc -l | tr -d ' ')"
        if [ "$busy" = 0 ] && [ "$(sysctl -n vm.loadavg | awk '{print ($2 < 3)}')" = 1 ]; then quiet=$((quiet + 1)); else quiet=0; fi
        [ "$quiet" -ge 6 ] && return 0
        sleep 10
    done
    return 1
}

step_device() {
    if [ "$PLATFORM" = android ]; then
        (cd "$ROOT" && scripts/check-ui-emulator-free.sh)
    else
        SIM_ID="$(xcrun simctl list devices | awk -v name="$AVD" '$1 == name {gsub(/[()]/, "", $2); print $2; exit}')"
        [ -n "$SIM_ID" ] || { echo "no simulator named $AVD; scripts/ios-ui-tests.sh makes it" >&2; return 1; }
        xcrun simctl boot "$SIM_ID" 2>/dev/null
        xcrun simctl bootstatus "$SIM_ID" >/dev/null
    fi
}

# set_iterations <the metric's benchmark, a .kt file>: BLOCK_LAUNCHES iterations; fails when the file has no such constant.
set_iterations() {
    # No `sed -i`: its form differs between macOS and the Linux of CI, which runs the self-test.
    sed "s/const val ITERATIONS = [0-9]*\$/const val ITERATIONS = $BLOCK_LAUNCHES/" "$1" >"$1.new" && mv "$1.new" "$1" \
        && grep -q "const val ITERATIONS = $BLOCK_LAUNCHES\$" "$1" || { echo "the launches of a block could not be set in $1" >&2; return 1; }
}

# keep_apks <side> <worktree>: the side's app, and the benchmark of the after side, which measures both.
keep_apks() {
    cp "$2/androidApp/app/build/outputs/apk/benchmark/app-benchmark.apk" "$OUT/$1.apk" || return 1
    [ "$1" = before ] || cp "$2/androidApp/benchmark/build/outputs/apk/benchmark/benchmark-benchmark.apk" "$OUT/benchmark.apk"
}

step_build() { # step_build <side>
    local tree
    tree="$(worktree_of "$1")"
    if [ "$PLATFORM" = android ]; then
        # Only in this throwaway worktree: the launches of a block.
        set_iterations "$tree/$BENCHMARKS/$(android_class).kt" || return 1
        (cd "$tree" && ./gradlew :androidApp:benchmark:assembleBenchmark :androidApp:app:assembleBenchmark --console=plain) >"$OUT/build-$1.log" 2>&1 || return 1
        keep_apks "$1" "$tree"
    else
        # The production variant first: a commit from before #625 needs its debug folder for the release one.
        (cd "$tree" && scripts/build-kmp-framework.sh --variant production && scripts/build-kmp-framework.sh --variant release) \
            >"$OUT/framework-$1.log" 2>&1 && ios_xcodebuild build-for-testing "$1" "$OUT/build-$1.log"
    fi
}

# step_series <number> <side> <log>: one series of iOS; writes $OUT/series<number>.tsv.
step_series() {
    xcrun simctl uninstall "$SIM_ID" "$BUNDLE" >/dev/null 2>&1
    ios_settle || { echo "the simulator did not come to rest in 20 minutes" >&2; return 1; }
    ios_xcodebuild test-without-building "$2" "$3" && ios_values "$3" "$2" >"$OUT/series$1.tsv"
}

# step_start <start> <try>: one emulator start with its four blocks; writes $OUT/start<start>-block<block>.tsv. Every log has
# the try in its name, so a failed start keeps its own.
step_start() {
    local name="$OUT/start$1-try$2" side block=0 rc=0
    start_emulator "$name-emulator.log" || { echo "the emulator did not boot ($name-emulator.log)" >&2; stop_emulator; return 1; }
    {
        { [ "$1" -le 2 ] || adb_ shell pm disable-user --user 0 com.android.vending; } && adb_ install -t "$OUT/benchmark.apk"
    } >"$name-install.log" 2>&1 || { echo "the emulator could not be prepared ($name-install.log)" >&2; rc=1; }
    if [ "$rc" = 0 ]; then
        for side in $(order_of_start "$1"); do
            block=$((block + 1))
            run_block "$side" "$name-block$block" "$OUT/start$1-block$block.tsv" \
                || { echo "block $block ($side) failed ($name-block$block.log)" >&2; rc=1; break; }
        done
    fi
    stop_emulator
    sleep "$PAUSE"
    return "$rc"
}

# run_block <side> <path without ending of its log and data> <tsv>
run_block() {
    local device="/sdcard/Android/media/$TEST_PACKAGE/compare" json
    adb_ uninstall "$APP_PACKAGE" >/dev/null 2>&1   # nothing to remove on the first block
    {
        adb_ install -t "$OUT/$1.apk" && adb_ shell rm -rf "$device" \
            && adb_ shell am instrument -w -e class "$TEST_PACKAGE.$(android_class)" -e androidx.benchmark.suppressErrors EMULATOR \
                -e additionalTestOutputDir "$device" "$TEST_PACKAGE/androidx.test.runner.AndroidJUnitRunner"
    } >"$2.log" 2>&1 && grep -q '^OK (1 test)' "$2.log" && adb_ pull "$device" "$2.data" >>"$2.log" 2>&1 || return 1
    json="$(find "$2.data" -name '*benchmarkData.json' | head -n 1)"
    [ -n "$json" ] && android_values "$json" "$1" >"$3" 2>>"$2.log" || return 1
    [ "$(awk -F '\t' '{print NF - 2}' "$3")" = "$BLOCK_LAUNCHES" ] || { echo "not $BLOCK_LAUNCHES values" >>"$2.log"; return 1; }
    find "$2.data" -name '*.perfetto-trace' -delete   # large; the values are kept
}

# android_values <benchmarkData.json> <side>, ios_values <xcodebuild log> <side>: the lines of a series file.
android_values() {
    python3 -I - "$1" "$2" "$(android_key)" <<'PY'
import json, sys
key = sys.argv[3]
runs = [v for b in json.load(open(sys.argv[1]))["benchmarks"] for v in b["metrics"][key]["runs"]]
print("\t".join([key[:-2], sys.argv[2]] + ["%.3f" % v for v in runs]))
PY
}
ios_values() {
    python3 -I - "$1" "$2" "$(ios_intervals)" <<'PY'
import re, sys
wanted = sys.argv[3].split(",")
found = {}
for line in open(sys.argv[1], errors="replace"):
    m = re.search(r"measured \[Duration \((%s)\), s\].*?values: \[([^\]]*)\]" % "|".join(wanted), line)
    if m:
        found[m.group(1)] = [float(v) * 1000 for v in m.group(2).split(",")]
if sorted(found) != sorted(wanted):
    sys.exit("the log does not have the values of " + " and ".join(wanted))
for name in sorted(found):
    print("\t".join([name, sys.argv[2]] + ["%.3f" % v for v in found[name]]))
PY
}

# --- the run -----------------------------------------------------------------------------------------------------------

no_result() { echo "NO_RESULT $*"; exit 3; }

# compare: BEFORE, AFTER, PLATFORM and OUT are set. The whole run; its exit status is the script's.
compare() {
    local side number=0 try log
    trap step_clean_up EXIT
    trap 'exit 130' INT TERM HUP
    say "$METRIC on $PLATFORM, before $BEFORE, after $AFTER, results in $OUT"
    step_worktrees >"$OUT/worktrees.log" 2>&1 || no_result "the worktrees could not be made ($OUT/worktrees.log)"
    step_device || no_result "the $PLATFORM device is not ready"
    for side in before after; do
        say "building $side"
        step_build "$side" || no_result "the build of $side failed ($OUT)"
    done
    if both_per_start; then
        for number in $(seq 1 "$STARTS"); do
            for try in 1 2; do
                say "emulator start $number of $STARTS ($(order_of_start "$number")), try $try"
                rm -f "$OUT/start$number"-block*.tsv
                step_start "$number" "$try" && break
                rm -f "$OUT/start$number"-block*.tsv
                [ "$try" = 1 ] || no_result "emulator start $number failed twice (its logs: $OUT/start$number-try*)"
            done
        done
        evaluate_starts "$OUT"
        return
    fi
    for side in $ORDER; do
        number=$((number + 1))
        for try in 1 2; do
            log="$OUT/series$number-$side-try$try.log"
            say "series $number of 8 ($side), try $try"
            rm -f "$OUT/series$number.tsv"
            step_series "$number" "$side" "$log" && break
            rm -f "$OUT/series$number.tsv"
            [ "$try" = 1 ] || no_result "series $number ($side) failed twice ($log)"
        done
    done
    evaluate_series "$OUT"
}

self_test() {
    local tmp fails=0 out rc n
    tmp="$(mktemp -d)"
    # shellcheck disable=SC2064 # expanded now: tmp is local
    trap "rm -rf -- '$tmp'" EXIT
    ok() { echo "ok   $1"; }
    bad() { echo "FAIL $1" >&2; printf '%s\n' "${2:-}" | sed 's/^/       /' >&2; fails=$((fails + 1)); }
    # fill <dir> <before ms> <after ms for series 2 3 5 8>: eight series of one metric, every launch of a series alike
    fill() {
        local d="$1" b="$2" side i=0 v line k; shift 2
        mkdir -p "$d"
        for side in $ORDER; do
            i=$((i + 1)); v="$b"
            if [ "$side" = after ]; then v="$1"; shift; fi
            line="start	$side"; for k in $(seq 1 20); do line="$line	$v"; done
            echo "$line" >"$d/series$i.tsv"
        done
    }
    # want <name> <exit> <last line> <dir>
    want() {
        out="$(bash "$SELF" --evaluate "$4" 2>&1)"; rc=$?
        if [ "$rc" = "$2" ] && [ "$(printf '%s\n' "$out" | tail -n 1)" = "$3" ]; then ok "$1"; else bad "$1: exit $rc" "$out"; fi
    }
    fill "$tmp/same" 500 500 500 500 500;      want "equal sides are not slower" 0 NOT_SLOWER "$tmp/same"
    fill "$tmp/slow" 500 560 560 560 560;      want "12% slower in every pair is slower" 1 SLOWER "$tmp/slow"
    fill "$tmp/three" 500 560 560 560 490;     want "slower in 3 of 4 pairs and over 5% is slower" 1 SLOWER "$tmp/three"
    fill "$tmp/two" 500 700 700 490 490;       want "over 5% but slower in only 2 of 4 pairs is not slower" 0 NOT_SLOWER "$tmp/two"
    fill "$tmp/limit" 500 525 525 525 525;     want "exactly 5% in every pair is not slower" 0 NOT_SLOWER "$tmp/limit"
    fill "$tmp/fast" 500 400 400 400 400;      want "a faster build is not slower" 0 NOT_SLOWER "$tmp/fast"
    fill "$tmp/twometrics" 500 500 500 500 500
    for n in 1 2 3 4 5 6 7 8; do sed 's/^start/screen/; /	after	/s/	500/	600/g' "$tmp/twometrics/series$n.tsv" >"$tmp/x" && cat "$tmp/x" >>"$tmp/twometrics/series$n.tsv"; done
    want "one slower metric of two makes the result slower" 1 SLOWER "$tmp/twometrics"
    fill "$tmp/missing" 500 500 500 500 500; rm "$tmp/missing/series6.tsv"
    want "a missing series is no result" 3 "NO_RESULT series 6 (before) is missing" "$tmp/missing"
    fill "$tmp/few" 500 500 500 500 500; cut -f1-19 "$tmp/few/series2.tsv" >"$tmp/x" && mv "$tmp/x" "$tmp/few/series2.tsv"
    want "fewer than 18 values are no result" 3 "NO_RESULT series 2 has 17 usable values of start, at least 18 are needed" "$tmp/few"
    fill "$tmp/side" 500 500 500 500 500; cp "$tmp/side/series1.tsv" "$tmp/side/series2.tsv"
    want "a series of the wrong side is no result" 3 "NO_RESULT series 2 is not readable as a series of after" "$tmp/side"

    printf '%s\n' '{"benchmarks":[{"metrics":{"timeToInitialDisplayMs":{"runs":[501.5,502]}}}]}' >"$tmp/a.json"
    if [ "$(android_values "$tmp/a.json" before)" = "timeToInitialDisplay	before	501.500	502.000" ]; then ok "the Android values are read"; else bad "the Android values" "$(android_values "$tmp/a.json" before)"; fi
    printf '%s\n' 'x: measured [Duration (FirstScreenAppear), s] average: 0.4, values: [0.500824, 0.441], performanceMetricID' \
        'x: measured [Duration (KoinStart), s] average: 0.0, values: [0.0004, 0.0005], performanceMetricID' \
        'x: measured [Duration (AppLaunch), s] average: 1.0, values: [1.1185, 1.0], performanceMetricID' >"$tmp/i.log"
    if [ "$(ios_values "$tmp/i.log" after)" = "AppLaunch	after	1118.500	1000.000
FirstScreenAppear	after	500.824	441.000" ]; then ok "the iOS values of both metrics are read"; else bad "the iOS values" "$(ios_values "$tmp/i.log" after)"; fi
    printf '%s\n' '{"benchmarks":[{"metrics":{"first_map_frameFirstMs":{"runs":[1501.5,1502]},"timeToInitialDisplayMs":{"runs":[1]}}}]}' >"$tmp/m.json"
    if [ "$(METRIC=first-map-frame; android_values "$tmp/m.json" after)" = "first_map_frameFirst	after	1501.500	1502.000" ]; then ok "the Android first map frame is read"; else bad "the Android first map frame" "$(METRIC=first-map-frame; android_values "$tmp/m.json" after)"; fi
    echo 'x: measured [Duration (FirstMapFrame), s] average: 0.7, values: [0.747, 0.75], performanceMetricID' >"$tmp/m.log"
    if [ "$(METRIC=first-map-frame; ios_values "$tmp/m.log" after)" = "FirstMapFrame	after	747.000	750.000" ]; then ok "the iOS first map frame is read"; else bad "the iOS first map frame" "$(METRIC=first-map-frame; ios_values "$tmp/m.log" after)"; fi
    if [ "$(METRIC=first-map-frame; android_class) $(METRIC=first-map-frame; ios_test) $(android_class) $(ios_test)" = "FirstMapFrameBenchmark test_coldLaunch_measuresFirstMapFrame ColdStartBenchmark test_coldLaunch_measuresFirstFrameAndStartupIntervals" ]; then ok "each metric runs its own benchmark and UI test"; else bad "the benchmark or UI test of a metric"; fi
    if grep -v AppLaunch "$tmp/i.log" >"$tmp/i2.log"; ios_values "$tmp/i2.log" after >/dev/null 2>&1; then bad "a log without AppLaunch was read"; else ok "a log without one of the metrics is refused"; fi

    # Both builds on every start. blocks <dir> <16 medians, in the order of the blocks>
    blocks() {
        local d="$1" start block side k line; shift
        mkdir -p "$d"
        for start in 1 2 3 4; do
            block=0
            for side in $(order_of_start "$start"); do
                block=$((block + 1)); line="start	$side"
                for k in $(seq 1 10); do line="$line	$1"; done
                shift; echo "$line" >"$d/start$start-block$block.tsv"
            done
        done
    }
    blocks "$tmp/s-same" 500 500 500 700 500 500 500 700 500 500 500 700 500 500 500 700
    want "the same build, the 4th block always slow: not slower" 0 NOT_SLOWER "$tmp/s-same"
    blocks "$tmp/s-slow" 500 540 540 700 540 500 500 756 500 540 540 700 540 500 500 756
    want "8% slower in both pairs, the 4th block always slow: slower" 1 SLOWER "$tmp/s-slow"
    blocks "$tmp/s-one" 500 600 600 500 600 500 500 600 500 515 515 500 515 500 500 515
    want "20% in one pair and 3% in the other is not slower" 0 NOT_SLOWER "$tmp/s-one"
    blocks "$tmp/s-limit" 500 525 525 500 525 500 500 525 500 525 525 500 525 500 500 525
    want "exactly 5% in both pairs is not slower" 0 NOT_SLOWER "$tmp/s-limit"
    blocks "$tmp/s-fast" 500 400 400 500 400 500 500 400 500 400 400 500 400 500 500 400
    want "a faster build is not slower, on every start" 0 NOT_SLOWER "$tmp/s-fast"
    # The block medians of the second pilot of 2026-12-23 (whole ms): the same build twice, then 60 ms added.
    blocks "$tmp/p-same1" 858 684 707 757 495 519 541 744 493 510 536 707 492 518 540 795
    want "the second pilot's first pair of equal builds: not slower" 0 NOT_SLOWER "$tmp/p-same1"
    blocks "$tmp/p-same2" 558 632 887 951 537 654 843 868 474 520 583 880 459 515 624 872
    want "the second pilot's second pair of equal builds: not slower" 0 NOT_SLOWER "$tmp/p-same2"
    blocks "$tmp/p-slow" 593 644 955 1031 512 526 767 981 480 554 702 919 494 475 526 734
    want "the second pilot's 60 ms: slower" 1 SLOWER "$tmp/p-slow"
    # The block medians of the first map frame's pilot of 2026-12-24 (whole ms). The second case pins a known limit, not a wish.
    blocks "$tmp/m-same" 2583 2975 3997 2753 2651 2786 2970 2716 1572 1962 1974 2418 2253 2664 3197 2632
    want "the map frame pilot's equal builds: not slower" 0 NOT_SLOWER "$tmp/m-same"
    blocks "$tmp/m-slow" 2522 2631 2649 3012 1595 1677 2293 1989 2323 2528 2512 2489 1729 1760 1763 2310
    want "the map frame pilot's 200 ms: missed" 0 NOT_SLOWER "$tmp/m-slow"
    cp -R "$tmp/s-same" "$tmp/s-missing"; rm "$tmp/s-missing/start3-block2.tsv"
    want "a missing block is no result" 3 "NO_RESULT start 3 block 2 (after) is missing" "$tmp/s-missing"
    cp -R "$tmp/s-same" "$tmp/s-few"; cut -f1-11 "$tmp/s-same/start1-block1.tsv" >"$tmp/s-few/start1-block1.tsv"
    want "a block with 9 values is no result" 3 "NO_RESULT start 1 block 1 (before) has 9 values, 10 usable ones are needed" "$tmp/s-few"
    cp -R "$tmp/s-same" "$tmp/s-side"; cp "$tmp/s-same/start1-block1.tsv" "$tmp/s-side/start1-block2.tsv"
    want "a block of the wrong side is no result" 3 "NO_RESULT start 1 block 2 (after) is not readable" "$tmp/s-side"
    cp -R "$tmp/s-same" "$tmp/s-nan"; sed 's/500$/nan/' "$tmp/s-same/start1-block1.tsv" >"$tmp/s-nan/start1-block1.tsv"
    want "a value that is no number is no result" 3 "NO_RESULT start 1 block 1 (before) has 10 values, 10 usable ones are needed" "$tmp/s-nan"
    printf '%s\n' 'private companion object {' '    const val ITERATIONS = 20' '}' >"$tmp/Bench.kt"
    if set_iterations "$tmp/Bench.kt" && grep -q 'ITERATIONS = 10$' "$tmp/Bench.kt"; then ok "the launches of a block are set"; else bad "the launches of a block"; fi
    for n in cold-start first-map-frame; do
        cp "$ROOT/$BENCHMARKS/$(METRIC=$n; android_class).kt" "$tmp/Bench.kt"
        if set_iterations "$tmp/Bench.kt"; then ok "the launches of a block are set in the real benchmark of $n"; else bad "the real benchmark of $n"; fi
    done
    echo 'val other = 20' >"$tmp/Bench.kt"
    if set_iterations "$tmp/Bench.kt" 2>/dev/null; then bad "a benchmark without the constant was accepted"; else ok "a benchmark without the constant is refused"; fi

    # The real step_start on a fake device. DEVICE_FAIL: the number of the first launch run that fails.
    device_run() { # device_run <dir> <start> <try> <DEVICE_FAIL> [metric]
        (
            PLATFORM=android; METRIC="${5:-cold-start}"; OUT="$1"; PAUSE=0; DEVICE_FAIL="$4"
            mkdir -p "$OUT"
            start_emulator() { echo boot >"$1"; }
            stop_emulator() { echo stop >>"$OUT/device"; }
            adb_() {
                case "$*" in
                    "install"*) echo "install ${3##*/}" >>"$OUT/device" ;;
                    *vending*) echo "play store off" >>"$OUT/device" ;;
                    *instrument*) echo "$*" >>"$OUT/classes"; if [ "$DEVICE_FAIL" != 0 ] && [ "$(grep -c '^run' "$OUT/device")" = "$((DEVICE_FAIL - 1))" ]; then echo "run failed" >>"$OUT/device"; echo "FAILURES of try $TRY"; else echo run >>"$OUT/device"; echo "OK (1 test)"; fi ;;
                    pull*) mkdir -p "$3" && echo '{"benchmarks":[{"metrics":{"timeToInitialDisplayMs":{"runs":[1,2,3,4,5,6,7,8,9,10]},"first_map_frameFirstMs":{"runs":[11,12,13,14,15,16,17,18,19,20]}}}]}' >"$3/x-benchmarkData.json" ;;
                esac
            }
            : >"$OUT/device"; TRY="$3"
            step_start "$2" "$3" 2>/dev/null
        )
    }
    if device_run "$tmp/d1" 1 1 0 && [ "$(tr '\n' ' ' <"$tmp/d1/device")" = "install benchmark.apk install before.apk run install after.apk run install after.apk run install before.apk run stop " ] \
        && [ "$(cut -f2 "$tmp"/d1/start1-block*.tsv | tr '\n' ' ')" = "before after after before " ]; then ok "an odd start: before, after, after, before, each installed anew"; else bad "an odd start" "$(cat "$tmp/d1/device")"; fi
    if device_run "$tmp/d4" 4 1 0 && [ "$(tr '\n' ' ' <"$tmp/d4/device")" = "play store off install benchmark.apk install after.apk run install before.apk run install before.apk run install after.apk run stop " ]; then ok "an even start has the other order, the second pair no Play Store"; else bad "an even start" "$(cat "$tmp/d4/device")"; fi
    if device_run "$tmp/dm" 1 1 0 first-map-frame && [ "$(grep -c 'benchmark.FirstMapFrameBenchmark ' "$tmp/dm/classes")" = 4 ] \
        && [ "$(cut -f1-3 "$tmp"/dm/start1-block*.tsv | tr '\t\n' '  ')" = "first_map_frameFirst before 11.000 first_map_frameFirst after 11.000 first_map_frameFirst after 11.000 first_map_frameFirst before 11.000 " ]; then ok "a start of the first map frame runs its benchmark and reads its values"; else bad "a start of the first map frame" "$(cat "$tmp"/dm/classes "$tmp"/dm/*.tsv)"; fi
    if device_run "$tmp/df" 1 1 3; then bad "a failed block passed"; else ok "a failed block fails the start"; fi
    if [ "$(tail -n 1 "$tmp/df/device")" = stop ]; then ok "a failed start stops its emulator"; else bad "a failed start" "$(cat "$tmp/df/device")"; fi
    device_run "$tmp/df" 1 2 0
    if grep -q "FAILURES of try 1" "$tmp/df/start1-try1-block3.log" && [ -s "$tmp/df/start1-try1-emulator.log" ] && grep -q '^OK' "$tmp/df/start1-try2-block3.log"; then ok "the logs of a failed start stay beside those of its second try"; else bad "the logs of a failed start" "$(ls "$tmp/df")"; fi

    # The run with fake steps. PLATFORM ios is the way of the eight series. FAKE_FAIL: `<step>` fails always, `series<n>` fails always, `once<n>` fails at its first try.
    run_fake() { # run_fake <name> <what fails> [platform]
        rm -rf "$tmp/$1"; mkdir -p "$tmp/$1"
        out="$(
            BEFORE=b; AFTER=a; PLATFORM="${3:-ios}"; OUT="$tmp/$1"; FAKE_FAIL="$2"; calls="$tmp/$1/calls"
            step_worktrees() { echo worktrees >>"$calls"; [ "$FAKE_FAIL" != worktrees ]; }
            step_device() { echo device >>"$calls"; [ "$FAKE_FAIL" != device ]; }
            step_build() { echo "build-$1" >>"$calls"; [ "$FAKE_FAIL" != "build-$1" ]; }
            step_clean_up() { echo clean >>"$calls"; }
            step_series() {
                echo "$1-$2" >>"$calls"
                [ "$FAKE_FAIL" != "series$1" ] || return 1
                if [ "$FAKE_FAIL" = "once$1" ] && [ ! -e "$OUT/failed-once" ]; then : >"$OUT/failed-once"; return 1; fi
                local k line="start	$2"; for k in $(seq 1 20); do line="$line	500"; done; echo "$line" >"$OUT/series$1.tsv"
            }
            step_start() {
                echo "start$1" >>"$calls"
                [ "$FAKE_FAIL" != "series$1" ] || return 1
                if [ "$FAKE_FAIL" = "once$1" ] && [ "$2" = 1 ]; then return 1; fi
                local side block=0 k line
                for side in $(order_of_start "$1"); do block=$((block + 1)); line="start	$side"; for k in $(seq 1 10); do line="$line	500"; done; echo "$line" >"$OUT/start$1-block$block.tsv"; done
            }
            compare 2>&1
        )"; rc=$?
        calls="$(tr '\n' ' ' <"$tmp/$1/calls")"
    }
    local calls all="worktrees device build-before build-after 1-before 2-after 3-after 4-before 5-after 6-before 7-before 8-after clean "
    run_fake run-ok none
    if [ "$rc" = 0 ] && [ "$calls" = "$all" ]; then ok "a run builds both sides first, measures in the fixed order and cleans up"; else bad "a run: exit $rc, $calls" "$out"; fi
    run_fake run-once once3
    if [ "$rc" = 0 ] && [ "$calls" = "${all/3-after /3-after 3-after }" ]; then ok "a series that fails once is measured again"; else bad "a series that fails once: exit $rc, $calls" "$out"; fi
    run_fake run-twice series4
    if [ "$rc" = 3 ] && [ "$calls" = "worktrees device build-before build-after 1-before 2-after 3-after 4-before 4-before clean " ] \
        && printf '%s\n' "$out" | tail -n 1 | grep -q '^NO_RESULT series 4 (before) failed twice'; then ok "a series that fails twice ends the run without a result, cleaned up"; else bad "a series that fails twice: exit $rc, $calls" "$out"; fi
    run_fake starts-ok none android
    if [ "$rc" = 0 ] && [ "$calls" = "worktrees device build-before build-after start1 start2 start3 start4 clean " ]; then ok "the Android cold start runs four starts"; else bad "the Android cold start: exit $rc, $calls" "$out"; fi
    run_fake starts-once once2 android
    if [ "$rc" = 0 ] && [ "$calls" = "worktrees device build-before build-after start1 start2 start2 start3 start4 clean " ]; then ok "a start that fails once is measured again"; else bad "a start that fails once: exit $rc, $calls" "$out"; fi
    run_fake starts-twice series3 android
    if [ "$rc" = 3 ] && printf '%s\n' "$out" | tail -n 1 | grep -q '^NO_RESULT emulator start 3 failed twice'; then ok "a start that fails twice: no result"; else bad "a start that fails twice: exit $rc, $calls" "$out"; fi
    METRIC=first-map-frame; run_fake map-ok none android; METRIC=cold-start
    if [ "$rc" = 0 ] && [ "$calls" = "worktrees device build-before build-after start1 start2 start3 start4 clean " ]; then ok "the Android first map frame runs four starts too"; else bad "the Android first map frame: exit $rc, $calls" "$out"; fi
    for n in worktrees device build-after; do
        run_fake "run-$n" "$n"
        case "$rc $calls" in "3 "*" clean ") case "$calls" in *1-before*) bad "a failed $n still measured" "$out" ;; *) ok "a failed $n: no result, nothing measured, cleaned up" ;; esac ;; *) bad "a failed $n: exit $rc, $calls" "$out" ;; esac
    done
    for n in "" "--before x" "--before x --after y" "--before x --after y --platform web" "--before x --after y --platform ios --metric jank" "--evaluate" "--bogus"; do
        # shellcheck disable=SC2086 # one word per argument
        bash "$SELF" $n >/dev/null 2>&1; rc=$?
        if [ "$rc" = 2 ]; then ok "usage error: '$n'"; else bad "'$n' exits $rc, not 2"; fi
    done
    if [ "$fails" = 0 ]; then echo "cold-start-compare self-test: all passed"; else echo "cold-start-compare self-test: $fails failed" >&2; fi
    [ "$fails" = 0 ]
}

BEFORE=""; AFTER=""; PLATFORM=""; OUT=""
case "${1:-}" in
    --self-test) [ $# -eq 1 ] || usage; self_test; exit $? ;;
    --evaluate) [ $# -eq 2 ] && [ -d "$2" ] || usage; evaluate "$2"; exit $? ;;
esac
while [ $# -gt 0 ]; do
    case "$1" in
        --before) [ $# -ge 2 ] || usage; BEFORE="$2"; shift 2 ;;
        --after) [ $# -ge 2 ] || usage; AFTER="$2"; shift 2 ;;
        --platform) [ $# -ge 2 ] || usage; PLATFORM="$2"; shift 2 ;;
        --metric) [ $# -ge 2 ] || usage; METRIC="$2"; shift 2 ;;
        --out) [ $# -ge 2 ] || usage; OUT="$2"; shift 2 ;;
        *) usage ;;
    esac
done
[ -n "$BEFORE" ] && [ -n "$AFTER" ] || usage
case "$PLATFORM" in android | ios) ;; *) usage ;; esac
case "$METRIC" in cold-start | first-map-frame) ;; *) usage ;; esac
BEFORE="$(git -C "$ROOT" rev-parse --verify --quiet "$BEFORE^{commit}")" || { echo "cold-start-compare: --before names no commit" >&2; exit 2; }
AFTER="$(git -C "$ROOT" rev-parse --verify --quiet "$AFTER^{commit}")" || { echo "cold-start-compare: --after names no commit" >&2; exit 2; }
[ -n "$OUT" ] || OUT="$HOME/agent-workspace/perf/$METRIC-$PLATFORM-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT" || exit 2
OUT="$(cd "$OUT" && pwd)"
if [ -z "${WF_HEAVY_RUN_HELD:-}" ]; then
    exec "$ROOT/scripts/heavy-run.sh" "$SELF" --before "$BEFORE" --after "$AFTER" --platform "$PLATFORM" --metric "$METRIC" --out "$OUT"
fi
compare
