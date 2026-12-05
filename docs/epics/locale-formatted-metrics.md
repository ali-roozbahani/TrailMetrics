# Epic: Distances, speeds, calories and durations formatted for the user's locale

- **Slug:** locale-formatted-metrics
- **Integration branch:** feature/epic/locale-formatted-metrics
- **Goal:** Every distance, speed, calories value and duration the user reads, in both apps and everywhere it appears (the
  Tracking, History and Details screens, the iOS Live Activity and its widget, the Android tracking, restart and session-ended
  notifications, the iOS session-ended notification), is formatted by the platform for the user's locale: metric or imperial
  units as the locale's measurement system says, the locale's decimal and grouping separators, and unit words and placeholders
  from each platform's own resources. `domain` no longer returns finished texts: `MetricsFormatter.kt` is deleted, and the
  platforms format the values `domain` already hands over (metres, metres per second, kilocalories, milliseconds). The widget
  uses the same iOS formatter as the app instead of its hand-written copy.
- **Out of scope:** an in-app unit setting (owner decision 2026-12-04: the locale decides; an override can come later); pace,
  elevation or any new metric; translations into other languages (the English source strings only; a language is a catalog
  column later); dates (they already follow the locale: `ActivityRow.dateFormatter`, Android's date formatting); spoken
  accessibility forms of the units (VoiceOver and TalkBack read the abbreviated text as today); stored data and the domain
  models (everything stays in SI units); the system-drawn timers (the Android chronometer and the iOS `Text(timerInterval:)`),
  except the `showsHours` switch of D6; the Route screen (it shows no metric); any change to `BOARD.md` by a subtask (the
  orchestrator's board commit does that).
- **Approved by:** Ali Roozbahani on 2026-12-04: D1 to D9 as written, with one change asked in the review of #489 and made in this
  plan: the Live Activity's `showsHours` is measured first and stays false if it shows an hour digit below an hour (D6, S2). The owner
  still merges the PR that adds this plan (`/docs/epics/` is a protected path).
- **Status:** approved, not started.
- **Source:** BOARD.md records `units-setting` (Order 75), `shared-metrics-formatter-user-visible-strings` (Order 226) and
  `ios-hardcoded-number-formatting` (Order 227), and the owner's decisions of 2026-12-04 that answer their open questions
  (D1 and D2 below).

## Why an epic

It spans `domain` (the deletion), `data`'s Android code (the notifications), `androidApp/` (core-ui and two features) and `iosApp/`
(a package, two features and the widget extension), and `main` should not hold one platform following the locale while the other
does not, nor a widget that formats differently from the app it belongs to (`epic-orchestration`, "Epic or single task?"). After a
first wave that writes one formatter per platform, the Android and iOS call sites have disjoint paths and run in parallel.

Unlike the usual shape, the shared-layer subtask is the **last** one: it only deletes `MetricsFormatter.kt`, which compiles until
its last caller has moved. Every earlier subtask leaves `main`-quality code (the domain functions still exist and are still
correct), so no pair has an interim state that only works together (`gate_with` is empty everywhere).

## What the code does today (read on 2026-12-04, `main` at ad81c53f)

- **`domain/src/commonMain/.../domain/util/MetricsFormatter.kt`** has four public functions and a private `formatFixed`:
  `formatDistance(meters)` ("0 m" to "999 m", truncated; "1.00 km" from 1000 m, two decimals), `formatSpeed(metersPerSecond: Float?)`
  ("3.6 km/h", one decimal; "-- km/h" for null; no negative zero), `formatCalories(Double?)` ("123 kcal", `roundToInt`; "-- kcal"),
  `formatElapsedTime(millis)` ("MM:SS", minutes not wrapped into hours: "100:05"). `formatFixed` rounds half to even and always
  writes `.`. Covered by `MetricsFormatterTest` (`domain/src/commonTest`). Nothing else in `domain` uses it.
- **Android callers:** `feature-history` `HistoryScreen.kt` (distance, time, calories) and `DetailsScreen.kt` (distance, time, speed,
  calories); `feature-tracking` `TrackingScreen.kt` (distance, time, speed, calories); `data/src/androidMain/.../data/tracking/`
  `TrackingNotificationText.kt` (distance; distance and time while paused), `RestartNoticeText.kt` (distance) and
  `SessionEndedNotifier.kt` (distance and time). The texts around them come from `data`'s `strings.xml`
  (`tracking_notification_*`, `restart_notice_paused`, `session_end_notification_text`). The features depend on `domain`, `core` and
  `core-ui`, not on `data`; `data` depends on `domain` only. `core-ui` has no test of its own and no Kover floor (its
  `build.gradle.kts` says why). The tracking notification's running time is the system chronometer (no text).
- **iOS callers** (through SharedKit): `History` `HistoryView.swift`, `DetailsView.swift`; `Tracking` `MetricsDisplay.swift`,
  `SessionEndedNotifier.swift` (body "%@ in %@. Tap to save it." from the Tracking catalog).
- **The Live Activity** (`iosApp/TrackingWidget/`) links no package: `TrackingActivityAttributes.swift` exists twice, byte-identical
  apart from the header (`iosApp/TrackingWidget/` and `iosApp/Packages/Tracking/Sources/Tracking/`), because the extension must not
  load SharedKit. Its `shownDistance` and `shownSpeed` re-implement the Kotlin rules with `String(format: "%.2f km")`,
  `"%.1f km/h"`, `"\(Int(distanceMeters)) m"` and `"-- km/h"`. The widget draws them; `TrackingLiveActivityController.showsTheSame`
  compares them to decide whether an update has anything new to show. The time is `Text(timerInterval:, showsHours: false)`.
- **`iosApp/Packages/DesignSystem`** depends on nothing (no SharedKit), has no tests, no resources and no `defaultLocalization`. The
  widget target's `packageProductDependencies` are empty; the app target links DesignSystem already, so its package reference is in
  `project.pbxproj`.
- **Tests run in the machine's locale.** No Robolectric test pins a locale (Robolectric's default is en-US), the Swift package tests
  run in the simulator's locale (en-US by default), and the iOS UI tests pass no locale argument
  (`TrailMetricsUITests/Support/XCUIApplication+Scenario.swift`). Today that does not matter, because nothing reads the locale; once
  the units follow it, en-US shows miles, so every test that asserts a metric text has to pin a metric locale (D9).

## Decisions

D1 and D2 are the owner's (2026-12-04) and are not open. D3 to D9 are the design that follows from them, each with the agent's
recommendation; the owner approves the plan with them as written or writes the change next to the number.

- **D1. Units follow the locale (owner; Android detail changed 2026-12-05, see "Owner decisions at S1's stop").** Metric or imperial as the platform's locale says. No in-app unit setting for now: it needs
  storage and UI that the locale already covers; an override can be added later. On Android the system is
  `android.icu.util.LocaleData.getMeasurementSystem(ULocale)`, on iOS `Locale.measurementSystem` (which follows the "Measurement
  System" choice in the iOS Region settings).
- **D2. Formatting is per platform and locale, not in the domain (owner; Android detail changed 2026-12-05, see "Owner decisions at S1's stop").** `domain` hands over numbers; Android formats them with
  `android.icu` (`MeasureFormat`, `MeasureUnit`, `NumberFormat`, all API 24, below `minSdk` 26) and iOS with the Foundation format styles
  (`Measurement.FormatStyle`, `Duration.TimeFormatStyle`), as `tm-ios`, "Numbers, units and durations", already asks.
- **D3. Which systems are imperial.** The US system and the UK system both show miles and miles per hour (UK roads and running use
  miles); every other locale shows kilometres and km/h. Calories are kilocalories everywhere (not a metric or imperial question), with
  the locale's unit word for them. *Recommended:* as written. Alternative: the UK system shows kilometres.
- **D4. The shapes.** Metric distance as today: whole metres below 1 km (truncated, so 999.9 m is "999 m", never "1,000 m"), from 1 km
  kilometres with two decimals. Imperial distance: miles with two decimals at every length ("0.05 mi"; no feet or yards, which would
  need a second threshold rule on each platform). Speed: one decimal, km/h or mph. Calories: whole kcal. Decimals round half to even
  (today's `formatFixed`, and the platform formatters' default); calories move from `roundToInt` (half up) to half to even, so 122.5
  shows "122 kcal" instead of "123 kcal". The units are passed explicitly (`usage: .asProvided` on iOS), never left for the
  platform to convert by itself. A value that would show as a negative zero shows as zero; a value that is not finite shows as the
  placeholder (speed, calories) or zero (distance), as `formatFixed` effectively does today. *Recommended:* as written.
- **D5. Placeholders.** An unknown speed or calories value shows "--" followed by the unit symbol of the locale's system ("-- km/h",
  "-- mph", "-- kcal"), as one string resource per unit on each platform (Android `core-ui` `strings.xml`, iOS DesignSystem's String
  Catalog), so a translator can change them. *Recommended:* as written (no visible change for a metric user). Alternative: a bare "--".
- **D6. Durations (Android detail changed 2026-12-05, see "Owner decisions at S1's stop").** "MM:SS" below an hour, as today; "H:MM:SS" from an hour on ("1:40:05" instead of "100:05"), in the locale's
  digits, from the platform's elapsed-time formatting (Android: a non-deprecated platform API such as `DateUtils.formatElapsedTime` or
  `MeasureFormat` with `FormatWidth.NUMERIC`, chosen by S1 and pinned by its tests; iOS: `Duration` with `.time(pattern:)`). The Android
  chronometer already shows hours this way. The Live Activity's timer gets `showsHours: true` so it shows hours the same way, **on one
  condition** (the owner's change of 2026-12-04): what `showsHours: true` shows below one hour on this iOS version is not documented and
  not measured, so S2 measures it first. If the timer shows an hour digit below an hour (for example "0:05:00" instead of "5:00"),
  `showsHours` stays false (the Live Activity keeps counting minutes past 60, as today) and only the app's own texts use H:MM:SS;
  otherwise it becomes true. *Recommended:* as written. Alternative: keep "100:05", which no platform API produces, so it would stay
  hand-written code on both platforms.
- **D7. Where the iOS formatter lives: DesignSystem.** One Swift type (`MetricsFormat`, provisional) in
  `iosApp/Packages/DesignSystem`, which already depends on nothing, so the widget can link it without loading SharedKit. It takes plain
  Swift values (`Double`, `Double?`, `Int64`) and a `Locale`; the callers convert the Kotlin types. The widget target links the
  DesignSystem product (one `project.pbxproj` edit: a product dependency of `TrackingWidgetExtension`; the package reference exists).
  Both copies of `TrackingActivityAttributes.swift` call it, so the twin keeps the data and loses the formatting. DesignSystem gets
  `defaultLocalization: "en"`, a `Localizable.xcstrings` for the placeholders and a test target (the gate and CI test every package with
  a `Tests/` directory). *Recommended:* as written. Alternative: a new package `MetricsFormatting` (a second package reference, a new
  row in `docs/architecture/OVERVIEW.md`, the same `project.pbxproj` edit).
- **D8. Where the Android formatter lives: `core-ui`, and `data` reaches it through a port.** The formatter (`MetricTexts`,
  provisional: plain Kotlin over `android.icu`, no Compose in its logic) lives in `androidApp/core-ui`, which both features already
  depend on, with a `rememberMetricTexts()` composable that builds it for the composition's locale
  (`LocalConfiguration.current.locales[0]`; `Configuration.locale` is deprecated and not used). `data` must not depend on an
  `androidApp` module (`tm-kmp-shared`, "Module boundaries": `data` to `domain` only), so `data/src/androidMain` declares the port it
  needs, `NotificationMetricTexts` (provisional: `distance(meters)`, `elapsedTime(millis)`), and `androidApp/app`, which depends on both,
  binds an adapter over `MetricTexts` in its Koin module. `TrackingNotificationText`, `RestartNoticeText` and `SessionEndedNotifier`
  take the port; the adapter reads the application context's current locale at each call, so a notification posted after a change of
  region uses the new one. *Recommended:* as written: no boundary changes, one formatter. Alternatives: (a) a new Android library
  module that `data` and the features both depend on (a new dependency edge for `data`, a boundary change in `tm-kmp-shared` and
  `docs/architecture/`); (b) a second Android formatter in `data/src/androidMain` (two copies of the rules on one platform, the thing this
  epic removes from iOS).
- **D9. Tests pin their locale.** Every test that asserts a formatted text names its locale: the formatter tests pass a `Locale`; the
  Robolectric screen tests of `feature-history` and `feature-tracking` pin `en-IE` (an English, metric locale with `.` as the decimal
  separator, so today's expected texts stay as they are) through their `@Config` qualifiers or the module's `robolectric.properties`;
  the iOS UI tests launch the app with `-AppleLanguages (en) -AppleLocale en_IE` from the launch helpers in
  `TrailMetricsUITests/Support/`; the Swift package tests pass the locale to the formatter and to anything that compares formatted
  texts (`TrackingLiveActivityController`). Each platform gets tests in en-US (miles), en-GB (miles), de-DE (comma decimal, kilometres)
  and one screen-level test that shows the locale reaches the screen. *Recommended:* as written (`en_IE` is provisional: S1 and S2
  confirm that both platforms report it as metric, and pick another English metric locale if one does not).

## Owner decisions at S1's stop (2026-12-05)

S1 stopped on the D6 re-plan trigger (on API 26 to 29 no non-deprecated Android API gives "MM:SS" with padded minutes in the passed
locale's digits) and on a flaw of D1/D2 (`LocaleData.getMeasurementSystem` and `LocaleData.MeasurementSystem` are API 28, `minSdk` 26; and
ICU before API 29 writes "kph" for km/h). The owner decided, in his words, and these replace the Android parts of D1, D2 and D6 where they
differ:

1. Durations: build "MM:SS" below an hour and "H:MM:SS" from an hour on from the integer hours, minutes and seconds, each formatted with ICU
   NumberFormat of the passed locale (minutes and seconds with two minimum integer digits, hours unpadded), joined with ":". One code path on
   every API level; no DateUtils, no MeasureFormat for durations.
2. Unit system: on API 28 and above LocaleData.getMeasurementSystem; on API 26 and 27 a fixed list from CLDR's measurementData (US system for
   US, LR, MM; UK system for GB; every other region metric). minSdk stays 26. Test the list for both API ranges.
3. Unit symbols (km, m, mi, km/h, mph, kcal) come from core-ui string resources, not from MeasureFormat (older ICU writes "kph"); the number
   itself is formatted with ICU NumberFormat for the locale. Today's metric texts ("1.23 km", "850 m") stay unchanged for en-IE.

For S2 (merged), the owner decided: the showsHours measurement of S2 is dropped (no tool can tap the simulator); showsHours stays false and
the acceptance item is waived by the owner. S2's protected-file changes are accepted (the plan names them). The 12.34 km tie rounding on the
widget is accepted (D4).

## Subtasks

```yaml
# feature/ for S1 to S5: the units follow the locale, which is new behavior for every non-metric or comma-decimal user
# (tm-pr-workflow, "Branching"); S6 only deletes and updates docs.
- id: S1
  title: Android - a locale-aware formatter for distance, speed, calories and elapsed time in core-ui
  branch: feature/locale-formatted-metrics-android-formatter
  skills: [tm-android, tm-robustness, tm-testing]
  depends_on: []
  gate_with: []
  duties:
    - the unit system, thresholds, decimals, rounding, placeholders and duration shape of D3 to D6, for an explicit Locale
    - no formatter instance (ICU's MeasureFormat and NumberFormat are not thread-safe) is shared across threads; the notification side
      calls from Dispatchers.Default and the service's main thread
    - no negative zero; a non-finite value shows as D4 says
    - no deprecated API (Configuration.locale is deprecated: locales[0])
  allowed_paths:
    - androidApp/core-ui/src/main/kotlin/dev/roozbahani/trailmetrics/core/ui/format/**
    - androidApp/core-ui/src/main/res/values/strings.xml
    - androidApp/core-ui/src/test/**
    - androidApp/core-ui/build.gradle.kts
  acceptance:
    - MetricTexts (provisional) formats distance, speed, calories and elapsed time for a given Locale and Resources; rememberMetricTexts()
      builds it for the composition's locale and is remembered per locale.
    - The placeholders are core-ui string resources (D5).
    - core-ui build.gradle.kts gets only the test dependencies already in the catalog (JUnit4, kotlin.test, Robolectric) and the unit-test
      options it needs; no new catalog entry, no Kover floor (the orchestrator adds it, see "Waves").
    - Tests (provisional names) in MetricTextsTest - `en-IE keeps today's metric texts` (every case of MetricsFormatterTest, with the D4
      calories tie change); `en-US shows miles and mph`; `en-GB shows miles and mph`; `de-DE writes a comma and kilometres`;
      `the placeholders follow the unit system`; `no negative zero`; `a non-finite value`; `an hour and more shows hours`.
  tier2: none - no screen uses it until S4; the formatter is covered by MetricTextsTest on the Android host.

- id: S2
  title: iOS - a locale-aware formatter in DesignSystem, used by the Live Activity and its controller
  branch: feature/locale-formatted-metrics-ios-formatter
  skills: [tm-ios, tm-robustness, tm-testing]
  depends_on: []
  gate_with: []
  duties:
    - the unit system, thresholds, decimals, rounding, placeholders and duration shape of D3 to D6, for an explicit Locale, with the
      units given explicitly (usage .asProvided), so the platform converts nothing by itself
    - the widget still links no SharedKit (it links DesignSystem only)
    - TrackingLiveActivityController.showsTheSame compares texts formatted for one locale (injected, default the current locale), so its
      tests do not depend on the simulator's locale
    - both copies of TrackingActivityAttributes.swift stay byte-identical apart from the header
    - before changing showsHours, measure what Text(timerInterval:, showsHours: true) shows below one hour on the iOS version of the
      pinned simulator (D6): the Live Activity of a session under an hour, read on the lock screen, with the iOS version, the elapsed time
      and the text seen written in the run record; showsHours becomes true only if no hour digit shows below an hour
  allowed_paths:
    - iosApp/Packages/DesignSystem/**
    - iosApp/TrackingWidget/**
    - iosApp/TrailMetrics.xcodeproj/project.pbxproj
    - iosApp/Packages/Tracking/Sources/Tracking/TrackingActivityAttributes.swift
    - iosApp/Packages/Tracking/Sources/Tracking/TrackingLiveActivityController.swift
    - iosApp/Packages/Tracking/Tests/TrackingTests/TrackingActivityDisplayTests.swift
    - iosApp/Packages/Tracking/Tests/TrackingTests/TrackingLiveActivityShownContentTests.swift
  acceptance:
    - MetricsFormat (provisional) in DesignSystem formats distance, speed, calories and elapsed time for a given Locale with the format
      styles; no String(format:) for a user-visible number anywhere in iosApp/TrackingWidget or the twin.
    - DesignSystem's Package.swift has defaultLocalization "en", its catalog holds the placeholders, and a DesignSystemTests target.
    - The widget target links the DesignSystem product.
    - The run record holds the showsHours measurement (iOS version, elapsed time, text seen). If no hour digit showed below an hour, the
      Live Activity's timer uses showsHours true; if one showed, showsHours stays false and the subtask's description says so (D6).
    - Tests (provisional names) in DesignSystemTests/MetricsFormatTests - the same cases as S1's MetricTextsTest; in TrackingTests -
      TrackingActivityDisplayTests asserts today's texts for en_IE and miles for en_US; TrackingLiveActivityShownContentTests pass with
      the locale given, unchanged in what they assert.
  tier2: human check, reason - the widget runs in its own process with the system's locale, which no UI-test launch argument reaches, and
    no test here reads the lock screen's text: with the simulator's region set to the United States, then Germany, start a session, lock,
    and read the Live Activity (lock screen and Dynamic Island expanded): miles and mph, then "1,23 km" with a comma; below an hour the
    timer shows no hour digit; past an hour (a restored session of more than an hour, scenario provisional) it shows hours if showsHours
    became true, minutes past 60 if it stayed false (D6).

- id: S3
  title: iOS - History, Details, the Tracking metrics and the session-ended notification use the formatter
  branch: feature/locale-formatted-metrics-ios-screens
  skills: [tm-ios, tm-robustness, tm-testing]
  depends_on: [S2]
  gate_with: []
  duties:
    - the views read the locale from the SwiftUI environment (\.locale); the notifier, which has no view, from the current locale at
      the time it posts
    - no SharedKit formatting function is called from iosApp after this subtask
  allowed_paths:
    - iosApp/Packages/History/**
    - iosApp/Packages/Tracking/Sources/Tracking/MetricsDisplay.swift
    - iosApp/Packages/Tracking/Sources/Tracking/SessionEndedNotifier.swift
    - iosApp/Packages/Tracking/Tests/TrackingTests/SessionEndedNotifierTests.swift
    - iosApp/TrailMetricsUITests/**
  acceptance:
    - HistoryView, DetailsView and MetricsDisplay format with MetricsFormat; SessionEndedNotifier builds its body from it.
    - The UI-test launch helpers pass the en_IE locale (D9) on every launch path; ElapsedTimeTicksUITests and AverageSpeedUITests pass
      unchanged.
    - A new UI test (provisional name MetricsFollowTheLocaleUITests) launches a restored session with -AppleLocale en_US and finds the
      Distance cell in miles and the Speed cell in mph.
    - SessionEndedNotifierTests builds its expected body with MetricsFormat for the locale it gives the notifier.
  tier2: MetricsFollowTheLocaleUITests (the locale reaches the Tracking screen), ElapsedTimeTicksUITests and AverageSpeedUITests (metric
    texts unchanged), SessionEndedNotifierTests. History and Details have no UI-test scenario with a saved activity's metrics: human
    check - with the simulator in the United States region, History and Details of a saved activity show miles and mph; in Germany, a
    comma.

- id: S4
  title: Android - History, Details and Tracking use the core-ui formatter
  branch: feature/locale-formatted-metrics-android-screens
  skills: [tm-android, tm-robustness, tm-testing]
  depends_on: [S1]
  gate_with: []
  duties:
    - the screens format for the composition's locale (rememberMetricTexts), so a change of locale recomposes with the new texts
    - the per-second recomposition of the Tracking time builds no new formatter each second (remembered per locale)
  allowed_paths:
    - androidApp/feature-history/**
    - androidApp/feature-tracking/**
  acceptance:
    - HistoryScreen, DetailsScreen and TrackingScreen import nothing from domain.util; they format with MetricTexts.
    - Every screen test class of both modules pins en-IE (D9); TrackingScreenTest's metric literals pass unchanged; the History and
      Details robots build their expected texts with MetricTexts for en-IE.
    - New cases (provisional names) - TrackingScreenTest `en-US shows the metrics in miles and mph`; HistoryScreenTest `en-US shows the
      distance in miles`; DetailsScreenTest `de-DE shows a comma`.
  tier2: the Robolectric cases above (the locale reaches each screen) and the existing screen tests (metric texts unchanged).

- id: S5
  title: Android - the tracking, restart and session-ended notifications format through a port bound in app
  branch: feature/locale-formatted-metrics-android-notifications
  skills: [tm-kmp-shared, tm-android, tm-robustness, tm-testing]
  depends_on: [S1]
  gate_with: []
  duties:
    - the adapter reads the application context's current locale at each call (no locale captured at Koin start)
    - the texts are built on the threads they are built on today (SessionEndedNotifier on Dispatchers.Default, the service's
      notification on its own thread); the adapter makes a new ICU formatter per call or keeps none across threads
    - TrackingService and SessionEndedNotifier resolve the port as they resolve their other dependencies; a missing binding fails a test,
      not a user's notification
  allowed_paths:
    - data/src/androidMain/kotlin/dev/roozbahani/trailmetrics/data/tracking/**
    - data/src/androidMain/kotlin/dev/roozbahani/trailmetrics/data/di/AndroidTrackingModule.kt
    - data/src/androidMain/res/values/strings.xml
    - data/src/androidHostTest/kotlin/dev/roozbahani/trailmetrics/data/tracking/**
    - shared/src/androidHostTest/kotlin/dev/roozbahani/trailmetrics/shared/di/KoinGraphAndroidTest.kt
    - androidApp/app/src/main/kotlin/dev/roozbahani/trailmetrics/di/**
    - androidApp/app/src/main/kotlin/dev/roozbahani/trailmetrics/format/**
    - androidApp/app/src/test/**
  acceptance:
    - NotificationMetricTexts (provisional) is declared in data/src/androidMain and is the only way the three texts format a metric; no
      file under data/ imports domain.util.
    - androidApp/app binds an adapter over core-ui's MetricTexts in its Koin module.
    - The data host tests use a fake port and keep their literal expectations ("Tracking · 1.23 km", "Paused · 850 m · 01:00", "Paused -
      1.23 km, tap to continue", "5.21 km in 42:10. Tap to save it.").
    - New cases (provisional names) in androidApp/app/src/test - NotificationMetricTextsAdapterTest `en-US gives miles`, `the locale is
      read at each call`; TrackingServiceNotificationTest `the paused notification shows miles in en-US`.
  tier2: the Robolectric cases above; the device tests that find the notification by "Tracking ·" pass unchanged. The text of a real
    notification in another locale is part of the final smoke check (reason - the system shade is not read by any host test).

- id: S6
  title: Delete MetricsFormatter from domain and bring the skills and docs up to date
  branch: chore/locale-formatted-metrics-domain-cleanup
  skills: [tm-kmp-shared, tm-testing]
  depends_on: [S3, S4, S5]
  gate_with: []
  duties: []
  allowed_paths:
    - domain/src/commonMain/kotlin/dev/roozbahani/trailmetrics/domain/util/MetricsFormatter.kt
    - domain/src/commonTest/kotlin/dev/roozbahani/trailmetrics/domain/util/MetricsFormatterTest.kt
    - domain/build.gradle.kts
    - domain/README.md
    - .claude/skills/tm-kmp-shared/SKILL.md
    - .claude/skills/tm-ios/SKILL.md
    - .claude/skills/tm-ios/strings-and-accessibility.md
    - .claude/skills/tm-android/**
    - LEARNINGS.md
    - docs/architecture/OVERVIEW.md
  acceptance:
    - MetricsFormatter.kt and MetricsFormatterTest.kt are deleted; git grep finds no formatDistance, formatSpeed, formatCalories or
      formatElapsedTime outside docs/epics.
    - tm-kmp-shared drops the MetricsFormatter known deviation; tm-ios "Numbers, units and durations" and "Strings" drop the board
      references and the widget exception and name MetricsFormat in DesignSystem as the one iOS formatter; tm-android names MetricTexts
      in core-ui and the data port as the Android way; LEARNINGS.md's formatFixed paragraph says the manual formatter was removed and
      why; domain/build.gradle.kts's coverage comment no longer names MetricsFormatter; OVERVIEW's core-ui row names MetricTexts, and
      OVERVIEW gets a DesignSystem row (it has none; the SharedKit row's "every other iOS package depends on this" is corrected with it)
      that names MetricsFormat and says the widget links it. Rule lines change only where they describe the code this epic changed.
  tier2: none - a deletion and docs; every caller moved and was tested in S3 to S5.
```

## Waves

- Wave 1: S1 ∥ S2 (disjoint: `androidApp/core-ui/**` vs `iosApp/Packages/DesignSystem/**`, `iosApp/TrackingWidget/**`, the xcodeproj and
  four named Tracking files; the only hotspot, `project.pbxproj`, is S2's alone)
- Wave 2: S3 ∥ S4 ∥ S5 (disjoint: `iosApp/Packages/History/**`, three named Tracking files and `iosApp/TrailMetricsUITests/**` vs
  `androidApp/feature-{history,tracking}/**` vs `data/src/androidMain` tracking files, one `shared` test and `androidApp/app/src/{main,test}`
  paths; `androidApp/app/**` is S5's alone; S3 needs S2's formatter, S4 and S5 need S1's)
- Wave 3: S6 (after every caller has moved)

Coverage floors (`config/kover-floors.properties`) are one file for all modules, so no subtask writes it: the orchestrator, in one commit
before the board commit and from the measured `koverLog` of the integrated branch, adds `core-ui`'s first floor (the entry plus the read in
its `build.gradle.kts`, as the feature modules do; S1 gives it its first tests) and raises the floors of the modules whose coverage rose by
the ratchet rule. `domain` loses a fully covered file in S6, which can lower its measured coverage (floor 96): see "Re-plan triggers".

## Responsibilities moved

- **Responsibility:** turning a metric into text (old owner: `domain`'s `MetricsFormatter`, plus the widget's hand-written copy; new
  owners: `core-ui`'s `MetricTexts` on Android, reached by `data` through the `NotificationMetricTexts` port (S1, S4, S5), and
  DesignSystem's `MetricsFormat` on iOS, app and widget (S2, S3)).
- **1. Lifetime.** The old owner was stateless top-level functions; the new owners hold a locale. Events that change what they hold: a
  change of locale or region -> Compose recomposes with the new `LocalConfiguration` and `rememberMetricTexts` builds a new formatter -> S4
  `en-US shows the metrics in miles and mph` (built per locale; the change itself: open risk, accepted: a locale change recreates the
  activity on Android, which the existing tests do not drive); SwiftUI views read `\.locale`, which updates -> S3 views; the notification
  adapter and the iOS notifier read the locale at each post -> S5 `the locale is read at each call`, S3 `SessionEndedNotifierTests`; a
  notification already posted keeps its text until it is posted again -> by design, the same as today for any text.
- **2. Ordering and timing.** `TrackingLiveActivityController` decides whether to send an update by comparing the shown texts: in metric
  the steps are unchanged (1 m, 10 m from 1 km, 0.1 km/h); in imperial a step of 0.01 mi is about 16 m, so a mile user's Live Activity is
  updated somewhat less often -> S2 `TrackingLiveActivityShownContentTests`; nothing else depends on when a text is built.
- **3. External resources.** None: no formatter subscribes to anything (no `NSLocale.currentLocaleDidChangeNotification` observer, no
  broadcast receiver), so nothing has to be released -> review of S1, S2.
- **4. Threads and contexts.** Android: screens format on the main thread (composition); `SessionEndedNotifier` builds its text on
  `Dispatchers.Default`, the service's notification text on the thread it builds it on today; ICU formatters are not thread-safe, so none
  is shared across threads -> S1 duty and review, S5 duty. iOS: the format styles are value types (`Sendable`); views on the main actor;
  the notifier is `@MainActor` as today; the widget formats in its own process -> S2, S3 tests.
- **5. Exit paths.** A formatter never fails: every value, unknown (null) or not finite included, has a text -> S1 and S2 `a non-finite
  value`, `no negative zero`, the placeholder cases.

## Existing tests that pin behavior the epic changes

Searched by behavior in `domain/src/commonTest`, `data/src/androidHostTest`, `shared/src/androidHostTest`, `androidApp/*/src/{test,androidTest}`,
`iosApp/Packages/*/Tests` and `iosApp/TrailMetricsUITests`: the literal texts "km", "km/h", "kcal", "-- ", a whole number before " m", "MM:SS"
patterns, and every use of `formatDistance`, `formatSpeed`, `formatCalories`, `formatElapsedTime`, `shownDistance` and `shownSpeed`.

- `MetricsFormatterTest` (`domain/src/commonTest`, all thirteen cases: thresholds, truncation, padding, rounding, the negative zero, the
  placeholders, minutes past 60): **deleted by S6**; its cases are re-expressed per platform in S1 `MetricTextsTest` and S2
  `MetricsFormatTests`, except "minutes past 60" (D6 changes it to hours) and the calories tie 122.5 (D4).
- `TrackingScreenTest` (`androidApp/feature-tracking`), asserts "0 m", "00:00", "-- km/h", "-- kcal", "00:01", "00:02", "166 m", "01:00":
  **kept**, with the class pinned to en-IE by S4 (D9).
- `HistoryScreenTest`, `DetailsScreenTest`, `HistoryScreenInsetsTest`, `DetailsScreenMapTest` (`androidApp/feature-history`), through
  `HistoryScreenRobot` and `DetailsScreenRobot`, which build the expected texts with the domain functions: **changed by S4**, the robots
  use `MetricTexts` for en-IE and the classes pin it (their existing `qualifiers` are kept and the locale added).
- `TrackingNotificationTextAndroidHostTest` ("Tracking · 1.23 km", "Paused · 850 m · 01:00"), `RestartNoticeTextAndroidHostTest`
  ("Paused - 1.23 km, tap to continue"), `SessionEndedNotifierAndroidHostTest` ("5.21 km in 42:10. Tap to save it." and the regex
  `^\d[\d.,]* (m|km) in 00:00\. Tap to save it\.$`) (`data/src/androidHostTest`): **changed by S5** to pass a fake port; the literals stay.
  The regex case either keeps the fake's "m"/"km" or is widened to "mi"; S5 says which.
- `KoinGraphAndroidTest` (`shared/src/androidHostTest`): **changed by S5 if** `SessionEndedNotifier`'s new parameter makes the `data` graph
  unresolvable without the app module; the port then joins `notResolved` with a reason, and an app test asserts the binding exists.
- `TrackingServiceNotificationTest` (`androidApp/app/src/test`): **kept**; S5 adds a case. If the service now needs the app's binding, the test
  gets it from the app module, not a fake.
- `NotificationBodyOpensTrackingTest`, `NotificationStopEndsSessionTest` (`androidApp/app/src/androidTest`), find "Tracking ·": **kept
  unchanged** (the prefix does not depend on the units).
- `TrackingActivityDisplayTests` (`iosApp/Packages/Tracking/Tests`), asserts "0 m", "999 m", "1.00 km", "12.35 km", "7.2 km/h", "0.0 km/h",
  "-- km/h" in the simulator's locale: **changed by S2** to give the locale (en_IE, same texts) and to add en_US.
- `TrackingLiveActivityShownContentTests` (`test_update_aDistanceThatShowsDifferently_isSent`, `test_update_aSpeedThatShowsDifferently_isSent`,
  `test_update_aSpeedThatIsLost_isSent`): **changed by S2** only to give the controller its locale; what they assert stays.
- `SessionEndedNotifierTests.test_routeEnd_postsOneNotificationWithDistanceAndTime` (iOS): **changed by S3**, the expected body from
  `MetricsFormat`.
- `ElapsedTimeTicksUITests` ("05:00", "400 m") and `AverageSpeedUITests` ("4.8 km/h", "km/h") (`iosApp/TrailMetricsUITests/Tracking`):
  **kept unchanged**, with the en_IE launch argument from S3's helpers.
- `TrackingViewModelShownSpeedTests` (iOS) and the domain `shownSpeed()` tests: **kept unchanged** (they assert the speed's value and
  kind, not its text).

## Acceptance coverage

| Goal criterion | Subtask | Check that proves it |
|---|---|---|
| Android units, separators and placeholders follow the locale | S1 | `MetricTextsTest` |
| iOS units, separators and placeholders follow the locale | S2 | `MetricsFormatTests` |
| Android screens follow the locale | S4 | the en-US and de-DE screen cases; the existing screen tests in en-IE |
| Android notifications follow the locale | S5 | `NotificationMetricTextsAdapterTest`, `TrackingServiceNotificationTest`; final smoke check |
| iOS screens and notification follow the locale | S3 | `MetricsFollowTheLocaleUITests`, `SessionEndedNotifierTests`; human check for History and Details |
| The widget uses the app's formatter, not a copy | S2 | `TrackingActivityDisplayTests`; no `String(format:)` in the widget; human check of the Live Activity |
| `domain` returns no finished texts | S6 | `MetricsFormatter.kt` deleted; no caller left (the build) |

## Re-plan triggers

- S1 or S2 finds that `en_IE` is not reported as metric, or that a platform's formatter cannot produce a D4 to D6 shape without
  hand-written number code (for example no non-deprecated Android API for "H:MM:SS" in the locale's digits): stop; the owner decides the
  shape again (D4 to D6) or the test locale (D9).
- Robolectric's `android.icu` does not give the same texts as a device for the locales tested: stop and report; the owner decides
  whether the formatter tests move to a device test.
- S2 cannot link DesignSystem into the widget extension without a change outside its paths (a build setting of the app target, an
  embedding phase): stop and ask (D7's alternative is a new package).
- S5 finds that the port cannot reach `TrackingService` and `SessionEndedNotifier` without building the session manager earlier or on the
  main thread (`OffMainLazy`): stop, D8 is decided again.
- S6's deletion lowers `domain`'s measured coverage below its floor (96): the floor is not lowered by the agent (`tm-pr-workflow`,
  "Coverage ratchet"); the run stops and the owner decides (a human PR that lowers the floor, or a test that covers something uncovered in
  `domain`).

## Epic-level Tier 2 (on the integrated branch before merge to main)

- The rules are written once per platform and tested there: `MetricTextsTest` (Android host) and `MetricsFormatTests` (iOS simulator), with
  the same cases; no formatting code is left in `domain` or in the widget.
- Human check (S2's, on the integrated branch): the Live Activity on the lock screen and in the Dynamic Island in the United States and
  Germany regions. Reason: the widget's process takes the system locale, which no test controls, and no test reads its text.
- Human check (S3's): iOS History and Details in the United States and Germany regions. Reason: no UI-test scenario shows a saved
  activity's metrics yet.
- Final smoke check, both platforms, device or emulator set to English (United States), then German (Germany): a short session shows miles
  and mph (then kilometres with a comma) on the Tracking screen, in the tracking notification while paused (Android), in the session-ended
  notification at a planned route's end, in History and in Details; "--" with the right unit before the first speed; a restored session
  of more than an hour shows "1:0x:xx".

## The epic's board commit (not a subtask)

The last commit of the integration branch (`tm-pr-workflow`, "Board", rule 5): deletes the records `units-setting` (decided by D1: the
locale, no setting; the formatting moved), `shared-metrics-formatter-user-visible-strings` (done: the domain returns values, both platforms
format from their own resources) and `ios-hardcoded-number-formatting` (done: the iOS app and widget use the locale through one formatter);
narrows `android-production-gaps-unassigned`, item (1), by removing the sentence that says unit words and number formats are shared code
covered by those two records; adds the records for drift and follow-ups the subtasks reported in the run record (an in-app unit override is
not one: the owner opens it if wanted); sets this plan's Status to `done`. The sweep of "Docs follow the code you changed" runs on the
integrated branch before it.
