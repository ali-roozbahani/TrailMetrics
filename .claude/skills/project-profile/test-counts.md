# Test counts of this project

Read from `pr-workflow`, `test-counts.md`. The rules are there; this file holds how this project's counts are taken, as it was
written before the method was made neutral (word for word).

From `pr-workflow`, `commits-push-pr.md`, "PR description", item 3:

3. **Tier 1**: the gate result on the pushed HEAD, which steps ran, and why the iOS steps
   were skipped if they were. It quotes the gate's last line as printed, `GATE_EXIT 0 HEAD <full sha>`, for the commit
   that is pushed: that line is what merge condition 6 reads (`scripts/queue/gate-evidence.sh`, `agent-loop`,
   `merge.md`). For test changes, include test counts before and after
   (Gradle: from `allTests` JUnit XML, not `./gradlew test`; iOS: from the gate's `xcodebuild` step logs),
   counted as `test-counts.md` says:
   - Report before and after for each module and iOS package the PR touches, and for the iOS UI tests when
     the PR changes them. No repo-wide total.

The counts:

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
       A change under `iosApp/TrailMetricsUITests/` makes the gate's decision `full`, so the UI suite runs whole,
       except on an epic subtask, which runs no UI suite when its plan says `ui_risk: none`, and where `--ui-select` selects classes (a changed class and the lists of the changed features): that count covers
       those classes and no others, and Tier 1 says which classes it counted. A `test-only` run runs no UI suite.
   - **Before.** A before count is the same count read from a gate run on the base, when one is at hand. Without
     one, it is the after count minus the tests the diff adds plus the tests it removes (Gradle: test functions;
     iOS: XCTest `func test...` methods), and Tier 1 says that it was derived from the diff.
   - A step the gate skipped has no count: Tier 1 says the step was skipped instead of giving a number. A `light`
     run skips both iOS test steps; a `test-only` run skips the UI suites and runs the package tests of the packages
     it names and no others; a diff with no iOS change skips both.
