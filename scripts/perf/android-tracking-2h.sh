#!/usr/bin/env bash
# The two-hour tracking measurement on the Android emulator: `tracking_2h_memory_mb` and `tracking_2h_cpu_pct`
# (docs/performance/android-tracking-2h.md). Unattended: it boots the gate's AVD (TrailMetrics_UITest, port 5560,
# -wipe-data), installs the app's `benchmark` build, starts a session through the UI (Route: the type Running, three
# waypoints by tap, Generate route, Start, the weight when asked and Start again; the Tracking screen then records by
# itself), feeds one fix per second with the emulator console (`adb emu geo fix`) along
# scripts/routes/sample-loop.csv, samples the app every 60 s from the host (`dumpsys meminfo` total PSS, utime + stime
# of /proc/<pid>/stat), stops after the duration, and writes the samples and a summary. The feed and the sampling run
# under scripts/heavy-run.sh, so no gate or other heavy run shares the Mac meanwhile.
#
#   scripts/perf/android-tracking-2h.sh <output dir> [--minutes <n>]   (default 120)
#
# Exit: 0 measured; 1 the session did not start, the app's process changed or ended, or a sample failed; 2 usage, the
# emulator was already attached, or it did not boot. Generating the route makes one Google Directions request with the
# build's key (network; the key is not read here). bash 3.2 compatible.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SDK="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
ADB="$SDK/platform-tools/adb"
EMULATOR="$SDK/emulator/emulator"
SERIAL=emulator-5560
PKG=dev.roozbahani.trailmetrics
SETTLE_S=180
SAMPLE_EVERY_S=60
SPEED_MPS=2.8 # about 10 km/h, a slow run
# The session starts 3 km north of the loop, so the loop never comes back to the planned route's start (a closed route
# ends where it starts), and the manager never ends the session by itself.
START_OFFSET_DEG=0.027

usage() { echo "usage: $0 <output dir> [--minutes <n>]" >&2; exit 2; }

if [ "${1:-}" = "--feed-and-sample" ]; then
    # Internal: the part that runs under the heavy-run lock.
    OUT="$2"; MINUTES="$3"; PID="$4"
    export ANDROID_SERIAL=$SERIAL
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
        out.append("%.7f %.7f" % (a[1] + (b[1] - a[1]) * t, a[0] + (b[0] - a[0]) * t))
print("\n".join(out))
PY
    mapfile_lines=$(wc -l < "$OUT/feed-points.txt" | tr -d ' ')
    end=$(( $(date +%s) + MINUTES * 60 ))
    next_sample=$(date +%s)
    i=0
    echo "elapsed_s,pss_kb,cpu_ticks,pid" > "$OUT/samples.csv"
    start=$(date +%s)
    while [ "$(date +%s)" -lt "$end" ]; do
        line=$(sed -n "$(( i % mapfile_lines + 1 ))p" "$OUT/feed-points.txt")
        # `geo fix` takes longitude first.
        "$ADB" emu geo fix $line >/dev/null
        i=$((i + 1))
        now=$(date +%s)
        if [ "$now" -ge "$next_sample" ]; then
            pid_now=$("$ADB" shell pidof "$PKG" | tr -d '\r')
            if [ "$pid_now" != "$PID" ]; then echo "the app's process changed or ended: '$pid_now' (was $PID)" >&2; exit 1; fi
            pss=$("$ADB" shell dumpsys meminfo "$PKG" | awk '/TOTAL PSS:/ {print $3; exit} /^ *TOTAL / {print $2; exit}')
            ticks=$("$ADB" shell cat "/proc/$PID/stat" | awk '{print $14 + $15}')
            [ -n "$pss" ] && [ -n "$ticks" ] || { echo "a sample failed at $((now - start)) s" >&2; exit 1; }
            echo "$((now - start)),$pss,$ticks,$PID" >> "$OUT/samples.csv"
            next_sample=$((next_sample + SAMPLE_EVERY_S))
        fi
        # One fix per second of wall time: wait for the second of the next fix, whatever the console call took.
        while [ "$(date +%s)" -lt $((start + i)) ]; do sleep 0.2; done
    done
    echo "$i" > "$OUT/fixes.txt"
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
export ANDROID_SERIAL=$SERIAL

if "$ADB" devices | awk 'NR>1 {print $1}' | grep -qx "$SERIAL"; then echo "$SERIAL is already attached" >&2; exit 2; fi
"$EMULATOR" -avd TrailMetrics_UITest -port 5560 -no-window -no-audio -no-snapshot -wipe-data -no-boot-anim \
    > "$OUT/emulator.log" 2>&1 &
emulator_pid=$!
# The device log is kept for every run, so a process that ended or changed can be explained.
trap '"$ADB" -s $SERIAL logcat -d > "$OUT/logcat.txt" 2>/dev/null || true; "$ADB" -s $SERIAL emu kill >/dev/null 2>&1 || true; wait $emulator_pid 2>/dev/null || true' EXIT
deadline=$(( $(date +%s) + 300 ))
until [ "$("$ADB" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; do
    [ "$(date +%s)" -lt "$deadline" ] || { echo "the emulator did not boot" >&2; exit 2; }
    sleep 2
done
sleep "$SETTLE_S"
{ echo "api $("$ADB" shell getprop ro.build.version.sdk | tr -d '\r')"
  echo "fingerprint $("$ADB" shell getprop ro.build.fingerprint | tr -d '\r')"
  "$EMULATOR" -version 2>/dev/null | head -1
  echo "commit $(git -C "$ROOT" rev-parse HEAD)"
  echo "clk_tck $("$ADB" shell getconf CLK_TCK | tr -d '\r')"; } > "$OUT/setup.txt"

(cd "$ROOT" && scripts/heavy-run.sh ./gradlew :androidApp:app:installBenchmark -q) > "$OUT/install.log" 2>&1
for permission in ACCESS_FINE_LOCATION ACCESS_COARSE_LOCATION POST_NOTIFICATIONS; do
    "$ADB" shell pm grant "$PKG" "android.permission.$permission"
done
"$ADB" shell svc power stayon true
# The Play Store updates Play services by itself on this image, and the app's Maps loader then kills its own process
# (CI_FLAKES.md, android-ui-process-death-phase2-crashed; the first two-hour run ended that way after 28 minutes): it is
# disabled for the run. The image is wiped at the next boot.
"$ADB" shell pm disable-user --user 0 com.android.vending > /dev/null
first=$(grep -vE '^\s*(#|$)' "$ROOT/scripts/routes/sample-loop.csv" | grep -viE '^lat' | head -1)
lat=$(echo "$first" | cut -d, -f1); lon=$(echo "$first" | cut -d, -f2)
start_lat=$(python3 -c "print($lat + $START_OFFSET_DEG)")
"$ADB" emu geo fix "$lon" "$start_lat" >/dev/null
"$ADB" shell am start -W -n "$PKG/.MainActivity" > /dev/null
# The Route screen takes its start point from a current fix: give it fixes for 15 s.
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do "$ADB" emu geo fix "$lon" "$start_lat" >/dev/null; sleep 1; done

# Keeps the screen of a failed step for the reader of the output directory.
fail() {
    "$ADB" shell uiautomator dump /sdcard/tm-dump.xml >/dev/null 2>&1 || true
    "$ADB" shell cat /sdcard/tm-dump.xml > "$OUT/failed-screen.xml" 2>/dev/null || true
    "$ADB" shell screencap -p /sdcard/tm-fail.png >/dev/null 2>&1 && "$ADB" pull /sdcard/tm-fail.png "$OUT/failed-screen.png" >/dev/null 2>&1 || true
    echo "$1" >&2
    exit 1
}

# Prints the centre of the first node whose text is $1, waiting up to $2 s for it; returns 1 when it never appears.
find_text() {
    local waited=0 bounds
    while [ "$waited" -lt "$2" ]; do
        "$ADB" shell uiautomator dump /sdcard/tm-dump.xml >/dev/null 2>&1 || true
        bounds=$("$ADB" shell cat /sdcard/tm-dump.xml 2>/dev/null | python3 -c '
import re, sys
xml = sys.stdin.read()
for node in re.findall(r"<node [^>]*>", xml):
    if re.search(r" text=\"%s\"" % re.escape(sys.argv[1]), node) and "enabled=\"true\"" in node:
        x1, y1, x2, y2 = map(int, re.search(r"bounds=\"\[(\d+),(\d+)\]\[(\d+),(\d+)\]\"", node).groups())
        print((x1 + x2) // 2, (y1 + y2) // 2)
        break' "$1")
        if [ -n "$bounds" ]; then echo "$bounds"; return 0; fi
        sleep 2; waited=$((waited + 2))
    done
    return 1
}

# Taps the node whose text is $1, waiting up to $2 s for it.
tap_text() {
    local bounds
    bounds=$(find_text "$1" "$2") || return 1
    "$ADB" shell input tap $bounds
}

# Generate route and the routed Start need an activity type, and the route three waypoints: taps on the map (as a user
# adds them), about 1 km around the start and above the bottom panel (a tap on the panel adds no point).
tap_text "Running" 60 || fail "the activity type Running not shown"
size=$("$ADB" shell wm size | awk -F': ' '/Physical size/ {print $2}' | tr -d '\r')
width=${size%x*}; height=${size#*x}
for point in "30 35" "75 40" "60 55"; do
    set -- $point
    x=$((width * $1 / 100)); y=$((height * $2 / 100))
    "$ADB" shell input tap "$x" "$y"
    sleep 2
done
tap_text "Generate route" 60 || fail "Generate route not enabled (no start point or waypoints?)"
tap_text "Start" 60 || fail "the routed Start not shown (no route generated?)"
# A new install has no weight: the profile sheet asks for it, and its Save does not go on to Tracking, so the routed
# Start is tapped again. The Tracking screen has no Start to tap: it records once it is open.
if tap_text "Weight (kg)" 10; then
    "$ADB" shell input text 70
    tap_text "Save" 10 || fail "Save not shown"
    tap_text "Start" 30 || fail "the routed Start not shown after the weight was saved"
fi
# Pause is disabled until the session's first fix, and find_text takes only an enabled button.
for _ in 1 2 3 4 5 6 7 8 9 10; do "$ADB" emu geo fix "$lon" "$start_lat" >/dev/null; sleep 1; done
find_text "Pause" 30 >/dev/null || fail "the session did not start (no Pause)"
app_pid=$("$ADB" shell pidof "$PKG" | tr -d '\r')
[ -n "$app_pid" ] || { echo "the app is not running" >&2; exit 1; }

started=$(date -u +%Y-%m-%dT%H:%M:%SZ)
(cd "$ROOT" && scripts/heavy-run.sh "$0" --feed-and-sample "$OUT" "$MINUTES" "$app_pid")
"$ADB" shell uiautomator dump /sdcard/tm-dump.xml >/dev/null 2>&1 || true
"$ADB" shell cat /sdcard/tm-dump.xml > "$OUT/end-screen.xml" 2>/dev/null || true
grep -q 'text="Pause"' "$OUT/end-screen.xml" || { echo "the session is no longer recording at the end" >&2; exit 1; }

clk_tck=$(awk '/^clk_tck / {print $2}' "$OUT/setup.txt")
python3 - "$OUT/samples.csv" "$started" "$(cat "$OUT/fixes.txt")" "$clk_tck" > "$OUT/summary.txt" <<'PY'
import csv, sys
rows = list(csv.DictReader(open(sys.argv[1])))
pss = [int(r["pss_kb"]) for r in rows]
first, last = rows[0], rows[-1]
wall = int(last["elapsed_s"]) - int(first["elapsed_s"])
cpu = (int(last["cpu_ticks"]) - int(first["cpu_ticks"])) / float(sys.argv[4])  # ticks per second of the device
print("started %s, samples %d, fixes %s" % (sys.argv[2], len(rows), sys.argv[3]))
print("tracking_2h_memory_mb peak %.1f MB, end %.1f MB, first sample %.1f MB (total PSS)" % (max(pss) / 1024, pss[-1] / 1024, pss[0] / 1024))
print("tracking_2h_cpu_pct %.2f%% of one core (%.1f s CPU over %d s)" % (100.0 * cpu / wall if wall else 0, cpu, wall))
PY
cat "$OUT/summary.txt"
