# iOS release build

How the release build of the iOS app is numbered (owner-approved plan of 2026-12-08,
`docs/epics/ios-release-readiness.md` once merged). The App Store Connect steps around it are in
`ios-app-store.md` in this folder. The Android counterpart is
`android-release-build.md`.

## Version numbers

Apple's pages (read 2026-12-08): `CFBundleShortVersionString` has "three period-separated integers, such as 10.14.1";
`CFBundleVersion` is one to three period-separated integers.

- **One source.** Both `Info.plist` files (`iosApp/TrailMetrics/` and `iosApp/TrackingWidget/`) read the build settings:
  `CFBundleShortVersionString` is `$(MARKETING_VERSION)` and `CFBundleVersion` is `$(CURRENT_PROJECT_VERSION)`. The
  values are set per target and configuration in `iosApp/TrailMetrics.xcodeproj/project.pbxproj` ("How a bump is
  made", below), and the app and the widget carry the same two values. That an extension's version has to match
  its app's is not read from Apple (neither key's page says so); keeping them equal is the policy either way.
- **`CURRENT_PROJECT_VERSION` (the build number) is a plain integer**, the analogue of Android's `versionCode`. Each
  build uploaded to App Store Connect raises it by 1, in the PR that prepares the upload, for every target
  together, and a number is never used twice. It counts on its own, independent of Android's `versionCode`.
- **`MARKETING_VERSION` (the version people see) has three integers** (`1.0.0`). Today it is `1.0`; the PR that prepares
  the first upload sets `1.0.0`, and the owner decides each later value.
- Both values live in the protected project file, so the PR that changes them is the owner's to merge.
- `scripts/check-ios-version-settings.sh` (in the gate's repo checks and CI's tooling job) fails when the values of
  `MARKETING_VERSION`, or of `CURRENT_PROJECT_VERSION`, are not all equal across the project's targets and
  configurations, and names two values that differ.
- **How a bump is made.** The two settings are set per target and configuration, not at the project level: each has
  nine values in `iosApp/TrailMetrics.xcodeproj/project.pbxproj` (the app, the widget and the UI-test target, each in
  Debug, Debug-UITest and Release), and `scripts/check-ios-version-settings.sh` compares all nine. So a bump changes
  every `MARKETING_VERSION`, or every `CURRENT_PROJECT_VERSION`, together, in a PR that edits the project file (for
  example `sed -i '' 's/CURRENT_PROJECT_VERSION = 1;/CURRENT_PROJECT_VERSION = 2;/' iosApp/TrailMetrics.xcodeproj/project.pbxproj`,
  then the check). Changing one target in Xcode's General tab changes that target's values only, and the check fails.
  The values, with their lines:

  ```bash
  grep -n 'MARKETING_VERSION = ' iosApp/TrailMetrics.xcodeproj/project.pbxproj
  grep -n 'CURRENT_PROJECT_VERSION = ' iosApp/TrailMetrics.xcodeproj/project.pbxproj
  ```

## Before the upload: the performance step

Owner decision of 2026-12-12. Cold start and first map frame of the release commit are within the budget of `docs/performance/README.md` (10% over
the baseline), measured by the steps of `docs/performance/ios-cold-start.md` and `docs/performance/ios-first-map-frame.md`, "How to measure again". A
number over the budget is the owner's decision before the upload. The agent can run this step.

## The Kotlin framework of a Release build

- A Release build and an Archive link the **release** `TrailMetricsShared.xcframework` (Kotlin's release
  configuration): `scripts/build-kmp-framework.sh` picks the `release` variant when Xcode's `CONFIGURATION` is
  `Release` and copies it to the path `SharedKit` links. Debug, the gate and CI keep the debug framework.
- Its debug info reaches the app's dSYM: `dwarfdump --name 'kfun:dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager#start' --regex TrailMetrics.app.dSYM`
  names the function with its Kotlin file and line (checked 2026-12-08 on a Release simulator build), and the dSYM is
  what the "Upload Crashlytics dSYM" phase sends.
- Cost: a release link takes about 46 s per slice (an Archive links the device slice; the XCFramework task links both),
  against about 7 s for a debug link; switching between Debug and Release in Xcode rebuilds each time.
- A Release build for the simulator passes `ARCHS=arm64`: the framework has no x86_64 simulator slice, and a generic
  simulator destination in Release builds both architectures.
- The Release build is smoke-tested in the full UI run of `main` and in its release step
  (`scripts/main-ui-run.sh --release`): `ReleaseSmokeUITests` through `scripts/ios-ui-tests.sh --release-smoke`
  launches the Release app on a simulator without the UI-test seam and walks Route and History. The per-PR gate does
  not run it.
