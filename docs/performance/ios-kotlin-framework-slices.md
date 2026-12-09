# A simulator-only Kotlin framework for simulator builds: design note

Status: **decided: not now** (owner decision of 2026-12-09, for the reasons at the end: a small saving, four protected
scripts, and the device slice's first failure moving to the owner's device run). Nothing is implemented, and its board
record is closed. Revisit it if a dispatch run shows the CI saving to be larger than 60 s, or once the release is past
and the device path is exercised by the owner's builds anyway.

## The question

Every Kotlin change rebuilds `TrailMetricsShared.xcframework` with both of its debug slices, the device slice
(`ios-arm64`) and the simulator slice (`ios-arm64-simulator`), although the gate, CI and a local run in the simulator use
the simulator slice only. The record estimated about 21 s per slice on the Apple M4 (2026-11-17). How much would a
simulator-only framework for simulator destinations save, what would it change, and what could go wrong?

## What it costs today (measured 2026-12-09)

Machine: the gate's Mac (Apple M4, 16 GB), Kotlin 2.4.10, a worktree of `main` at `b2265974`, warm Gradle daemon, each
run through `scripts/heavy-run.sh`. A "Kotlin change" is a new one-line `internal val` in
`domain/src/commonMain/.../util/Clock.kt`, a different one before each timed run, so every run recompiles `domain` and
relinks. Commands, the real ones of `scripts/build-kmp-framework.sh`:

- both slices: `./gradlew :shared:assembleTrailMetricsSharedDebugXCFramework` (what the gate, Xcode's pre-action and CI run)
- simulator only: `./gradlew :shared:linkDebugFrameworkIosSimulatorArm64` (the simulator half of the same task; turning it
  into an XCFramework, `xcodebuild -create-xcframework`, would add about a second)

| Build | Both slices | Simulator slice only | Saved |
|---|---|---|---|
| Production, one Kotlin change (3 runs each) | 14.3, 10.1, 9.4 s (median 10.1) | 8.2, 6.5, 6.6 s (median 6.6) | **3.5 s** |
| Test-only variant, one Kotlin change: `:shared` and `:shared-uitest` (5 runs each, order alternated) | 17.7, 35.9, 22.7, 23.4, 20.3 s (median 22.7) | 20.2, 22.8, 16.5, 19.3, 18.3 s (median 19.3) | **3.4 s** |
| Production, cold (`:domain`, `:data`, `:core`, `:shared` cleaned; 2 runs each) | 27.6, 23.8 s | 20.0, 19.9 s | **4 to 8 s** |

- The record's 21 s per slice no longer holds: a whole incremental rebuild of both slices takes about 10 s today, and the
  device slice's own part of it (its compile and link) is about a third.
- **The gate:** a Kotlin change runs the test-only variant (before the package tests) and the production framework (before
  the iOS build), so a simulator-only build would save about 7 s of a full gate that takes 15 to 25 minutes (the iOS UI
  tests alone take about 760 s): under 1 %.
- **The local build in Xcode:** about 3.5 s per Kotlin change, in a build that also compiles the Swift packages and the
  app.
- **CI** (not measured on the runner): `ios-build` builds the production framework from cold in a median of 89 s (33 to
  195 s; `docs/performance/ios-ci-job-duration.md`; 96 s in the dispatch run 48369734424) and the test-only variant in a
  median of 40 s. If the cold ratio above holds on the runner (the simulator slice is about 75 to 85 % of both), the saving
  is about 15 to 25 s of a job whose median is 968 s (16 min). A dispatch run of a branch with the change would measure
  it; that is the first step if the owner wants the change.

## What it would change

1. `scripts/build-kmp-framework.sh` (protected): a slice set next to the variant (`simulator` or `all`), chosen from the
   caller (`--slices simulator` for the gate and CI; in Xcode from `SDK_NAME`, `iphonesimulator*` or `iphoneos*`, which the
   pre-action sees only when the scheme provides the build settings of the app target). The simulator set runs
   `link<Debug>FrameworkIosSimulatorArm64` (both modules for the test-only variant) and wraps the framework with
   `xcodebuild -create-xcframework`, or a second XCFramework task in `shared/build.gradle.kts` (protected too).
2. **The stamp**, `shared/build/.xcode_kmp_stamp`: `<variant> <slices> <hash>` in place of `<variant> <hash>`, so a device
   build after a simulator-only build always rebuilds, and its self-test gains the cases (simulator then device, device
   then simulator, a hash change in each).
3. `iosApp/Packages/SharedKit/Package.swift` can keep its one `binaryTarget` path: an XCFramework with only the simulator
   slice at the same path works for simulator destinations. Its fail mode is the risk below.
4. `scripts/check-variant-api.sh` and `scripts/check-production-framework.sh` (protected) both fail unless they find exactly
   the two slices `ios-arm64` and `ios-arm64-simulator`: each would accept a simulator-only framework, with new self-test
   cases. `scripts/check-swift-api.sh` reads the generated header and SKIE's Swift of one link, which exist in either set.
5. **The release path stays as it is:** `--variant release` (Release and Archive, `docs/release/ios-release-build.md`)
   keeps both slices; it could even be device-only, but nothing is gained there (an archive is rare) and a simulator run
   of the Release configuration (the Release smoke test of `scripts/main-ui-run.sh`) needs the simulator slice.

An estimated 60 to 90 changed lines (not written) in four protected scripts and their self-tests, plus `tm-ios` (`build-and-schemes.md`) and
`tm-kmp-shared` (`kmp-build.md`), which describe the stamp and the two slices.

## What could go wrong

- **A device build that links a simulator-only framework.** If the slice choice in Xcode misreads the destination (a
  per-user scheme without the pre-action's build settings, a destination switch without a build in between), the link
  fails with "no matching slice" or, worse, the stamp says up to date for the wrong set. The stamp's slice field prevents
  the second; the first is a confusing failure on the owner's device run, the one build the agent never sees.
- **The two checks loosened.** `check-variant-api.sh` and `check-production-framework.sh` exist to catch a missing or
  wrong slice; teaching them to accept one slice weakens what they prove unless each still requires both slices where
  both are built (Release, the owner's device build).
- **CI stops proving the device slice compiles.** Today every iOS run of CI compiles the iOS device target of the Kotlin
  code. With the simulator slice only, a Kotlin error specific to `iosArm64` (an `expect`/`actual` or a cinterop path that
  differs by target) would first show in the owner's device build or an archive. The Gradle task
  `:shared:compileKotlinIosArm64` (a compile without the link) would keep that check for a few seconds.

## Recommendation

**Do not do it now.** It saves about 3.5 s per Kotlin change locally and about 7 s in a full gate (under 1 % of it), and an
estimated 15 to 25 s of a CI iOS job that is not measured on the runner, while it changes four protected scripts and the
stamp's meaning, weakens two framework checks or makes them more complex, and moves the first failure of a device-only
problem to the owner's device build, right before a release. The record's premise (21 s per slice, 42 s for both) is
about 1.7 times today's cold build of both slices (24 to 28 s) and about 4 times the incremental one (10 s). The revisit
condition is in the Status line at the top.
