# Android: Play Console inputs for the first internal-testing release

What the owner enters in Play Console for `dev.roozbahani.trailmetrics`, prepared from the code. Each requirement links
to Google's page that states it (checked 2026-12-07); Google's own text is not copied here, so read the page when a
step is unclear. The texts below are the app's, to paste or adapt. Where an answer depends on code, the file that
decides it is named, so the answer can be checked again when the code changes.

## Facts the answers rest on

| Fact | Where it is decided |
|---|---|
| Location: fine and coarse, while in use only; no `ACCESS_BACKGROUND_LOCATION` | `androidApp/app/src/main/AndroidManifest.xml` |
| A foreground service of type `location` runs only while a session the user started records | `TrackingService` (`data/src/androidMain/.../tracking/TrackingService.kt`), `TrackingSessionManager` |
| Recorded sessions (GPS path, distance, times, calories), map snapshots and the planned route stay in local storage | Room database (`data`), `filesDir` (`MapSnapshotSaver`) |
| Nothing is backed up or transferred to another device | `allowBackup="false"`, `res/xml/data_extraction_rules.xml`, `backup_rules.xml` (#535) |
| The privacy policy is linked inside the app: "Privacy Policy" in the Route screen's profile sheet opens its URL (section 4) in the browser | `UserProfileBottomSheet`, `PrivacyPolicy` (`androidApp/feature-route`) |
| Planning a route sends its start point and the waypoints the user placed, over HTTPS, to the Google Directions API, with the API key | `DirectionsRepositoryImpl` (`data`) |
| The map tiles come from the Google Maps SDK for Android | `maps-compose`, `play-services-maps` |
| Crash reports: Firebase Crashlytics, release build only, no Analytics; no location or route data in a report (rule E5) | `androidApp/app/build.gradle.kts`, `tm-robustness` E5 |
| No account, no sign-in, no ads, no in-app purchases | (none in the code) |
| Prominent disclosure before every location request | `core-ui` `LocationPermissionRequest`, text `permission_location_disclosure_text` (#537) |
| Release build: R8 on, AAB built, signed with the upload key and uploaded by the owner, Play App Signing | `androidApp/app/build.gradle.kts`, `android-release-build.md` in this folder |

## 1. Foreground service declaration (location type)

Required: every app that targets Android 14 or later and uses a foreground service declares each type in App content
(https://support.google.com/googleplay/android-developer/answer/13392821). The page asks for a description, the
user impact if the task is deferred or interrupted, and a video link.

- **Type**: Location. **Use case**: the page's navigation / activity-tracking use case.
- **Description (paste)**: "TrailMetrics records a run, walk or bike ride that the user starts with the Start button.
  While the session records, a foreground service of type location receives GPS fixes so the route, distance, speed
  and time keep being recorded with the screen off or another app in front. The service starts only when the user
  starts or resumes a session and stops when the user saves or discards it, or when its planned route is completed. A
  notification is shown for the whole session, with Pause and Resume, which act without opening the app, and a Stop
  action that pauses the recording and opens the app to save, resume or discard it."
- **Impact if deferred or interrupted (paste)**: "The part of the route walked or ridden while the service was not
  running is missing from the recording: distance, speed and the drawn path would be wrong, and a session the user
  is in the middle of would stop recording without the user knowing."
- **Video (owner)**: a screen recording of: open the app, plan or skip a route, tap Start (the disclosure and the
  system dialog on a fresh install), the notification appearing, the screen turned off and on with the session still
  counting, Stop from the notification and Save (from 200 m on) or Discard in the sheet the app then shows. Upload it
  unlisted and paste the link.

## 2. Location permission and the prominent disclosure

- The app requests fine and coarse location while in use only. Background location is not requested, so the
  background-location declaration and its video do not apply
  (https://support.google.com/googleplay/android-developer/answer/9799150).
- The User Data policy asks for an in-app disclosure before the runtime prompt when data use may go beyond what the
  user expects (https://support.google.com/googleplay/android-developer/answer/10144311). The app shows its
  disclosure before every system location request; the wording is the one the owner confirmed in #537, with the
  distance check of a repeated route added by the owner's decision of 2026-12-24 (`core-ui` `strings.xml`,
  `permission_location_disclosure_text`).
- **Coming deadline (not needed for the first internal release)**: a policy announced 2026-10-29 makes, from
  2027-01-27, apps that use `ACCESS_FINE_LOCATION` submit a declaration of why coarse location or the system location
  button is not enough, and apps targeting API 37 use the location button for one-time precise requests
  (https://support.google.com/googleplay/android-developer/answer/18100766,
  https://support.google.com/googleplay/android-developer/answer/16909972). Proposed justification: "Continuous
  precise location is the core feature: the app records the route, distance and speed of a run, walk or ride from
  GPS fixes every few seconds; approximate location (about 3 km) cannot measure a route." Whether the Route screen's
  one-time "start where you are" request must move to the location button is the owner's decision before that date. While it
  shows a repeated route, the Route screen reads the location continuously, not once.

## 3. Data safety form

The form is not required while the app is only on the internal testing track; it is required before a closed, open
or production release (https://support.google.com/googleplay/android-developer/answer/10787469). Prepared answers:

- "Collected" means sent off the device; data handled only on the device is not declared (same page). Recorded
  sessions, snapshots and the planned route stay on the device and are not backed up (#535), so they are not declared.
- **Does the app collect or share any of the required user data types?** Yes.
- **Is all of the user data collected by your app encrypted in transit?** Yes: the Directions request and Crashlytics
  use HTTPS (Firebase: https://firebase.google.com/docs/android/play-data-disclosure).
- **Do you provide a way for users to request that their data is deleted?** The form asks only when data is
  collected; Crashlytics data is deleted automatically after 90 days, which the page accepts as deletion within 90
  days. The owner picks the answer (and, if "yes", the request channel, for example the privacy contact address).

| Data type (Play) | Collected | Shared | Ephemeral | Required or optional | Purpose | Source |
|---|---|---|---|---|---|---|
| Location > Precise location | Yes: the start point and waypoints of a planned route go to the Google Directions API | No (Google processes it for the developer) | Yes, if the owner accepts that neither the app nor its use keeps it | Optional (only when the user plans a route) | App functionality | `DirectionsRepositoryImpl` |
| App info and performance > Crash logs | Yes (Crashlytics: stack trace, exception class and message, app state at the crash) | No | No | Required (no in-app switch) | Analytics (crash diagnosis) | record `android-play-release-checklist`, Firebase page above |
| App info and performance > Diagnostics | Yes (device model, OS version, RAM, disk, rooted flag) | No | No | Required | Analytics | same |
| Device or other IDs | Yes (Crashlytics installation UUID and Firebase installation ID, per installation) | No | No | Required | Analytics | same |

- The Maps SDK for Android collects its own data when the map is shown; check its entry in the Google Play SDK Index
  (https://play.google.com/sdks) and add what it declares. Not checked here.
- Not collected: personal info, financial info, health and fitness data in Play's sense (the recorded session never
  leaves the device), messages, photos, audio, files, calendar, contacts, app activity, web browsing, advertising ID.

## 4. Privacy policy (`docs/privacy-policy.html`)

The policy is `docs/privacy-policy.html` (the owner's text of 2026-12-10, a first version to be revised before the
first public store release: board record `privacy-policy-revision-before-public-release`). GitHub Pages publishes it
from `main`, folder `/docs`, once the owner turns Pages on (a repository setting, the owner's step), at
https://ali-roozbahani.github.io/TrailMetrics/privacy-policy.html, the URL for App content and for the link inside the app.

What Play asks of it, and the inputs from the code it was written from:

Required for every app; a public, active, non-PDF URL entered in App content and linked in the app
(https://support.google.com/googleplay/android-developer/answer/10144311,
https://support.google.com/googleplay/android-developer/answer/9859455). It must name the developer, a privacy
contact, what is accessed, collected, used and shared, how it is protected, and the retention and deletion policy.
Inputs from the code:

- Developer name as on the store listing; privacy contact address (owner).
- Location: used on the device to record sessions, to place a route's start and, while the Route screen shows a
  repeated route, to check how far the user is from it; while recording, also in the
  background through a foreground service with a notification. Stored only on the device; not backed up; deleted
  with the activity in History or by uninstalling.
- Route planning: start point and waypoints sent to the Google Directions API (Google's privacy policy applies to
  that request); the map is the Google Maps SDK.
- Crash reports: Firebase Crashlytics (what it collects as in section 3, kept 90 days, no location or route data,
  no advertising ID).
- No account, no ads, no sale of data, no analytics beyond crash reports.
- The link inside the app is "Privacy Policy" in the Route screen's profile sheet (`PrivacyPolicy.URL`, `androidApp/feature-route`):
  it opens the URL above in the browser, and shows the address when no app can open it.

## 5. Steps that stay the owner's in Play Console

- [ ] **App signing and upload** (Play App Signing, mandatory for new apps:
  https://developer.android.com/studio/publish/app-signing). The build has no signing config (owner decision of
  2026-12-07); the owner signs the bundle in Android Studio with his upload key:
  1. Once: create the upload keystore outside the repository (Android Studio's "Create new..." in the dialog of step
     3, or `keytool -genkeypair -v -keystore ~/keys/trailmetrics-upload.jks -alias upload -keyalg RSA -keysize 4096
     -validity 10000`), and keep it and its passwords backed up outside the repository. Never commit either.
  2. Check out the commit to release; `scripts/main-ui-run.sh --release` exits 0 on it; for a later release,
     `versionCode` in `androidApp/app/build.gradle.kts` is raised by 1 in the PR that prepares it.
  3. Android Studio: Build > Generate Signed App Bundle or APK > Android App Bundle; module `androidApp.app`; the
     upload keystore, its password, the alias `upload` and the key password; build variant `release`.
  4. The signed bundle goes to the dialog's destination folder (by default `androidApp/app/release/`, which git
     ignores: a signed bundle is never committed). Keep `androidApp/app/build/outputs/mapping/release/mapping.txt`
     with the bundle.
  5. Play Console: create the release on the internal testing track, upload the bundle (the first upload enrols the
     app in Play App Signing with the upload key's certificate), and upload `mapping.txt` as its deobfuscation file.
  6. Run the final smoke test (below).
- [ ] **Maps API key restriction**: set, shown by the owner on 2026-12-23: the Android key is restricted to the Maps SDK for
  Android alone and to Android apps with the package `dev.roozbahani.trailmetrics` and one SHA-1 fingerprint. Still open:
  the release SHA-1 (the next item). The rule: in Google Cloud Console, restrict the key to Android apps with package name
  `dev.roozbahani.trailmetrics` and the SHA-1 of each certificate that signs a build using it: the app signing key
  (Play Console, the App signing page of App integrity), the upload key if uploaded builds are installed directly,
  and the debug key for development; restrict its APIs to Maps SDK for Android
  (https://developers.google.com/maps/api-security-best-practices). The directions request does not use this key: it
  has its own, `DIRECTIONS_API_KEY_ANDROID`, restricted to the Directions API (`ios-app-store.md`, section 6). New apps
  may be enrolled in a signing scheme with more than one fingerprint: register every fingerprint the App signing page
  lists (https://support.google.com/googleplay/android-developer/answer/9842756).
- [ ] **Release SHA-1 on both keys, before the first release**: the Android directions key (`DIRECTIONS_API_KEY_ANDROID`)
  is restricted to Android apps with the debug SHA-1 only (owner, 2026-12-11), so a release build is refused by it; the
  Maps SDK key holds one SHA-1 fingerprint (owner, 2026-12-23) and needs the same release SHA-1 (the item above). Add
  the SHA-1 of the Play App Signing key (the App signing page, as above), and of the upload key if upload-signed builds are installed directly, to both keys. Put the
  same value in `local.properties` as `ANDROID_CERT_SHA1_RELEASE`: the release build sends it as `X-Android-Cert` on the
  directions request, while the debug and benchmark builds (signed with the debug key) send `ANDROID_CERT_SHA1`
  (`androidApp/app/build.gradle.kts`).
- [ ] **Content rating**: the IARC questionnaire (https://support.google.com/googleplay/android-developer/answer/9898843).
  Expected answers: no violence, no user-generated content shared with others, location is not shared with other
  users, no purchases.
- [ ] **Target audience and content**: 18+ or 13+ as the owner decides; any group under 13 brings in the Families
  policy (https://support.google.com/googleplay/android-developer/answer/9867159).
- [ ] **App content declarations**: privacy policy URL; ads: no; app access: no sign-in needed; health apps: select
  "Activity and fitness" (https://support.google.com/googleplay/android-developer/answer/14738291); foreground service
  (section 1); data safety (section 3) before any non-internal track.
- [ ] **Internal testing track**: up to 100 testers by email
  (https://support.google.com/googleplay/android-developer/answer/9845334). For a personal developer account created
  after 2023-11-13, production access needs a closed test with at least 12 testers opted in for 14 days
  (https://support.google.com/googleplay/android-developer/answer/14151465).
- [ ] **Target SDK**: new apps and updates must target API 36 or higher since 2026-08-31; the app targets 37
  (https://support.google.com/googleplay/android-developer/answer/11926878). Check the page each August for the next
  year's level.
- [ ] **Release check**: before uploading, `scripts/main-ui-run.sh --release` exits 0 on the commit the AAB is built
  from (`agent-loop`, "The full UI run on main").
- [ ] **Performance**: cold start and first map frame are within the budget (`android-release-build.md`, "Building the bundle",
  step 2).
- [ ] **Final smoke test**: the signed bundle from the internal track through every screen
  (`android-release-build.md`, "Building the bundle", step 6).
