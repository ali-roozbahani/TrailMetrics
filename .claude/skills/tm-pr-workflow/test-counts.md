# Test counts for the PR description

Read from `commits-push-pr.md`, "PR description". The rules are there; this file holds how the counts of Tier 1 are taken.

   - One count per module and test task: each KMP module per target (`domain`, `data`:
     `testAndroidHostTest` and `iosSimulatorArm64Test`; `shared` and `shared-uitest`:
     `iosSimulatorArm64Test`),
     each Android module's `testDebugUnitTest`.
   - A count is the `tests` attribute summed over the XML files in
     `<module>/build/test-results/<task>/` after the gate's `allTests test` run.
   - All counts at once:
     `for d in */build/test-results/*/ androidApp/*/build/test-results/*/; do echo "$d $(cat "$d"*.xml | grep -o '<testsuite [^>]* tests="[0-9]*"' | sed 's/.* tests="//; s/"//' | awk '{s+=$1} END {print s+0}')"; done`
   - **iOS.** The package tests and the UI tests run under `xcodebuild`, not Gradle, so their counts come from
     the gate's step logs (`~/agent-workspace/gate-logs/<run>/`, the path the gate prints on each step's line):
     - Package tests: one count per package the PR touches, from the `iOS package tests` log
       (`<nn>-iOS-package-tests.log`). A package's lines start at `--- <Package>: xcodebuild test`; its count is
       the number in the last `Executed <n> tests` line before its `** TEST SUCCEEDED **` (or `** TEST FAILED **`),
       which is the total of all its suites. All packages at once:
       `awk '/^--- .*: xcodebuild test$/ {p = $2; sub(/:$/, "", p)} /Executed [0-9]+ tests?,/ {n = $0; sub(/.*Executed /, "", n); sub(/ .*/, "", n)} /^\*\* TEST (SUCCEEDED|FAILED) \*\*/ {print p, n}' <log>`
     - UI tests: one count, for a PR that changes `iosApp/TrailMetricsUITests/`, from the `iOS UI tests` log
       (`<nn>-iOS-UI-tests.log`): the number in its last `Executed <n> tests` line,
       `awk '/Executed [0-9]+ tests?,/ {n = $0; sub(/.*Executed /, "", n); sub(/ .*/, "", n)} END {print n}' <log>`.
       A run of selected classes (the test-only scope, or `--ui-select` on an epic subtask) counts only those
       classes; Tier 1 says which classes it counted.
   - **Before.** A before count is the same count read from a gate run on the base, when one is at hand. Without
     one, it is the after count minus the tests the diff adds plus the tests it removes (Gradle: test functions;
     iOS: XCTest `func test...` methods), and Tier 1 says that it was derived from the diff.
   - A step the gate skipped (a `light` or `test-only` run, no iOS change) has no count: Tier 1 says the step was
     skipped instead of giving a number.
