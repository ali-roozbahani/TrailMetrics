# Android release build

How the release build of the Android app is made, signed and numbered (owner decisions of 2026-12-07). The Play
Console steps around it, the signing steps included, are in `android-play-console.md` in this folder.

## Who builds what

- **The owner builds the Android App Bundle** on his own machine and uploads it to Play Console. CI and the agent
  never build a signed release and never hold a key.
- **Play App Signing.** Google keeps the app signing key; the owner signs each bundle with an **upload key**
  (https://developer.android.com/studio/publish/app-signing). A lost upload key can be reset in Play Console; the
  app signing key never leaves Google.
- **CI builds the minified release variant unsigned** (step "Build the minified release" of the `android-build`
  job in `.github/workflows/ci.yml`), so a change that breaks R8 fails `main`'s push run, not the owner's next upload.

## The upload key

The keystore file and its two passwords are never in the repository, and the agent never reads them. The build has
no signing config (owner decision of 2026-12-07): `release` builds unsigned, and the owner signs the bundle in
Android Studio with his upload key (Build > Generate Signed App Bundle or APK), which asks for the passwords. The
steps are in `android-play-console.md`, section 5, "App signing and upload".

## Version numbers

- `versionCode` is a plain integer in `androidApp/app/build.gradle.kts`. Each release uploaded to Play raises it by 1,
  in the PR that prepares the release (Play refuses a bundle whose `versionCode` it has already seen).
- `versionName` stays `"1.0"` until the owner changes it.

## Building the bundle (owner)

From a clean checkout of the commit to release:

1. `scripts/main-ui-run.sh --release` exits 0: the full UI run of this commit is green.
2. **Cold start and first map frame** of this commit are within the budget of `docs/performance/README.md` (10% over the baseline), measured by
   the steps of `docs/performance/android-cold-start.md` and `docs/performance/android-first-map-frame.md`, "How to measure again". A number over the budget
   is your decision before the upload. The agent can run this step.
3. `ANDROID_CERT_SHA1_RELEASE` in `local.properties` is the SHA-1 of the Play App Signing key
   (`android-play-console.md`, section 5, "Release SHA-1 on both keys"): the release build sends it on the directions
   request, and the restricted key refuses any other. Without it the release build sends an empty SHA-1.
4. Build and sign the bundle in Android Studio with the upload key (above). For a check without signing,
   `./gradlew :androidApp:app:bundleRelease` writes the unsigned `androidApp/app/build/outputs/bundle/release/app-release.aab`.
5. Keep `androidApp/app/build/outputs/mapping/release/mapping.txt` with the release. Play Console takes it to show
   readable crash stacks. With `google-services.json` in `androidApp/app/`, the Crashlytics Gradle plugin uploads it
   for Crashlytics; without the file the upload is off, so CI and the gate build.
6. The final smoke test on a device, with the bundle from Play's internal track: Route with the map and a generated
   route, Tracking with a session started and finished (the notification, Stop), History, Details. This is what the
   automated smoke test cannot reach (below).

## R8 and keep rules

R8 and resource shrinking are on for `release` (`isMinifyEnabled`, `isShrinkResources`,
`proguard-android-optimize.txt`). AGP 9.2's `optimization { enable }` block needs the experimental flag
`android.r8.gradual.support`, so the build uses the stable minify DSL.

The app's own keep rules are in `androidApp/app/src/main/keepRules/rules.keep`. Each rule says what it protects and
which run showed it. Everything else comes from the consumer rules the libraries ship.

**What the automated smoke test covers.** The `benchmark` build type follows `release`: R8 is on with the same rules,
the build is signed with the debug key, and it is never shipped. `MinifiedAppSmokeTest` (`androidApp/benchmark`) runs
it as a black box in the gate's Android UI step (`scripts/android-ui-tests.sh`):
- the start: Application, Koin, and the navigation graph with every route's serialized arguments;
- Route (its Generate Route button; no location is mocked);
- History (Room);
- the bottom bar back to Route.

It failed with the app's one rule removed: the app crashed at start because type-safe navigation could not find the
renamed `ActivityType`.

**What it cannot reach.** Tracking opens only from a generated route, which needs the directions API (network,
paid). So a recorded session, its save, Details, the map tiles and a crash report reaching Firebase are left to the
owner's final smoke test (step 6).

The `benchmark` build type also drives the cold-start Macrobenchmark. Since it is minified now, earlier baselines
were measured on a different build (`docs/performance/android-cold-start.md`).
