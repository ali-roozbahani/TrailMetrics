# Notable engineering decisions

Smaller decisions that shape the code, each with its reason. The big ones are ADRs (`OVERVIEW.md`, "Related documents").

- **State and events are separate.** Lasting UI state is a `StateFlow` on Android and `@Published` properties on iOS. One-shot
  events (navigation, a permission request, an error message) go through a `Channel` on Android and are handled explicitly in the
  ViewModel on iOS, so an old event never replays.
- **The domain knows the outside world only through interfaces.** `TrackingSessionManager` reaches the clock, the log, the platform's
  tracking service, the location and the saved session through `Clock`, `Logger`, `TrackingServiceLauncher`, `LocationRepository` and
  `TrackingSessionStore`: interfaces of `domain` with an implementation in `data`. The session logic is tested with hand-written
  fakes and no platform framework.
- **Route progress looks only a little ahead.** "Nearest point of the route" jumps on a closed loop where the path comes close to
  itself. `calculateRouteProgress` searches a window (`searchWindow`) that starts at the last known position.
- **Stop asks, it never decides.** Stop (the button, Back, the notification or the Live Activity) pauses the session and opens a sheet
  with Save, Resume and Discard. An activity is saved only by Save there, or by Finish after a completed planned route. A stopped
  session can be saved from 200 m on, a completed planned route at any distance. So no abandoned session is saved silently, and one
  tap never loses a recording.
- **The screens are shared, the navigation is native.** `AppRoute` in `core` says which screens exist and what data they carry. Each
  platform puts it into its own navigation: type-safe `composable<T>()` on Android, `NavigationStack` with `NavigationPath` on iOS.
- **`core` and `core-ui` are two modules.** The Compose compiler plugin works on every Kotlin compilation of a module, the iOS ones
  too, so Compose code cannot live in a module with an iOS target. See `ADR-003-core-ui-split.md`.
- **Tests use hand-written fakes, no mocking library.** Kotlin/Native has no reflection, so a mocking library would not work in the
  shared modules. Repositories are tested over HTTP against Ktor's `MockEngine`, and Robolectric runs the tests that need the Android
  framework. The whole testing stack: `.claude/skills/tm-testing/SKILL.md`.
