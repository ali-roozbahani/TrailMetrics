# Plan: the iOS app release-ready, up to the owner's own steps

- **Slug:** ios-release-readiness (board record of the same name)
- **Status:** approved by the owner on 2026-12-08 (queue 4): the PRs below, in the local queue, no epic integration
  branch. This file is the plan as approved, with the owner's decisions; it is not a status tracker (the PRs and the
  board record are).
- **Goal:** the iOS app is as ready for its first App Store Connect upload as the Android app is for Play
  (`docs/release/android-release-build.md`, `android-play-console.md`, `android-production-decisions.md`): every item
  the agent can do is done, and every step that needs the owner's Apple account, Google Cloud console or a device is
  written down in an owner checklist, `docs/release/ios-app-store.md`.

## The epic's items, as found on 2026-12-08

| # | Item (board record) | State | Where |
|---|---|---|---|
| 1 | Privacy manifests: app, widget, KMP framework | done (#322); the first-upload check is the owner's (`ios-privacy-manifest-first-upload-check`) | `iosApp/TrailMetrics/PrivacyInfo.xcprivacy`, `iosApp/TrackingWidget/PrivacyInfo.xcprivacy` |
| 2 | The Release build linked the debug XCFramework (its board record is deleted by PR 2) | done in PR 2: Release and Archive link the release XCFramework | `scripts/build-kmp-framework.sh` (variant `release`), `docs/release/ios-release-build.md` |
| 3 | The Always location request removed | done | `Info.plist` has the when-in-use string only; `IosLocationRepositoryImpl` calls `requestWhenInUseAuthorization` |
| 4 | Signing, archive, TestFlight | owner; the project side is in place (team, automatic signing, Archive uses Release, the Release-only "Upload Crashlytics dSYM" phase) | `ios-app-store.md` (PR 9) |
| 5 | A version and build number policy | done in #550 | `docs/release/ios-release-build.md` |
| 6 | Privacy policy and App Privacy inputs | open: PR 9; entering them in App Store Connect is the owner's | `ios-app-store.md` |
| 7 | Review notes for background location and the Live Activity | open: PR 9 | `ios-app-store.md` |
| 8 | Restricted directions keys (`ios-release-readiness-restricted-directions-keys`) | open: PR 7 (code); creating the keys is the owner's | `data/build.gradle.kts` (BuildKonfig) |
| – | The accessibility pass on a device (`ios-accessibility-manual-pass`) | owner | `ios-app-store.md` |

## Parity with Android

| Android | iOS | Decision |
|---|---|---|
| Prominent disclosure before the system location request (#537) | none before; the system alert came first | a disclosure plus explicit permission, owner decision 2 below: #552 |
| No backup, no device transfer (#535) | the database (Documents) and the map snapshots (Application Support) were backed up | excluded from backup, owner decision 1: #553 |
| Release logging (#542) | debug lines stay in release (owner decision of 2026-12-08); lines that carried a path or message name the error by class or code (#545) | done |
| Privacy policy link in the app (`android-privacy-policy-link-in-app`) | none | an in-app link, owner decision 4; waits for the owner's URL |
| Background location justification | the purpose string named the map and route planning only | reworded to name recording with the screen off: #551 |
| The tracking notification | the Live Activity | in place; the review note goes in the checklist |
| `MinifiedAppSmokeTest` | none | a Release-configuration smoke test, owner decision 6: PR 8 |
| Export compliance (no Android analogue) | `ITSAppUsesNonExemptEncryption` missing | `NO`, HTTPS through the system only: #551 |

## The owner's decisions of 2026-12-08

1. **Backup:** the database (and the files SQLite creates next to it) and the map snapshots are excluded from backup.
   `UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace` stay unset, because the database is in Documents
   (checked by `AppInfoPlistUITests`). Docs, the checklist and tests say "excluded from backup", never "not
   transferred": what a device-to-device transfer does with excluded files is not known.
2. **Disclosure:** a disclosure plus explicit permission (App Review 5.1.2(i): where personal data is shared with third
   parties, and permission first; the start point and the user's waypoints go to Google's directions service). One
   sheet with the content of Android's disclosure, shown once before the first location request or the first route
   request; Continue / Not now; the answer kept on the device; declining leaves route planning off with a clear
   message. A UI test.
3. **Restricted directions keys:** split per platform through BuildKonfig, two keys in `local.properties`, no value in
   the repository. The checklist says which restrictions Google supports for this key type, read from Google's page;
   where an application restriction is not supported, it recommends the API restriction plus a quota cap and a budget
   alert, since the API is paid.
4. **Privacy policy link in the iOS app:** yes (5.1.1(i): in App Store Connect and inside the app). Its PR waits for
   the owner's URL and does not start before.
5. **App Privacy:** Precise Location is declared as collected (App Functionality, not linked, not tracking), because
   the route points go to a third party; consistent with the privacy manifest.
6. **Release smoke test:** it runs in the full UI run of `main` and in the release step
   (`scripts/main-ui-run.sh --release`), not in the per-PR gate.

## The PRs, in order

Queue order: the agent's entries first, then the owner's (a protected path), each pushed after the one before it is
merged. Each PR's own description has its Done when in full.

| # | PR | Who merges | Done when |
|---|---|---|---|
| 1 | This plan, and the board record narrowed to it | owner (`docs/epics/`) | merged |
| 2 | Release and Archive link the release XCFramework | owner (`Package.swift`, `build-kmp-framework.sh`) | the record's Done when: a symbol check of the Release binary, the Kotlin functions in the app's dSYM, the gate and CI on the debug framework, the cold-start baseline measured again |
| 3 | Version and build number policy | merged, #550 | both plists read the build settings; the policy in `ios-release-build.md` |
| 4 | Export key and purpose string | merged, #551 | `ITSAppUsesNonExemptEncryption` NO; the purpose string names recording with the screen off; UI-tested |
| 5 | The disclosure sheet | merged, #552 | decision 2, with its UI tests |
| 6 | Backup exclusion | merged, #553 | decision 1, the flag read back from the files in tests |
| 7 | Restricted keys per platform | owner (`data/build.gradle.kts`) | decision 3: each platform reads its own key; no value in the repository |
| 8 | Release smoke test | owner (UI test scripts) | decision 6: the Release build launched without the UI-test seam reaches Route and History |
| 9 | `docs/release/ios-app-store.md` | agent, after 7 and 8 | the owner checklist below |
| – | Privacy policy link in the app | after the owner's URL | decision 4 |

Found on the way and queued: `ios-pbxproj-dead-infoplist-keys` (the app target's unused `INFOPLIST_KEY_*` settings,
among them the old purpose string; owner, protected).

## The owner checklist (PR 9)

`docs/release/ios-app-store.md`, as `android-play-console.md` is for Play: a facts table from the code; the App
Privacy answers (decision 5, Crash Data and Other Diagnostic Data from Crashlytics); the privacy policy's inputs
(5.1.1(i)); export compliance; the age rating questions; signing and archive (keep the archive of each distributed
build); the first TestFlight upload checks (`ios-privacy-manifest-first-upload-check`); the accessibility pass
(`ios-accessibility-manual-pass`); how each platform's restricted directions key reaches the app, with Google's
restrictions; review notes for background location and the Live Activity; the final smoke test of the archived build
on a device.

## Sources

Read on 2026-12-08 from Apple's and Google's own pages (the Apple documentation pages through their JSON form,
`developer.apple.com/tutorials/data/documentation/...`), and not stored here: the App Review Guidelines (2.5.4,
2.5.16, 4.5.3, 5.1.1, 5.1.2, 5.1.5), privacy manifest files and the required-reason codes, encryption export
compliance and `ITSAppUsesNonExemptEncryption`, `CFBundleVersion` and `CFBundleShortVersionString`, optimizing data
for iCloud backup and `isExcludedFromBackup`, `UIFileSharingEnabled`, `LSSupportsOpeningDocumentsInPlace`,
`allowsBackgroundLocationUpdates`, `NSLocationWhenInUseUsageDescription`, building with debugging information,
App Privacy details, upcoming requirements; Google Maps Platform's API security best practices, the
Directions API key and billing pages. Not read from Apple: whether an app extension's version must equal its app's,
what a device-to-device transfer does with files excluded from backup, and the age rating values (the page gave
its navigation only). Each doc that relies on a fact marks the
ones not read from Apple.
