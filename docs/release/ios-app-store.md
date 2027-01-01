# iOS: App Store Connect inputs and the owner's steps for the first TestFlight upload

What the owner enters in App Store Connect for `dev.roozbahani.TrailMetrics`, and does with the Apple account, the
Google Cloud console and a device, prepared from the code (plan: `docs/epics/ios-release-readiness.md`). Apple's and
Google's pages were read on 2026-12-08 and are named where a step depends on them; their text is not copied here, so
read the page when a step is unclear. A fact marked **not read from Apple** comes from elsewhere and is to be checked
at the step. The build side is in `ios-release-build.md` in this folder; the Android counterpart is
`android-play-console.md`.

## Facts the answers rest on

| Fact | Where it is decided |
|---|---|
| Bundle IDs: app `dev.roozbahani.TrailMetrics`, Live Activity widget `dev.roozbahani.TrailMetrics.TrackingWidget`; team `H4R92SZXP8`, automatic signing; iOS 26.5 or later | `iosApp/TrailMetrics.xcodeproj/project.pbxproj` |
| App Group `group.dev.roozbahani.TrailMetrics` in both entitlements; no shared container is used | `TrailMetrics.entitlements`, `TrackingWidgetExtension.entitlements` |
| Location: when in use only (no Always request), with the background mode `location` while a session records | `iosApp/TrailMetrics/Info.plist`, `IosLocationRepositoryImpl` (`data`) |
| Purpose string: "TrailMetrics uses your location to record your route, distance and speed while you run, walk or cycle, also with the screen off while a session is recording, to start a planned route where you are, and to check how far you are from a route you repeat." | `Info.plist` (#551; the repeated route by the owner's decision of 2026-12-24) |
| A disclosure with explicit permission comes before the first location request and the first route request; Not now leaves route planning off | Route package, `LocationDisclosureSheet` (#552) |
| Planning a route sends its start point and the waypoints the user placed, over HTTPS, to Google's Directions API, with the iOS key | `DirectionsRepositoryImpl` (`data`), BuildKonfig `DIRECTIONS_API_KEY_IOS` |
| The map comes from the Google Maps SDK for iOS (its own privacy manifest) | `ios-maps-sdk` in the feature packages |
| Recorded sessions, the history, the route draft (Room database in Documents) and the map snapshots (Application Support) stay on the device and are excluded from backup; Documents is not shared (`UIFileSharingEnabled`, `LSSupportsOpeningDocumentsInPlace` unset) | `DatabaseBackupExclusion.kt`, `MapSnapshotSaver.swift` (#553), `AppInfoPlistUITests` |
| User defaults of a Release build: two keys, both **in backups** (only the database and the map snapshots are excluded, #553): `user_profile`, the user profile as JSON, which holds the body weight (`weightKg`) the calories need; `locationDisclosureAccepted`, a Boolean, the answer to the disclosure. Neither holds location or route data | `UserProfileRepositoryImpl` through `KeyValueStorage` (`data`, iOS `NSUserDefaults`), `UserDefaultsLocationDisclosureConsent` (Route package) |
| Crash reports: Firebase Crashlytics, Release only, with the owner's `GoogleService-Info.plist`; no Analytics; no location or route data in a report (rule E5) | `CrashReporting.swift`, `tm-robustness` E5 |
| Privacy manifests: the app declares Precise Location, Crash Data and Other Diagnostic Data (App Functionality, not linked, not tracking) and the reasons CA92.1 (user defaults) and C617.1 (file timestamps); the widget declares nothing | `iosApp/TrailMetrics/PrivacyInfo.xcprivacy`, `iosApp/TrackingWidget/PrivacyInfo.xcprivacy` |
| `ITSAppUsesNonExemptEncryption` = NO: HTTPS through the system only | `Info.plist` (#551) |
| Live Activity while a session records, with Pause or Resume, which act without opening the app, and Stop, which pauses the session and opens the app to save, resume or discard it; ended when the session is saved or discarded or its planned route is completed | `TrackingLiveActivityController`, `iosApp/TrackingWidget/` |
| No account, no sign-in, no ads, no in-app purchases, no tracking (no IDFA, no App Tracking Transparency prompt) | (none in the code) |
| The privacy policy is linked inside the app: "Privacy Policy" in the Route screen's profile sheet opens it in the browser (owner decision of 2026-12-10) | `UserProfileSheet`, `PrivacyPolicy` (Route package) |
| Version `MARKETING_VERSION` (three integers), build `CURRENT_PROJECT_VERSION` (+1 per upload) | `ios-release-build.md` |

## What a backup holds

Only the database and the map snapshots are excluded from backup (#553). A backup of the device holds the app's two
user-defaults keys, `user_profile` (the body weight in kilograms, as JSON) and `locationDisclosureAccepted` (whether
the disclosure was accepted), and whatever the third-party SDKs (Google Maps, Firebase) keep in the app's container,
which is not listed or checked here. The UI-test build's own keys (`uiTestScenario`, `uiTestScenarioPersists`,
`uiTestNoScenario`, `uiTestPersistedScenario`) exist only in the Debug-UITest build (`#if UITEST_SEAM`), not in a
Release build. The privacy policy (section 2) says that the weight can be in a device backup.

## 1. App Privacy (App Store Connect > App Privacy)

Apple's App Privacy details page: "collect" means data sent off the device beyond what a request needs in real time,
the practices of third-party code count, and a privacy policy URL is required.

| Data type | Collected | Linked to the user | Tracking | Purpose | Why |
|---|---|---|---|---|---|
| Location > Precise Location | yes | no | no | App Functionality | the route's start point and waypoints go to Google's directions service (owner decision 5 of 2026-12-08) |
| Diagnostics > Crash Data | yes | no | no | App Functionality | Crashlytics |
| Diagnostics > Other Diagnostic Data | yes | no | no | App Functionality | Crashlytics (its own manifest declares it); Firebase Installations and GoogleDataTransport declare it for Analytics in theirs: check the generated privacy report (step 5) and answer what it shows |

Nothing else: no contact info, health and fitness data is not sent anywhere (the sessions stay on the device), no
identifiers, no usage data. Keep the answers and the app's privacy manifest the same; a change to one is a change to
the other.

## 2. The privacy policy

The policy is `docs/privacy-policy.html` (the owner's text of 2026-12-10, a first version to be revised before the
first public store release: board record `privacy-policy-revision-before-public-release`). GitHub Pages publishes it
from `main`, folder `/docs`, once the owner turns Pages on (a repository setting, the owner's step), at
https://ali-roozbahani.github.io/TrailMetrics/privacy-policy.html, the URL for App Store Connect and for the link inside the app.

App Review Guideline 5.1.1(i): a link to the policy in App Store Connect's metadata **and** inside the app, easily
reached; the policy says what data the app collects, how and for what; that any third party with access to it gives
the same protection; how long data is kept, and how a user withdraws consent or asks for deletion. Inputs from the
code:

- On the device only: the recorded sessions (GPS path, distance, times, calories), the history, the planned route and
  the map snapshots; excluded from backup; deleted with the app (no account, so no server copy).
- In the user's device backup: the body weight the user enters for the calories, and whether they accepted the
  location disclosure ("What a backup holds").
- Sent to Google (Directions API): a planned route's start point and the points the user adds, when they plan a route,
  after the in-app disclosure; Google's own terms apply to it.
- The map: the Google Maps SDK loads the map tiles for the area shown.
- Sent to Firebase Crashlytics (Release builds): crash reports and diagnostics, with no location or route data.
- Withdrawing consent: "Not now" on the disclosure, or turning location off in Settings; deleting the app deletes all
  data.
- The owner enters the URL above in App Store Connect. The in-app link is "Privacy Policy" in the Route screen's profile
  sheet (Android has the same link, with the same URL).

## 3. Export compliance

`ITSAppUsesNonExemptEncryption` is NO in the app, so App Store Connect does not ask at each upload. Apple's page: NO
when the app, third-party libraries included, uses no encryption or only exempt forms, and HTTPS through the system
(`URLSession`) is typically exempt; the page also mentions a possible year-end self-classification report for exempt
use. The owner confirms the answer in App Store Connect at the first upload.

## 4. Age rating

The age rating questionnaire is required in App Store Connect (since 2026-01-31, Apple's upcoming requirements page).
The app has no user-generated content, messaging, web access, shared location with other people, gambling, mature
themes or medical advice; it shows distance, speed and estimated calories of the user's own activities. The age
rating values and their definitions are **not read from Apple** (the page gave its navigation only): read the
questionnaire there and answer from these facts.

## 5. Signing, archive and the first TestFlight upload

1. Restricted keys (section 6: in place since 2026-12-11, app restrictions included) and the release version
   (`ios-release-build.md`: `MARKETING_VERSION` 1.0.0, a new `CURRENT_PROJECT_VERSION`).
2. `scripts/main-ui-run.sh --release` exits 0 on the commit to release: the full UI run of `main`, the Release smoke
   test included, is green.
3. In Xcode: scheme `TrailMetrics`, any iOS device, Product > Clean Build Folder, then Product > Archive (Release: the
   release Kotlin framework). The clean comes first because the Release smoke test of step 2 starts from an empty build
   folder too, and an incremental Release build has once kept an old resource bundle in the app and crashed at launch
   (`LEARNINGS.md`, "An incremental Xcode build can keep a package's old resource bundle"). With
   `GoogleService-Info.plist` in `iosApp/TrailMetrics/`, the "Upload Crashlytics dSYM" phase uploads the archive's own
   dSYM (an Archive's UUID differs from a Run build's). Its path to `Crashlytics/run` assumes Xcode's default package
   checkout; check it at the first archive made with `-clonedSourcePackagesDirPath` (CI, Xcode Cloud).
4. Keep the archive of every build that is distributed (Apple's page on debugging information: the dSYMs of a
   distributed build are needed to symbolicate its crashes).
5. Organizer > Distribute App > App Store Connect, automatic signing.
6. The privacy manifest check of the first upload (`ios-privacy-manifest-first-upload-check`): App Store Connect's
   email or the upload's warnings about missing required-reason entries, and Xcode's privacy report of the archive
   (Organizer > the archive > Generate Privacy Report; the menu path is **not read from Apple**) against section 1. The manifests of #322 were written before
   Apple's page could be read; on 2026-12-08 Apple's reasons page confirms CA92.1 ("information that is only
   accessible to the app itself") and C617.1 (files "inside the app container, app group container, or the app's
   CloudKit container").
7. The dSYM upload check, in the same TestFlight session as the final smoke test (section 8). Step 3 says the dSYM is
   uploaded, and so far only a simulator `dwarfdump` shows that it holds the Kotlin debug info
   (`ios-release-build.md`, "The Kotlin framework of a Release build"); the first Archive is the first time the upload
   path runs. No build of the app crashes in Kotlin on purpose, so the check uses a throwaway build:
   - On a local branch that is never pushed, make the first line of both `TrackingSessionManager.start` functions
     (`domain/.../tracking/TrackingSessionManager.kt`) `error("dSYM check")`. `start` is called from Swift and has no
     `@Throws`, so the exception reaches the Kotlin hook (`installFatalKotlinExceptionReporter`) and ends the process.
   - Give it its own `CURRENT_PROJECT_VERSION`, archive it as in step 3 and upload it as in step 5, for internal
     testers only; never submit it for review. Install it from TestFlight, start a tracking session (the app crashes),
     and launch it again so Crashlytics sends the reports.
   - Pass: in Crashlytics, the non-fatal event the Kotlin hook records (type `kotlin.IllegalStateException`, reason
     `dSYM check`) shows Kotlin frames with their file and line, `TrackingSessionManager.kt` with the line of the
     `error` call among them, and the crash issue beside it shows symbolicated frames. Crashlytics lists the build's dSYM
     UUID as uploaded.
   - Fail: frames shown as addresses or as Swift frames only, or a "missing dSYM" notice for the build. Then the
     release build is not uploaded until the upload phase is fixed (its log is in the Archive's build log, phase
     "Upload Crashlytics dSYM").
   - Then delete the branch, and archive and upload the release build from the commit of step 2.

## 6. The restricted directions keys

Each platform reads its own key (`DIRECTIONS_API_KEY_ANDROID`, `DIRECTIONS_API_KEY_IOS` in `local.properties`; the
shared `DIRECTIONS_API_KEY` is the fallback of a debug build).

State, as the owner reported it on 2026-12-11:

- Two keys exist, one per platform, each in the owner's own `local.properties` under its platform's name. No key value
  is in the repository.
- Each key is restricted to the Directions API (Legacy) alone, with a daily quota of 500 requests.
- A monthly budget alert of 5 EUR is set.
- Both keys were verified working by the owner, one on each platform.
- Each key has an application restriction, set and verified by the owner on 2026-12-11:
  - Android key: Android apps, package `dev.roozbahani.trailmetrics` with the debug SHA-1. The debug app gets routes; a
    request without the headers is refused (`REQUEST_DENIED`). The client sends `X-Android-Package` and
    `X-Android-Cert` (`PlatformHttpClient.android.kt`).
  - iOS key: iOS apps, bundle id `dev.roozbahani.TrailMetrics`. The app gets routes since #605, which added the header
    `X-Ios-Bundle-Identifier` (`PlatformHttpClient.ios.kt`; before it, the restricted key refused every request); a
    request without the header is refused.
  - So the Directions API (Legacy) does check both app restrictions, which Google's pages left open (below).
- The **Maps SDK keys** are other keys, restricted too, as the owner showed on 2026-12-23:
  - iOS key: the Maps SDK for iOS alone; iOS apps, bundle id `dev.roozbahani.TrailMetrics`.
  - Android key: the Maps SDK for Android alone; Android apps, package `dev.roozbahani.trailmetrics` with one SHA-1
    fingerprint. Adding the release SHA-1 is still open (below).
- An application restriction only checks headers the caller sends. Anyone who extracts a key from a build can send the
  same package, SHA-1 or bundle id, so the daily quota and the budget alert remain the real defence.
- **Before the first Android release** (`android-play-console.md`, section 5): the Android key's restriction holds the
  debug SHA-1 only, so a release build would be refused. Add the SHA-1 of the certificate that signs the installed
  release (the Play App Signing key's; the upload key's too if upload-signed builds are installed directly) on the
  Android directions key and on the Maps SDK key, and put it in `local.properties` as `ANDROID_CERT_SHA1_RELEASE`.
  Each build type sends its own SHA-1 (`androidApp/app/build.gradle.kts`, bound to `data` through Koin): the release
  build `ANDROID_CERT_SHA1_RELEASE`, the debug and benchmark builds (signed with the debug key) `ANDROID_CERT_SHA1`.

What Google's pages say (read 2026-12-08):

- The API is the **Directions API (Legacy)**: "As of October 2026, Directions API (Legacy) can no longer be enabled
  for new Google Cloud projects. Existing projects remain fully supported." So the new keys are created in the
  existing project; a new project would need the Routes API, a code change.
- API restrictions are supported: restrict each key to the Directions API alone.
- Application restrictions: the Directions key page lists **IP addresses** only for this API; the security best
  practices page lists websites, IP addresses, Android apps and iOS apps as types, but notes that the app types may not
  be fully supported for older (legacy) web services and recommends a proxy for them. Whether the Directions API
  (Legacy) enforces an Android-app or iOS-app restriction is not stated on the pages read; the owner's checks of
  2026-12-11 (above) show that it does.
- The API is paid (billing is required; "While there is no maximum number of requests per day", a quota reached stops
  the service). A budget alert "notifies you about costs, but it doesn't cap usage"; lowering the daily quota is the
  cap.

The recommendation was each key restricted to the Directions API, a daily quota per key sized to expected use and a
budget alert; that is the state above, with the app restrictions on top. What the app shows when a request is refused
for the quota was not tried. A proxy server, which Google recommends for unrestricted mobile keys, is not in this plan.

## 7. Review notes (App Store Connect > App Review Information)

- Background location: "TrailMetrics records a run, walk or ride the user starts. While a session records, the app
  uses location in the background (with the screen off) to keep recording the route; it stops when the user pauses
  or stops, or when the planned route is completed. It asks for location only while in use and shows its own
  disclosure first." (Guideline 2.5.4: background location used for its intended purpose.)
- Live Activity: "While a session records, a Live Activity shows its distance, time and speed on the Lock Screen,
  with Pause or Resume, which act without opening the app, and a Stop button, which pauses the recording and opens
  the app to save, resume or discard it; it ends with the
  session." (4.5.3: Live Activities are not used for messages.)
- How to see it: plan a route on the Route screen (choose an activity type, tap three points, Generate route), tap
  Start (the Tracking screen opens and records by itself), and lock the device. No account is needed.

## 8. On a device, before the release

- The accessibility pass (`ios-accessibility-manual-pass`): Reduce Motion, the zoom buttons at large text sizes, the
  widget's grouping on the Lock Screen, VoiceOver on each screen, the disclosure sheet included.
- Backup: with a recorded activity, back up to iCloud and restore (another device, or after an erase): History is
  empty after the restore. What a device-to-device transfer does with files excluded from backup is **not read from
  Apple**, so this check is the backup and restore only.
- The final smoke test of the archived build, from TestFlight: first launch shows the disclosure before the system's
  location alert; Route with the map and a generated route; Tracking recorded with the screen off, stopped with the
  Live Activity's Stop and saved (from 200 m on) in the sheet the app then shows; History and Details with the map snapshot.
