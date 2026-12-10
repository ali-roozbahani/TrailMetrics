# Android two-hour tracking: `tracking_2h_memory_mb` and `tracking_2h_cpu_pct`

**Emulator numbers, one run.** They describe this code on an emulator on a Mac, with the map drawn by the emulator's
software GPU (SwiftShader): not what a phone does. The owner decided on one unattended run per platform (plan
`docs/epics/performance-baseline-remaining-metrics.md`), so the spread between two runs is known only from the
interrupted first attempt below.

## Result (2026-12-10, baseline)

| Metric | Value |
|---|---|
| `tracking_2h_memory_mb` | **peak 81.8 MB, end 73.4 MB** (total PSS; the peak is the first sample, taken when the feed starts) |
| `tracking_2h_cpu_pct` | **73.9% of one core** (5274.8 s of CPU over 7140 s, from the first sample to the last) |

- 120 samples, one a minute; 7200 fixes, one a second; the session was still tracking at the end (the Pause button
  shown) and the app's process was the same from the first sample to the last.
- Memory fell from 81.8 MB at the first sample to between 69 and 74 MB, and did not grow over the two hours: no sign
  of a leak at this rate of updates.
- CPU per minute: 76 to 83% in the first ten minutes, then 68 to 78% for the rest, with no trend. Almost all of it
  is drawing the map; the next section has the split by thread.
- An earlier attempt (commit d3c36391) stopped after 28 minutes, when the app's process was replaced. Its 28 samples:
  PSS peak 78.3 MB, 64.4 MB at the end; CPU 78.0% of one core. The device log was not kept then; the cause assumed
  is a self-update of Play services, which ended the app's process in a gate run the same morning (`CI_FLAKES.md`,
  `android-ui-process-death-phase2-crashed`). The harness now keeps the device log and disables the Play Store app for
  the run; the run above had no such restart.

## CPU by thread (2026-12-10)

A 10-minute run of the same harness (`--minutes 10`, commit fdab78be; 73.9% of one core again) with the app's
threads read twice, 301 s apart, from `/proc/<pid>/task/*/stat` (utime + stime) and `comm`:

| Thread | Share of one core |
|---|---|
| `GLThread_127` (the Maps SDK's map renderer) | 54.3% |
| `RenderThread` (Android's UI renderer, `hwui`) | 16.5% |
| main thread (`ni.trailmetrics`) | 0.6% |
| all others (coroutine dispatchers, binder, JIT, GC) | 0.4% |
| **total** | **71.8%** |

So 70.8 of the 71.8 points draw the screen, the map above all, on the emulator's software GPU (SwiftShader); the app's
own work per fix (the main thread, the coroutine dispatchers that run the location path) is under 1% of a core. The
emulator number says little about a phone, whose GPU draws the map; it shows a regression in the app's own threads
only when they grow well past that 1%.

## What is measured

The app's process while a tracking session runs on the Tracking screen, from the host every 60 s:
`dumpsys meminfo <package>`, its TOTAL PSS line, and `utime + stime` of `/proc/<pid>/stat` (CPU in clock ticks,
100 a second). The CPU figure is the difference between the last and the first sample over the time between them. The
screen stays on (`svc power stayon true`), so the map draws as the position moves: the case of a user who keeps the
app open, not of a session in the background.

The location feed is the emulator's console (`adb emu geo fix`), one fix a second along `scripts/routes/sample-loop.csv`
at 2.8 m/s, a slow run; it starts 3 km north of the loop, so the session never reaches the planned route's end and
never ends by itself.

## Setup

- Emulator: the gate's AVD `TrailMetrics_UITest`, API 37 (Android 17, build CP31.260623.005), 4 cores, 4 GB RAM,
  emulator 36.6.11.0, GPU through ANGLE on SwiftShader, started headless with `-wipe-data` on port 5560, then 180 s of
  settle after `sys.boot_completed`.
- Host: Mac with Apple M4, 16 GB, macOS 27.2.1, nothing else heavy running (the run holds `scripts/heavy-run.sh`'s lock).
- Build: the app's `benchmark` build type (release, minified with R8, debug-signed, profileable), commit a145bead,
  with whatever Maps key and `google-services.json` this Mac's local configuration gives (not read).
- Session: Route with three waypoints, Generate Route (one Directions request over the network), Start Tracking,
  weight 70 kg, Start.

## How to measure again

```bash
scripts/perf/android-tracking-2h.sh <output dir>            # 120 minutes; --minutes <n> for a shorter try
```

It boots the AVD, installs the build, starts the session through the UI, feeds and samples under
`scripts/heavy-run.sh`, and writes `setup.txt`, `samples.csv` (`elapsed_s,pss_kb,cpu_ticks,pid`), `summary.txt` and
`logcat.txt` into the output directory. It exits 1 when the session did not start or the app's process changed.
