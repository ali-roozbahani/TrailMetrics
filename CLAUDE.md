# TrailMetrics

Cross-platform GPS activity tracker. Shared business logic in Kotlin Multiplatform,
native UI per platform (Jetpack Compose on Android, SwiftUI on iOS).
Compose Multiplatform is a deliberate non-goal (docs/architecture/ADR-001).

## Map

- `domain`  pure Kotlin: models (incl. `RouteError`), use cases, repository interfaces, session state
  machines (e.g. `TrackingSessionManager`)
- `data`    repository implementations, Room, Ktor, expect/actual platform services
- `core`    commonMain only: `AppRoute`, `RouteUiError` (no UI framework)
- `shared`  umbrella: Koin composition root (`initKoin`), XCFramework export, `KoinHelper`
- `shared-uitest`  test-only variant of the framework: the iOS UI-test seam and the Swift test support; no production code depends on it
- `androidApp/{app,feature-*,core-ui}`  Compose UI, Android-only Koin modules
- `iosApp/{TrailMetrics.xcodeproj,Packages/*}`  SwiftUI, one SPM package per feature

Full module graph and rationale: `docs/architecture/OVERVIEW.md`.

## Skills (load the matching one before working)

Load the skill as the first tool call of a task, alone, before any other command (no
exploration in the same turn; for a task that ends in a PR, load `pr-workflow` and
`agent-loop` together there), and do `pr-workflow`'s "Before starting" steps before the first
edit.

- `tm-kmp-shared`       anything in domain / data / core / shared, or a change that crosses platforms
- `tm-android`          anything under androidApp/
- `tm-ios`              anything under iosApp/
- `design-folder`           any UI work or any change to design/, with the platform skill
- `tm-testing`          writing or changing tests on any platform
- `tm-robustness`       any Kotlin or Swift change, with the area skill (crashes, ANR, exceptions,
                        threads, leaks)
- `pr-workflow`      every task that ends in a commit, push or PR (branching, gate, PR description)
- `epic-orchestration`  a change big enough to split into parallel subtasks across layers/platforms
- `agent-loop`       every task that ends in a PR, named or picked from the board ("take the next
                        task"); with `pr-workflow`
- `project-profile`     this project's facts that the four workflow skills above point to (accounts, modules,
                        the gate's steps, coverage ratchets, CI jobs and GitHub settings, design tokens); with them
- `project-review`      this app's review items, which the reviewer reads with `pr-review`

The workflow skills (`pr-workflow`, `agent-loop`, `epic-orchestration`, `design-folder`) are written for any project;
what they read of this one is in `config/workflow/` (the settings) and `project-profile`.

Subagents are part of the loop: `explorer` for open-ended or large searches, `implementer` for a piece of
code in its own worktree; the main agent orchestrates and alone integrates, gates, pushes and merges
(`agent-loop`, "Subagents").

Open epics, owner-opened decisions, designs and sweeps, flakes at count 3 and the records of a roadmap step live in
`BOARD.md`; a follow-up
found while a task is done becomes a PR of the local queue, also when it needs the owner (`agent-loop`). How to add and remove records: `pr-workflow` → "Board".

## Presentation layer: MVI

The Android ViewModels are on MVI (`onAction(Action)`, single `Action`/`Event` sealed types); the
ones that predate it were migrated from the old public-methods style (`onStartClicked()`,
`onPauseClicked()`, ...).
`tm-android`'s MVI section is the target shape for every new screen and ViewModel; it also
lists the remaining known deviations in the migrated code, which are not to be copied.

## Testing stack (fixed, do not introduce alternatives)

`kotlin.test` for `domain` and any other commonTest/KMP code, with hand-written fakes;
HTTP-level repository tests in `data` commonTest use Ktor `MockEngine` (`ktor-client-mock`).
Android tests: JUnit4 + `kotlin.test` assertions + `kotlinx-coroutines-test` + hand-written
fakes; Robolectric (catalog entry) runs the tests that need the Android framework; each module's
`build.gradle.kts` is the source of truth for which modules use it.
MockK and Turbine are not in the catalog. No JUnit5, no AssertK, no Truth. Details: `tm-testing`.

## Hard rules (always apply)

- Never commit to or push to `main`. Work on a branch: `feature/`, `bugfix/` or `chore/` prefix.
- Never call a deprecated API. Never add a third-party dependency unless the task names it.
- Never cross a module boundary listed in `tm-kmp-shared`; stop and report instead.
- Before any push, `scripts/pre-push-check.sh` must pass locally. Unless
  `scripts/classify-changes.sh` decides `light` (no changed file can affect the Android or iOS build or
  tests: docs, skills, tooling scripts that no build step runs) or `test-only` (every changed file is a test
  source: that package's or module's tests run, with SwiftLint, detekt, `koverVerify` and, for Kotlin tests,
  `lint`; `scripts/classify-changes.sh --test-scope` names the tests and the exceptions), it runs Gradle
  `detekt`, `lint`, `allTests test` and `assembleDebug` (plus SwiftLint and the iOS build when
  iOS code or shared code changed), a non-blocking merged Kover coverage report, an enforced
  `koverVerify` (per-module minimum line coverage) and the full UI tests of the platform or platforms
  the diff touches (`scripts/classify-changes.sh --ui-scope`: Android on a dedicated AVD, iOS on a
  pinned simulator; on iOS only the classes that use the changed features' screens when only features changed, `--ui-select`; a few basic UI tests on both for a diff of only gate scripts, tooling and settings, `--ui-basic`; on an epic
  subtask none, unless its plan marks it with a `ui_risk`; the epic's final gate runs both suites). CI's Android and iOS build and test jobs run on `main`, after the merge
  (a push is classified light or full from its own diff, like a pull request; a light push skips them and verifies
  nothing older, and a full push that can affect one platform only runs that platform's job alone,
  `scripts/main-ci-status.sh`), and on an epic PR (`feature/epic/**`, full); any other pull request gets the tooling check, and merge condition 6
  (`agent-loop`) checks that the gate passed on its exact head. A full CI run of a branch, or again
  after a runner-not-acquired red run, is `workflow_dispatch` (`gh workflow run CI --ref <branch>`).
  `./gradlew test` alone runs zero KMP tests.
- Do not change docs/architecture, CI config, lint config or this file as a side effect
  of an unrelated task. Fixing a skill or CLAUDE.md line that describes the exact code the
  task changed, or the wiring (CI, gate, CODEOWNERS) of a file it adds or changes, is part
  of the task, not a side effect (see `pr-workflow`).
- If docs or conventions are ambiguous for the task, state the assumption you made.
- Send the owner one short push notification (the PushNotification tool) when you need their answer, are blocked, have a
  PR ready for their merge or give a final report, also while background work is still running; never for progress
  updates. When its result says it was not sent, say so in the reply and build no workaround.
