# Crash reporting (optional)

Both apps report crashes to Firebase Crashlytics, without Analytics, and only when the Firebase project's config file is present. The
files are git-ignored. Without them the apps build and run, and nothing is reported.

| | Android | iOS |
|---|---|---|
| Config file | `google-services.json` in `androidApp/app/` | `GoogleService-Info.plist` in `iosApp/TrailMetrics/` |
| Reports | the release build | a Release build, which also uploads its dSYM |
| Reports from a debug build, for a manual check | `-Ptrailmetrics.crashReportingInDebug=true` | the launch argument `-crashReportingInDebug` |

The debug switches are for one local run and are never committed.

## Reading a Kotlin crash on iOS

Every fatal Kotlin crash on iOS has the same top frame, `weakRefReadBarrier (.cold.1)` (the way Kotlin ends the process), so Crashlytics
groups them all into one crash issue. Start from the non-fatal event instead: the Kotlin hook records it with
`record(exceptionModel:)`, and it is grouped by Kotlin exception type and frames. No custom key is set, because it is not verified that
one reaches the disk before the process ends.
