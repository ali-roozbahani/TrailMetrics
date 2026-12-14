#!/usr/bin/env bash
# Change classification: does a diff need the full CI and gate run, or only the checks that
# always run (board, protected paths, scripts index, script self-tests, Kover floors, Room schema,
# design tokens)?
# A diff is `light` when none of its files can affect the Android or iOS build or their tests: docs,
# the design files under design/ except design/tokens.json, skills and agent files, CODEOWNERS and the
# reviewer's workflow, and the tooling scripts under scripts/ that no app job runs. This script is the
# one place that decides it. CI's plan job calls it with --github, scripts/pre-push-check.sh with --base.
#
#   scripts/classify-changes.sh --base <ref>       files of `git diff --no-renames <ref> HEAD`
#   scripts/classify-changes.sh --files <path>...  classify the given paths instead
#   scripts/classify-changes.sh --github           CI: `pull_request` classifies the diff from
#                                                  PR_BASE_SHA to HEAD, and a `push` (to main) the
#                                                  diff from PUSH_BEFORE_SHA (`github.event.before`)
#                                                  to HEAD, each base fetched if missing by
#                                                  scripts/ci/pr-base.sh, with the same rules; a
#                                                  force push (PUSH_FORCED=true), a push without a
#                                                  usable before commit, workflow_dispatch and an
#                                                  epic PR (below) are always full. A full diff
#                                                  then gets its CI platform (below). Writes
#                                                  `decision=<light|android|ios|full>` to
#                                                  $GITHUB_OUTPUT and the result to
#                                                  $GITHUB_STEP_SUMMARY.
#   scripts/classify-changes.sh --self-test        run the fixtures in scripts/classify-changes-fixtures/
#   --ci           (before --base or --files) classify as CI does: the gate-only scripts are light
#   --ui-scope     (before --base or --files) print which platform's UI tests the diff needs, instead of
#                  light or full (see "UI scope" below)
#   --ci-platform  (before --base or --files) print which platform's CI build job the diff needs, instead of
#                  light or full, as --github reads it (see "CI platform" below); implies --ci
#   --test-scope   (before --base or --files) print whether every changed file is a test source and which tests
#                  then run, instead of light or full (see "Test scope" below); not with --ui-scope or --github
#   --ui-select    (before --base or --files) print which iOS UI-test classes an epic subtask's diff maps to, instead
#                  of light or full (see "iOS UI selection" below); not with --ui-scope, --test-scope or --github
#   --root <dir>   (first) run git in another repository (used by the fixtures)
#
# --base compares two trees (`<ref>` and HEAD), so <ref> is the merge-base (the gate) or the
# PR's base SHA (CI, where HEAD is the PR's merge commit). --no-renames lists both paths of a
# rename, so a source file renamed into docs/ still counts as source.
#
# Output (read by the callers, keep it stable): the first line is `light` or `full`. For
# `light`, one line per file as `<file>  (<allowlist entry>)`. For `full`, one line per file
# that made it full as `<file>  (not on the allowlist)`, `<file>  (heavy script: <entry>)` or
# `<file>  (heavy file: <entry>)`, or one line `(no file list: <reason>)`.
# Exit 0 for both; exit 2 for a usage error, for a --github run that could not write its output, and
# for a --github run in which scripts/check-heavy-scripts.sh failed (stdout still starts with `full`,
# the decision written is `full`, and the CI step fails).
#
# Fail safe: `light` only when the file list was computed without an error, is not empty, every
# file in it matches an allowlist entry and none matches a heavy-script or heavy-file entry. Anything else is
# `full`. Callers treat anything but exit 0 with a first line of exactly `light` as `full` too.
#
# Scripts. `scripts/**` is on the allowlist, so a change to a tooling script is light, except the
# scripts on HEAVY_SCRIPTS below: those that the Android or iOS jobs, Gradle, the Xcode project or the
# gate's build steps start (directly or through another heavy script), that decide this very
# classification, or whose self-test runs only in the iOS job. A heavy entry wins over the
# allowlist. `scripts/check-heavy-scripts.sh` fails when something that those steps start is not on the
# list, so a script added later is not missed silently; `--github` runs it first (below).
#
# Design. `design/**` is on the allowlist: a feature's spec.md and index.html are read by people, not by a build. The
# exception is design/tokens.json, on HEAVY_FILES below: the colors of both apps come from it, so a change of it is full
# for the gate and for CI, with both platforms' UI tests and both build jobs (owner decision of 2026-12-12). A heavy file wins
# over the allowlist, as a heavy script does. That the code has the file's colors is checked in every run, light ones
# too, by scripts/check-design-tokens.sh.
#
# Gate or CI. A script can be one that only the local gate runs. GATE_ONLY_HEAVY_SCRIPTS names those:
# full for the gate (`--base`, `--files`: the default, the stricter reading) and light for CI (`--github`, or `--ci` with `--base`/`--files`), where no Android or iOS job
# runs them and their self-tests run in the always-run `tooling` job. The reading is chosen by the caller,
# never by the diff, and an error or an unknown mode is the stricter one.
#
# UI scope (`--ui-scope`, read by the gate). The first line is `ui-scope: <android|ios|both|none>`, then one line per
# file as `<file>  (<scope>)`. The map, per file (a diff's scope is the union):
#   a file that is light (on the allowlist, not a heavy script or file): none (docs, design/, skills, tooling scripts), except
#     scripts/android-ui-tests.sh and scripts/ios-ui-tests.sh, the UI tests' runners: android and ios
#   androidApp/**: android;   iosApp/** and shared-uitest/**: ios
#   .github/workflows/*.yml and *.yaml: none. A workflow cannot change what the local UI tests do; the light or
#     full decision of such a file is the same as before (ci.yml is `full`), and a secrets reference is the
#     workflow guard's business (scripts/check-workflow-guard.sh), not the UI scope's
#   the coverage floor files, config/kover-floors.properties and config/ios-package-coverage-floors.properties: none. A
#     floor changes no app, so no UI test can see it; the decision stays full, so the tests and the coverage checks run
#     (owner decision of 2026-12-12, W2 of docs/epics/workflow-speed-and-rules.md)
#   everything else: both. That is domain/, data/, core/, shared/, the root Gradle files and the version catalog,
#   design/tokens.json (a heavy file), and, failing safe, any heavy script, the gate's own scripts and any path not
#   mentioned here.
# A diff whose file list cannot be read exactly (the cases that make the classification `(no file list: ...)`)
# is `both`. Callers treat anything but a first line of exactly one of the four values as `both`.
#
# CI platform (`--ci-platform`, and `--github` for a full diff; owner decision of 2026-12-08, task ci-platform-scope). The
# first line is `ci-platform: <android|ios|both|none>`, then one line per file as `<file>  (<scope>)`. It decides
# which of CI's two build jobs a full push of main needs: `--github` writes `decision=android` (only the Android job
# runs), `decision=ios` (only the iOS job) or `decision=full` (both) for `android`, `ios` and `both`. The map, per
# file, the first that matches (a diff's scope is the union), read as CI reads the classification (`--ci`):
#   a heavy script: both (a build step runs it); design/tokens.json, a heavy file: both (both apps' colors come from it)
#   a file that is light (on the allowlist): none
#   androidApp/**/*.gradle.kts, androidApp/**/*.gradle, androidApp/**/gradle.properties: both (Gradle build files:
#     the iOS job's Gradle configures every module, so they can break it)
#   androidApp/**: android
#   iosApp/**: ios (no Android step reads it)
#   everything else: both. That is domain/, data/, core/, shared/, shared-uitest/ (a Gradle module the Android job
#     lints and tests, unlike the UI scope's ios), the root Gradle files, gradle/**, .github/workflows/** and any path
#     not mentioned here.
# `--github` prints the first line of this answer after its own result lines (whose first line stays light or full).
# Fail safe as the other modes: a diff whose file list cannot be read exactly is `both`, and `--github` writes
# `full` for any answer but exactly `ci-platform: android` or `ci-platform: ios`. workflow_dispatch, an epic PR, a
# force push, a push without a usable before commit and a failed heavy-scripts check stay `full` without a platform.
#
# Test scope (`--test-scope`, read by the gate when the decision is not light; owner decision D6 of
# docs/epics/gate-speed-and-live-activity-flake.md). The first line is `test-only` or `full`.
#   test-only: every changed file is a test source. Then one line per Gradle task to run, `gradle: <task>`, and one
#     line per iOS package whose tests run, `ios: <package>` (each once, in the order of the diff), then one line per
#     file as `<file>  (<rule>)`. The gate runs those tests, with SwiftLint, detekt, koverVerify and, when there is a
#     `gradle:` line, Android lint; it skips the production framework, the iOS build, assembleDebug and the UI suites
#     (it still builds the test-only framework variant that the iOS package tests link).
#   full: one line per file as `<file>  (<rule>)`, or one line `(no file list: <reason>)`.
# The rules, per file, the first that matches:
#   */src/androidTest/**, */src/androidDeviceTest/**, */src/androidInstrumentedTest/**: full (instrumented tests: the
#     UI suite runs; D6's androidTest exception)
#   shared-uitest/**: full (D6's exception: the full iOS scope, that is the full gate)
#   androidApp/core-testing/**: test-only, `gradle: test` (D6's exception: the module is a `testImplementation`
#     dependency only, so its dependents' tests run; the root `test` runs the unit tests of every Android module,
#     whichever of them depends on it now or later)
#   iosApp/Packages/TestSupport/**: test-only, `ios: History`, `ios: Route`, `ios: Tracking` (D6's exception)
#   iosApp/Packages/<P>/Tests/**: test-only, `ios: <P>`
#   androidApp/{app,core-ui,feature-route,feature-tracking,feature-history}/src/test/**: test-only,
#     `gradle: :androidApp:<module>:test`
#   {domain,core,data,shared}/src/<set>/** with <set> one of KMP_TEST_SOURCE_SETS: test-only,
#     `gradle: :<module>:allTests` and `gradle: :<module>:testAndroidHostTest`
#   anything else: full (a path in no rule: production code, docs, scripts, iosApp/TrailMetricsUITests/**, a module
#     or a source set not named here)
# A diff is test-only only when every file is; one file that is not makes it full (a mixed diff). Fail safe as the
# light/full decision: an error, an unreadable or empty list, or a bad entry is `full`. Callers treat anything but
# exit 0 with a first line of exactly `test-only` and at least one `gradle:` or `ios:` line as `full`.
#
# iOS UI selection (`--ui-select`, read by the gate for an epic subtask only, when the iOS UI suite runs anyway; owner
# decision D7 of docs/epics/gate-speed-and-live-activity-flake.md). The first line is `select` or `full`.
#   select: every changed file maps to a feature. Then one line per iOS UI-test class to run,
#     `class: TrailMetricsUITests/<Class>` (AccessibilityAuditUITests and LaunchUITests first, in every selection, then
#     the classes of Route, Tracking and History, in that order, each once), then one line per file as `<file>  (<rule>)`.
#   full: one line per file as `<file>  (<rule>)`, or one line `(no file list: <reason>)`, or, when every file maps but
#     the map does not match HEAD's UI-test sources, a line `(no selection: <reason>)` before the file lines.
# The map, per file:
#   iosApp/Packages/Route/**: the classes in iosApp/TrailMetricsUITests/Route/ (UI_SELECT_ROUTE)
#   iosApp/Packages/Tracking/**: the classes in iosApp/TrailMetricsUITests/Tracking/ (UI_SELECT_TRACKING)
#   iosApp/Packages/History/**: DetailsDeleteTwiceUITests and DetailsFailedDeleteUITests (UI_SELECT_HISTORY)
#   anything else: no map entry, the full suite (DesignSystem, SharedKit, TestSupport, the app target iosApp/TrailMetrics/**,
#     the UI-test sources themselves, shared Kotlin, androidApp/**, docs, scripts: any path not named here)
# Two mapped packages select the union of their classes; a mapped and an unmapped path (a mixed diff) is `full`.
# LaunchPerformanceTests is never selected (scripts/ios-ui-tests.sh leaves it out of the full suite too). There is no
# Android selection: the Android UI suite is never narrowed. The class lists are written below, not read from the
# folders, so a reviewer sees what a selection runs; before it answers `select`, the classifier checks them against
# HEAD's tree: every listed class file is there and declares its class, and the Route/, Tracking/ and Details* class
# files of a selected feature are exactly the listed ones. A class added, renamed or removed without this list is a
# `full` answer with its reason (fail safe), never a class left out. Fail safe as the other modes: an error, an
# unreadable or empty list is `full`. Callers treat anything but exit 0 with a first line of exactly `select` and well
# formed `class:` lines (AccessibilityAuditUITests and LaunchUITests among them) as `full`.
#
# Bash 3.2 (macOS /bin/bash) compatible; needs nothing but git.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# The allowlist of changes that cannot affect the builds. Each entry has one of three forms, compared literally (no glob,
# no substring):
#   <dir>/**   every path that starts with `<dir>/`
#   *<suffix>  every path whose file name (after the last `/`) ends with <suffix>, at any depth
#   <path>     exactly that path
ALLOWLIST=(
    'docs/**'
    'design/**'
    '*.md'
    'BOARD.md'
    '.claude/**'
    '.github/CODEOWNERS'
    'scripts/**'
)

# The scripts that stay full although scripts/** is allowlisted (same three forms), for the gate and for CI.
# Why each is here (what CI's Android and iOS jobs run or depend on):
#   build-kmp-framework.sh   run by the Xcode project's build phases and scheme pre-actions, by CI's iOS jobs
#                            and by the gate's iOS steps; it runs check-variant-api.sh
#   check-variant-api.sh     run by build-kmp-framework.sh --variant uitest (its fixtures are read only by its
#                            --self-test, a `tooling` self-test: light)
#   check-production-framework.sh   a step of CI's iOS job; its self-test runs only there (group macos)
#   check-swift-api.sh              a step of CI's iOS job (the Swift-visible API dump); its self-test runs in tooling
#   check-no-analytics-linked.sh    a step of CI's Android and iOS jobs and of the gate's full and iOS steps
#                            (self-test: tooling)
#   check-room-schema.*      `--check-export-fresh` is a step after the Android build, in CI and the gate
#   check-ios-coverage.sh, .py   `--results` is a step of CI's iOS job and of the gate's iOS steps, after the package
#                            tests (its fixtures are read only by its --self-test, a `tooling` self-test: light)
#   check-localized-strings.*, check-optional-try.*   SwiftLint rules; their self-tests run only in
#                            CI's iOS job (group ios-swiftlint)
#   swiftlint-pin.sh         CI's iOS job installs and checks SwiftLint with it, the gate's iOS steps check the
#                            version with it; its self-test is a `tooling` one (light)
#   run-limited.sh           the time limit of the gate's UI-test steps and of each iOS package's tests in CI's iOS job
#                            (self-test: tooling)
#   classify-changes.sh      CI's plan job runs it and its decision gates the Android and iOS jobs; also the
#                            gate's (a wrong list would make everything light). Its fixtures are read only by its
#                            --self-test, a `tooling` self-test: light
#   lib/**                   the reader of the project's settings, config/workflow/. This classifier takes its own rules
#                            through it from S3 of docs/epics/neutral-workflow.md on, in CI's plan job too, which is why
#                            it is not gate-only; its self-test is a `tooling` one
#   ci/**                    pr-base.sh, which the classification and CI's base-comparing steps use
#   checks/self-tests.sh, checks/self-tests.list, checks/self-tests-fixtures/**   what the iOS job runs: the
#                            runner and the list of the groups it runs. The tooling list and scripts-index.sh
#                            are light: only the always-run jobs and the gate read them
#   check-heavy-scripts.*    the check that keeps this list complete; `--github` (CI's plan job) runs it
# Keep the list in step with what runs: scripts/check-heavy-scripts.sh checks it.
HEAVY_SCRIPTS=(
    'scripts/build-kmp-framework.sh'
    'scripts/check-variant-api.sh'
    'scripts/check-production-framework.sh'
    'scripts/check-swift-api.sh'
    'scripts/check-no-analytics-linked.sh'
    'scripts/check-room-schema.sh'
    'scripts/check-room-schema.py'
    'scripts/check-ios-coverage.sh'
    'scripts/check-ios-coverage.py'
    'scripts/check-localized-strings.sh'
    'scripts/check-localized-strings-fixtures/**'
    'scripts/check-optional-try.sh'
    'scripts/check-optional-try-fixtures/**'
    'scripts/swiftlint-pin.sh'
    'scripts/run-limited.sh'
    'scripts/classify-changes.sh'
    'scripts/lib/**'
    'scripts/ci/**'
    'scripts/checks/self-tests.sh'
    'scripts/checks/self-tests.list'
    'scripts/checks/self-tests-fixtures/**'
    'scripts/check-heavy-scripts.sh'
    'scripts/check-heavy-scripts.py'
)

# The scripts that only the local gate runs: full when the gate classifies (CLASSIFY_FOR=gate, the default),
# light when CI does (CLASSIFY_FOR=ci). No step of .github/workflows/ci.yml, no Xcode build phase and no
# Gradle file runs them, and their self-tests are in scripts/checks/self-tests-tooling.list (run by CI's
# `tooling` job in every run, and by the gate in every run). For the gate they stay full so that a change to
# them is exercised by running the gate in full.
#   pre-push-check.sh        the gate itself (CI's tooling self-tests that read it run in every run)
#   heavy-run.sh             the gate starts itself under it and Gradle runs go through it (self-test: tooling)
#   filter-xcode-log.sh, scrub-env.sh   the gate's xcodebuild steps and its environment (self-tests: tooling)
#   android-ui-tests.sh, ios-ui-tests.sh   the gate's UI test steps (the gate runs them; their self-tests of the
#                            device log keep and the simulator log capture: tooling)
#   ui-flake.sh              the gate records every UI-test step with it (self-test: tooling)
#   check-ui-emulator-free.sh   the gate's check for a stray UI-test emulator before its long steps (self-test: tooling)
# scripts/check-heavy-scripts.sh fails when a CI step, Gradle or the Xcode project runs one of these.
GATE_ONLY_HEAVY_SCRIPTS=(
    'scripts/pre-push-check.sh'
    'scripts/heavy-run.sh'
    'scripts/filter-xcode-log.sh'
    'scripts/scrub-env.sh'
    'scripts/android-ui-tests.sh'
    'scripts/ios-ui-tests.sh'
    'scripts/ui-flake.sh'
    'scripts/check-ui-emulator-free.sh'
)

# The files that stay full although the allowlist has their folder (same three forms), for the gate and for CI.
#   design/tokens.json       the source of both apps' colors (see "Design" in the header)
HEAVY_FILES=(
    'design/tokens.json'
)

# Who is classifying: `gate` (the default: the local gate, --files, --base) or `ci` (--github, or --ci).
CLASSIFY_FOR=gate

# `--ui-scope`: classify_list prints the UI scope instead of the light/full decision (see "UI scope").
UI_SCOPE_MODE=0

# The UI scope of one path: $1 the path, $2 the heavy-script or heavy-file entry it matched (or ""), $3 the allowlist entry
# it matched (or ""). Prints android, ios, both or none.
ui_scope_of_path() {
    case "$1" in
        scripts/android-ui-tests.sh) echo android; return ;;
        scripts/ios-ui-tests.sh) echo ios; return ;;
        config/kover-floors.properties | config/ios-package-coverage-floors.properties) echo none; return ;;
    esac
    if [ -z "$2" ] && [ -n "$3" ]; then
        echo none
        return
    fi
    # A workflow file directly under .github/workflows/ cannot change
    # what the local UI tests do: CI is not part of them. Its light or full decision is not touched; only this answer
    # is. A `case` pattern's `*` also matches `/`, so the folder is tested first: a file in a subfolder stays `both`.
    local workflow_rest="${1#.github/workflows/}"
    if [ "$workflow_rest" != "$1" ] && [ "${workflow_rest#*/}" = "$workflow_rest" ]; then
        case "$workflow_rest" in
            *.yml | *.yaml) echo none; return ;;
        esac
    fi
    case "$1" in
        androidApp/*) echo android ;;
        iosApp/* | shared-uitest/*) echo ios ;;
        *) echo both ;;
    esac
}

# `--ci-platform`: classify_list prints the CI platform instead of the light/full decision (see "CI platform").
CI_PLATFORM_MODE=0

# The CI platform of one path: $1 the path, $2 the heavy-script or heavy-file entry it matched (or ""), $3 the allowlist entry
# it matched (or ""). Prints android, ios, both or none.
ci_platform_of_path() {
    if [ -n "$2" ]; then
        echo both
        return
    fi
    if [ -n "$3" ]; then
        echo none
        return
    fi
    case "$1" in
        androidApp/*.gradle.kts | androidApp/*.gradle | androidApp/*/gradle.properties | androidApp/gradle.properties) echo both ;;
        androidApp/*) echo android ;;
        iosApp/*) echo ios ;;
        *) echo both ;;
    esac
}

# `--test-scope`: classify_list prints the test scope instead of the light/full decision (see "Test scope").
TEST_SCOPE_MODE=0

# The Gradle modules whose unit tests `src/test/**` holds (com.android.application and com.android.library modules;
# androidApp/benchmark has none, androidApp/core-testing is an exception of its own).
ANDROID_TEST_MODULES=(
    'androidApp/app'
    'androidApp/core-ui'
    'androidApp/feature-route'
    'androidApp/feature-tracking'
    'androidApp/feature-history'
)
# The Kotlin Multiplatform modules with an Android host-test target (`withHostTestBuilder`), so both `allTests`
# (every target's tests, iOS simulator included) and `testAndroidHostTest` exist. shared-uitest is an exception.
KMP_TEST_MODULES=(
    'domain'
    'core'
    'data'
    'shared'
)
# Their test source sets. Device-test source sets are not on it: they are instrumented tests (full).
KMP_TEST_SOURCE_SETS=(
    'commonTest'
    'iosTest'
    'iosArm64Test'
    'iosSimulatorArm64Test'
    'appleTest'
    'nativeTest'
    'androidHostTest'
)

# The test scope of one path. Sets TS_GRADLE (Gradle tasks, space-separated), TS_IOS (iOS packages, space-separated)
# and TS_RULE (the rule, for the output line). Both lists empty: the path is not a test source (full).
test_scope_of_path() {
    local path="$1" module set rest package after
    TS_GRADLE=""
    TS_IOS=""
    TS_RULE="in no test-only rule"
    case "$path" in
        */src/androidTest/?* | */src/androidDeviceTest/?* | */src/androidInstrumentedTest/?*)
            TS_RULE="instrumented test source: the UI suite runs, full"
            return
            ;;
        shared-uitest/?*)
            TS_RULE="shared-uitest: the full iOS scope runs, full"
            return
            ;;
        androidApp/core-testing/?*)
            TS_GRADLE="test"
            TS_RULE="core-testing, a testImplementation dependency: its dependents' tests (gradle test)"
            return
            ;;
        iosApp/Packages/TestSupport/?*)
            TS_IOS="History Route Tracking"
            TS_RULE="TestSupport: the tests of History, Route and Tracking"
            return
            ;;
        iosApp/Packages/?*/Tests/?*)
            rest="${path#iosApp/Packages/}"
            package="${rest%%/*}"
            after="${rest#*/}"
            case "$after" in
                Tests/?*)
                    case "$package" in
                        *[!A-Za-z0-9_-]*) ;;
                        *)
                            TS_IOS="$package"
                            TS_RULE="test source of the iOS package $package"
                            ;;
                    esac
                    ;;
            esac
            return
            ;;
    esac
    for module in "${ANDROID_TEST_MODULES[@]}"; do
        case "$path" in
            "$module/src/test/"?*)
                TS_GRADLE=":${module//\//:}:test"
                TS_RULE="test source of :${module//\//:}"
                return
                ;;
        esac
    done
    for module in "${KMP_TEST_MODULES[@]}"; do
        for set in "${KMP_TEST_SOURCE_SETS[@]}"; do
            case "$path" in
                "$module/src/$set/"?*)
                    TS_GRADLE=":$module:allTests :$module:testAndroidHostTest"
                    TS_RULE="KMP test source ($set) of :$module"
                    return
                    ;;
            esac
        done
    done
}

# Prints the list $1 (words, each followed by one space) with the words of $2 appended that it does not hold yet.
test_scope_union() {
    local list="$1" word
    for word in $2; do
        case " $list" in
            *" $word "*) ;;
            *) list="$list$word " ;;
        esac
    done
    printf '%s' "$list"
}

# `--ui-select`: classify_list prints the iOS UI selection instead of the light/full decision (see "iOS UI selection").
UI_SELECT_MODE=0
# The UI-test target's folder; each entry below is a class file under it, without `.swift`, whose class has the
# file's name.
UI_SELECT_DIR='iosApp/TrailMetricsUITests'
UI_SELECT_ALWAYS=(
    'Accessibility/AccessibilityAuditUITests'
    'LaunchUITests'
)
UI_SELECT_ROUTE=(
    'Route/LocationDisclosureUITests'
    'Route/PrivacyPolicyLinkUITests'
    'Route/RouteGenerateThenResetUITests'
    'Route/RouteGenerateTwiceUITests'
    'Route/RouteMapLongPressUITests'
    'Route/RouteNoConnectionRetryUITests'
    'Route/RoutePlanRelaunchUITests'
    'Route/ThemeChoiceUITests'
)
UI_SELECT_TRACKING=(
    'Tracking/AverageSpeedUITests'
    'Tracking/ElapsedTimeTicksUITests'
    'Tracking/FinishedSessionDiscardUITests'
    'Tracking/LiveActivityStopUITests'
    'Tracking/MetricsFollowTheLocaleUITests'
    'Tracking/RestoredSessionOfferUITests'
    'Tracking/SessionEndedNotificationUITests'
    'Tracking/StartWaitsForRestoreUITests'
    'Tracking/TrackingFinishTwiceUITests'
    'Tracking/TrackingSessionNotSavedUITests'
    'Tracking/TrackingSessionNotSavedWithErrorUITests'
    'Tracking/TrackingStopConfirmsUITests'
)
UI_SELECT_HISTORY=(
    'DetailsDeleteTwiceUITests'
    'DetailsFailedDeleteUITests'
)

# The feature a path maps to (Route, Tracking or History), or nothing (no map entry).
ui_select_feature_of_path() {
    case "$1" in
        iosApp/Packages/Route/?*) echo Route ;;
        iosApp/Packages/Tracking/?*) echo Tracking ;;
        iosApp/Packages/History/?*) echo History ;;
    esac
}

# The map's entries of `always` or a feature, one per line.
ui_select_entries() {
    case "$1" in
        always) printf '%s\n' "${UI_SELECT_ALWAYS[@]}" ;;
        Route) printf '%s\n' "${UI_SELECT_ROUTE[@]}" ;;
        Tracking) printf '%s\n' "${UI_SELECT_TRACKING[@]}" ;;
        History) printf '%s\n' "${UI_SELECT_HISTORY[@]}" ;;
    esac
}

# The rule of a mapped path, for its output line.
ui_select_rule() {
    case "$1" in
        Route) echo "Route: the classes in $UI_SELECT_DIR/Route/" ;;
        Tracking) echo "Tracking: the classes in $UI_SELECT_DIR/Tracking/" ;;
        History) echo "History: the two Details* classes" ;;
    esac
}

# ui_select_check_tree <feature>...: returns 0 when the map of `always` and of each feature matches HEAD's tree in
# $ROOT: every entry's file is there and declares its class, and the class files of the feature's folder (Route/,
# Tracking/, the Details* files of the target's top level) are exactly its entries. Otherwise prints why and returns 1.
ui_select_check_tree() {
    local tree feature entry path name content want got re
    tree="$(git -C "$ROOT" ls-tree -r --name-only HEAD -- "$UI_SELECT_DIR/" 2>/dev/null)" \
        || { echo "cannot list $UI_SELECT_DIR/ in HEAD"; return 1; }
    for feature in always "$@"; do
        for entry in $(ui_select_entries "$feature"); do
            path="$UI_SELECT_DIR/$entry.swift"
            name="${entry##*/}"
            case $'\n'"$tree"$'\n' in
                *$'\n'"$path"$'\n'*) ;;
                *) echo "$path is not in HEAD"; return 1 ;;
            esac
            content="$(git -C "$ROOT" show "HEAD:$path" 2>/dev/null)" || { echo "cannot read $path in HEAD"; return 1; }
            re="(^|[^A-Za-z0-9_])class[[:space:]]+$name([^A-Za-z0-9_]|\$)"
            if ! [[ "$content" =~ $re ]]; then
                echo "$path does not declare class $name"
                return 1
            fi
        done
        case "$feature" in
            Route | Tracking)
                got="$(printf '%s\n' "$tree" | sed -n "s#^$UI_SELECT_DIR/\\($feature/[^/]*UITests\\)\\.swift\$#\\1#p" | sort)"
                ;;
            History)
                got="$(printf '%s\n' "$tree" | sed -n "s#^$UI_SELECT_DIR/\\(Details[^/]*UITests\\)\\.swift\$#\\1#p" | sort)"
                ;;
            *) continue ;;
        esac
        want="$(ui_select_entries "$feature" | sort)"
        if [ "$got" != "$want" ]; then
            echo "the map of $feature is out of date: HEAD has [$(printf '%s' "$got" | tr '\n' ' ')], the map [$(printf '%s' "$want" | tr '\n' ' ')]"
            return 1
        fi
    done
    return 0
}

# Prints the result of a diff whose features are $1 (words, each followed by one space; empty: none) and whose file
# lines are $2, when $3 is 0 (every file mapped); else `full` with the file lines.
ui_select_result() {
    local features="$1" lines="$2" unmapped="$3" reason feature entry
    if [ "$unmapped" -ne 0 ] || [ -z "$features" ]; then
        printf 'full\n%s' "$lines"
        return
    fi
    # shellcheck disable=SC2086 # one word per feature
    if ! reason="$(ui_select_check_tree $features)"; then
        printf 'full\n(no selection: %s)\n%s' "$reason" "$lines"
        return
    fi
    printf 'select\n'
    for feature in always Route Tracking History; do
        case "always $features" in
            *"$feature "*) ;;
            *) continue ;;
        esac
        for entry in $(ui_select_entries "$feature"); do
            printf 'class: TrailMetricsUITests/%s\n' "${entry##*/}"
        done
    done
    printf '%s' "$lines"
}

# Returns 0 when path $2 matches allowlist entry $1, 1 when it does not, 2 when the entry has
# none of the three forms.
entry_matches() {
    local entry="$1" path="$2" prefix suffix name
    case "$entry" in
        *'/**')
            prefix="${entry%'**'}"
            case "$prefix" in /* | *'*'* | *'?'* | *'['*) return 2 ;; esac
            [ "${#path}" -gt "${#prefix}" ] && [ "${path:0:${#prefix}}" = "$prefix" ]
            ;;
        '*'*)
            suffix="${entry#'*'}"
            case "$suffix" in '' | */* | *'*'* | *'?'* | *'['*) return 2 ;; esac
            name="${path##*/}"
            [ "${#name}" -ge "${#suffix}" ] && [ "${name:$((${#name} - ${#suffix}))}" = "$suffix" ]
            ;;
        '' | /* | *'*'* | *'?'* | *'['*)
            return 2
            ;;
        *)
            [ "$path" = "$entry" ]
            ;;
    esac
}

# Classifies the NUL-separated paths in file $1 and prints the result (format in the header).
classify_list() {
    local list="$1" path entry matched rc count=0 light_lines="" full_lines="" heavy heavy_kind
    local ui_lines="" ui_android=0 ui_ios=0 ui_one ui_result
    local cp_lines="" cp_android=0 cp_ios=0 cp_one cp_result
    local ts_lines="" ts_gradle="" ts_ios="" ts_not_test=0 word
    local us_lines="" us_features="" us_unmapped=0 us_feature
    for entry in "${HEAVY_SCRIPTS[@]}" "${GATE_ONLY_HEAVY_SCRIPTS[@]}"; do
        entry_matches "$entry" "x"
        if [ $? -eq 2 ]; then
            printf 'full\n(no file list: heavy-script entry %s has no supported form)\n' "$entry"
            return 0
        fi
    done
    for entry in "${HEAVY_FILES[@]}"; do
        entry_matches "$entry" "x"
        if [ $? -eq 2 ]; then
            printf 'full\n(no file list: heavy-file entry %s has no supported form)\n' "$entry"
            return 0
        fi
    done
    for entry in "${ALLOWLIST[@]}"; do
        entry_matches "$entry" "x"
        if [ $? -eq 2 ]; then
            printf 'full\n(no file list: allowlist entry %s has no supported form)\n' "$entry"
            return 0
        fi
    done
    while IFS= read -r -d '' path; do
        count=$((count + 1))
        matched=""
        heavy=""
        heavy_kind="heavy script"
        for entry in "${HEAVY_SCRIPTS[@]}"; do
            entry_matches "$entry" "$path"
            if [ $? -eq 0 ]; then
                heavy="$entry"
                break
            fi
        done
        if [ -z "$heavy" ] && [ "$CLASSIFY_FOR" != ci ]; then
            for entry in "${GATE_ONLY_HEAVY_SCRIPTS[@]}"; do
                entry_matches "$entry" "$path"
                if [ $? -eq 0 ]; then
                    heavy="$entry"
                    break
                fi
            done
        fi
        if [ -z "$heavy" ]; then
            for entry in "${HEAVY_FILES[@]}"; do
                entry_matches "$entry" "$path"
                if [ $? -eq 0 ]; then
                    heavy="$entry"
                    heavy_kind="heavy file"
                    break
                fi
            done
        fi
        if [ -z "$heavy" ]; then
            for entry in "${ALLOWLIST[@]}"; do
                entry_matches "$entry" "$path"
                rc=$?
                if [ "$rc" -eq 0 ]; then
                    matched="$entry"
                    break
                fi
            done
        fi
        if [ "$UI_SCOPE_MODE" -eq 1 ]; then
            ui_one="$(ui_scope_of_path "$path" "$heavy" "$matched")"
            ui_lines="$ui_lines$path  ($ui_one)"$'\n'
            case "$ui_one" in
                android) ui_android=1 ;;
                ios) ui_ios=1 ;;
                both) ui_android=1; ui_ios=1 ;;
            esac
        fi
        if [ "$CI_PLATFORM_MODE" -eq 1 ]; then
            cp_one="$(ci_platform_of_path "$path" "$heavy" "$matched")"
            cp_lines="$cp_lines$path  ($cp_one)"$'\n'
            case "$cp_one" in
                android) cp_android=1 ;;
                ios) cp_ios=1 ;;
                both) cp_android=1; cp_ios=1 ;;
            esac
        fi
        if [ "$TEST_SCOPE_MODE" -eq 1 ]; then
            test_scope_of_path "$path"
            ts_lines="$ts_lines$path  ($TS_RULE)"$'\n'
            if [ -z "$TS_GRADLE" ] && [ -z "$TS_IOS" ]; then
                ts_not_test=1
            fi
            ts_gradle="$(test_scope_union "$ts_gradle" "$TS_GRADLE")"
            ts_ios="$(test_scope_union "$ts_ios" "$TS_IOS")"
        fi
        if [ "$UI_SELECT_MODE" -eq 1 ]; then
            us_feature="$(ui_select_feature_of_path "$path")"
            if [ -n "$us_feature" ]; then
                us_lines="$us_lines$path  ($(ui_select_rule "$us_feature"))"$'\n'
                us_features="$(test_scope_union "$us_features" "$us_feature")"
            else
                us_lines="$us_lines$path  (no map entry: the full suite)"$'\n'
                us_unmapped=1
            fi
        fi
        if [ -n "$heavy" ]; then
            full_lines="$full_lines$path  ($heavy_kind: $heavy)"$'\n'
        elif [ -n "$matched" ]; then
            light_lines="$light_lines$path  ($matched)"$'\n'
        else
            full_lines="$full_lines$path  (not on the allowlist)"$'\n'
        fi
    done <"$list"
    if [ "$UI_SCOPE_MODE" -eq 1 ] && [ "$count" -gt 0 ]; then
        if [ "$ui_android" -eq 1 ] && [ "$ui_ios" -eq 1 ]; then ui_result=both
        elif [ "$ui_android" -eq 1 ]; then ui_result=android
        elif [ "$ui_ios" -eq 1 ]; then ui_result=ios
        else ui_result=none
        fi
        printf 'ui-scope: %s\n%s' "$ui_result" "$ui_lines"
    elif [ "$CI_PLATFORM_MODE" -eq 1 ] && [ "$count" -gt 0 ]; then
        if [ "$cp_android" -eq 1 ] && [ "$cp_ios" -eq 1 ]; then cp_result=both
        elif [ "$cp_android" -eq 1 ]; then cp_result=android
        elif [ "$cp_ios" -eq 1 ]; then cp_result=ios
        else cp_result=none
        fi
        printf 'ci-platform: %s\n%s' "$cp_result" "$cp_lines"
    elif [ "$TEST_SCOPE_MODE" -eq 1 ] && [ "$count" -gt 0 ]; then
        if [ "$ts_not_test" -eq 0 ] && [ -n "$ts_gradle$ts_ios" ]; then
            printf 'test-only\n'
            for word in $ts_gradle; do printf 'gradle: %s\n' "$word"; done
            for word in $ts_ios; do printf 'ios: %s\n' "$word"; done
            printf '%s' "$ts_lines"
        else
            printf 'full\n%s' "$ts_lines"
        fi
    elif [ "$UI_SELECT_MODE" -eq 1 ] && [ "$count" -gt 0 ]; then
        ui_select_result "$us_features" "$us_lines" "$us_unmapped"
    elif [ "$count" -eq 0 ]; then
        printf 'full\n(no file list: the list of changed files is empty)\n'
    elif [ -z "$full_lines" ]; then
        printf 'light\n%s' "$light_lines"
    else
        printf 'full\n%s' "$full_lines"
    fi
}

# Classifies `git diff --no-renames <base> HEAD` in $ROOT and prints the result.
classify_git() {
    local base="$1" tmp
    tmp="$(mktemp -d 2>/dev/null)" || { printf 'full\n(no file list: mktemp failed)\n'; return 0; }
    if ! git -C "$ROOT" rev-parse --git-dir >/dev/null 2>&1; then
        printf 'full\n(no file list: %s is not a git repository)\n' "$ROOT"
    elif ! git -C "$ROOT" rev-parse --verify --quiet --end-of-options "HEAD^{commit}" >/dev/null 2>&1; then
        printf 'full\n(no file list: HEAD is not a commit)\n'
    elif ! git -C "$ROOT" rev-parse --verify --quiet --end-of-options "$base^{commit}" >/dev/null 2>&1; then
        printf 'full\n(no file list: base %s is not a commit here (missing, or shallow history))\n' "$base"
    elif ! git -C "$ROOT" diff --no-ext-diff --no-renames --name-only -z --end-of-options "$base" HEAD \
            >"$tmp/list" 2>"$tmp/err"; then
        printf 'full\n(no file list: git diff failed: %s)\n' "$(head -n 1 "$tmp/err")"
    else
        classify_list "$tmp/list"
    fi
    rm -rf "$tmp"
}

# Classifies the paths given as arguments and prints the result.
classify_files() {
    local tmp
    if [ $# -eq 0 ]; then
        printf 'full\n(no file list: no files given)\n'
        return 0
    fi
    tmp="$(mktemp 2>/dev/null)" || { printf 'full\n(no file list: mktemp failed)\n'; return 0; }
    printf '%s\0' "$@" >"$tmp"
    classify_list "$tmp"
    rm -f "$tmp"
}

# An epic PR (owner decision of 2026-12-03): a pull request whose head branch starts with feature/epic/ and is a
# branch of this repository (PR_HEAD_REPO equal to PR_BASE_REPO, both set), so a fork's branch of that name is not
# one. Its decision is always full, whatever the diff: CI confirms the exact head of an epic PR as it does a push of
# main (.github/workflows/ci.yml, `plan`).
is_epic_pr() {
    local ref="${PR_HEAD_REF:-}" head_repo="${PR_HEAD_REPO:-}" base_repo="${PR_BASE_REPO:-}"
    case "$ref" in
        feature/epic/?*) ;;
        *) return 1 ;;
    esac
    [ -n "$head_repo" ] && [ "$head_repo" = "$base_repo" ]
}

# CI mode (see the header). EVENT_NAME, PR_BASE_SHA, PUSH_BEFORE_SHA, PUSH_FORCED, PR_HEAD_REF, PR_HEAD_REPO and
# PR_BASE_REPO come from the workflow's env, never from interpolated event text. scripts/ci/pr-base.sh validates and
# fetches the base (a pull request's base, or a push's before commit), as it does for CI's other base-comparing steps;
# this function only words its answer.
# A push to main is classified like a pull request (owner decision of 2026-12-07): since the build jobs moved to main
# (2026-11-30), an always-full push ran both build jobs for every merged docs, skill or tooling PR. Anything unsure stays
# full: a force push (the before commit need not be an ancestor), a before that is missing or all zeros, one that is not
# a commit here after the fetch, and any error. A light push run verifies nothing beyond "nothing broke"
# (scripts/main-ci-status.sh, "Light and full").
# A full diff read from git then gets its CI platform (see "CI platform"; owner decision of 2026-12-08): `android` or
# `ios` when only that platform's build job is needed, `full` otherwise. Only a diff classified from its base gets one;
# every "always full" answer above stays `full`.
github_mode() {
    local result decision=full event="${EVENT_NAME:-}" base rc heavy_report="" heavy_failed=0
    local platform_base="" platform_result="" platform_first
    CLASSIFY_FOR=ci
    # The list of heavy scripts must be complete before any decision is trusted (see the header).
    if [ -x "$SCRIPT_DIR/check-heavy-scripts.sh" ]; then
        heavy_report="$("$SCRIPT_DIR/check-heavy-scripts.sh" --root "$ROOT" 2>&1)" || heavy_failed=1
    else
        heavy_report="scripts/check-heavy-scripts.sh is missing or not executable"
        heavy_failed=1
    fi
    local base_name=PR_BASE_SHA
    [ "$event" = push ] && base_name=PUSH_BEFORE_SHA
    base="$("$SCRIPT_DIR/ci/pr-base.sh" --root "$ROOT" 2>/dev/null)"
    rc=$?
    if [ "$event" = push ] && [ "${PUSH_FORCED:-}" != false ]; then
        # Only a push GitHub reports as not forced is classified; true, empty or anything else is unsure.
        result=$'full\n(push event: a force push, or PUSH_FORCED is not false: always full)'
    else
        case "$rc" in
            0) result="$(classify_git "$base")"; platform_base="$base" ;;
            # Not a commit here even after the fetch: classify_git names the base it cannot read (and is full).
            1) result="$(classify_git "${!base_name:-}")" ;;
            4) result="full"$'\n'"(no file list: $base_name is not a commit SHA)" ;;
            3)
                if [ "$event" = push ]; then
                    result=$'full\n(push event without a usable before commit (missing or all zeros): always full)'
                else
                    result="full"$'\n'"(event '$event': always full)"
                fi
                ;;
            *) result="full"$'\n'"(no file list: scripts/ci/pr-base.sh exited $rc)" ;;
        esac
    fi
    [ "${result%%$'\n'*}" = "light" ] && decision=light
    if [ "$decision" = full ] && [ -n "$platform_base" ]; then
        platform_result="$(CI_PLATFORM_MODE=1 classify_git "$platform_base")"
        platform_first="${platform_result%%$'\n'*}"
        case "$platform_first" in
            'ci-platform: android') decision=android ;;
            'ci-platform: ios') decision=ios ;;
            *) decision=full ;;
        esac
    fi
    if [ "$event" = pull_request ] && is_epic_pr; then
        result="full"$'\n'"(epic pull request, head ${PR_HEAD_REF}: always full; the diff alone would be ${decision})"
        decision=full
        platform_result=""
    fi
    if [ "$heavy_failed" = 1 ]; then
        decision=full
        result="full"$'\n'"(heavy-scripts check failed: every change is full until it passes)"
        platform_result=""
    fi
    printf '%s\n' "$result"
    [ -z "$platform_result" ] || printf '%s\n' "${platform_result%%$'\n'*}"
    if [ -z "${GITHUB_OUTPUT:-}" ] || ! printf 'decision=%s\n' "$decision" >>"$GITHUB_OUTPUT"; then
        echo "classify-changes: could not write to GITHUB_OUTPUT" >&2
        return 2
    fi
    if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
        {
            printf '### Change classification: %s\n\n' "$decision"
            if [ "$decision" = light ]; then
                printf 'No changed file can affect the Android or iOS build or tests, so the heavy steps are skipped.\n\n'
            elif [ "$decision" = android ]; then
                printf 'Only the Android build job runs: no changed file can affect the iOS build or tests.\n\n'
            elif [ "$decision" = ios ]; then
                printf 'Only the iOS build job runs: no changed file can affect the Android build or tests.\n\n'
            else
                printf 'All steps run.\n\n'
            fi
            printf '%s\n' "$result" | sed 's/^/    /'
            if [ -n "$platform_result" ]; then
                printf '\nCI platform:\n\n%s\n' "$platform_result" | sed 's/^/    /'
            fi
            if [ "$heavy_failed" = 1 ]; then
                printf '\nThe heavy-scripts check failed:\n\n%s\n' "$heavy_report" | sed 's/^/    /'
            fi
        } >>"$GITHUB_STEP_SUMMARY" || true
    fi
    if [ "$heavy_failed" = 1 ]; then
        # Fail the CI step (the decision above is already full and written): the list of heavy scripts
        # is incomplete, which is a defect of the repository, not of the pull request's size.
        printf '%s\n' "classify-changes: heavy-scripts check failed:" "$heavy_report" >&2
        return 2
    fi
    return 0
}

# --- Self-test -------------------------------------------------------------------------------
# Each directory in scripts/classify-changes-fixtures/ is one case:
#   changes  (optional) one change per line, fields separated by a tab: `A <path>`, `M <path>`,
#            `D <path>` or `R <old path> <new path>`. A `files/` directory next to it is copied into
#            the repository as it is before the base commit. The case runs in a temporary git
#            repository with a base commit (holding every path that is modified, deleted or
#            renamed) and a head commit (the changes applied). No changes: head is empty.
#   expect   `args: ...` (default `--base {BASE}`), `env: NAME=VALUE`, `setup: shallow` (run in
#            a depth-1 clone that lacks the base), `setup: no-repo` (run outside any git
#            repository) or `setup: ui-test-classes` (the base commit holds a stub file, declaring its
#            class, for every class of the --ui-select map, and Performance/LaunchPerformanceTests.swift;
#            a `files/` directory is copied after them, so it can change one), `exit: N` (default 0), `decision: light|full` (the first line of
#            stdout), `contains: text`, `absent: text`, `output: line` (a line of
#            $GITHUB_OUTPUT). `{BASE}` in args and env is the base commit's SHA.

fixture_git() {
    git -C "$1" -c user.name=classify-self-test -c user.email=self-test@example.invalid \
        -c commit.gpgsign=false -c core.hooksPath=/dev/null -c gc.auto=0 -c maintenance.auto=false "${@:2}"
}

# remove_scratch <dir>: removes a scratch directory as scripts/check-skill-rule-changes.py's remove_scratch does. Only
# "Directory not empty" is retried, up to 5 attempts 0.2 s apart: something may still be writing into it (one CI run of
# that script failed this way; the writer is unknown). Any other error fails at once. When every attempt fails, it names
# the directory and what is left under it (at most 50 relative paths) on stderr, so a CI log shows it. SCRATCH_RM and
# SCRATCH_SLEEP stand in for rm and sleep in remove_scratch_cases.
remove_scratch() {
    local dir="$1" attempt err left
    for attempt in 1 2 3 4 5; do
        [ "$attempt" -eq 1 ] || ${SCRATCH_SLEEP:-sleep} 0.2
        if err="$(${SCRATCH_RM:-rm} -rf -- "$dir" 2>&1)"; then
            return 0
        fi
        case "$err" in
            *"irectory not empty"*) ;;
            *) printf 'cannot remove %s: %s\n' "$dir" "$err" >&2; return 1 ;;
        esac
    done
    left="$(cd "$dir" 2>/dev/null && find . -mindepth 1 | sed 's|^\./||' | LC_ALL=C sort \
        | awk 'NR <= 50 { printf "%s%s", (NR > 1 ? ", " : ""), $0 } NR == 51 { printf ", ..."; exit }')"
    printf 'cannot remove %s after 5 attempts (%s); still present: %s\n' "$dir" "$err" "${left:-nothing}" >&2
    return 1
}

make_fixture_repo() {
    local repo="$1" changes="$2" setup="${3:-}" op a b entry
    git init -q "$repo" || return 1
    echo seed >"$repo/seed.txt"
    if [ "$setup" = ui-test-classes ]; then
        for entry in "${UI_SELECT_ALWAYS[@]}" "${UI_SELECT_ROUTE[@]}" "${UI_SELECT_TRACKING[@]}" "${UI_SELECT_HISTORY[@]}" \
                'Performance/LaunchPerformanceTests'; do
            mkdir -p "$repo/$UI_SELECT_DIR/$(dirname "$entry")" || return 1
            printf 'import XCTest\n\nfinal class %s: XCTestCase {}\n' "${entry##*/}" >"$repo/$UI_SELECT_DIR/$entry.swift" || return 1
        done
    fi
    # files/ (optional, next to `changes`): files that exist in the base commit as they are.
    if [ -d "$(dirname "$changes")/files" ]; then
        cp -R "$(dirname "$changes")/files/." "$repo/" || return 1
    fi
    if [ -f "$changes" ]; then
        while IFS=$'\t' read -r op a b || [ -n "$op" ]; do
            case "$op" in
                M | D | R) mkdir -p "$repo/$(dirname "$a")" && echo "base $a" >"$repo/$a" || return 1 ;;
            esac
        done <"$changes"
    fi
    fixture_git "$repo" add -A && fixture_git "$repo" commit -q -m base || return 1
    if [ -f "$changes" ]; then
        while IFS=$'\t' read -r op a b || [ -n "$op" ]; do
            case "$op" in
                A) mkdir -p "$repo/$(dirname "$a")" && echo "added $a" >"$repo/$a" ;;
                M) echo "changed" >>"$repo/$a" ;;
                D) fixture_git "$repo" rm -q -- "$a" ;;
                R) mkdir -p "$repo/$(dirname "$b")" && fixture_git "$repo" mv -- "$a" "$b" ;;
                '') ;;
                *) echo "unknown change '$op'" >&2; false ;;
            esac || return 1
        done <"$changes"
    fi
    fixture_git "$repo" add -A && fixture_git "$repo" commit -q --allow-empty -m head
}

# fixture_output_has <text> <file>...: whether any of the files holds the text (fixed string). grep reads the files
# itself, with no pipe: `cat <files> | grep -q` under this script's pipefail is false when grep has its match and exits
# before cat has written everything (cat dies of SIGPIPE, exit 141). That race made a `contains:` check of a passing
# fixture fail (github-heavy-scripts-check-fails, whose stdout and stderr are both non-empty) in about 1 of 9 tries
# when 8 self-tests ran at once, and never seen when they ran one after another (S6 of
# docs/epics/gate-speed-and-live-activity-flake.md). self_test checks it on an output far larger than a pipe's buffer.
fixture_output_has() {
    local text="$1"
    shift
    grep -Fq -- "$text" "$@"
}

run_fixture() {
    local dir="$1" entry="$2" name tmp repo root base line key value
    local args="--base {BASE}" setup="" want_exit=0 want_decision="" got_exit got_decision item
    local -a envs=() contains=() absent=() outputs=() errors=() argv=() envv=()
    name="$(basename "$dir")"
    while IFS= read -r line || [ -n "$line" ]; do
        key="${line%%: *}"
        value="${line#*: }"
        case "$key" in
            args) args="$value" ;;
            env) envs+=("$value") ;;
            setup) setup="$value" ;;
            exit) want_exit="$value" ;;
            decision) want_decision="$value" ;;
            contains) contains+=("$value") ;;
            absent) absent+=("$value") ;;
            output) outputs+=("$value") ;;
        esac
    done <"$dir/expect"

    tmp="$(mktemp -d)" || return 1
    repo="$tmp/repo"
    if ! make_fixture_repo "$repo" "$dir/changes" "$setup" >"$tmp/setup.log" 2>&1; then
        echo "--- $name: SELF-TEST FAIL: could not build the fixture repository"
        sed 's/^/    /' "$tmp/setup.log"
        remove_scratch "$tmp"
        return 1
    fi
    base="$(git -C "$repo" rev-parse HEAD~1)"
    root="$repo"
    case "$setup" in
        shallow)
            root="$tmp/shallow"
            git clone -q --depth 1 "file://$repo" "$root" 2>"$tmp/setup.log" || errors+=("could not clone")
            ;;
        no-repo)
            root="$tmp/no-repo"
            mkdir "$root"
            ;;
    esac

    read -r -a argv <<<"${args//\{BASE\}/$base}"
    for item in ${envs[@]+"${envs[@]}"}; do
        envv+=("${item//\{BASE\}/$base}")
    done
    : >"$tmp/github_output"
    (cd "$tmp" && env -u EVENT_NAME -u PR_BASE_SHA -u PR_HEAD_REF -u PR_HEAD_REPO -u PR_BASE_REPO \
        GITHUB_OUTPUT="$tmp/github_output" GITHUB_STEP_SUMMARY="$tmp/summary" \
        GIT_CEILING_DIRECTORIES="$tmp" ${envv[@]+"${envv[@]}"} \
        bash "$entry" --root "$root" ${argv[@]+"${argv[@]}"}) >"$tmp/stdout" 2>"$tmp/stderr"
    got_exit=$?
    got_decision="$(head -n 1 "$tmp/stdout")"

    [ "$got_exit" = "$want_exit" ] || errors+=("exit $got_exit, expected $want_exit")
    [ -z "$want_decision" ] || [ "$got_decision" = "$want_decision" ] \
        || errors+=("decision '$got_decision', expected '$want_decision'")
    for item in ${contains[@]+"${contains[@]}"}; do
        fixture_output_has "$item" "$tmp/stdout" "$tmp/stderr" || errors+=("missing: $item")
    done
    for item in ${absent[@]+"${absent[@]}"}; do
        fixture_output_has "$item" "$tmp/stdout" "$tmp/stderr" && errors+=("unexpected: $item")
    done
    for item in ${outputs[@]+"${outputs[@]}"}; do
        grep -Fxq -- "$item" "$tmp/github_output" || errors+=("GITHUB_OUTPUT lacks: $item")
    done

    echo "--- $name (classify-changes.sh ${args}${setup:+, setup $setup}): exit $got_exit"
    cat "$tmp/stdout" "$tmp/stderr" | sed 's/^/    /'
    remove_scratch "$tmp" || errors+=("could not remove the scratch directory $tmp")
    if [ ${#errors[@]} -gt 0 ]; then
        for item in "${errors[@]}"; do echo "    SELF-TEST FAIL: $item"; done
        return 1
    fi
    return 0
}

# The output check of the fixtures (fixture_output_has) on a stdout whose first line holds the text and that goes on far
# past a pipe's buffer (about 1.5 MB): the old `cat stdout stderr | grep -Fq` was false here every time, because grep
# exits at line 1 and cat then dies of SIGPIPE. Also a text in the second file only, and an absent text.
output_check_case() {
    local tmp item errors=()
    tmp="$(mktemp -d)" || { echo "--- output check: SELF-TEST FAIL: mktemp failed"; return 1; }
    awk 'BEGIN { print "first-line marker"; for (i = 0; i < 40000; i++) print "padding past the pipe buffer, line " i }' \
        >"$tmp/stdout"
    printf 'second-file marker\n' >"$tmp/stderr"
    fixture_output_has "first-line marker" "$tmp/stdout" "$tmp/stderr" \
        || errors+=("a text on line 1 of a 1.5 MB output was not found")
    fixture_output_has "second-file marker" "$tmp/stdout" "$tmp/stderr" \
        || errors+=("a text in the second file was not found")
    fixture_output_has "no such marker" "$tmp/stdout" "$tmp/stderr" \
        && errors+=("an absent text was found")
    remove_scratch "$tmp" || errors+=("could not remove the scratch directory $tmp")
    echo "--- output check (contains/absent on a 1.5 MB output, no pipe)"
    if [ ${#errors[@]} -gt 0 ]; then
        for item in "${errors[@]}"; do echo "    SELF-TEST FAIL: $item"; done
        return 1
    fi
    return 0
}

# remove_scratch with a stand-in rm and sleep (SCRATCH_RM, SCRATCH_SLEEP), the cases of check-skill-rule-changes.py's
# remove_scratch: "Directory not empty" twice, then removed (3 rm calls, 2 sleeps); every time (fails, naming the
# directory and the file left); "Permission denied" (fails at once: 1 rm call, no sleep). Prints one line per case and
# returns the number of failed cases.
fake_rm() {
    local calls
    calls=$(($(cat "$FAKE_DIR/rm") + 1))
    echo "$calls" >"$FAKE_DIR/rm"
    if [ "$FAKE_RM_ERROR" = permission ]; then
        echo "rm: $3: Permission denied" >&2
        return 1
    fi
    if [ "$FAKE_RM_FAILS" = always ] || [ "$calls" -le "$FAKE_RM_FAILS" ]; then
        echo "rm: $3: Directory not empty" >&2
        return 1
    fi
}

fake_sleep() {
    echo $(($(cat "$FAKE_DIR/sleep") + 1)) >"$FAKE_DIR/sleep"
}

remove_scratch_case() {
    local name="$1" fails="$2" error="$3" want_status="$4" want_rm="$5" want_sleep="$6" target="$7" err status problem=""
    echo 0 >"$FAKE_DIR/rm"
    echo 0 >"$FAKE_DIR/sleep"
    err="$(FAKE_RM_FAILS="$fails" FAKE_RM_ERROR="$error" SCRATCH_RM=fake_rm SCRATCH_SLEEP=fake_sleep \
        remove_scratch "$target" 2>&1)"
    status=$?
    [ "$status" -eq "$want_status" ] || problem="status $status, expected $want_status"
    [ -n "$want_rm" ] && [ "$(cat "$FAKE_DIR/rm")" != "$want_rm" ] \
        && problem="${problem:+$problem; }$(cat "$FAKE_DIR/rm") rm calls, expected $want_rm"
    [ -n "$want_sleep" ] && [ "$(cat "$FAKE_DIR/sleep")" != "$want_sleep" ] \
        && problem="${problem:+$problem; }$(cat "$FAKE_DIR/sleep") sleeps, expected $want_sleep"
    if [ "$fails" = always ]; then
        case "$err" in
            *"$target"*".git/gc.pid"*) ;;
            *) problem="${problem:+$problem; }error does not name the directory and the file left: $err" ;;
        esac
    fi
    if [ -n "$problem" ]; then
        echo "    FAIL $name: $problem"
        return 1
    fi
    echo "    ok   $name"
}

remove_scratch_cases() {
    local failed=0 left
    FAKE_DIR="$(mktemp -d)" || { echo "    FAIL remove_scratch: mktemp failed"; return 3; }
    left="$FAKE_DIR/left"
    mkdir -p "$left/.git" && echo 1 >"$left/.git/gc.pid"
    echo "--- remove_scratch (stand-in rm and sleep)"
    remove_scratch_case 'ENOTEMPTY twice, then removed: returns after 2 sleeps' 2 '' 0 3 2 /scratch/x \
        || failed=$((failed + 1))
    remove_scratch_case 'ENOTEMPTY every time: fails, naming the directory and what is left' always '' 1 5 4 "$left" \
        || failed=$((failed + 1))
    remove_scratch_case 'Permission denied: fails at once, no sleep' 0 permission 1 1 0 /scratch/x \
        || failed=$((failed + 1))
    rm -rf "$FAKE_DIR"
    return "$failed"
}

self_test() {
    local fixtures="$SCRIPT_DIR/classify-changes-fixtures" entry="$SCRIPT_DIR/classify-changes.sh"
    local dir total=0 failed=0
    # The cases build their own repositories; nothing from the caller's git setup applies.
    unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
    export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
    remove_scratch_cases
    failed=$((failed + $?))
    total=$((total + 3))
    output_check_case || failed=$((failed + 1))
    total=$((total + 1))
    for dir in "$fixtures"/*/; do
        [ -f "$dir/expect" ] || continue
        total=$((total + 1))
        run_fixture "${dir%/}" "$entry" || failed=$((failed + 1))
    done
    echo "classify-changes self-test: $((total - failed))/$total fixtures passed"
    [ "$total" -gt 0 ] && [ "$failed" -eq 0 ]
}

# --- Entry point -----------------------------------------------------------------------------

usage_error() {
    printf 'full\n(no file list: usage error: %s)\n' "$1"
    echo "usage: classify-changes.sh [--root <dir>] [--ci] [--ui-scope | --ci-platform | --test-scope | --ui-select] (--base <ref> | --files <path>... | --github | --self-test)" >&2
    exit 2
}

# Runs a classification function. Without --ui-scope its output is the decision. With it, a result that is not
# a `ui-scope:` line (the function answered `full` with `(no file list: ...)`: an unreadable list, an empty diff,
# a bad entry) is `both`, the fail-safe, and the reason line is kept.
# With --test-scope, a result whose first line is neither `test-only` nor `full` is `full` (never reached today: every
# answer of classify_list starts with one of them; kept so that a later change fails safe).
ui_scope_wrap() {
    local out
    # With --ci-platform: a result that is not a `ci-platform:` line is `both`, the fail-safe, as for --ui-scope.
    if [ "$CI_PLATFORM_MODE" -eq 1 ]; then
        out="$("$@")"
        case "$out" in
            'ci-platform: '*) printf '%s\n' "$out" ;;
            *) printf 'ci-platform: both\n%s\n' "${out#*$'\n'}" ;;
        esac
        return
    fi
    # With --ui-select the same: a first line that is neither `select` nor `full` is `full`.
    if [ "$UI_SELECT_MODE" -eq 1 ]; then
        out="$("$@")"
        case "${out%%$'\n'*}" in
            select | full) printf '%s\n' "$out" ;;
            *) printf 'full\n(no file list: unexpected answer: %s)\n' "${out%%$'\n'*}" ;;
        esac
        return
    fi
    if [ "$TEST_SCOPE_MODE" -eq 1 ]; then
        out="$("$@")"
        case "${out%%$'\n'*}" in
            test-only | full) printf '%s\n' "$out" ;;
            *) printf 'full\n(no file list: unexpected answer: %s)\n' "${out%%$'\n'*}" ;;
        esac
        return
    fi
    if [ "$UI_SCOPE_MODE" -ne 1 ]; then
        "$@"
        return
    fi
    out="$("$@")"
    case "$out" in
        'ui-scope: '*) printf '%s\n' "$out" ;;
        *) printf 'ui-scope: both\n%s\n' "${out#*$'\n'}" ;;
    esac
}

main() {
    local mode="" base=""
    local -a files=()
    while [ $# -gt 0 ]; do
        case "$1" in
            --root)
                [ $# -ge 2 ] || usage_error "--root needs a directory"
                ROOT="$2"
                shift 2
                ;;
            --ci)
                CLASSIFY_FOR=ci
                shift
                ;;
            --ui-scope)
                UI_SCOPE_MODE=1
                shift
                ;;
            --ci-platform)
                CI_PLATFORM_MODE=1
                CLASSIFY_FOR=ci
                shift
                ;;
            --test-scope)
                TEST_SCOPE_MODE=1
                shift
                ;;
            --ui-select)
                UI_SELECT_MODE=1
                shift
                ;;
            --base)
                [ $# -ge 2 ] && [ -n "$2" ] || usage_error "--base needs a ref"
                mode=base
                base="$2"
                shift 2
                ;;
            --files)
                mode=files
                shift
                [ $# -eq 0 ] || files=("$@")
                set --
                ;;
            --github | --self-test)
                mode="${1#--}"
                shift
                ;;
            *)
                usage_error "unknown argument '$1'"
                ;;
        esac
    done
    if [ "$TEST_SCOPE_MODE" -eq 1 ]; then
        [ "$UI_SCOPE_MODE" -eq 0 ] || usage_error "--test-scope and --ui-scope together"
        case "$mode" in github | self-test) usage_error "--test-scope with --$mode" ;; esac
    fi
    if [ "$UI_SELECT_MODE" -eq 1 ]; then
        [ "$UI_SCOPE_MODE" -eq 0 ] || usage_error "--ui-select and --ui-scope together"
        [ "$TEST_SCOPE_MODE" -eq 0 ] || usage_error "--ui-select and --test-scope together"
        case "$mode" in github | self-test) usage_error "--ui-select with --$mode" ;; esac
    fi
    if [ "$CI_PLATFORM_MODE" -eq 1 ]; then
        [ "$UI_SCOPE_MODE$TEST_SCOPE_MODE$UI_SELECT_MODE" = 000 ] \
            || usage_error "--ci-platform with --ui-scope, --test-scope or --ui-select"
        case "$mode" in github | self-test) usage_error "--ci-platform with --$mode" ;; esac
    fi
    case "$mode" in
        base) ui_scope_wrap classify_git "$base" ;;
        files) ui_scope_wrap classify_files ${files[@]+"${files[@]}"} ;;
        github) github_mode ;;
        self-test) self_test ;;
        *) usage_error "no mode given" ;;
    esac
}

main "$@"
