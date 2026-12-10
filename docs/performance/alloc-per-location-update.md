# Allocation per location update: `alloc_per_location_update_bytes` (shared code, JVM)

**JVM numbers.** They describe the shared Kotlin code on a desktop JVM (HotSpot), not ART on a phone and not
Kotlin/Native on iOS. They show a change of the shared path between two builds on this setup; the ART and
Kotlin/Native counts are measured after the release
([plan](../epics/performance-baseline-remaining-metrics.md), order 4).

## Result (2026-12-10, baseline)

| Run (a new JVM each) | Bytes per update, by series | Median |
|---|---|---|
| 1 | 811, 809, 809, 811, 809 | 809 |
| 2 | 810, 809, 809, 811, 809 | 809 |
| 3 | 811, 809, 809, 811, 809 | 809 |

The baseline of `alloc_per_location_update_bytes` for the shared path on this setup is **809 bytes per update**, the
median of the five series of run 1.

- Of these, **176 bytes** per update are the harness: the same feed collected by an empty collector on the same
  dispatcher gives 176 bytes in every series of every run (the `yield()` after each fix and its dispatch on the
  executor). The manager's own path is therefore about 633 bytes per update. A comparison uses the 809 of the same
  harness, not the difference.
- Noise: the series spread by 2 bytes (0.25%), the runs by none, so on this setup the 10% budget
  (`README.md`) is far above the noise. A test with a threshold could use it later; this one has none.

## What is measured

The path from one `LocationUpdate.Success` to the emitted `TrackingState` in `TrackingSessionManager`
(`domain`, `observeLocation()`): the speed calculation, the state reducer (`UpdateTrackingStateUseCase`, which adds
the point to the `RecordedPath` without copying the path), the route-completion check (a session without a planned
route), the `StateFlow` update, and the state collector's `persist` call, which builds the `StoredTrackingSession` and
takes the store's lock.

Not measured:

- The store's write: the test's store keeps nothing. The real store (`data`) serializes the session on every save, a
  cost of its own that grows with the path; it is outside the shared path this metric names.
- The platform's location callback and its flow (`data`): the test's feed emits pre-built updates.
- A session with a planned route (the route-completion tracker then also measures the distance to the plan).

## Setup

- Host: Mac with Apple M4, 16 GB, macOS 27.2.1.
- JVM: OpenJDK 64-Bit Server VM 21.0.7+6-LTS, aarch64 (the JVM that Gradle's `testAndroidHostTest` runs on), default
  heap and GC settings, JIT on.
- Code: `main` at `9836c520` plus the test; Kotlin 2.4.10, kotlinx.coroutines 1.11.0.
- Harness: `domain/src/androidHostTest/.../tracking/AllocationPerLocationUpdateTest.kt`. Each series builds a new
  `TrackingSessionManager` on a scope of one thread of its own (a single-thread executor), starts a session, and feeds
  1,100 fixes (one second and about 11 m apart): 100 of warm-up, then 1,000 counted. The feed reads that thread's
  allocated bytes (`com.sun.management.ThreadMXBean.getCurrentThreadAllocatedBytes`, in the JDK) right before the
  first counted fix and after the last one, and yields after each fix, so the state collector saves each state before
  the next fix. Five series per run; the test checks that every fix reached the state.

## How to measure again

```bash
scripts/heavy-run.sh ./gradlew :domain:testAndroidHostTest --tests '*AllocationPerLocationUpdateTest*' --rerun
cat domain/build/performance/alloc-per-location-update.txt
```

The test also runs with every `allTests` (the gate), in under a second; the file it writes is the result of the last
run.
