# Android: production gaps decided for the first release

The owner's decisions of 2026-12-07 on the eleven production gaps of the Android app that the Android spike of
2026-11-15 listed and that no record owned, for an app that goes to internal testing first. The item numbers are
the spike's. Each item says what exists, what was decided and
why; a declined item is reopened only by a new reason, not by a new list.

## Done before the first release

- **Release logging** (item 4). Done in #542: `AndroidLogger` writes debug lines only when the app is debuggable
  (`AndroidLoggerAndroidHostTest`), and no log line carries location data or an exception's message, on either
  platform (`tm-robustness` E6; the last lines were fixed in the follow-up `log-exception-class-only-sweep`).

## Owner settings

- **Dependency vulnerability alerts** (item 5). Done: the owner switched on GitHub's Dependabot security alerts (a
  repository setting; no pull requests, no workflow). Version-update pull requests (Dependabot or Renovate for Gradle, SwiftPM and
  GitHub Actions, with the Kotlin, KSP, SKIE, Compose compiler and Room group moving together) come after the first
  release.

## After the first release, in the design phase

These are product and design work, not gaps of the release: they go to the design phase after the first release and
have no board record until then.

- **Localization** (item 1). Every user-visible text is a string resource and numbers and units follow the locale
  (`core-ui` `MetricTexts`); translations, `localeConfig` and a per-language check wait for the choice of store
  countries.
- **Accessibility beyond the content descriptions** (item 2). A TalkBack and large-font pass of the four screens,
  then headings, merged metric cells, a polite live region for state changes (never for the per-second metrics) and
  a font-scale test per screen.
- **Large screens and foldables** (item 10). The app shows its phone layout, with no orientation or resizability
  limit; adaptive layouts (navigation rail, two panes) and per-screen size tests come with the design.

## Declined

- **Network security configuration and certificate pinning** (item 3): the app calls one HTTPS host and target 37
  already refuses cleartext, and pinning Google's rotating certificates would break the directions call until a new
  release.
- **More lint gating** (item 6): lint errors already fail the gate and CI, and the minified release build in CI runs
  lint's fatal checks on the release variant.
- **Instrumented tests in CI** (item 7): the gate runs the full Android UI suite (process death and the minified
  smoke test included) on a pinned emulator for every Android change, and the full UI run of `main`
  repeats it unless that gate tested the same files (a change of texts that no build or test reads does not count,
  `config/main-ui-reuse-paths.txt`).
- **In-app updates, review prompts, remote config, a kill switch** (item 8): each is a new third-party dependency,
  and Play updates the testers of the internal track itself.
- **Scheduled background work** (item 9): nothing in the app needs it; a sync feature would bring its own task.
- **Deep links** (item 11): no feature shares a destination, and the recreated Activity with the Tracking screen is
  already covered by `RecreatedTrackingScreenTest` (`androidApp/app`).
