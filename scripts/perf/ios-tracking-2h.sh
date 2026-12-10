#!/usr/bin/env bash
# The two-hour tracking measurement on the iOS simulator: `tracking_2h_memory_mb` and `tracking_2h_cpu_pct`
# (docs/performance/ios-tracking-2h.md). Unattended: it boots the gate's simulator (TrailMetrics_UITest) without erasing
# it, settles, uninstalls the app, sets the simulator's location near scripts/routes/sample-loop.csv, and runs the UI
# test LaunchPerformanceTests.test_trackingSession_staysRecordingForTheDuration in the Release configuration, which
# starts a session through the UI and keeps the app in the foreground for the duration. Once the test prints its
# marker, the script feeds one location per second (`xcrun simctl location set`) along the loop and samples the app's process on the host every 60 s (`footprint`, the
# physical footprint; `ps -o time=`, its CPU time). Everything runs under scripts/heavy-run.sh, so no gate or other heavy
# run shares the Mac meanwhile.
#
#   scripts/perf/ios-tracking-2h.sh <output dir> [--minutes <n>]   (default 120)
#
# Exit: 0 measured; 1 the test failed or never started the session, the app's process changed or ended, or a sample
# failed; 2 usage. Generating the route makes one Google Directions request with the build's key (network; the key is
# not read here). bash 3.2 compatible.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SIM_NAME=TrailMetrics_UITest
BUNDLE=dev.roozbahani.TrailMetrics
SAMPLE_EVERY_S=60
SPEED_MPS=2.8 # about 10 km/h, a slow run
# The session starts 3 km north of the loop, so the loop never comes back to the planned route's start (a closed route
# ends where it starts), and the session never ends by itself.
START_OFFSET_DEG=0.027
MARKER=TM_TRACKING_SESSION_STARTED

usage() { echo "usage: $0 <output dir> [--minutes <n>]" >&2; exit 2; }

# Prints "<footprint bytes> <cpu seconds>" of process $1, or nothing when it is gone.
sample_process() {
    local bytes cpu
    bytes=$(footprint -f bytes "$1" 2>/dev/null | awk '/Footprint:/ {for (i = 1; i <= NF; i++) if ($i == "Footprint:") {print $(i + 1); exit}}')
    # `ps -o time=` prints [hours:]minutes:seconds.hundredths.
    cpu=$(ps -o time= -p "$1" 2>/dev/null | awk -F: '{s = 0; for (i = 1; i <= NF; i++) s = s * 60 + $i; print s}')
    [ -n "$bytes" ] && [ -n "$cpu" ] && echo "$bytes $cpu"
}

# The app's process on the host: the simulator runs it as a Mac process from the app bundle's path, followed by its
# launch arguments (the widget extension's path goes on into PlugIns/). Prints nothing when it is not running.
app_pid() { pgrep -f "/TrailMetrics\.app/TrailMetrics( |\$)" | head -1 || true; }

if [ "${1:-}" = "--locked" ]; then
    # Internal: the part that runs under the heavy-run lock.
    OUT="$2"; MINUTES="$3"; SIM_ID="$4"
    python3 - "$ROOT/scripts/routes/sample-loop.csv" "$SPEED_MPS" > "$OUT/feed-points.txt" <<'PY'
import math, sys
pts = []
for line in open(sys.argv[1]):
    line = line.strip()
    if not line or line.startswith('#') or line.lower().startswith('lat'):
        continue
    lat, lon = (float(x) for x in line.split(',')[:2])
    pts.append((lat, lon))
speed = float(sys.argv[2])
out = []
for (a, b) in zip(pts, pts[1:] + pts[:1]):
    dy = (b[0] - a[0]) * 111320.0
    dx = (b[1] - a[1]) * 111320.0 * math.cos(math.radians(a[0]))
    steps = max(1, int(round(math.hypot(dx, dy) / speed)))
    for k in range(steps):
        t = k / steps
        out.append("%.7f,%.7f" % (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t))
print("\n".join(out))
PY
    xcrun simctl uninstall "$SIM_ID" "$BUNDLE" >/dev/null 2>&1 || true
    (cd "$ROOT/iosApp" && TEST_RUNNER_TM_TRACKING_MINUTES="$MINUTES" xcodebuild test -project TrailMetrics.xcodeproj \
        -scheme TrailMetricsUITests -configuration Release \
        -destination "platform=iOS Simulator,id=$SIM_ID" -skipMacroValidation \
        -only-testing:TrailMetricsUITests/LaunchPerformanceTests/test_trackingSession_staysRecordingForTheDuration \
        CODE_SIGNING_ALLOWED=NO ARCHS=arm64 EXCLUDED_ARCHS=x86_64 ONLY_ACTIVE_ARCH=NO \
        -enableCodeCoverage NO 2>&1 | "$ROOT/scripts/filter-xcode-log.sh" > "$OUT/xcodebuild.log") &
    test_pid=$!
    # A failed step ends the test run too, so no xcodebuild is left holding the simulator.
    trap 'pkill -P "$test_pid" 2>/dev/null || true; kill "$test_pid" 2>/dev/null || true' EXIT
    # The build and the session's start take minutes; give them 30.
    deadline=$(( $(date +%s) + 1800 ))
    until grep -q "$MARKER" "$OUT/xcodebuild.log" 2>/dev/null; do
        if ! kill -0 "$test_pid" 2>/dev/null || [ "$(date +%s)" -ge "$deadline" ]; then
            echo "the test did not start the session (xcodebuild.log)" >&2; exit 1
        fi
        sleep 2
    done
    PID=$(app_pid)
    [ -n "$PID" ] || { echo "the app is not running" >&2; exit 1; }
    lines=$(wc -l < "$OUT/feed-points.txt" | tr -d ' ')
    end=$(( $(date +%s) + MINUTES * 60 ))
    next_sample=$(date +%s)
    i=0
    echo "elapsed_s,footprint_bytes,cpu_s,pid" > "$OUT/samples.csv"
    start=$(date +%s)
    while [ "$(date +%s)" -lt "$end" ]; do
        xcrun simctl location "$SIM_ID" set "$(sed -n "$(( i % lines + 1 ))p" "$OUT/feed-points.txt")" >/dev/null
        i=$((i + 1))
        now=$(date +%s)
        if [ "$now" -ge "$next_sample" ]; then
            pid_now=$(app_pid)
            if [ "$pid_now" != "$PID" ]; then echo "the app's process changed or ended: '$pid_now' (was $PID)" >&2; exit 1; fi
            sample=$(sample_process "$PID") || { echo "a sample failed at $((now - start)) s" >&2; exit 1; }
            set -- $sample
            echo "$((now - start)),$1,$2,$PID" >> "$OUT/samples.csv"
            next_sample=$((next_sample + SAMPLE_EVERY_S))
        fi
        # One location per second of wall time: wait for the second of the next one, whatever the call took.
        while [ "$(date +%s)" -lt $((start + i)) ]; do sleep 0.2; done
    done
    echo "$i" > "$OUT/fixes.txt"
    # The test ends itself a minute after the duration and checks that the session is still recording.
    wait "$test_pid" || true
    trap - EXIT
    grep -q '\*\* TEST SUCCEEDED \*\*' "$OUT/xcodebuild.log" || { echo "the test failed (xcodebuild.log)" >&2; exit 1; }
    exit 0
fi

[ $# -ge 1 ] || usage
OUT="$1"; shift
MINUTES=120
while [ $# -gt 0 ]; do
    case "$1" in
        --minutes) MINUTES="${2:?}"; shift 2 ;;
        *) usage ;;
    esac
done
mkdir -p "$OUT"

SIM_ID=$(xcrun simctl list devices | awk -v name="$SIM_NAME" '$1 == name {gsub(/[()]/, "", $2); print $2; exit}')
[ -n "$SIM_ID" ] || { echo "no simulator named $SIM_NAME" >&2; exit 2; }
xcrun simctl boot "$SIM_ID" >/dev/null 2>&1 || true
xcrun simctl bootstatus "$SIM_ID" -b >/dev/null
# Settled as docs/performance/ios-cold-start.md says: no simulator process above 20% CPU and the host's 1-minute load
# under 3 for 60 s (at most 15 minutes).
ok=0; n=0
while [ $ok -lt 6 ] && [ $n -lt 90 ]; do
    sleep 10; n=$((n + 1))
    busy=$(ps -Ao pcpu,command | grep -E "simruntime|CoreSimulator/Devices" | grep -v grep | awk '$1 > 20' | wc -l | tr -d ' ')
    load=$(sysctl -n vm.loadavg | awk '{print $2}')
    if [ "$busy" = 0 ] && awk "BEGIN {exit !($load < 3)}"; then ok=$((ok + 1)); else ok=0; fi
done
{ echo "simulator $SIM_NAME $SIM_ID"
  xcrun simctl list devices | grep "$SIM_ID" | head -1
  xcrun simctl list runtimes | grep -i 'iOS' | tail -1
  xcodebuild -version | tr '\n' ' '; echo
  echo "settled after $((n * 10)) s"
  echo "commit $(git -C "$ROOT" rev-parse HEAD)"; } > "$OUT/setup.txt"

first=$(grep -vE '^\s*(#|$)' "$ROOT/scripts/routes/sample-loop.csv" | grep -viE '^lat' | head -1)
lat=$(echo "$first" | cut -d, -f1); lon=$(echo "$first" | cut -d, -f2)
start_lat=$(python3 -c "print($lat + $START_OFFSET_DEG)")
xcrun simctl location "$SIM_ID" set "$start_lat,$lon"

started=$(date -u +%Y-%m-%dT%H:%M:%SZ)
(cd "$ROOT" && scripts/heavy-run.sh "$0" --locked "$OUT" "$MINUTES" "$SIM_ID")
xcrun simctl location "$SIM_ID" clear >/dev/null 2>&1 || true

python3 - "$OUT/samples.csv" "$started" "$(cat "$OUT/fixes.txt")" > "$OUT/summary.txt" <<'PY'
import csv, sys
rows = list(csv.DictReader(open(sys.argv[1])))
mb = [int(r["footprint_bytes"]) / 1048576.0 for r in rows]
first, last = rows[0], rows[-1]
wall = int(last["elapsed_s"]) - int(first["elapsed_s"])
cpu = float(last["cpu_s"]) - float(first["cpu_s"])
print("started %s, samples %d, fixes %s" % (sys.argv[2], len(rows), sys.argv[3]))
print("tracking_2h_memory_mb peak %.1f MB, end %.1f MB, first sample %.1f MB (physical footprint)" % (max(mb), mb[-1], mb[0]))
print("tracking_2h_cpu_pct %.2f%% of one core (%.1f s CPU over %d s)" % (100.0 * cpu / wall if wall else 0, cpu, wall))
PY
cat "$OUT/summary.txt"
