# Comment style: survey of 2026-12-10

The owner's decision of 2026-12-10: a comment answers why, not what. It is written only when the code cannot say it
itself (the reason for a choice, a constraint, a workaround, a trap); a comment that repeats what the code does is not
wanted, in Kotlin and in Swift. The rule is in `tm-android` ("Comments (Kotlin)", `kotlin-conventions.md`) and `tm-ios`
("Comments (Swift)"), and the review checks it (`tm-pr-review`, item 19). This file records how the code's comments read
when the rule was made; the owner decided the same day to clean up the existing ones (last section).

## Counts (main at 246f4a2d)

The `.kt` and `.swift` files that git tracks under each area. A file counts as test code when its path has a test
source set (`test`, `androidTest`, `commonTest`, `iosTest`, `androidHostTest`, `Tests`, `TestSupport`), `UITests` or
`benchmark`; everything else, `androidApp/core-testing` included, as production. A `//` comment line is a line that
starts with `//` but not `///`, a SwiftLint directive, `MARK` or `TODO`. The first six lines of each file (Xcode's
header) are left out. A doc comment is a `/** */` block or a run of `///` lines. Code lines are the other non-blank
lines.

| Area | Kind | Files | Code lines | `//` comment lines | Doc comments (lines) |
|---|---|---|---|---|---|
| Android (`androidApp/`) | production | 50 | 4101 | 159 | 122 (370) |
| | test | 78 | 10701 | 266 | 177 (500) |
| Shared (`domain`, `data`, `core`, `shared`, `shared-uitest`) | production | 140 | 4099 | 159 | 267 (967) |
| | test | 102 | 9960 | 219 | 107 (264) |
| iOS (`iosApp/`) | production | 74 | 4457 | 271 | 245 (567) |
| | test | 117 | 7888 | 393 | 162 (360) |

## Classified samples

**`//` comments.** In each area, the production `//` blocks (a run of `//` lines counted once, by its first line;
Android 95, shared 75, iOS 92) were sampled with Python's `random.sample`, seed 20261210, 20 per area, and each was read
with the code under it.

| Area | Says why | Repeats what |
|---|---|---|
| Android | 17 | 3 |
| Shared | 19 | 1 |
| iOS | 20 | 0 |
| **All** | **56 of 60** | **4 of 60** |

**Doc comments.** In each area, 10 production doc comments (`androidApp/core-testing` left out here), same seed, each
read with its declaration. A doc comment that states a contract the signature cannot say (a result at its edges, a
precondition, a side effect, a lifetime) counts as needed.

| Area | Contract or reason | Repeats the declaration |
|---|---|---|
| Android | 10 | 0 |
| Shared | 8 | 2 |
| iOS | 9 | 1 |
| **All** | **27 of 30** | **3 of 30** |

## Examples

Says why (the kinds the rule keeps):

- A reason for a choice: `androidApp/feature-history/src/main/kotlin/dev/roozbahani/trailmetrics/feature/history/HistoryScreen.kt`,
  "One formatter per screen, not one per row and recomposition (tm-robustness P2)."
- A constraint: `data/src/androidMain/kotlin/dev/roozbahani/trailmetrics/data/tracking/RestoredNotification.kt`,
  "The tracking notification's Stop PendingIntent uses request code 0."
- A workaround: `androidApp/core-testing/src/main/kotlin/dev/roozbahani/trailmetrics/core/testing/FakeGoogleMap.kt`,
  "The setters reject null, so clear the private static field `zza` each factory keeps its delegate in."
- A trap: `iosApp/Packages/Route/Sources/Route/RouteViewModel.swift`, "Not a stored `let events` created once in
  init(): AsyncStream supports only one ..."
- A contract in a doc comment: `iosApp/Packages/Tracking/Sources/Tracking/NotificationCenterClient.swift`, "Asks for
  alert and sound; true when the user allows. A failed request is false, never thrown."

Repeats what (the kinds the rule stops):

- A section label: `androidApp/feature-history/src/main/kotlin/dev/roozbahani/trailmetrics/feature/history/HistoryScreen.kt`,
  "Route image snapshot".
- The next line in words: `androidApp/feature-tracking/src/main/kotlin/dev/roozbahani/trailmetrics/feature/tracking/TrackingViewModel.kt`,
  "Let the user retry."; the same file, "Nothing is saved or discarded; the user can tap Finish again."
- A field described by what it holds: `domain/src/commonMain/kotlin/dev/roozbahani/trailmetrics/domain/tracking/UnsavedSessionWarning.kt`, "Whether this session
  may no longer raise the warning ...".
- A doc comment that repeats its name: `shared-uitest/src/iosMain/kotlin/dev/roozbahani/trailmetrics/uitest/testsupport/SwiftTestSupport.kt`,
  "Cancels every coroutine launched in this scope." on `fun cancel()`; `data/src/commonMain/kotlin/dev/roozbahani/trailmetrics/data/local/database/WriteTransaction.kt`, "[WriteTransaction] on a
  Room database's writer connection." on `RoomWriteTransaction`.

## What the survey says about a cleanup

About 7% of the sampled `//` comments and 10% of the sampled doc comments repeat what the code says: at those rates,
about 18 of the 262 production `//` blocks and 63 of the 634 production doc comments (a sample of 90, so a rough
figure), each harmless. The survey did not recommend a cleanup pass (many
files for little gain). The owner decided on 2026-12-10 to clean up the existing comments anyway, area by area: #595
(Android production code), #596 (shared), #597 (iOS), #598 (tests on every platform) and their follow-ups. The counts
and examples above describe the code before that cleanup; some of the quoted examples were removed by it.
