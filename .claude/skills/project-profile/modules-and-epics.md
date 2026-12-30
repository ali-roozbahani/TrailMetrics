# This project's modules, and how its epics split

Read from `epic-orchestration`, "Epic or single task?", "allowed_paths conventions for this repo", "Natural seams", "Hotspots" and
`plan-format.md`, and from `pr-workflow`, "Boundaries". The rules are there, in neutral words; this file holds this project's
layers, paths and examples, word for word as the method said them before it was made neutral.

## The module map and its boundaries

- The map of the modules is `CLAUDE.md`, "Map"; the full module graph and its reasons are `docs/architecture/OVERVIEW.md`.
- The module boundaries are listed in `tm-kmp-shared`; `tm-android` and `tm-ios` hold the platform rules (deprecated APIs among them).
- Never cross a module boundary listed in `tm-kmp-shared`. If
  the task seems to need it, stop and report. Don't work around it.
- Never call a deprecated API (details per platform in `tm-android` / `tm-ios`).
- Follow the structure, naming and pattern of the reference that the task's `Context`
  points to. The exception is a reference that hasn't been migrated to its target
  pattern yet. Then follow the target pattern and say so. (The Android ViewModels
  are on MVI; the migration ended with #54; `tm-android` lists the deviations that remain.)

## Epic or single task?

Use an epic only when **all** of these hold:

- The change spans at least two of: the shared layer (`domain`/`data`/`core`/`shared`),
  Android UI (`androidApp/`), iOS UI (`iosApp/`).
- After a first contract subtask (models, use case, Koin binding, `KoinHelper` getter),
  the rest splits into subtasks with disjoint `allowed_paths` that can run in parallel.
  The usual shape is Android UI ∥ iOS UI.

## allowed_paths conventions for this repo

- A subtask's tests go in its own paths: `domain/src/commonTest/**` alongside the
  `domain/src/commonMain/**` files it changes, `androidApp/feature-x/src/test/**` alongside
  `feature-x`. Tests are never a separate parallel subtask (`tm-testing` owns how to write
  them).
- `allowed_paths` never overrides a boundary. Module boundaries from `tm-kmp-shared` and
  the protected paths stay off-limits unless the epic's human-approved scope names them.
- **Disjoint means no file could match two concurrent subtasks' entries.** Check it on the
  entries, not only on the files you expect: `androidApp/**` and
  `androidApp/feature-history/**` overlap.

### Natural seams

| Area | Typical entry | Notes |
|---|---|---|
| Android feature UI | `androidApp/feature-<name>/**` | One module per feature. Includes its Koin UI module (`di/<Name>UiModule.kt`) and tests. |
| iOS feature UI | `iosApp/Packages/<Name>/**` | One SPM package per feature. Adding files to an existing package doesn't touch `project.pbxproj`. Exclude `.build/` (build output, not source). |
| Android design system | `androidApp/core-ui/**` | Shared by all Android features. At most one subtask per wave. |
| iOS design system | `iosApp/Packages/DesignSystem/**` | Same rule. |

### Hotspots

Many kinds of change route through these files. Give each to **at most one subtask at a
time**, usually the contract subtask or a final wiring subtask:

- `domain/**`, `data/**`, `core/**`, `shared/**`. Keep shared-layer work in **one** contract
  subtask that runs first. Split it (domain first, then data/shared) only if it's large,
  and then sequentially. Specific hot files: the Koin modules in `data`'s `di`
  package, `KoinHelper.kt` and `KoinInit.kt` in `shared`'s `di` package,
  `core/**` (`AppRoute`, `RouteUiError`).
- `androidApp/app/**`: `TrailMetricsApplication.kt` (Koin start), `MainActivity.kt` and
  `navigation/` (routes, bottom bar).
- `iosApp/TrailMetrics/**` (`ContentView.swift` routing, `TrailMetricsApp.swift`) and
  `iosApp/TrailMetrics.xcodeproj/**`. `project.pbxproj` changes whenever a package or an
  app-target file is added, and it merges badly. Never give it to two subtasks at once.
- `settings.gradle.kts`, any `build.gradle.kts`, `gradle/libs.versions.toml`,
  `Package.swift`. These change only when adding a module, and dependencies need the
  task to name them (`pr-workflow` → Boundaries).

Because every subtask that touches the shared layer also triggers the iOS gate and needs an
XCFramework rebuild, UI subtasks that need a new shared API always `depends_on` the
contract subtask. They never run alongside it with a stubbed API.

## The review of a subtask

What another platform sees of the shared code is, in this app, what Swift sees of the Kotlin framework: its declarations, the `@Throws`
annotations and SKIE's output (`project-review`, item 6). The sentences of `epic-orchestration`, `subtask-merge.md` that named it, word for
word:

- The reviewer escalates a change that its `TASK` does not name: deleted or weakened tests (`pr-review`, item 5), a change of what Swift sees or of an `@Throws` (item 6), and a removed or rewritten rule line in a skill or `CLAUDE.md` (item 10). The draft therefore has a part "Named by the plan" that lists, each with the plan's acceptance or contract line that authorises it: the tests the subtask deletes or changes (by name, and what changes in each); a raised Kover floor (never a lowered one); the Kotlin declarations visible to Swift that the plan's contract adds (class, flow, signature); each line of the subtask's `protected_edits` whose file the diff changes (`plan-format.md`, "Protected edits"); and the exact change of every rule line that the check below lists.
- It is **a stop of this subtask** for any other reason: a destructive or unverified Room migration, an `@Throws` or SKIE change, a deleted or weakened test that the plan does not name, a rule-weakening line, a protected path outside the subtask's `allowed_paths`, a protected path that its `allowed_paths` reach only through a wide `dir/**` entry (for example `.claude/**`, `scripts/**` or `.github/**`: the owner's approval of the plan does not cover a folder that large) and that its `protected_edits` do not list exactly, a file of its `protected_edits` whose finding says `beyond the described change` or does not say `only the described change`, `critical`, or `cannot judge`.
- A subtask is scoped by its own diff (owner decision of 2026-12-12): the `test-only` class (`scripts/classify-changes.sh --test-scope`), the UI scope (`--ui-scope`) and whether the iOS steps run are taken from the integration tip the subtask was brought up to (step 2), not from `main`, so an Android-only subtask does not build iOS because a merged sibling changed it; the epic's final gate builds both: the gate finds that tip itself, from the subtask's branch name and the local `feature/epic/<slug>`, and a narrowed pass is recorded for step 7 but writes no push marker. The iOS UI selection (`scripts/classify-changes.sh --ui-select`) is taken from the same tip, in the same way.

## The path rule of this project's plans

`config/workflow/plan-checks.json` holds one path rule, `swift-api-dump` (`epic-orchestration`, `plan-format.md`, "Path rules"):
a subtask whose `allowed_paths` reach `domain/src/commonMain/`, `core/src/commonMain/`, `shared/src/commonMain/` or
`shared/src/iosMain/` names `config/swift-api/**`, or waives the rule with a reason (for example "adds nothing Swift sees"). These
are the folders whose declarations the exported framework holds: `shared/build.gradle.kts` exports `:domain` and `:core`, and the
framework is `:shared` itself; `:data` is not exported and `:shared-uitest` is the test variant. A change of them can change the
dump that the gate step "swift api dump" (`scripts/check-swift-api.sh`) compares, and its fix writes the dump in
`config/swift-api/`. Its `owner_names` lets an `Approved by` line name the owner as "Ali Roozbahani".

## A worker's tests

From `epic-orchestration`, `subtask-prompt.md`, "Tests to run", word for word:

<for a subtask that changes code, first: the checks of its own files only (owner decision of 2026-12-30). Fix what they find before you hand back. Not `scripts/pre-push-check.sh --static`: the orchestrator runs that once, after `take`.
- Kotlin: `scripts/heavy-run.sh ./gradlew :<module>:detekt :<module>:detektTyped`, for an Android module with `:<module>:lint` in the same command.
- Swift: `swiftlint lint --strict --config iosApp/.swiftlint.yml iosApp/Packages/<Package>` (or the changed folder of `iosApp/`), from the worktree's root.
- A script: `scripts/<name>.sh --self-test` of each script it changes.>
<every command in backticks, exactly as the worker runs it after `cd <Worktree> && `: after a first block the guard allows only these as tests (`implementer.md`, "After a first block").>
<then the module's tests the subtask's tier2 names, through scripts/heavy-run.sh, e.g. `scripts/heavy-run.sh ./gradlew :domain:allTests`>
<and what the gate runs that a module's tests do not: for a Koin definition, `:shared:allTests` (the graph check, `KoinGraphAndroidTest`); for code in a module with a Kover floor, `:<module>:koverVerify`. In the session-ended epic, S3's list had neither (nor detekt) and its first full gate found all three.>
<for Swift code of an iOS package with `Tests/`: `scripts/heavy-run.sh scripts/ios-package-tests.sh <Package>` (the package's tests and its coverage floor, owner decision of 2026-12-30). A new view file goes on its package's `exclude.` line, so name `config/ios-package-coverage-floors.properties` in the allowed paths when the piece adds one.>
<for a subtask that adds or changes a UI test: that class alone, e.g. `scripts/heavy-run.sh scripts/ios-ui-tests.sh --tests TrailMetricsUITests/<Class>`. Its gate may run no UI suite, so this is its only run before the epic's final gate. Say in the hand-back which class ran and its result.>

**A task file that names `detekt` names `detektTyped` next to it** (owner decision of 2026-12-22), for a single task's worker and an
epic's alike, in one command: `scripts/heavy-run.sh ./gradlew :<module>:detekt :<module>:detektTyped`. Why: the plain task has no type
resolution, so it passes code that the gate's typed run fails (`tm-robustness`, "Mechanical rules"); in the streak task (#696) that
finding in `Streak.kt` came late and left a worker `BLOCKED`. The orchestrator's `--static` run holds both for every module.

## The epic run on this machine

From `epic-orchestration`, `running-an-epic.md` and `spawning-subtasks.md`, word for word: the sentences that name this project's
account, secrets files, build tools and daemons.

- **When a subtask ends** (merged or stopped), its worktree is gone and every process of it ended: `scripts/subagent/worktree.sh take` and `remove` end them, never the heavy-run lock holder, an emulator or a simulator, or a shared build daemon (the Gradle or Kotlin daemon), and print one `processes:` line each (`worktree.sh`, header, "Processes").
- **Then one local review and one gate of the whole branch** (the gate's result is the `GATE_EXIT <n> HEAD <sha>` line the gate prints last, read with `scripts/gate-result.sh`, never the exit code of a wrapper or a background task), which are what the push hook reads: `scripts/local-review-prepare.sh <draft>` on the final HEAD (its base, the merge-base with `origin/main`, is exactly right here: the whole epic against `main`), the `pr-reviewer`, `scripts/local-review-record-verdict.sh` (the verdict must be for the HEAD that will be pushed, with no `[blocking]` and a disposition for every `[important]`; the draft lists every `deferred:` finding of `keep-notes.md`, so the review checks that the later subtask's fix is in, and the form is refused here), then `scripts/pre-push-check.sh` on that same HEAD, full and in the background (the epic touches the shared layer and both apps, so the Android and iOS steps and both UI suites run). When the preparation says that the diff is larger than one reviewer reads, the review is a split one (`--split`; `pr-review`, "A split review").
- As soon as the gate has started its long steps (its output shows `ui emulator free`, or the unit tests), the epic branch is pushed. An epic PR gets the same CI as a push of `main` (owner decision of 2026-12-03): the tooling check, `plan` with the decision `full`, the Android and iOS build jobs and the checks `Android — all stages` and `iOS — all stages`.
- **Measure what the epic calls for** (`docs/performance/README.md`, "When to measure"): `scripts/perf/measure-scope.sh` on the whole branch, then the comparison it names, against the merge-base with `origin/main`. `SLOWER` is a stop for the owner.
- **Before the run:** delete the ruleset for `feature/epic/*` if there is one (the pre-flight says if it applies; the owner deletes it, the orchestrator never does); merge the plan's PR into `main`; have the machine on, logged in as `peter-christofer-bot`, with the iOS secrets config and `local.properties` in the clone.
- `--ios` and `--android` as the subtask's tests need them (the links
   to the git-ignored iOS secrets config and `local.properties`, never read or copied; `worktree.sh` header). It prints the task file's path.
- It also ends the worker's leftover processes (never the heavy-run lock holder, an emulator or a simulator, or a
   shared build daemon: the Gradle or Kotlin daemon) and prints a `processes:` line for each, which goes in the subtask's close note (`running-an-epic.md`, step 3.8).
- **Resource contention.** Every subtask runs the gate without the two UI suites, unless its plan marks it with a `ui_risk` (`plan-format.md`, "UI-risky subtasks"). The gate's heavy steps (Gradle
  `detekt`, `lint`, `allTests test`, the Kover coverage report and `koverVerify`,
  `assembleDebug`, plus SwiftLint, the XCFramework build and `xcodebuild` once the diff
  touches `iosApp/` or the shared layer) run unless `scripts/classify-changes.sh` decides
  `light`; that script, not this skill, says which changes are `light`. Since the heavy-run lock (`scripts/heavy-run.sh`, which the gate starts itself under)
  only one Gradle or `xcodebuild` run goes at a time on this machine, whoever starts it: the others wait and say who they wait for.
- **Untracked local files don't come along.** `--ios` and `--android` of `worktree.sh create` put symbolic links to the iOS secrets config and `local.properties` in
  the worktree. Never read, print, copy or commit them. A gate in the main clone has the real files.

From `agent-loop`, `subagents.md`, word for word:

- The usual shape is a Kotlin or Swift side and a
  test or UI side that only use the contract.
- `take` and `remove` end every process left in the worktree (by its current directory or the worktree
   path in its command line; never the heavy-run lock holder, an emulator or a simulator, or a shared build daemon: the Gradle or Kotlin
   daemon) and print a
   `processes:` line for each; those lines go in the report's line for the subagent.
- **Heavy runs: one at a time on this Mac** (16 GB: two concurrent Gradle or `xcodebuild` runs took twice
  as long each and pushed swap up). Every Gradle or `xcodebuild` command goes through
  `scripts/heavy-run.sh <command>`; the gate starts itself under it, and an implementer runs its module's
  tests that way.

## Test names

A test name the plan writes is the
name the test will have, or the plan marks it `(provisional)`; a native Kotlin test name, for one, cannot contain a comma.

## Tests reached through a helper

The epic route-redesign (2026-12-17) changed the preselected activity type of the route panel. Its plan named the tests that assert
the type, but about 30 more reached it through helpers, and both panel subtasks stopped on red tests the plan did not name (the
helpers as that run named them; some have changed since):

- Android (`androidApp/feature-route` tests): `showRouteGenerating` of `RouteScreenTest`, the panel assertions of `RouteScreenRobot`
  (`assertPanelShown`/`NotShown` then), and `generate()` and `generateRoute()`;
- iOS (`iosApp/Packages/Route/Tests`, `iosApp/TrailMetricsUITests/Route`): `makeViewModelWithGeneratedRoute`, the unreadable-profile
  helper of `RouteViewModelUnreadableProfileTests`, and `XCUIApplication+RouteMap`'s `addRouteWaypoints`;
- a production file outside the subtasks' paths that used the default as a fallback.

The owner then approved a change of the plan (commit 330e30b5 on the integration branch). The search of `plan-format.md`, "Existing
tests", finds these helpers by what they set up and then their callers by name, for example `git grep -l showRouteGenerating -- androidApp`
and `git grep -l makeViewModelWithGeneratedRoute -- iosApp`.

## The skills of a plan

The plan's `skills` list names this project's skills, for example `skills: [tm-kmp-shared, tm-testing]` for a shared-layer subtask. The
subtask template of `epic-orchestration`, `plan-format.md`, as it was with this project's skills, word for word:

```yaml
- id: S1
  title: <imperative summary>
  branch: <feature|bugfix|chore>/<epic-slug>-<subtask-slug>
  skills: [tm-kmp-shared, tm-testing]
  depends_on: []
  gate_with: []   # the ids of subtasks whose interim state only works together with this one (see below); [] when none
  duties:         # the duties of the old owner that this subtask must cover (see "Responsibilities moved"); [] when it moves none
    - <duty>
  allowed_paths:
    - <a file path, or a directory as `dir/**`; no other wildcard: the start check (`running-an-epic.md`, step 1.4) stops the run on
      any other form, because `scripts/subagent/worktree.sh` takes a path or a directory and no glob>
  protected_edits:  # optional; only for protected files that a wide `dir/**` entry above reaches (see "Protected edits")
    - <exact file path>: <what changes in it>
  waive:            # optional; only for a path rule this subtask's paths reach and that does not hold for it (see "Path rules")
    <rule id>: <why the rule does not hold for this subtask>
  removes:          # required when the subtask removes or renames a name (see "Removed names"); left out when it removes none
    - name: "<a user-visible label, accessibility identifier, test tag, class name or file name>"
      kept:         # optional: files outside allowed_paths that keep the name, each with why
        - <exact file path>: <why it keeps the name>
  design: <UI subtasks: `design/<feature>/spec.md#<state-id>`, one or more, or "no design" (`design-folder`)>
  ui_risk: <none, or the reason why this subtask's own gate runs the UI tests (see "UI-risky subtasks")>
  acceptance:
    - <checkable statement>
  tier2: <the automated tests that cover the subtask's user-visible behavior, or the human
    check with its reason (`pr-workflow` Tier 2), or "none — <why>">
```

## A worked example of a plan

Moved word for word from `epic-orchestration`, `plan-format.md`, "Worked example: personal records on History".

The feature: History on both platforms shows the user's longest distance and fastest
average pace across saved activities.

````markdown
# Epic: Personal records on History

- **Slug:** personal-records
- **Integration branch:** feature/epic/personal-records
- **Goal:** Both History screens show a "Personal records" section (longest distance,
  fastest average pace) computed once in `domain` from `ActivityHistoryRepository`.
- **Out of scope:** persisting records;
  records per `ActivityType`; any change to Tracking or Route.
- **Approved by:** <human> on 2026-10-01

## Subtasks

```yaml
- id: S1
  title: Add GetPersonalRecordsUseCase and expose it to both platforms
  branch: feature/personal-records-shared
  skills: [tm-kmp-shared, tm-testing]
  depends_on: []
  allowed_paths:
    - domain/src/commonMain/kotlin/dev/roozbahani/trailmetrics/domain/model/PersonalRecords.kt
    - domain/src/commonMain/kotlin/dev/roozbahani/trailmetrics/domain/usecase/GetPersonalRecordsUseCase.kt
    - domain/src/commonTest/kotlin/dev/roozbahani/trailmetrics/domain/usecase/GetPersonalRecordsUseCaseTest.kt
    - data/src/commonMain/kotlin/dev/roozbahani/trailmetrics/data/di/UseCaseModule.kt
    - shared/src/iosMain/kotlin/dev/roozbahani/trailmetrics/shared/di/KoinHelper.kt
  acceptance:
    - PersonalRecords is a pure domain model; GetPersonalRecordsUseCase reads
      ActivityHistoryRepository and returns null fields when history is empty.
    - kotlin.test cases cover empty history, one activity, ties, and zero-distance
      activities, using the existing FakeActivityHistoryRepository.
    - Bound in useCaseModule; KoinHelper has a concrete getPersonalRecordsUseCase().
  tier2: none — no UI yet

- id: S2
  title: Show personal records on Android History
  branch: feature/personal-records-android
  skills: [tm-android, tm-testing]
  depends_on: [S1]
  allowed_paths:
    - androidApp/feature-history/**
  acceptance:
    - HistoryScreen shows the section above the list; hidden when there is no history.
    - The records are new HistoryState fields only; HistoryViewModel keeps its MVI
      shape (no new public method besides onAction).
    - HistoryUiModule gets the use case via Koin; ViewModel test covers both states.
  tier2: HistoryScreenTest (Compose UI, Robolectric): empty history → no section; two saved
    activities → values match. HistoryViewModelTest covers both states.

- id: S3
  title: Show personal records on iOS History
  branch: feature/personal-records-ios
  skills: [tm-ios]
  depends_on: [S1]
  allowed_paths:
    - iosApp/Packages/History/Sources/**
    - iosApp/Packages/History/Tests/**
  acceptance:
    - HistoryViewModel resolves the use case via a KoinHelper default-parameter init.
    - HistoryView shows the same section with the same empty-state rule as Android.
  tier2: Swift unit tests of HistoryViewModel in HistoryTests: empty history → no records;
    two saved activities → values match. Human check (the iOS UI-test target has no
    scenario for this screen yet): HistoryView hides the section with empty
    history and shows the values of two saved activities.
```

## Waves

- Wave 1: S1
- Wave 2: S2 ∥ S3   (disjoint: androidApp/feature-history/** vs iosApp/Packages/History/**;
  neither touches app/, TrailMetrics/, the xcodeproj or the shared layer)

## New permanent gate steps

none: no subtask adds a permanent gate step.

## Epic-level Tier 2

- The records are computed once, in `domain`: GetPersonalRecordsUseCaseTest runs on the
  Android host and the iOS simulator.
- Deleting the record-holding activity updates the section: a HistoryScreenTest case on
  Android, a HistoryViewModel unit test on iOS; on iOS the View's update is a human check
  (the iOS UI-test target has no scenario for this screen yet).
- Final smoke check: the same data on both platforms shows identical records and formatting.
````

A plan whose subtasks add permanent gate steps fills "New permanent gate steps" with their table and costs; this project's
worked example of that section is `docs/epics/neutral-workflow.md`, "What the new permanent steps cost".

Notes on the example: S2 and S3 don't need `androidApp/app/**` or `iosApp/TrailMetrics/**`
because History is already routed on both platforms. If a feature needed a new screen
route, that wiring would be a separate subtask after S2/S3, or it would go into exactly
one of them.
