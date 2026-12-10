# iOS two-hour tracking: `tracking_2h_memory_mb` and `tracking_2h_cpu_pct`

**Simulator numbers, one run.** The simulator runs the app as a Mac process on an M4 core and the Mac's memory manager,
with the map drawn by the Mac's GPU: not what an iPhone uses. The owner decided on one unattended run per platform (plan
`docs/epics/performance-baseline-remaining-metrics.md`), so the spread between two runs is not known.

## Result (2026-12-10, baseline)

| Metric | Value |
|---|---|
| `tracking_2h_memory_mb` | **peak 216.9 MB, end 216.8 MB** (physical footprint, MiB; 185.8 MB at the first sample, when the feed starts) |
| `tracking_2h_cpu_pct` | **13.7% of one core** (975.6 s of CPU over 7140 s, from the first sample to the last) |

- 120 samples, one a minute; 7200 locations, one a second; the session was still recording at the end (the test's last
  check: Pause shown) and the app's process was the same from the first sample to the last.
- Memory rose from 185.8 MB to 213 MB in the first minute of the feed, then by about 4 MB over the two hours (213 to
  217 MB, about 2 MB an hour, with no step). One run cannot tell a slow leak from caches filling (the map's tiles
  along the loop, the session's growing path); a second run, or a longer one, would.
- CPU per minute: 12 to 15% throughout, with no trend.
- Against Android (`android-tracking-2h.md`): the two setups differ (an emulator with a software GPU against a Mac
  process), so the numbers are not compared.

## What is measured

The app's process while a tracking session runs on the Tracking screen, sampled on the Mac every 60 s: `footprint -f
bytes <pid>` (the physical footprint, what iOS's memory limit counts) and `ps -o time= -p <pid>` (CPU time). The CPU
figure is the difference between the last and the first sample over the time between them. The app stays in the
foreground, so the map draws as the position moves: the case of a user who keeps the app open, not of a session in the
background.

The location feed is `xcrun simctl location set`, one location a second along `scripts/routes/sample-loop.csv` at
2.8 m/s, a slow run; the session starts 3 km north of the loop, so it never reaches the planned route's end and never
ends by itself.

## Setup

- Simulator: the gate's `TrailMetrics_UITest`, iPhone 17, iOS 26.5 (23F77), booted without erase and settled as
  `ios-cold-start.md` says (60 s here), the app uninstalled before the run.
- Host: Mac with Apple M4, 16 GB, macOS 27.2.1, Xcode 27.2 (27B52), nothing else heavy running (the run holds
  `scripts/heavy-run.sh`'s lock).
- Build: Release (the release Kotlin framework), commit f0fe7368, with whatever Maps key this Mac's iOS secrets config
  gives (not read).
- Session: `LaunchPerformanceTests.test_trackingSession_staysRecordingForTheDuration` (the UI-test class the gate
  skips): three long presses on the Route map, Generate (one Directions request over the network), Start Tracking,
  weight 70 kg, Start; it then waits for the duration plus one minute, reading only the app's state.

## How to measure again

```bash
scripts/perf/ios-tracking-2h.sh <output dir>            # 120 minutes; --minutes <n> for a shorter try
```

It boots and settles the simulator, runs the test under `scripts/heavy-run.sh`, feeds and samples once the test prints
`TM_TRACKING_SESSION_STARTED`, and writes `setup.txt`, `samples.csv` (`elapsed_s,footprint_bytes,cpu_s,pid`),
`summary.txt` and `xcodebuild.log` into the output directory. It exits 1 when the test fails or never starts the
session, or the app's process changes.
