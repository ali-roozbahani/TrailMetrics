# The reasons for a human check in this project

Read from `tm-pr-workflow`, `tier2.md`. The rule (a human check only for one of three reasons) is there; this file holds what those
reasons are here, the ones that name a tool, a device or a test target, word for word as the method said them before it was made neutral.

The user-visible behavior of a change (a screen, a ViewModel state, a navigation, a
notification text), on each platform it touches, is validated by automated tests: unit,
integration and UI tests (`tm-testing`), not by a human on a device.

1. **No automated test can observe it.** In this repo: real GPS hardware and the platform
   location providers (every test uses a fake `LocationRepository`); what the real Maps SDK
   draws (Compose UI tests show the map as an empty `Box` or a shadowed `MapView`, and the
   map's content is not asserted, on iOS either); OS-level permission dialogs, the
   tracking notification and the iOS Live Activity (`TrackingWidget`); and a human judgement
   of visual design against Figma.
2. **A test seam or test target that does not exist yet.** It must be tracked by a queued
   PR or a `BOARD.md` record ("Board", rule 1) that the PR names. The iOS UI-test target `TrailMetricsUITests` has a
   launch test and the scenarios landed so far (Details delete, Route, Tracking), and the app
   has its launch-time fake seam (the `UITEST_SEAM` entry); the other scenarios land with later
   subtasks of `docs/epics/ios-ui-tests.md`, so an iOS-only user-visible behavior whose logic no
   Swift unit test in the packages covers and no scenario reaches may still need this.

For docs-, test-, CI- or skill-only changes, say plainly that nothing
user-visible changes (see #32, #35).

The UI-risky kinds of change of an epic subtask in this app (`epic-orchestration`, `plan-format.md`, "UI-risky subtasks"): a permission,
a notification or the Live Activity.
