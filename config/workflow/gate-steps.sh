# shellcheck shell=bash
# shellcheck disable=SC2034,SC2154 # the gate sets and reads many of these variables
# The steps of this project's local gate. scripts/pre-push-check.sh, the engine, sources this file and calls the functions
# named in its header ("The step file"); it keeps the order of the groups, the stop at the first failure, the passes and
# the records. This file holds functions and data only: sourcing it starts nothing and prints nothing. The gate stops
# before any step when it is missing, cannot be read or lacks a function, and when it replaces a function of the gate.
# Top-level variables are plain assignments (`declare` would make them local: the gate sources this file in a function).
#
# A step is a call of run_step, pre_long_check or gate_run_self_tests with its name in double quotes:
# scripts/check-workflow-config.sh finds the steps by that, and lists one that is gone for the reviewer.
#
# Read as text by: scripts/check-heavy-scripts.sh (the blocks that only a full or test-only gate runs: an `if` on DECISION, on
# a RUN_ variable or on gate_ui_due), scripts/check-ios-scope.sh (the marked iOS scope block) and
# scripts/check-room-schema.sh (the place of gate_clear_room_output). Each of them fails when it finds no step here.
#
# The groups and their steps, cheapest first across both platforms, a step never before one it depends on (the PR that set
# the order has the measured table: chore/gate-stop-at-first-failure):
#   (a) gate_repo_checks: the repo checks and the script self-tests, no build
#   (b) gate_static_checks: SwiftLint's pin, SwiftLint and its rules' self-tests, Android lint, detekt (detekt detektTyped,
#       all source sets, androidTest and androidHostTest included). Android lint before detekt because it is cheaper:
#       median 4.4 s against 15.8 s over the gate logs of 2026-11-29 to 2026-12-03 (68 and 69 runs). A tie would put
#       detekt first: it caught most of the late failures. Then `coverage verify (static)`: the coverage floors of the
#       modules the diff changes (gate_static_kover, entry 424), so a missed floor stops --static, before the review. Last,
#       for a change of shared code, `swift api dump (static)` (gate_static_swift_api), for the same reason.
#   before the long steps, gate_pre_long_checks: the iOS secrets config and the stray UI emulator
#   (w) gate_diff_checks: scripts/checks/gate-wiring.sh plants one violation per step of (a) and (b) in a scratch copy and
#       fails when the gate does not stop on it. 3.5 to 4 minutes, so it runs only when the branch's own diff has a file
#       that can disconnect a check (GATE_WIRING_PATHS), whatever the decision is. Then scripts/checks/second-project.sh
#       runs the method's files in another project, only when the diff has a file of the method (SECOND_PROJECT_PATHS)
#   (c) gate_unit_tests: Android/KMP allTests test, then the iOS package tests (after the test-only XCFramework they link)
#       with coverage, and their logic coverage against config/ios-package-coverage-floors.properties
#   (d) gate_builds: coverage verify, assembleDebug and the checks of its output, the production XCFramework and the iOS build
#   (e) gate_ui_tests: the Android UI tests, then the iOS UI tests
#
# test-only (owner decision D6 of docs/epics/gate-speed-and-live-activity-flake.md): (a) as always; (b) SwiftLint, detekt and,
# when a Kotlin test changed (a `gradle:` line), Android lint; (c) only the named Gradle test tasks, and for named iOS
# packages the test-only XCFramework variant they link and only those packages' tests and coverage floors; (d) coverage
# verify and the Room schema export check. Skipped, each with a `skip` line that says why: the full unit tests, the coverage
# report, assembleDebug and its analytics check, the production XCFramework and its check, the iOS build and its analytics
# check, the checks before the long steps and both UI suites.

# --- data the gate reads ----------------------------------------------------------------------------------------------

# The groups that have no step in this project, by the name of their function (an empty group that is not named here stops
# the gate). None.
GATE_EMPTY_GROUPS=""
# The platform whose UI suite can be narrowed to single classes (gate_read_ui_select reads the answer).
GATE_UI_SELECT_PLATFORM=ios
# The screenshot classes: without their environment variable every test of them skips itself, in the full suite too. In a
# selection a skipped test counts as run for these two classes only.
UI_CLASSES_THAT_SKIP="TrailMetricsUITests/RouteSpecScreenshotUITests TrailMetricsUITests/HistorySpecScreenshotUITests"
# What a light gate says.
GATE_LIGHT_TEXT="no changed file can affect the Android or iOS build or tests: Android/KMP and iOS steps skipped"
# What a failed step shows of its log: Gradle's "What went wrong" block, and the error lines (compiler errors, failed
# tests, assertion and exception lines, detekt findings, a check's own "!!" lines).
GATE_FAILURE_BLOCK_START='^\* What went wrong:'
GATE_FAILURE_BLOCK_END='^\* Try:'
GATE_FAILURE_LINES='^e: |: error:|: Error:|FAILED|Exception|AssertionError|\[[A-Za-z]+\]$|^!! '

# --- this project's conditions: what is due ---------------------------------------------------------------------------

RUN_IOS_STEPS=false      # the iOS steps (gate_project_conditions)
TOUCHES_IOS_OR_SHARED=true
TEST_GRADLE_TASKS=""     # test-only: the Gradle test tasks, and the iOS packages whose tests run (gate_read_test_scope)
TEST_IOS_PACKAGES=""

# Limits for the whole UI step of each platform: config/ui-test-limits.properties is their one source of truth
# (scripts/main-ui-run.sh reads the same file), with the measurements they come from.
ui_test_limit() {
    local value
    value="$(sed -n "s/^$1=\([0-9][0-9]*\)\$/\1/p" config/ui-test-limits.properties 2>/dev/null)"
    if [ -z "$value" ]; then
        echo "pre-push-check: no integer $1 in config/ui-test-limits.properties" >&2
        return 1
    fi
    printf '%s' "$value"
}

gate_project_start() {
    ANDROID_UI_LIMIT="$(ui_test_limit ANDROID_UI_LIMIT)" || return 1
    IOS_UI_LIMIT="$(ui_test_limit IOS_UI_LIMIT)" || return 1
    gate_read_method_list
}

# The files of the method, for the second project of group (w): the entries of config/workflow/neutral-files.txt (the list
# scripts/check-neutral.sh reads, its comment has the forms) as patterns of a `case`, a file as itself and a folder with `*`,
# and with them the workflow's settings and the second project's own files. Not a skill's text: an entry under
# .claude/skills/ and a Markdown file other than an agent's are left out, as no step of the second project reads them.
# Fail safe: a list that cannot be read or has no file sets SECOND_PROJECT_PROBLEM, and then both steps of (w) run. Until
# the list is read (gate_project_start) the patterns are the fixed ones.
SECOND_PROJECT_LIST="config/workflow/neutral-files.txt"
SECOND_PROJECT_PATHS=('config/workflow/*' 'scripts/checks/second-project.sh' 'scripts/checks/second-project-fixtures/*')
SECOND_PROJECT_PROBLEM=""
# gate_read_method_list [<list file>]: the patterns from the list (default: the project's own).
gate_read_method_list() {
    local file="${1:-$REPO_ROOT/$SECOND_PROJECT_LIST}" line files=0
    SECOND_PROJECT_PATHS=('config/workflow/*' 'scripts/checks/second-project.sh' 'scripts/checks/second-project-fixtures/*')
    SECOND_PROJECT_PROBLEM=""
    if [ ! -f "$file" ] || [ ! -r "$file" ]; then
        SECOND_PROJECT_PROBLEM="the list of method files cannot be read: $SECOND_PROJECT_LIST"
        return 0
    fi
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line#"${line%%[![:space:]]*}"}"
        line="${line%"${line##*[![:space:]]}"}"
        case "$line" in '' | '#'* | *' '*) continue ;; esac
        files=$((files + 1))
        case "$line" in .claude/skills/*) continue ;; .claude/agents/*) ;; *.md) continue ;; esac
        case "$line" in */) SECOND_PROJECT_PATHS+=("$line*") ;; *) SECOND_PROJECT_PATHS+=("$line") ;; esac
    done < "$file"
    [ "$files" -gt 0 ] || SECOND_PROJECT_PROBLEM="the list of method files cannot be read: $SECOND_PROJECT_LIST names no file"
}

# >>> iOS scope: IOS_PATHS, gate_project_scope, TOUCHES_IOS_OR_SHARED (begin) >>>
# --- Decide scope: did this branch touch iOS, shared/domain/data/core or the framework's build? ---
# The iOS steps run for a changed file under iosApp/, domain/, data/, core/, shared/ or
# shared-uitest/ (the test-only variant of the framework, ADR-002) that is not markdown, for the
# root Gradle files that configure the shared framework's build, for the Gradle
# wrapper and daemon JVM files that run it (gradlew, gradle/wrapper/gradle-wrapper.jar and
# .properties, gradle/gradle-daemon-jvm.properties), for scripts/build-kmp-framework.sh, the
# iOS steps' own framework build, and for config/ios-package-coverage-floors.properties, which the
# iOS package tests are measured against. Not for gradlew.bat (Windows only, nothing here runs it),
# the gate script (CI's macOS iOS jobs run in full for it) or scripts/check-variant-api.sh (only
# `--variant uitest` runs it; deliberately NOT part of the UI scope, and its self-test
# runs in every gate run). Exact paths and an exact `.md` suffix, as in scripts/classify-changes.sh:
# `data/README.md.kt` counts, `androidApp/app/build.gradle.kts` does not.
IOS_PATHS='^(iosApp/|domain/|data/|core/|shared/|shared-uitest/)|^(build\.gradle\.kts|settings\.gradle\.kts|gradle\.properties|gradle/libs\.versions\.toml|gradle/wrapper/gradle-wrapper\.properties|gradle/wrapper/gradle-wrapper\.jar|gradle/gradle-daemon-jvm\.properties|gradlew|scripts/build-kmp-framework\.sh|config/ios-package-coverage-floors\.properties)$'
IOS_PATHS_EXCLUDED='\.md$'
# Each path is matched as one string with bash's =~, never line by line.
gate_ios_path() {
    [[ "$1" =~ $IOS_PATHS ]] && [[ ! "$1" =~ $IOS_PATHS_EXCLUDED ]]
}
# The gate read the changed files (gate_read_changes: CHANGED_PATHS, GATE_CHANGES_PROBLEM). Fail-safe: when it could not
# read them exactly, TOUCHES_IOS_OR_SHARED is true and a warning says why. An empty list read without an error stays false.
gate_project_scope() {
    local path
    TOUCHES_IOS_OR_SHARED=false
    for path in ${CHANGED_PATHS[@]+"${CHANGED_PATHS[@]}"}; do
        if gate_ios_path "$path"; then TOUCHES_IOS_OR_SHARED=true; fi
    done
    if [ -n "$GATE_CHANGES_PROBLEM" ]; then
        TOUCHES_IOS_OR_SHARED=true
        echo "Warning: the changed-file list for the iOS scope is not exact: $GATE_CHANGES_PROBLEM"
        echo "         iOS/shared checks required: true (fail-safe)"
    fi
}
# <<< iOS scope: IOS_PATHS, gate_project_scope, TOUCHES_IOS_OR_SHARED (end) <<<

# gate_touches_ios <base>: prints true when the diff from <base> to HEAD has an iOS path (gate_ios_path), false when it has
# none, and true when the list cannot be read (fail safe).
gate_touches_ios() {
    local list path answer=false
    list="$(mktemp 2>/dev/null)" || { echo true; return 0; }
    if git -C "$REPO_ROOT" diff --no-ext-diff --no-renames --name-only -z --end-of-options "$1" HEAD >"$list" 2>/dev/null; then
        while IFS= read -r -d '' path; do
            if gate_ios_path "$path"; then answer=true; fi
        done <"$list"
    else
        answer=true
    fi
    rm -f "$list"
    echo "$answer"
}

# gate_project_subtask_scope <base>: an epic subtask's iOS scope is its own diff's, from the integration tip. A file list
# that could not be read exactly (GATE_CHANGES_PROBLEM) keeps its `true`.
gate_project_subtask_scope() {
    [ -n "${GATE_CHANGES_PROBLEM:-}" ] || TOUCHES_IOS_OR_SHARED="$(gate_touches_ios "$1")"
}

# gate_project_conditions: one flag for both the secrets config check and the iOS steps, so the iOS steps never run without
# that check having run first. The iOS UI tests need the same builds, so they set it too: a file that needs the iOS UI suite
# but is not an iOS path (config/swift-api/, a heavy script) needs the iOS build steps as well, and an epic subtask whose UI
# suites the plan turns off afterwards still runs them.
gate_project_conditions() {
    RUN_IOS_STEPS=false
    if [ "$DECISION" = full ] && { [ "$TOUCHES_IOS_OR_SHARED" = true ] || gate_ui_due ios; }; then
        RUN_IOS_STEPS=true
    fi
}

# gate_static_conditions: what else decides which checks of (a) and (b) run, as one word of the static pass's note: whether the
# iOS steps run, and whether a test-only diff has Gradle tests (Android lint).
gate_static_conditions() {
    echo "$RUN_IOS_STEPS:$([ -n "$TEST_GRADLE_TASKS" ] && echo gradle || echo -)"
}

# gate_read_test_scope <output of classify-changes.sh --test-scope>: returns 0 and sets TEST_GRADLE_TASKS and
# TEST_IOS_PACKAGES (space-separated) when the first line is exactly `test-only`, there is at least one `gradle:` or
# `ios:` line and every one of them is a plain name (a Gradle task path, a package directory name). Anything else
# returns 1, and the gate stays full (fail safe).
gate_read_test_scope() {
    local out="$1" line gradle="" ios=""
    TEST_GRADLE_TASKS=""
    TEST_IOS_PACKAGES=""
    [ "${out%%$'\n'*}" = test-only ] || return 1
    while IFS= read -r line; do
        case "$line" in
            'gradle: '*)
                line="${line#gradle: }"
                [[ "$line" =~ ^:?[A-Za-z0-9_-]+(:[A-Za-z0-9_-]+)*$ ]] || return 1
                gradle="$gradle${gradle:+ }$line"
                ;;
            'ios: '*)
                line="${line#ios: }"
                [[ "$line" =~ ^[A-Za-z0-9_-]+$ ]] || return 1
                ios="$ios${ios:+ }$line"
                ;;
        esac
    done <<< "$out"
    [ -n "$gradle$ios" ] || return 1
    TEST_GRADLE_TASKS="$gradle"
    TEST_IOS_PACKAGES="$ios"
}

# gate_read_ui_select <output of classify-changes.sh --ui-select>: returns 0 and sets GATE_UI_CLASSES (space-separated
# `TrailMetricsUITests/<Class>`) when the first line is exactly `select`, every `class:` line names one plain class of
# the UI-test target, AccessibilityAuditUITests and LaunchUITests are among them and LaunchPerformanceTests is not.
# Anything else returns 1, and the full iOS UI suite runs (fail safe).
gate_read_ui_select() {
    local out="$1" line classes="" always=0
    GATE_UI_CLASSES=""
    [ "${out%%$'\n'*}" = select ] || return 1
    while IFS= read -r line; do
        case "$line" in
            'class: '*)
                line="${line#class: }"
                [[ "$line" =~ ^TrailMetricsUITests/[A-Za-z_][A-Za-z0-9_]*$ ]] || return 1
                case "$line" in
                    TrailMetricsUITests/LaunchPerformanceTests | TrailMetricsUITests/ReleaseSmokeUITests) return 1 ;;
                    TrailMetricsUITests/AccessibilityAuditUITests | TrailMetricsUITests/LaunchUITests) always=$((always + 1)) ;;
                esac
                case " $classes " in
                    *" $line "*) ;;
                    *) classes="$classes${classes:+ }$line" ;;
                esac
                ;;
        esac
    done <<< "$out"
    [ "$always" -ge 2 ] && [ -n "$classes" ] || return 1
    case " $classes " in
        *" TrailMetricsUITests/AccessibilityAuditUITests "*) ;;
        *) return 1 ;;
    esac
    case " $classes " in
        *" TrailMetricsUITests/LaunchUITests "*) ;;
        *) return 1 ;;
    esac
    GATE_UI_CLASSES="$classes"
}

# --- reports before the first step ------------------------------------------------------------------------------------

gate_scope_report() {
    echo "iOS/shared checks required: $TOUCHES_IOS_OR_SHARED"
}

# Report only: the performance measurements this branch calls for (docs/performance/README.md, "When to measure"). The
# gate never measures and never fails on it.
gate_branch_reports() {
    echo "==> performance measurements this branch calls for (report only, never fails the gate)"
    scripts/perf/measure-scope.sh --base "$BASE_REF" 2>&1 | sed 's/^/    /' || true
}

gate_test_only_report() {
    echo "    decision test-only: tests ${TEST_GRADLE_TASKS:-(no Gradle task)}; iOS packages ${TEST_IOS_PACKAGES:-(none)};"
    echo "    skipped: the full unit tests, the coverage report, assembleDebug, the production framework, the iOS build, both UI suites"
}

# --- (a) the repo checks and the script self-tests: every classification, no build ------------------------------------

# Coverage floors (config/kover-floors.properties) only go up: compared with the merge base, in
# every classification, light included (no Gradle needed). Same check as CI's tooling job, which
# compares with the PR's base commit. Fail closed: a missing or non-executable script, or no
# merge-base with origin/main (BASE_REF fell back to HEAD~1, which is not this branch's base),
# fails the step.
check_kover_floors() {
    local script="$REPO_ROOT/scripts/check-kover-floors.sh"
    if [ ! -f "$script" ] || [ ! -x "$script" ]; then
        echo "scripts/check-kover-floors.sh is missing or not executable"
        return 1
    fi
    if [ "$BASE_REF" = HEAD~1 ]; then
        echo "no merge-base with origin/main: nothing to compare the floors with"
        return 1
    fi
    "$script" --base "$BASE_REF"
}

# iOS coverage floors (config/ios-package-coverage-floors.properties) only go up, every entry has its package and every
# package with Tests/ its entry: compared with the merge base, in every classification (no Xcode needed), like the
# Kover floors. Same check as CI's tooling job. Fail closed like check_kover_floors.
check_ios_coverage_floors() {
    local script="$REPO_ROOT/scripts/check-ios-coverage.sh"
    if [ ! -f "$script" ] || [ ! -x "$script" ]; then
        echo "scripts/check-ios-coverage.sh is missing or not executable"
        return 1
    fi
    if [ "$BASE_REF" = HEAD~1 ]; then
        echo "no merge-base with origin/main: nothing to compare the floors with"
        return 1
    fi
    "$script" --base "$BASE_REF"
}

# Room schema (Decision 4 of docs/epics/protected-paths-review-2.md): exported schema files are
# append-only, a version bump has its schema file, migration and test, no destructive fallback.
# Compared with the merge base, in every classification, light included (no Gradle needed). Same
# check as CI's tooling job, which compares with the PR's base commit. Fail closed as above.
check_room_schema() {
    local script="$REPO_ROOT/scripts/check-room-schema.sh"
    if [ ! -f "$script" ] || [ ! -x "$script" ]; then
        echo "scripts/check-room-schema.sh is missing or not executable"
        return 1
    fi
    if [ "$BASE_REF" = HEAD~1 ]; then
        echo "no merge-base with origin/main: nothing to compare the Room schema with"
        return 1
    fi
    "$script" --base "$BASE_REF"
}

# The project's settings (config/workflow/): valid, fitting the repository, and compared with the merge base. A setting that
# became weaker does not fail the step: it is for the reviewer, and gate_weaker_lines shows it. In every classification
# (no build needed). Fail closed as check_kover_floors.
check_workflow_config() {
    local script="$REPO_ROOT/scripts/check-workflow-config.sh"
    if [ ! -f "$script" ] || [ ! -x "$script" ]; then
        echo "scripts/check-workflow-config.sh is missing or not executable"
        return 1
    fi
    "$script" --validate || return 1
    # Every UI-test class is in a list of ui_selection, or a selection could leave it out without anyone knowing (owner
    # decision of 2026-12-23).
    "$REPO_ROOT/scripts/classify-changes.sh" --ui-classes || return 1
    if [ "$BASE_REF" = HEAD~1 ]; then
        echo "no merge-base with origin/main: nothing to compare the settings with"
        return 1
    fi
    "$script" --base "$BASE_REF"
}

gate_repo_checks() {
    # --base: the slug of a record this branch deleted must not be named in any other file (CI: same check, base fetched by the script).
    run_step "board check" scripts/check-board.sh --base "$BASE_REF"

    # The links between docs/roadmap.md, design/, BOARD.md and docs/epics/, both ways (docs/roadmap.md, "How the links work";
    # 385 PR 4). Forecast 0.1 to 0.5 s; an unreadable source fails it. CI's tooling job runs its --self-test.
    run_step "roadmap links" scripts/check-roadmap-links.sh

    # Protected paths (.github/CODEOWNERS): the file must be valid. Same command as CI's tooling job.
    run_step "protected paths" scripts/check-protected-paths.sh --validate

    # The workflow's settings. CI's tooling job runs the script's --self-test, which also validates the committed settings.
    run_step "workflow config" check_workflow_config
    gate_weaker_lines "$GATE_STEP_LOG"

    # A diff that touches .github/workflows/pr-review.yml, or adds a reference to secrets in a workflow file, is pushed
    # by the owner, not the agent (agent-loop, section 5). The push hook allows a push only after this gate passed,
    # so a failure here keeps the agent from pushing such a branch. Every other workflow change passes.
    run_step "workflow guard" scripts/check-workflow-guard.sh --base "$BASE_REF"

    # A push trigger may name only branches that never have a pull request (main): a push run and a pull_request run for the
    # same head commit are two runs. CI's tooling job runs this script's --self-test, which also scans the committed workflows.
    run_step "ci triggers" scripts/check-ci-triggers.sh

    # No println/print in production Kotlin: detekt cannot see them (config/detekt/detekt.yml). Same command as CI's tooling job.
    run_step "no println" scripts/check-no-println.sh

    # Every swiftlint:disable comment under iosApp/ has a ` - <reason>` (SwiftLint accepts one without). Same command as CI's tooling job.
    run_step "swiftlint disable reason" scripts/check-swiftlint-disable-reason.sh

    # The app and the widget carry one version and one build number: every MARKETING_VERSION and every
    # CURRENT_PROJECT_VERSION of the Xcode project is equal (docs/release/ios-release-build.md). Same as CI's tooling job.
    run_step "ios version settings" scripts/check-ios-version-settings.sh

    # The colors in the code of both apps equal the color tokens of design/tokens.json, light and dark, and no production
    # Kotlin under androidApp/ reads a Material color role without a token. Same command as CI's tooling job.
    run_step "design tokens" scripts/check-design-tokens.sh

    # scripts/README.md indexes every script under scripts/ (one line each). Same as CI's tooling job.
    run_step "scripts index check" scripts/checks/scripts-index.sh --check

    # The lists of heavy scripts (config/workflow/scope.json) must name every script that a build or test
    # step runs, or a script change would be called light by mistake. In CI `classify-changes.sh --github`
    # runs the same check first and fails its step.
    run_step "heavy scripts check" scripts/check-heavy-scripts.sh

    run_step "kover floors" check_kover_floors
    run_step "ios coverage floors" check_ios_coverage_floors
    run_step "room schema" check_room_schema

    # No term of this project in a method file, and no method script that config/workflow/neutral-files.txt lacks
    # (docs/epics/neutral-workflow.md, V9). About 2.5 s. CI's tooling job runs its --self-test.
    run_step "neutral check" scripts/check-neutral.sh

    # Script self-tests: the lists scripts/checks/self-tests-tooling.list and scripts/checks/self-tests.list, which
    # CI runs too. Their check fails when a script with a --self-test is on neither. Last in (a): together they take
    # minutes, every other check of (a) about a second.
    run_step "self-test list check" scripts/checks/self-tests.sh --check
    gate_run_self_tests "script self-tests (tooling, macos)" tooling macos
}

# --- (b) the static checks of both platforms (unless the decision is light), cheapest first ---------------------------

gate_have_swiftlint() {
    command -v swiftlint >/dev/null 2>&1
}

# gate_clear_room_output: clears Room's schema build output before the first Gradle step (lint, the tests and assembleDebug
# all run :data:copyRoomSchemas). Room writes it only when the schema differs from the committed one, so an entity
# change that was built and then reverted leaves a stale file that copyRoomSchemas would copy back over
# data/schemas/, a false red in "room schema export fresh". Without it the KSP tasks run again (about 2 seconds
# on a warm build) and write it only for a real difference; copyRoomSchemas finds no source and leaves
# data/schemas/ alone. scripts/check-room-schema.sh --self-test checks that it comes first, also when the static checks
# are left out for a noted --static pass (gate_static_taken_over).
gate_clear_room_output() {
    rm -rf "$REPO_ROOT/data/build/intermediates/room/schemas"
}

# gate_static_kover_tasks: prints the Gradle tasks of the static coverage step (entry 424), one per line, or `ALL` and the
# reason on the next line when every module's koverVerify runs, or nothing when no changed file is in a module with a floor.
# The modules with a floor are the keys of config/kover-floors.properties (each module's build file reads its own entry
# by its directory name); a key is mapped to the one `include(":...")` of settings.gradle.kts whose last segment is the
# key. When either file cannot be read, or a key maps to no project or to more than one, it is ALL (the stricter side).
# A change of the floors, the settings, the root build files or gradle/ counts as every module with a floor.
gate_static_kover_tasks() {
    local floors="$REPO_ROOT/config/kover-floors.properties" settings="$REPO_ROOT/settings.gradle.kts"
    local keys includes key matches project dir path tasks="" all=false
    if [ ! -r "$floors" ] || [ ! -r "$settings" ]; then printf 'ALL\nconfig/kover-floors.properties or settings.gradle.kts cannot be read\n'; return 0; fi
    keys="$(sed -n 's/^\([A-Za-z0-9_-]*\)=.*$/\1/p' "$floors")"
    includes="$(grep -oE 'include\("(:[A-Za-z0-9_-]+)+"\)' "$settings" | sed 's/^include("//; s/")$//')"
    if [ -z "$keys" ] || [ -z "$includes" ]; then printf 'ALL\nno module with a floor, or no project, could be read\n'; return 0; fi
    while IFS= read -r path; do
        case "$path" in
            config/kover-floors.properties | settings.gradle.kts | build.gradle.kts | gradle.properties | gradle/*) all=true ;;
        esac
    done <<< "${CHANGED_FILES:-}"
    for key in $keys; do
        matches="$(printf '%s\n' "$includes" | awk -F: -v k="$key" '$NF == k')"
        if [ "$(printf '%s\n' "$matches" | grep -c .)" != 1 ]; then printf 'ALL\nthe floor %s names no project of settings.gradle.kts, or more than one\n' "$key"; return 0; fi
        project="$matches"; dir="$(printf '%s' "${project#:}" | tr ':' '/')"
        if [ "$all" = true ]; then tasks="$tasks$project:koverVerify"$'\n'; continue; fi
        while IFS= read -r path; do
            case "$path" in "$dir"/*) tasks="$tasks$project:koverVerify"$'\n'; break ;; esac
        done <<< "${CHANGED_FILES:-}"
    done
    printf '%s' "$tasks"
}

# gate_static_kover: the coverage floors of the modules this branch changes, in the static part (entry 424: #654 missed
# core-ui's floor only in the full gate, after the local review). The full gate keeps its own `coverage verify` of every
# module; a noted --static pass leaves this step out of the full gate with the rest of the static part.
gate_static_kover() {
    local out
    out="$(gate_static_kover_tasks)"
    case "$out" in
        "") gate_skip "coverage verify (static)" "no changed file is in a module with a floor" ;;
        ALL*) echo "    coverage verify (static): every module, because $(printf '%s\n' "$out" | sed -n 2p)"
            run_step "coverage verify (static)" ./gradlew koverVerify --console=plain ;;
        *) echo "    coverage verify (static): $(printf '%s' "$out" | sed 's/:koverVerify$//' | tr '\n' ' ')"
            # shellcheck disable=SC2046
            run_step "coverage verify (static)" ./gradlew $(printf '%s' "$out" | tr '\n' ' ') --console=plain ;;
    esac
}

# gate_swift_api_due: 0 when a changed file can change the API that Swift sees of the shared framework: production code or a
# build file of domain, data, core or shared, the build files of IOS_PATHS outside iosApp/ and shared-uitest/, or the dump
# itself. Also 0 when the changed files could not be read exactly (fail safe).
gate_swift_api_due() {
    local path
    [ -z "${GATE_CHANGES_PROBLEM:-}" ] || return 0
    while IFS= read -r path; do
        case "$path" in
            config/swift-api/*) return 0 ;;
            iosApp/* | shared-uitest/* | config/* | */src/*Test/*) continue ;;
        esac
        if gate_ios_path "$path"; then return 0; fi
    done <<< "${CHANGED_FILES:-}"
    return 1
}

# gate_static_swift_api: the Swift API check in the static part (owner decision of 2026-12-31: #768 missed the dump only in
# the full gate, after the local review). The full gate keeps its own `swift api dump`, on the framework the iOS build links.
gate_static_swift_api() {
    if gate_swift_api_due; then
        run_step "swift api dump (static)" bash -c 'scripts/build-kmp-framework.sh && scripts/check-swift-api.sh'
    else
        gate_skip "swift api dump (static)" "no changed file can change the API of the shared framework"
    fi
}

gate_static_checks() {
    # test-only keeps SwiftLint on whatever the test source is (D6: the steps that stay on).
    if [ "$RUN_IOS_STEPS" = true ] || [ "$DECISION" = test-only ]; then
        if ! gate_have_swiftlint; then
            echo "  FAIL  swiftlint: not installed (scripts/swiftlint-pin.sh --install <dir>, then put <dir> first on PATH)"
            gate_stop "swiftlint"
        fi
        # The version in config/swiftlint.pin is what CI installs; another version here could pass what CI fails.
        run_step "swiftlint version" scripts/swiftlint-pin.sh --check
        run_step "swiftlint" bash -c 'cd iosApp && swiftlint lint --strict'
        # The SwiftLint rules' self-tests, group `ios-swiftlint` of scripts/checks/self-tests.list: the
        # two rules that keep hardcoded user-visible strings out of iOS code, and the `optional_try`
        # custom rule with its "Invalid configuration" check. They need swiftlint, like the step above.
        gate_run_self_tests "script self-tests (ios-swiftlint)" ios-swiftlint
    fi
    if [ "$DECISION" = full ]; then
        gate_clear_room_output
        run_step "android lint"  ./gradlew lint --console=plain
        # All of detekt's source sets, androidTest and androidHostTest included (detektTyped is the type-resolution run).
        run_step "detekt"        ./gradlew detekt detektTyped --console=plain
        gate_static_kover
        gate_static_swift_api
    elif [ "$DECISION" = test-only ]; then
        # The same clearing first (the test tasks run :data:copyRoomSchemas as well), then detekt, and Android lint
        # only for a Kotlin test change (D6; O2: KMP test sources count as Kotlin).
        gate_clear_room_output
        if [ -n "$TEST_GRADLE_TASKS" ]; then
            run_step "android lint"  ./gradlew lint --console=plain
        else
            gate_skip "android lint" "test-only: no Kotlin test source changed"
        fi
        run_step "detekt"        ./gradlew detekt detektTyped --console=plain
        gate_static_kover
    fi
}

# gate_static_taken_over: the full gate leaves (a) and (b) out because --static passed for this commit. What they do besides
# checking still has to happen: the WEAKER lines of that run's workflow config step are shown again, and Room's stale
# output is cleared before the first Gradle step.
gate_static_taken_over() {
    gate_weaker_lines "$GATE_STATIC_LOGS"/*-workflow-config.log
    gate_clear_room_output
}

# --- before the long steps (full gate only): what would make them fail for a reason that is not the branch ------------

# The iOS build needs this git-ignored file (README "iOS", step 2; CI writes a placeholder).
# Without it xcodebuild fails at settings resolution (LEARNINGS.md, item 4). It holds a Maps key: this is an
# existence test only, the file is never read, sourced or printed, and the gate never creates it. Fail-safe:
# anything that makes the test false (no file, a directory, an unreadable parent directory) stops the gate;
# nothing here can skip the iOS steps.
IOS_SECRETS_CONFIG="iosApp/TrailMetrics/Secrets.xcconfig"
ios_secrets_config_present() {
    [ -f "$REPO_ROOT/$IOS_SECRETS_CONFIG" ] && return 0
    echo "!!  iOS secrets config missing: $IOS_SECRETS_CONFIG"
    echo "    This branch's changes need the iOS steps, and the iOS build cannot start without"
    echo "    this git-ignored file. Create it as README.md, \"Setup\" > \"iOS\", step 2 describes,"
    echo "    in this checkout (a new clone or worktree does not have it). Never commit it."
    return 1
}

gate_pre_long_checks() {
    if [ "$RUN_IOS_STEPS" = true ]; then
        pre_long_check "iOS secrets config" ios_secrets_config_present
    fi
    # Gate run 9 of the session-ended epic: the Android UI step failed after about 20 minutes because another
    # subtask's emulator-5560 was still attached. Only that serial, the dedicated one (scripts/check-ui-emulator-free.sh);
    # the developer's own emulator does not trip it, and the gate never ends an emulator.
    if gate_ui_due android; then
        pre_long_check "ui emulator free" scripts/check-ui-emulator-free.sh
    fi
    if [ "$DECISION" = test-only ]; then
        gate_skip "iOS secrets config" "test-only: no iOS app build (the package tests do not read it)"
        gate_skip "ui emulator free" "test-only: no UI suite"
    fi
}

# --- (w) the checks that only a change of certain files calls for (full gate only, any decision) ----------------------

# The files that can disconnect a check, as patterns of a `case` (`*` also matches `/`): every script, the workflow's
# settings, detekt's settings, SwiftLint's settings at any depth and its pin, the Gradle build files at any depth and the
# version catalog.
GATE_WIRING_PATHS=(
    'scripts/*'
    'config/workflow/*'
    'config/detekt/*'
    '.swiftlint.yml' '*/.swiftlint.yml'
    'config/swiftlint.pin'
    '*.gradle.kts' '*.gradle'
    'gradle.properties' '*/gradle.properties'
    'gradle/libs.versions.toml'
)

# gate_second_project_due: 0 when the second project runs: the branch's own diff has a file of the method
# (SECOND_PROJECT_PATHS, gate_read_method_list), the diff cannot be read, or the list cannot be read; GATE_DIFF_WHY says why.
gate_second_project_due() {
    if [ -n "$SECOND_PROJECT_PROBLEM" ]; then
        GATE_DIFF_WHY="$SECOND_PROJECT_PROBLEM"
        return 0
    fi
    gate_diff_has "is a file of the method" "${SECOND_PROJECT_PATHS[@]}"
}

# Another check of this kind: its own list of patterns, and the same five lines with its name. When the list of method files
# cannot be read, both run.
gate_diff_checks() {
    if [ -n "$SECOND_PROJECT_PROBLEM" ] || gate_diff_has "can disconnect a check" "${GATE_WIRING_PATHS[@]}"; then
        [ -z "$SECOND_PROJECT_PROBLEM" ] || GATE_DIFF_WHY="$SECOND_PROJECT_PROBLEM"
        echo "==> gate wiring: $GATE_DIFF_WHY"
        run_step "gate wiring" scripts/checks/gate-wiring.sh
    else
        gate_skip "gate wiring" "$GATE_DIFF_WHY"
    fi
    # scripts/checks/second-project.sh: the method's files, copied out of this repository, run a small project of another
    # kind in a temporary folder (docs/epics/neutral-workflow.md, "The second project stays on this machine"). 0.5 to 1.5
    # minutes, so only for a change of the method; never in --static, and not in CI.
    if gate_second_project_due; then
        echo "==> second project: $GATE_DIFF_WHY"
        run_step "second project" scripts/checks/second-project.sh
    else
        gate_skip "second project" "$GATE_DIFF_WHY"
    fi
}

# --- (c) unit tests of both platforms ---------------------------------------------------------------------------------

gate_unit_tests() {
    local ios_packages=""
    if [ "$DECISION" = full ]; then
        run_step "unit tests"    ./gradlew allTests test --console=plain
    elif [ "$DECISION" = test-only ]; then
        if [ -n "$TEST_GRADLE_TASKS" ]; then
            # One word per task; gate_read_test_scope accepted only task names (letters, digits, `:`, `_`, `-`).
            # shellcheck disable=SC2086
            run_step "unit tests (test-only)" ./gradlew $TEST_GRADLE_TASKS --console=plain
        else
            gate_skip "unit tests" "test-only: no Kotlin test source changed"
        fi
        if [ -z "$TEST_IOS_PACKAGES" ]; then
            gate_skip "KMP XCFramework (test-only variant)" "test-only: no iOS package test changed"
            gate_skip "iOS package tests" "test-only: no iOS package test changed"
            gate_skip "iOS package coverage" "test-only: no iOS package test changed"
        fi
        ios_packages="$TEST_IOS_PACKAGES"
    fi
    # test-only with iOS packages: the test-only variant still builds (O10: the package tests link it), and only the
    # named packages are tested.
    if [ "$RUN_IOS_STEPS" = true ] || [ -n "$ios_packages" ]; then
        # The Swift package tests use the Kotlin test support (SwiftTestFlow and the rest), which only
        # the test-only variant of the framework holds (:shared-uitest, ADR-002 "Amendment"). So the
        # variant is built here first (a dependency: it runs before the package tests that link it), the
        # way CI's ios-build job builds it. The production build in (d) switches back (the stamp records the variant).
        run_step "KMP XCFramework (test-only variant)" scripts/build-kmp-framework.sh --variant uitest

        # Every iosApp/Packages/<Name>/ with a Tests/ directory is tested; others are skipped. With arguments
        # (test-only), only the packages they name; a named package that does not exist fails the step. Each package's
        # coverage (docs/quality/ios-coverage.md) goes to <coverage dir>/<Name>.xcresult and, as xccov's JSON report,
        # <Name>.json, which the next step reads.
        local coverage_dir="$GATE_LOG_DIR/ios-coverage"
        # shellcheck disable=SC2016,SC2086 # the script is single-quoted on purpose; one word per package name
        run_step "iOS package tests" bash -c '
            set -uo pipefail
            coverage_dir="$1"
            shift
            mkdir -p "$coverage_dir" || exit 1
            filter="$PWD/scripts/filter-xcode-log.sh"
            if [ ! -f "$filter" ] || [ ! -x "$filter" ]; then
                echo "scripts/filter-xcode-log.sh is missing or not executable: xcodebuild not run"
                exit 1
            fi
            SIM_ID="$(xcrun simctl list devices available iPhone \
                | grep -oE "[0-9A-F]{8}-([0-9A-F]{4}-){3}[0-9A-F]{12}" | tail -1)"
            if [ -z "$SIM_ID" ]; then
                echo "No available iPhone simulator (see LEARNINGS.md: xcodebuild -downloadPlatform iOS)"
                exit 1
            fi
            status=0
            if [ "$#" -gt 0 ]; then
                pkgs=()
                for name in "$@"; do
                    if [ ! -f "iosApp/Packages/$name/Package.swift" ]; then
                        echo "--- $name: no iosApp/Packages/$name/Package.swift, but the test-only scope names it"
                        exit 1
                    fi
                    pkgs+=("iosApp/Packages/$name/")
                done
            else
                pkgs=(iosApp/Packages/*/)
            fi
            for pkg in "${pkgs[@]}"; do
                name="$(basename "$pkg")"
                if [ ! -d "$pkg/Tests" ]; then
                    echo "--- $name: no Tests/, skipped"
                    continue
                fi
                echo "--- $name: xcodebuild test"
                rm -rf "$coverage_dir/$name.xcresult" "$coverage_dir/$name.json"
                (cd "$pkg" && xcodebuild test \
                    -scheme "$name" \
                    -destination "platform=iOS Simulator,id=$SIM_ID" \
                    -skipMacroValidation \
                    -enableCodeCoverage YES \
                    -resultBundlePath "$coverage_dir/$name.xcresult" \
                    CODE_SIGNING_ALLOWED=NO 2>&1 | "$filter") || status=1
                xcrun xccov view --report --json "$coverage_dir/$name.xcresult" >"$coverage_dir/$name.json" \
                    || { echo "--- $name: no coverage report from xccov"; status=1; }
            done
            exit $status
        ' ios-package-tests "$coverage_dir" $ios_packages
        # Each package's logic-file line coverage and its floor, printed on every run (config/ios-package-coverage-floors.properties).
        # shellcheck disable=SC2086 # one word per package name
        run_step "iOS package coverage" scripts/check-ios-coverage.sh --results "$coverage_dir" $ios_packages
    fi
}

# --- (d) coverage verify and the builds -------------------------------------------------------------------------------

# Coverage report (Kover, merged across modules in the root project). Best-effort: never stops the gate; the
# enforced part is the "coverage verify" step.
gate_coverage_report() {
    local out line
    out="$(mktemp 2>/dev/null || echo "")"
    if [ -n "$out" ] \
        && ./gradlew :koverXmlReport :koverHtmlReport :koverLog --console=plain >"$out" 2>&1; then
        line="$(grep -m1 'line coverage:' "$out" | sed 's/^.*line coverage: *//' || true)"
        echo "    merged line coverage: ${line:-unknown}"
        echo "    report: $REPO_ROOT/build/reports/kover/html/index.html (XML: build/reports/kover/report.xml)"
    else
        echo "    warning: coverage report failed; continuing (does not affect the gate result)"
        [ -n "$out" ] && tail -n 20 "$out" | sed 's/^/    /'
    fi
    [ -n "$out" ] && rm -f "$out"
    return 0
}

gate_builds() {
    if [ "$DECISION" = full ]; then
        echo "==> coverage report (best-effort, non-blocking)"
        GATE_CURRENT_STEP="coverage report"
        gate_exec gate_coverage_report || true

        # Regression gate: each module's koverVerify rules (minimum line coverage in domain, data and
        # the three androidApp feature modules, values in config/kover-floors.properties; the other
        # modules have no rules yet).
        run_step "coverage verify" ./gradlew koverVerify --console=plain

        run_step "assembleDebug" ./gradlew assembleDebug --console=plain
        # Crashlytics without Analytics or the advertising ID (owner decision 2026-11-25): reads the merged manifest
        # that assembleDebug just wrote.
        run_step "no analytics (android)" scripts/check-no-analytics-linked.sh --android

        # Schema export freshness: the build must leave data/schemas/ as committed. Room's KSP step
        # rewrites the current version's schema file when an entity changed without a version bump,
        # and adds a file for a new version. A converter that keeps its column type does not change
        # the exported schema, so this step does not see it (the migration harness and pr-review
        # item 12 do). Only after the Gradle build ran.
        run_step "room schema export fresh" scripts/check-room-schema.sh --check-export-fresh
    elif [ "$DECISION" = test-only ]; then
        # D6 keeps koverVerify on and skips the builds. The schema export check is a check of what the Gradle steps
        # left (koverVerify builds :data too), so it stays; the analytics check reads assembleDebug's output, so not.
        gate_skip "coverage report" "test-only: not run (the enforced part, coverage verify, runs)"
        run_step "coverage verify" ./gradlew koverVerify --console=plain
        gate_skip "assembleDebug" "test-only: no app build"
        gate_skip "no analytics (android)" "test-only: no app build to read"
        run_step "room schema export fresh" scripts/check-room-schema.sh --check-export-fresh
        gate_skip "KMP XCFramework" "test-only: no production framework build"
        gate_skip "production framework check" "test-only: no production framework build"
        gate_skip "swift api dump" "test-only: no production framework build"
        gate_skip "iOS build" "test-only: no iOS app build"
        gate_skip "no analytics (ios)" "test-only: no iOS app build to read"
    fi
    if [ "$RUN_IOS_STEPS" = true ]; then
        # Same hash-gated script as the Xcode scheme pre-action, so the iOS build never links a stale
        # XCFramework, whichever Xcode scheme is picked up.
        run_step "KMP XCFramework" scripts/build-kmp-framework.sh

        # No test-only Kotlin (the Swift test support of :shared-uitest) in the production framework
        # that was just built; the same check runs in CI's ios-build job.
        run_step "production framework check" scripts/check-production-framework.sh

        # The Swift-visible API of the framework just built equals the committed dump (config/swift-api/);
        # the same check runs in CI's ios-build job.
        run_step "swift api dump" scripts/check-swift-api.sh

        # Both xcodebuild steps print their output (stderr too) through scripts/filter-xcode-log.sh,
        # which drops Xcode's dumps of the build settings it passes to script phases (`export NAME\=value`
        # lines, a Maps key among them). pipefail keeps xcodebuild's failure. Fail closed: without an
        # executable filter the step fails before xcodebuild starts, so nothing unfiltered is printed.
        run_step "iOS build" bash -c '
            set -o pipefail
            filter="$PWD/scripts/filter-xcode-log.sh"
            if [ ! -f "$filter" ] || [ ! -x "$filter" ]; then
                echo "scripts/filter-xcode-log.sh is missing or not executable: xcodebuild not run"
                exit 1
            fi
            cd iosApp
            xcodebuild build \
                -project TrailMetrics.xcodeproj \
                -scheme TrailMetrics \
                -destination "generic/platform=iOS Simulator" \
                -skipMacroValidation \
                ARCHS=arm64 \
                EXCLUDED_ARCHS=x86_64 \
                ONLY_ACTIVE_ARCH=NO \
                CODE_SIGNING_ALLOWED=NO 2>&1 | "$filter"
        '
        # The app the step above built: no analytics or advertising-ID code linked (owner decision 2026-11-25).
        run_step "no analytics (ios)" scripts/check-no-analytics-linked.sh --ios
    fi
}

# --- (e) the UI tests: Android, then iOS ------------------------------------------------------------------------------

# run_limited <seconds> <command> [args...]: runs the command with a hard limit for the whole step
# (scripts/run-limited.sh: it kills the command's process group when the limit is hit, exit code 124).
run_limited() {
    scripts/run-limited.sh "$@"
}

# One UI-test step: the platform's runner script under a time limit, with its own elapsed time. The runner prints
# the pins it ran on (emulator and image, simulator and runtime, Xcode). No retry: red is red (tm-testing). The run
# is recorded by scripts/ui-flake.sh (its log, its result), which says when a pass follows a failure that nothing
# related explains: a local flake, counted and logged like a CI flake (pr-workflow, "Flake log"). The record never
# changes the step's result. The runner gets the step's log as TM_UI_STEP_LOG: scripts/ios-ui-tests.sh keeps the
# simulator's log of a run that did not pass next to it (`<step log without .log>-simulator.log`),
# scripts/android-ui-tests.sh the device log (`<step log without .log>-logcat.log`). An iOS run of an epic subtask's
# selection (GATE_UI_CLASSES, gate_ui_select) and a run of the basic tests are recorded with --selected, so ui-flake.sh
# never takes such a pass as the pass of a flake. A run of the basic tests that passed fails here when one of them did not
# run (ui_expected_tests_ran).
ui_tests_step() {
    local label="$1" platform="$2" limit="$3" started=$SECONDS status log result basic expected
    local -a selected=()
    shift 3
    log="$(mktemp)"
    basic="$(gate_ui_basic_tests "$platform")"
    expected="$basic"
    if [ -z "$basic" ] && [ "$platform" = ios ] && [ -n "${GATE_UI_CLASSES:-}" ]; then expected="$(tr ' ' '\n' <<< "$GATE_UI_CLASSES")"; fi
    # The results of an earlier run must not count for this one.
    if [ -n "$basic" ] && [ "$platform" = android ]; then rm -f "$ANDROID_UI_RESULTS"/TEST-*.xml; fi
    TM_UI_STEP_LOG="$GATE_STEP_LOG" run_limited "$limit" "$@" 2>&1 | tee "$log"
    status=${PIPESTATUS[0]}
    if [ $status -eq 124 ]; then
        echo "$label: timeout, the step was killed at the limit of ${limit} s"
    fi
    echo "$label: $((SECONDS - started)) s (limit ${limit} s)"
    if [ $status -eq 0 ] && [ -n "$expected" ] && ! ui_expected_tests_ran "$platform" "$log" "$expected"; then status=1; fi
    result=fail
    [ $status -eq 0 ] && result=pass
    if [ -n "$expected" ]; then selected=(--selected); fi
    gate_ui_flake_record --platform "$platform" --result "$result" --log "$log" --context gate ${selected[@]+"${selected[@]}"} || true
    rm -f "$log"
    return $status
}
# ui_expected_tests_ran <platform> <log of the run> <tests, one per line>: 0 when every one of these classes had a test that ran
# and passed in this run (owner decision of 2026-12-23: a green exit code alone does not show that a test ran). A skipped
# test does not count, and a result that cannot be read is a no. iOS: the lines `Test Case '-[<target>.<Class> <test>]'
# passed` of the log. Android: Gradle's result files, which the step removed before the run.
ANDROID_UI_RESULTS="androidApp/app/build/outputs/androidTest-results/connected/debug"
ui_expected_tests_ran() {
    local platform="$1" log="$2" tests="$3" test passed skipped="" missing=0
    case "$platform" in
        ios)
            passed="$(sed -n "s/^Test Case '-\[\([A-Za-z0-9_]*\)\.\([A-Za-z0-9_]*\) [^]]*\]' passed .*/\1\/\2/p" "$log")"
            skipped="$(sed -n "s/^Test Case '-\[\([A-Za-z0-9_]*\)\.\([A-Za-z0-9_]*\) [^]]*\]' skipped .*/\1\/\2/p" "$log")"
            ;;
        android) passed="$(android_ui_tests_passed)" ;;
        *) passed="" ;;
    esac
    while IFS= read -r test; do
        if grep -qxF -- "$test" <<< "$passed"; then
            echo "expected UI test ran and passed: $test"
        elif [[ " $UI_CLASSES_THAT_SKIP " == *" $test "* ]] && grep -qxF -- "$test" <<< "$skipped"; then
            echo "expected UI test started and skipped itself, as in the full suite: $test"
        else
            echo "!! expected UI test did not run: $test"
            missing=1
        fi
    done <<< "$tests"
    return $missing
}
# android_ui_tests_passed: the classes of Gradle's result files that have a passed test, one per line.
android_ui_tests_passed() {
    python3 -I -S -c '
import sys, xml.etree.ElementTree as tree
for path in sys.argv[1:]:
    for case in tree.parse(path).getroot().iter("testcase"):
        if not any(part.tag in ("skipped", "failure", "error") for part in case):
            print(case.get("classname"))' "$ANDROID_UI_RESULTS"/TEST-*.xml 2>/dev/null
}
# gate_ui_flake_record <args>: records a UI-test run with scripts/ui-flake.sh. Its own function so the self-test can
# see the arguments.
gate_ui_flake_record() {
    scripts/ui-flake.sh --record "$@"
}

# ui_suite_not_run <name>: the two lines of a suite that this gate leaves out.
ui_suite_not_run() {
    echo "==> $1"
    if [ "${UI_RISK_SKIP:-false}" = true ]; then
        echo "    skipped: $UI_RISK_NOTE"
    else
        echo "    skipped: the UI scope of this branch is $UI_SCOPE (decision $DECISION)"
    fi
}

gate_ui_tests() {
    local basic test tests=""
    local -a named=()
    if [ "$DECISION" = test-only ]; then
        echo "==> Android UI tests"
        echo "    skipped: test-only diff (scripts/classify-changes.sh --test-scope): no UI suite runs"
        echo "==> iOS UI tests"
        echo "    skipped: test-only diff (scripts/classify-changes.sh --test-scope): no UI suite runs"
        return 0
    fi
    # The Android UI tests: the full instrumented suite on the dedicated AVD (scripts/android-ui-tests.sh boots
    # it, prints the emulator, image, API and ABI it ran on, and goes through heavy-run like every Gradle run).
    # With basic tests (gate_ui_basic_tests) only those run: the runner's filter takes several classes, separated by commas.
    if gate_ui_due android; then
        basic="$(gate_ui_basic_tests android)"
        if [ -n "$basic" ]; then
            tests="${basic//$'\n'/,}"
            echo "==> Android UI tests: the basic tests only (scripts/classify-changes.sh --ui-basic)"
            run_step "Android UI tests" ui_tests_step "Android UI tests" android "$ANDROID_UI_LIMIT" scripts/android-ui-tests.sh --tests "$tests"
        else
            run_step "Android UI tests" ui_tests_step "Android UI tests" android "$ANDROID_UI_LIMIT" scripts/android-ui-tests.sh
        fi
    else
        ui_suite_not_run "Android UI tests"
    fi
    # The iOS UI tests: the full suite of scheme TrailMetricsUITests on the pinned simulator
    # (scripts/ios-ui-tests.sh builds the test-only variant, prints the simulator, runtime and Xcode it ran
    # on and filters the log through scripts/filter-xcode-log.sh; a run that did not pass keeps the simulator's log
    # next to the step's log). Only when the branch's UI scope includes iOS.
    # Last: `--variant uitest` leaves the test-only framework at the debug path, and a normal build after it
    # rebuilds the production one. With an iOS UI selection (gate_ui_select), only the selected
    # classes run, in the same one run of the script, and so do the basic tests.
    if [ "$RUN_IOS_STEPS" = true ] && gate_ui_due ios; then
        basic="$(gate_ui_basic_tests ios)"
        if [ -n "$basic" ]; then
            while IFS= read -r test; do named+=(--tests "$test"); done <<< "$basic"
            echo "==> iOS UI tests: the basic tests only (scripts/classify-changes.sh --ui-basic)"
            run_step "iOS UI tests" ui_tests_step "iOS UI tests" ios "$IOS_UI_LIMIT" scripts/ios-ui-tests.sh "${named[@]}"
        elif [ -n "${GATE_UI_CLASSES:-}" ]; then
            local class
            local -a selected=()
            for class in $GATE_UI_CLASSES; do selected+=(--tests "$class"); done
            echo "==> iOS UI tests: the selection of ${GATE_SUBTASK_LABEL:+epic subtask }${GATE_SUBTASK_LABEL:-this branch} ($((${#selected[@]} / 2)) classes, scripts/classify-changes.sh --ui-select)"
            run_step "iOS UI tests" ui_tests_step "iOS UI tests" ios "$IOS_UI_LIMIT" scripts/ios-ui-tests.sh "${selected[@]}"
        else
            run_step "iOS UI tests" ui_tests_step "iOS UI tests" ios "$IOS_UI_LIMIT" scripts/ios-ui-tests.sh
        fi
    else
        ui_suite_not_run "iOS UI tests"
    fi
}

# --- the self-test's part (scripts/pre-push-check.sh --self-test; nothing else calls these functions) -----------------

# Words that belong to this project: the self-test fails when the gate script itself has one of them (any case).
GATE_SELF_TEST_OWN_WORDS='trailmetrics|android|ios|iosApp|gradle|gradlew|xcode|xcodebuild|xcframework|kotlin|swift|swiftlint|detekt|kover|room|emulator|simulator'

# gate_expected_steps <part>: the decided order (owner decision, chore/gate-stop-at-first-failure), each step followed by
# `|`, when everything is due: `repo` (a), `static` (b), `machine` the checks before the long steps, `long` (c) to (e), and
# `diff` (w) when its every check is due. (w) is not due in the scratch repository of the self-test unless a case says so,
# and the triggers have cases of their own; nor is `swift api dump (static)`, last of (b), whose cases are P1c. A change of the order changes this list in the same diff. The self-tests are
# the self-test's own: `fake <groups> self-test <n>`.
gate_expected_steps() {
    case "$1" in
        repo) echo 'board check|roadmap links|protected paths|workflow config|workflow guard|ci triggers|no println|swiftlint disable reason|ios version settings|design tokens|scripts index check|heavy scripts check|kover floors|ios coverage floors|room schema|neutral check|self-test list check|fake tooling+macos self-test 1|fake tooling+macos self-test 2|' ;;
        diff) echo 'gate wiring|second project|' ;;
        static) echo 'swiftlint version|swiftlint|fake ios-swiftlint self-test 1|fake ios-swiftlint self-test 2|android lint|detekt|coverage verify (static)|' ;;
        machine) echo 'iOS secrets config|ui emulator free|' ;;
        long) echo 'unit tests|KMP XCFramework (test-only variant)|iOS package tests|iOS package coverage|coverage report|coverage verify|assembleDebug|no analytics (android)|room schema export fresh|KMP XCFramework|production framework check|swift api dump|iOS build|no analytics (ios)|Android UI tests|iOS UI tests|' ;;
        *) return 1 ;;
    esac
}

# gate_self_test_conditions <iOS steps> <Android UI> <iOS UI> <test-only Gradle tasks> <test-only iOS packages>: the
# conditions of one run of the self-test's st_run.
gate_self_test_conditions() {
    RUN_IOS_STEPS="$1"
    GATE_UI_PLATFORMS=""
    [ "$2" != true ] || GATE_UI_PLATFORMS=android
    [ "$3" != true ] || GATE_UI_PLATFORMS="$GATE_UI_PLATFORMS ios"
    TEST_GRADLE_TASKS="$4"
    TEST_IOS_PACKAGES="$5"
    ANDROID_UI_LIMIT=1
    IOS_UI_LIMIT=1
    gate_have_swiftlint() { return 0; }
}

# gate_project_self_test: the cases of this project's steps and conditions. Called inside the self-test: it uses that one's
# helpers (st_run, st_steps, st_last, st_ok, st_bad), its scratch repository $st_repo at $st_sha and its lists $a (group a),
# $b (group b) and $full.
gate_project_self_test() {
    # P1. The order. Belt and braces for the one move the owner named: no UI step before detekt and the unit tests.
    case "$(st_steps order)" in
        *'Android UI tests|'*'detekt|'* | *'iOS UI tests|'*'detekt|'* | *'Android UI tests|'*'unit tests|'*) st_bad "a UI step runs before detekt or the unit tests" ;;
        *) st_ok "the UI steps come after detekt and the unit tests" ;;
    esac
    # P1b. The static coverage step (entry 424): with this project's floors and settings in the scratch repository, a change
    # in core-ui runs core-ui's koverVerify alone and a missed floor stops --static with that step; a docs change runs
    # none; a floor that names no project runs every module (the stricter side).
    printf 'domain=97\ncore-ui=80\n' > "$st_repo/config-kover.tmp"; mkdir -p "$st_repo/config"; mv "$st_repo/config-kover.tmp" "$st_repo/config/kover-floors.properties"
    printf 'include(":androidApp:core-ui")\ninclude(":domain")\n' > "$st_repo/settings.gradle.kts"
    CHANGED_FILES="androidApp/core-ui/src/main/A.kt" st_run static full false false false "coverage verify (static)" kover-miss
    if [ "$(st_last kover-miss)" = "STATIC_EXIT 1 HEAD $st_sha" ] && grep -q '^  FAIL  coverage verify (static)' "$ST_ROOT/kover-miss.out" \
        && grep -qxF 'coverage verify (static): ./gradlew :androidApp:core-ui:koverVerify --console=plain' "$ST_ROOT/kover-miss.args" \
        && grep -qF 'coverage verify (static): :androidApp:core-ui' "$ST_ROOT/kover-miss.out"; then
        st_ok "--static on a commit that misses core-ui's floor stops at that module's coverage step"
    else st_bad "the static coverage step for core-ui: $(st_last kover-miss); $(grep 'coverage verify' "$ST_ROOT/kover-miss.args" "$ST_ROOT/kover-miss.out" | tr '\n' ' ')"; fi
    CHANGED_FILES="docs/a.md" st_run static full false false false - kover-none
    case "$(st_steps kover-none)" in
        *'coverage verify (static)'*) st_bad "a docs change ran the static coverage step: $(st_steps kover-none)" ;;
        *) if grep -q '^  skip  coverage verify (static)' "$ST_ROOT/kover-none.out"; then st_ok "a change in no module with a floor runs no static coverage step"
           else st_bad "the skip of the static coverage step is not printed"; fi ;;
    esac
    printf 'domain=97\ncore-ui=80\nmissing-module=50\n' > "$st_repo/config/kover-floors.properties"
    CHANGED_FILES="androidApp/core-ui/src/main/A.kt" st_run static full false false false - kover-all
    if grep -qxF 'coverage verify (static): ./gradlew koverVerify --console=plain' "$ST_ROOT/kover-all.args" \
        && grep -qF 'every module, because the floor missing-module names no project' "$ST_ROOT/kover-all.out"; then
        st_ok "a floor that names no project runs every module's coverage step"
    else st_bad "a floor without a project: $(grep 'coverage verify' "$ST_ROOT/kover-all.args" | tr '\n' ' ')"; fi
    rm -rf "$st_repo/config" "$st_repo/settings.gradle.kts"
    # P1c. The static Swift API check: a change of shared code builds the framework and compares it, last of the static part,
    # and a difference stops --static there; a change that cannot reach the framework's API runs none and says so; a file list
    # that could not be read runs it.
    CHANGED_FILES="domain/src/commonMain/kotlin/A.kt" st_run static full true false false "swift api dump (static)" api-miss
    if [ "$(st_last api-miss)" = "STATIC_EXIT 1 HEAD $st_sha" ] && [ "$(tail -n 1 "$ST_ROOT/api-miss.steps")" = "swift api dump (static)" ] \
        && grep -qxF 'swift api dump (static): bash -c scripts/build-kmp-framework.sh && scripts/check-swift-api.sh' "$ST_ROOT/api-miss.args"; then
        st_ok "--static on a change of shared code stops at the Swift API check when the API differs from the dump"
    else st_bad "the static Swift API check: $(st_last api-miss); $(st_steps api-miss)"; fi
    CHANGED_FILES="iosApp/TrailMetrics/A.swift" st_run static full true false false - api-none
    case "$(st_steps api-none)" in
        *'swift api dump (static)'*) st_bad "a Swift change ran the static Swift API check: $(st_steps api-none)" ;;
        *) if grep -q '^  skip  swift api dump (static)' "$ST_ROOT/api-none.out"; then st_ok "a change of Swift code alone runs no static Swift API check"
           else st_bad "the skip of the static Swift API check is not printed"; fi ;;
    esac
    rm -f "$st_repo/.git/.static-passed" # of the --static run above
    local api_path
    for api_path in shared/src/iosMain/kotlin/A.kt core/src/commonMain/kotlin/A.kt data/src/commonMain/kotlin/A.kt shared/build.gradle.kts \
        gradle/libs.versions.toml scripts/build-kmp-framework.sh config/swift-api/TrailMetricsShared.h; do
        if (GATE_CHANGES_PROBLEM=""; CHANGED_FILES="docs/a.md"$'\n'"$api_path"; gate_swift_api_due); then st_ok "the Swift API check is due for $api_path"
        else st_bad "the Swift API check is not due for $api_path"; fi
    done
    for api_path in domain/src/commonTest/kotlin/A.kt domain/README.md shared-uitest/src/iosMain/kotlin/A.kt androidApp/app/src/main/kotlin/A.kt \
        config/ios-package-coverage-floors.properties ""; do
        if (GATE_CHANGES_PROBLEM=""; CHANGED_FILES="$api_path"; gate_swift_api_due); then st_bad "the Swift API check is due for '$api_path'"
        else st_ok "the Swift API check is not due for '$api_path'"; fi
    done
    if (GATE_CHANGES_PROBLEM="unreadable"; CHANGED_FILES=""; gate_swift_api_due); then st_ok "an unreadable file list runs the Swift API check"
    else st_bad "an unreadable file list left the Swift API check out"; fi
    st_run full full false false false - android-only-no-ui
    if [ "$(st_steps android-only-no-ui)" = "${a}android lint|detekt|coverage verify (static)|unit tests|coverage report|coverage verify|assembleDebug|no analytics (android)|room schema export fresh|" ]; then
        st_ok "without iOS and UI scope no iOS, emulator or UI step runs"
    else st_bad "Android-only, no UI: $(st_steps android-only-no-ui)"; fi
    # The framework variants: the test-only one before the package tests, the production one in (d), and the iOS UI tests,
    # which build the test-only one again, last of all.
    if [ "$(grep -E 'build-kmp-framework|^iOS UI tests:' "$ST_ROOT/order.args" | tr '\n' '/')" \
        = 'KMP XCFramework (test-only variant): scripts/build-kmp-framework.sh --variant uitest/KMP XCFramework: scripts/build-kmp-framework.sh/iOS UI tests: ui_tests_step iOS UI tests ios 1 scripts/ios-ui-tests.sh/' ] \
        && [ "$(tail -n 1 "$ST_ROOT/order.steps")" = "iOS UI tests" ]; then
        st_ok "the production framework is built after the test-only variant, and the iOS UI tests come last"
    else st_bad "the framework variants: $(grep 'build-kmp-framework' "$ST_ROOT/order.args" | tr '\n' '/')"; fi
    # A failure block has Gradle's reason and the error lines, and not the rest.
    local fx_got
    printf '%s\n' 'line one' '* What went wrong:' 'the reason' '* Try:' 'run with --info' 'e: A.kt:1 broken' 'A.kt:2:1: text [MagicNumber]' > "$ST_ROOT/excerpt.log"
    fx_got="$(gate_failure_excerpt "$ST_ROOT/excerpt.log" | tr '\n' '/')"
    if [ "$fx_got" = '      * What went wrong:/      the reason/      e: A.kt:1 broken/      A.kt:2:1: text [MagicNumber]/' ]; then
        st_ok "a failed step shows Gradle's reason and the error lines"
    else st_bad "the failure block: $fx_got"; fi

    # P2. check_workflow_config with a fake script that records its arguments and fails on the option named in ST_WC_FAIL.
    local wc_root="$ST_ROOT/wc" wc_got
    mkdir -p "$wc_root/scripts"
    # st_wc <base> <failing option or ->: `<exit code>|<the script's arguments>|<output>`
    st_wc() {
        local out rc
        : > "$ST_ROOT/wc.args"
        out="$(REPO_ROOT="$wc_root"; BASE_REF="$1"; export ST_WC_ARGS="$ST_ROOT/wc.args" ST_WC_FAIL="$2"; check_workflow_config 2>&1)"; rc=$?
        echo "$rc|$(tr '\n' ';' < "$ST_ROOT/wc.args")|$out"
    }
    st_wc_expect() { # st_wc_expect <why> <want> <base> <failing option>
        wc_got="$(st_wc "$3" "$4")"
        if [ "$wc_got" = "$2" ]; then st_ok "workflow config: $1"; else st_bad "workflow config: $1: got $wc_got, want $2"; fi
    }
    st_wc_expect "a missing script fails" "1||scripts/check-workflow-config.sh is missing or not executable" abc -
    # shellcheck disable=SC2016 # the fake script's own variables
    printf '%s\n' '#!/bin/bash' 'echo "$*" >> "$ST_WC_ARGS"' '[ "$1" != "$ST_WC_FAIL" ]' > "$wc_root/scripts/check-workflow-config.sh"
    st_wc_expect "a script that cannot be started fails" "1||scripts/check-workflow-config.sh is missing or not executable" abc -
    chmod +x "$wc_root/scripts/check-workflow-config.sh"
    # The question for the lists of UI-test classes goes to the classifier; its fake records it in the same way.
    cp "$wc_root/scripts/check-workflow-config.sh" "$wc_root/scripts/classify-changes.sh"
    st_wc_expect "both questions, against the merge-base" "0|--validate;--ui-classes;--base abc;|" abc -
    st_wc_expect "a UI-test class in no list fails" "1|--validate;--ui-classes;|" abc --ui-classes
    st_wc_expect "invalid settings fail" "1|--validate;|" abc --validate
    st_wc_expect "a comparison that fails is a failure" "1|--validate;--ui-classes;--base abc;|" abc --base
    st_wc_expect "no merge-base fails" "1|--validate;--ui-classes;|no merge-base with origin/main: nothing to compare the settings with" HEAD~1 -

    # P3. The test-only class (D6 of docs/epics/gate-speed-and-live-activity-flake.md): one sequence for each kind of
    # test-only diff, the tasks and packages it passes, the steps it skips with their reason, and its pass records.
    local bs ts_kotlin ts_ios ts_both st_missing
    bs='swiftlint version|swiftlint|fake ios-swiftlint self-test 1|fake ios-swiftlint self-test 2|'
    ts_kotlin="$a$bs"'android lint|detekt|coverage verify (static)|unit tests (test-only)|coverage verify|room schema export fresh|'
    ts_ios="$a$bs"'detekt|coverage verify (static)|KMP XCFramework (test-only variant)|iOS package tests|iOS package coverage|coverage verify|room schema export fresh|'
    ts_both="$a$bs"'android lint|detekt|coverage verify (static)|unit tests (test-only)|KMP XCFramework (test-only variant)|iOS package tests|iOS package coverage|coverage verify|room schema export fresh|'
    # st_skip <name> <step>...: the steps that have no `skip` line in $ST_ROOT/<name>.out, or nothing.
    st_skip() {
        local run="$1" step missing=""
        shift
        for step in "$@"; do
            grep -qF -- "$(printf '  skip  %-40s' "$step")" "$ST_ROOT/$run.out" || missing="$missing [$step]"
        done
        printf '%s' "$missing"
    }
    st_run full test-only false false false - to-android ":androidApp:feature-route:test"
    if [ "$(st_steps to-android)" = "$ts_kotlin" ]; then st_ok "Android test-only runs (a), SwiftLint, Android lint, detekt, its tests, coverage verify, the schema check"
    else st_bad "Android test-only ran: $(st_steps to-android)"; fi
    if grep -qxF 'unit tests (test-only): ./gradlew :androidApp:feature-route:test --console=plain' "$ST_ROOT/to-android.args"; then
        st_ok "Android test-only runs only that module's test task"
    else st_bad "Android test-only, the unit test command: $(grep '^unit tests' "$ST_ROOT/to-android.args")"; fi
    st_missing="$(st_skip to-android "KMP XCFramework (test-only variant)" "iOS package tests" "iOS package coverage" "coverage report" \
        "assembleDebug" "no analytics (android)" "KMP XCFramework" "production framework check" "swift api dump" "iOS build" "no analytics (ios)" \
        "iOS secrets config" "ui emulator free")"
    if [ -z "$st_missing" ]; then st_ok "Android test-only prints a skip line for every step it skips"
    else st_bad "Android test-only has no skip line for:$st_missing"; fi
    if [ "$(grep -cxF '    skipped: test-only diff (scripts/classify-changes.sh --test-scope): no UI suite runs' "$ST_ROOT/to-android.out")" = 2 ]; then
        st_ok "test-only skips both UI suites and says why"
    else st_bad "test-only, the UI suites: $(grep -A1 '==> .* UI tests' "$ST_ROOT/to-android.out" | tr '\n' '/')"; fi

    st_run full test-only false false false - to-kmp ":domain:allTests :domain:testAndroidHostTest"
    if [ "$(st_steps to-kmp)" = "$ts_kotlin" ]; then st_ok "KMP test-only runs the Kotlin sequence (Android lint included, O2)"
    else st_bad "KMP test-only ran: $(st_steps to-kmp)"; fi
    if grep -qxF 'unit tests (test-only): ./gradlew :domain:allTests :domain:testAndroidHostTest --console=plain' "$ST_ROOT/to-kmp.args"; then
        st_ok "KMP test-only runs only that module's test tasks"
    else st_bad "KMP test-only, the unit test command: $(grep '^unit tests' "$ST_ROOT/to-kmp.args")"; fi

    st_run full test-only false false false - to-ios "" "Route"
    if [ "$(st_steps to-ios)" = "$ts_ios" ]; then st_ok "iOS test-only runs (a), SwiftLint, detekt, the test-only variant, the package tests, coverage verify, the schema check"
    else st_bad "iOS test-only ran: $(st_steps to-ios)"; fi
    if grep -qxF 'KMP XCFramework (test-only variant): scripts/build-kmp-framework.sh --variant uitest' "$ST_ROOT/to-ios.args" \
        && grep -q 'ios-package-tests .*/ios-coverage Route$' "$ST_ROOT/to-ios.args" \
        && grep -qE '^iOS package coverage: scripts/check-ios-coverage.sh --results .*/ios-coverage Route$' "$ST_ROOT/to-ios.args"; then
        st_ok "iOS test-only builds the test-only variant (O10), tests only the named package and checks only its coverage"
    else st_bad "iOS test-only, the commands: $(grep -E '^KMP|ios-package-tests|^iOS package coverage' "$ST_ROOT/to-ios.args" | tr '\n' '/')"; fi
    st_missing="$(st_skip to-ios "android lint" "unit tests" "coverage report" "assembleDebug" "no analytics (android)" \
        "KMP XCFramework" "production framework check" "swift api dump" "iOS build" "no analytics (ios)" "iOS secrets config" "ui emulator free")"
    if [ -z "$st_missing" ]; then st_ok "iOS test-only prints a skip line for every step it skips"
    else st_bad "iOS test-only has no skip line for:$st_missing"; fi
    if [ "$(cat "$ST_ROOT/to-ios.rc")" = 0 ] && [ "$(st_last to-ios)" = "GATE_EXIT 0 HEAD $st_sha" ] \
        && [ -e "$st_repo/.git/.pre-push-check-passed" ] && grep -qx "$st_sha" "$st_repo/.git/.gate-passed-heads" 2>/dev/null; then
        st_ok "an ordinary test-only pass writes the push marker and records the pass, as a full pass does"
    else st_bad "an ordinary test-only pass: rc $(cat "$ST_ROOT/to-ios.rc"), last line '$(st_last to-ios)', or a record missing"; fi

    st_run full test-only false false false - to-both ":androidApp:feature-history:test" "History"
    if [ "$(st_steps to-both)" = "$ts_both" ]; then st_ok "a Kotlin and iOS test-only diff runs both test sequences in the decided order"
    else st_bad "Kotlin and iOS test-only ran: $(st_steps to-both)"; fi
    st_run full test-only false false false "unit tests (test-only)" to-stop ":domain:allTests"
    if [ "$(st_steps to-stop)" = "$a$bs"'android lint|detekt|coverage verify (static)|unit tests (test-only)|' ] && [ "$(cat "$ST_ROOT/to-stop.rc")" = 1 ] \
        && [ ! -e "$st_repo/.git/.pre-push-check-passed" ] && [ ! -e "$st_repo/.git/.gate-passed-heads" ]; then
        st_ok "a failed test-only step stops the gate and records nothing"
    else st_bad "a failed test-only step: $(st_steps to-stop), rc $(cat "$ST_ROOT/to-stop.rc")"; fi

    # The narrowed pass of an epic subtask: recorded for merge-subtask.sh, no push marker (one from an earlier run is
    # removed), and still GATE_EXIT 0, which subtask-merge.md step 6 reads.
    st_run full test-only false false false - narrowed "" "Route" true
    if [ "$(cat "$ST_ROOT/narrowed.rc")" = 0 ] && [ "$(st_last narrowed)" = "GATE_EXIT 0 HEAD $st_sha" ] \
        && grep -qx "$st_sha" "$st_repo/.git/.gate-passed-heads" 2>/dev/null; then
        st_ok "a narrowed subtask pass ends with GATE_EXIT 0 and is recorded in .gate-passed-heads"
    else st_bad "a narrowed subtask pass: rc $(cat "$ST_ROOT/narrowed.rc"), last line '$(st_last narrowed)', or not recorded"; fi
    if [ ! -e "$st_repo/.git/.pre-push-check-passed" ] && grep -qF 'no push marker written' "$ST_ROOT/narrowed.out" \
        && ! grep -qF 'Safe to commit/push' "$ST_ROOT/narrowed.out"; then
        st_ok "a narrowed subtask pass leaves no push marker (an earlier one is removed) and says so"
    else st_bad "a narrowed subtask pass left a push marker or did not say so: $(tail -n 4 "$ST_ROOT/narrowed.out" | tr '\n' '/')"; fi

    # Reading the classifier's test-scope answer: only a well-formed test-only answer is test-only (fail safe).
    local ts_in ts_got
    for ts_in in "full"$'\n'"x  (in no test-only rule)" "test-only" "test-only"$'\n'"gradle: :a;rm -rf x" \
        "test-only"$'\n'"ios: ../Route" "Test-only"$'\n'"ios: Route" ""; do
        if (gate_read_test_scope "$ts_in"); then st_bad "a malformed or full test-scope answer was read as test-only: $(printf '%s' "$ts_in" | tr '\n' '/')"
        else st_ok "not test-only: '$(printf '%s' "$ts_in" | tr '\n' '/')'"; fi
    done
    ts_got="$(gate_read_test_scope "test-only"$'\n'"gradle: :domain:allTests"$'\n'"gradle: test"$'\n'"ios: Route"$'\n'"domain/src/commonTest/A.kt  (x)" \
        && echo "$TEST_GRADLE_TASKS|$TEST_IOS_PACKAGES")"
    if [ "$ts_got" = ":domain:allTests test|Route" ]; then st_ok "a test-only answer gives its tasks and packages"
    else st_bad "a test-only answer was read as '$ts_got'"; fi

    # P4. The iOS UI selection of an epic subtask (D7, O1's detection): gate_ui_select with a fixed classifier answer,
    # then the sequence with what it decided. A subtask with a selection runs only the selected classes and its pass is
    # narrowed (recorded, no push marker); an ordinary branch with the same diff runs the same classes and writes the
    # marker; an integration branch and a selection that is switched off get the full suite; any answer that is not a well-formed selection is the full suite; the Android suite is never narrowed.
    local us_answer us_classes us_got us_in
    us_answer="select"$'\n'"class: TrailMetricsUITests/AccessibilityAuditUITests"$'\n'"class: TrailMetricsUITests/LaunchUITests"$'\n'"class: TrailMetricsUITests/RouteGenerateTwiceUITests"$'\n'"iosApp/Packages/Route/Sources/Route/A.swift  (Route: the classes in iosApp/TrailMetricsUITests/Route/)"
    us_classes="TrailMetricsUITests/AccessibilityAuditUITests TrailMetricsUITests/LaunchUITests TrailMetricsUITests/RouteGenerateTwiceUITests"
    # st_select <subtask label or ""> <run iOS UI: true|false> <classifier answer> [<classifier exit> [<assignments>]]: prints
    # `<GATE_UI_CLASSES>|<GATE_NARROWED>|<GATE_NARROWED_KIND>|<base the classifier got, or nothing>`.
    st_select() {
        rm -f "$ST_ROOT/select.base"
        (
            GATE_SUBTASK_LABEL="$1"; GATE_UI_PLATFORMS=android; ST_ANSWER="$3"; ST_ANSWER_RC="${4:-0}"
            [ "$2" != true ] || GATE_UI_PLATFORMS="android ios"
            TEST_SCOPE_BASE=0123456789abcdef; GATE_NARROWED=false; GATE_NARROWED_KIND="test-only class"
            BASE_REF=main-base; DECISION=full; GATE_SETTINGS_PROBLEM=""; ST_BRANCH=chore/plain; ST_ALLOWED=0
            eval "${5:-}"
            git() { [ -n "$ST_BRANCH" ] && echo "$ST_BRANCH"; }
            gate_ui_selection_allowed() { return "$ST_ALLOWED"; }
            gate_classify_ui_select() { echo "$1" > "$ST_ROOT/select.base"; printf '%s\n' "$ST_ANSWER"; return "$ST_ANSWER_RC"; }
            gate_ui_select
            echo "$GATE_UI_CLASSES|$GATE_NARROWED|$GATE_NARROWED_KIND|$(cat "$ST_ROOT/select.base" 2>/dev/null)"
        )
    }
    us_got="$(st_select "chore/demo-s1 of feature/epic/demo (tip 0123456789ab)" true "$us_answer")"
    if [ "$us_got" = "$us_classes|true|iOS UI selection|0123456789abcdef" ]; then
        st_ok "an epic subtask whose iOS UI suite runs gets the selection, taken from the integration tip, and a narrowed pass"
    else st_bad "an epic subtask with a selection: $us_got"; fi
    us_got="$(st_select "" true "$us_answer")"
    if [ "$us_got" = "$us_classes|false|test-only class|main-base" ]; then st_ok "an ordinary branch with the same diff: the selection, taken from the merge-base, and a full pass"
    else st_bad "an ordinary branch with the same diff: $us_got"; fi
    local us_label us_edit
    while IFS='=' read -r us_in us_label us_edit; do
        us_got="$(st_select "$us_label" true "$us_answer" 0 "${us_edit//:=/=}")"
        if [ "$us_got" = "|false|test-only class|" ]; then st_ok "the full iOS UI suite, the classifier is not asked: $us_in"
        else st_bad "a selection for $us_in: $us_got"; fi
    done <<'CASES'
an epic's integration branch==ST_BRANCH:=feature/epic/demo
no branch==ST_BRANCH:=""
no merge-base==BASE_REF:=HEAD~1
settings that cannot be read==GATE_SETTINGS_PROBLEM:=x
the selection switched off==ST_ALLOWED:=3
the misses not readable==ST_ALLOWED:=2
the selection switched off, on an epic subtask=chore/demo-s1 of feature/epic/demo=ST_ALLOWED:=3
CASES
    us_got="$(st_select "chore/demo-s1 of feature/epic/demo (tip 0123456789ab)" false "$us_answer")"
    if [ "$us_got" = "|false|test-only class|" ]; then st_ok "no iOS UI suite: no selection is made"
    else st_bad "no iOS UI suite: $us_got"; fi
    for us_in in "full"$'\n'"iosApp/TrailMetrics/A.swift  (no map entry: the full suite)" "select" \
        "select"$'\n'"class: TrailMetricsUITests/LaunchUITests"$'\n'"class: TrailMetricsUITests/RouteGenerateTwiceUITests" \
        "select"$'\n'"class: TrailMetricsUITests/AccessibilityAuditUITests"$'\n'"class: TrailMetricsUITests/LaunchUITests"$'\n'"class: TrailMetricsUITests/A;rm -rf x" \
        "select"$'\n'"class: TrailMetricsUITests/AccessibilityAuditUITests"$'\n'"class: TrailMetricsUITests/LaunchUITests"$'\n'"class: TrailMetricsUITests/LaunchPerformanceTests" \
        "select"$'\n'"class: TrailMetricsUITests/AccessibilityAuditUITests"$'\n'"class: TrailMetricsUITests/LaunchUITests"$'\n'"class: OtherTarget/RouteGenerateTwiceUITests" \
        "Select"$'\n'"class: TrailMetricsUITests/AccessibilityAuditUITests"$'\n'"class: TrailMetricsUITests/LaunchUITests" ""; do
        us_got="$(st_select "chore/demo-s1 of feature/epic/demo (tip 0123456789ab)" true "$us_in")"
        case "$us_got" in
            "|false|test-only class|0123456789abcdef") st_ok "not a selection, the full suite: '$(printf '%s' "$us_in" | tr '\n' '/')'" ;;
            *) st_bad "a full or malformed --ui-select answer gave: $us_got for '$(printf '%s' "$us_in" | tr '\n' '/')'" ;;
        esac
    done
    us_got="$(st_select "chore/demo-s1 of feature/epic/demo (tip 0123456789ab)" true "$us_answer" 1)"
    if [ "$us_got" = "|false|test-only class|0123456789abcdef" ]; then st_ok "a classifier error is the full suite, whatever it printed"
    else st_bad "a classifier error: $us_got"; fi

    # The sequence with a selection: the same steps, the iOS UI step names each class once, the Android one is unchanged,
    # and the pass is narrowed: GATE_EXIT 0, recorded in .gate-passed-heads, no push marker (an earlier one removed).
    st_run full full true true true - ui-select "" "" true "$us_classes" "iOS UI selection"
    if [ "$(st_steps ui-select)" = "$full" ]; then st_ok "a subtask with a selection runs the full gate's steps in the decided order"
    else st_bad "a subtask with a selection ran: $(st_steps ui-select)"; fi
    if grep -qxF "iOS UI tests: ui_tests_step iOS UI tests ios 1 scripts/ios-ui-tests.sh --tests TrailMetricsUITests/AccessibilityAuditUITests --tests TrailMetricsUITests/LaunchUITests --tests TrailMetricsUITests/RouteGenerateTwiceUITests" "$ST_ROOT/ui-select.args" \
        && grep -qxF "Android UI tests: ui_tests_step Android UI tests android 1 scripts/android-ui-tests.sh" "$ST_ROOT/ui-select.args"; then
        st_ok "the iOS UI step runs only the selected classes in one run; the Android UI step is not narrowed"
    else st_bad "the UI steps with a selection: $(grep 'UI tests:' "$ST_ROOT/ui-select.args" | tr '\n' '/')"; fi
    if [ "$(cat "$ST_ROOT/ui-select.rc")" = 0 ] && [ "$(st_last ui-select)" = "GATE_EXIT 0 HEAD $st_sha" ] \
        && grep -qx "$st_sha" "$st_repo/.git/.gate-passed-heads" 2>/dev/null && [ ! -e "$st_repo/.git/.pre-push-check-passed" ] \
        && grep -qF 'All required checks of the iOS UI selection passed for epic subtask' "$ST_ROOT/ui-select.out" \
        && grep -qF 'no push marker written' "$ST_ROOT/ui-select.out" && ! grep -qF 'Safe to commit/push' "$ST_ROOT/ui-select.out"; then
        st_ok "a pass with an iOS UI selection is recorded for merge-subtask.sh and writes no push marker (an earlier one is removed)"
    else st_bad "a pass with an iOS UI selection: rc $(cat "$ST_ROOT/ui-select.rc"), last line '$(st_last ui-select)', marker or record wrong: $(tail -n 4 "$ST_ROOT/ui-select.out" | tr '\n' '/')"; fi
    # The ordinary branch with the same diff: what gate_ui_select decided for it (the classes, not narrowed).
    st_run full full true true true - ui-ordinary "" "" false "$us_classes"
    if grep -qxF "iOS UI tests: ui_tests_step iOS UI tests ios 1 scripts/ios-ui-tests.sh --tests TrailMetricsUITests/AccessibilityAuditUITests --tests TrailMetricsUITests/LaunchUITests --tests TrailMetricsUITests/RouteGenerateTwiceUITests" "$ST_ROOT/ui-ordinary.args" \
        && [ -e "$st_repo/.git/.pre-push-check-passed" ] && grep -qx "$st_sha" "$st_repo/.git/.gate-passed-heads" 2>/dev/null; then
        st_ok "an ordinary branch with the same diff runs the selected classes and writes the push marker"
    else st_bad "an ordinary branch with the same diff: $(grep 'iOS UI tests:' "$ST_ROOT/ui-ordinary.args"), marker $([ -e "$st_repo/.git/.pre-push-check-passed" ] && echo present || echo absent)"; fi
    st_run full full true true true "iOS UI tests" ui-select-fail "" "" true "$us_classes" "iOS UI selection"
    if [ "$(cat "$ST_ROOT/ui-select-fail.rc")" = 1 ] && [ "$(st_last ui-select-fail)" = "GATE_EXIT 1 HEAD $st_sha" ] \
        && [ ! -e "$st_repo/.git/.gate-passed-heads" ] && ! grep -qF 'All required checks' "$ST_ROOT/ui-select-fail.out"; then
        st_ok "a failed selected iOS UI step stops the gate and records no pass"
    else st_bad "a failed selected iOS UI step: rc $(cat "$ST_ROOT/ui-select-fail.rc")"; fi

    # P4b. The basic UI tests (gate_ui_basic decides, with its own cases in the engine's self-test): each runner gets only the
    # named tests, the steps and their order stay, and the pass is a full one with a push marker.
    local bt_ios=TrailMetricsUITests/LaunchUITests bt_android=dev.roozbahani.trailmetrics.WaypointMarkerContentDescriptionTest
    ST_UI_BASIC="android: $bt_android"$'\n'"android: a.B"$'\n'"ios: $bt_ios"$'\n'"ios: TrailMetricsUITests/C" \
        st_run full full true true true - ui-basic
    if [ "$(st_steps ui-basic)" = "$full" ] \
        && grep -qxF "Android UI tests: ui_tests_step Android UI tests android 1 scripts/android-ui-tests.sh --tests $bt_android,a.B" "$ST_ROOT/ui-basic.args" \
        && grep -qxF "iOS UI tests: ui_tests_step iOS UI tests ios 1 scripts/ios-ui-tests.sh --tests $bt_ios --tests TrailMetricsUITests/C" "$ST_ROOT/ui-basic.args" \
        && [ "$(st_last ui-basic)" = "GATE_EXIT 0 HEAD $st_sha" ] && [ "$(cat "$st_repo/.git/.pre-push-check-passed" 2>/dev/null)" = "$st_sha" ]; then
        st_ok "basic UI tests: both UI steps run the named tests only, every other step stays, and the pass allows a push"
    else st_bad "basic UI tests: $(st_steps ui-basic), $(grep 'UI tests:' "$ST_ROOT/ui-basic.args" | tr '\n' '/'), $(st_last ui-basic)"; fi

    # P5. A static pass that is taken over still clears Room's stale schema output.
    # The folder is made after the --static run, which clears it as well.
    rm -f "$st_repo/.git/.static-passed"
    st_run static full true true true - room-static
    mkdir -p "$st_repo/data/build/intermediates/room/schemas"
    st_run full full true true true - room-reused
    if [ "$(st_steps room-reused)" = "${full#"$a$b"}" ] && [ ! -e "$st_repo/data/build/intermediates/room/schemas" ]; then st_ok "the skip still clears Room's stale schema output"
    else st_bad "Room's schema output after the skip: $(st_steps room-reused)"; fi
    rm -f "$st_repo/.git/.static-passed"

    # P6. The scope of an epic subtask (W2): from its integration tip, so a sibling's merged iOS file does not bring the
    # iOS steps into an Android subtask. An ordinary branch, the integration branch, a decision that is not full and a
    # file list that could not be read keep what the merge-base gave.
    local sc="$ST_ROOT/scope" sc_tip sc_base sc_got
    sc_git() { git -C "$sc" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
    # sc_scope <branch> [<decision> [<problem of the file list>]]: `<base of the scope>|<iOS steps needed>`
    sc_scope() {
        sc_git switch -q "$1" || return 1
        (
            REPO_ROOT="$sc"; BASE_REF="$sc_base"; DECISION="${2:-full}"; GATE_CHANGES_PROBLEM="${3:-}"
            TOUCHES_IOS_OR_SHARED=true # what the diff to main says: it holds the sibling's iOS file
            gate_test_scope_base
            gate_subtask_scope
            echo "$UI_SCOPE_BASE|$TOUCHES_IOS_OR_SHARED"
        )
    }
    # sc_commit <path>: one commit that adds the file
    sc_commit() { mkdir -p "$sc/$(dirname "$1")" && echo x > "$sc/$1" && sc_git add -A && sc_git commit -q -m "$1"; }
    if git init -q "$sc" && sc_git commit -q --allow-empty -m base && sc_git branch -M main \
        && sc_git switch -q -c feature/epic/demo && sc_commit iosApp/Packages/Route/Sibling.swift \
        && sc_git switch -q -c chore/demo-android && sc_commit androidApp/app/A.kt \
        && sc_git switch -q -c chore/demo-ios feature/epic/demo && sc_commit iosApp/B.swift \
        && sc_git switch -q -c chore/demo-floor feature/epic/demo && sc_commit config/ios-package-coverage-floors.properties \
        && sc_git switch -q -c chore/demo-md feature/epic/demo && sc_commit iosApp/README.md \
        && sc_git switch -q -c chore/plain feature/epic/demo && sc_commit androidApp/app/C.kt; then
        sc_base="$(sc_git rev-parse main)"; sc_tip="$(sc_git rev-parse feature/epic/demo)"
        sc_expect() { # sc_expect <why> <want> <sc_scope arguments>
            local why="$1" want="$2"; shift 2
            sc_got="$(sc_scope "$@")"
            if [ "$sc_got" = "$want" ]; then st_ok "$why"; else st_bad "$why: got $sc_got, want $want"; fi
        }
        sc_expect "an Android subtask after a merged iOS sibling needs no iOS steps" "$sc_tip|false" chore/demo-android
        sc_expect "an iOS subtask needs the iOS steps" "$sc_tip|true" chore/demo-ios
        sc_expect "a raised iOS coverage floor needs the iOS steps" "$sc_tip|true" chore/demo-floor
        sc_expect "a Markdown file under iosApp/ needs no iOS steps" "$sc_tip|false" chore/demo-md
        sc_expect "an ordinary branch keeps the merge-base" "$sc_base|true" chore/plain
        sc_expect "the integration branch keeps the merge-base" "$sc_base|true" feature/epic/demo
        sc_expect "a light decision is not scoped again" "$sc_base|true" chore/demo-android light
        sc_expect "a file list that could not be read keeps the iOS steps" "$sc_tip|true" chore/demo-android full "git diff failed"
        if [ "$(REPO_ROOT="$sc"; gate_touches_ios no-such-ref)" = true ]; then st_ok "a base that cannot be read needs the iOS steps"
        else st_bad "a base that cannot be read was read as no iOS change"; fi
        # The iOS build steps run for an iOS path, and for the iOS UI suite without one; only in a full gate.
        local rc_case rc_want rc_got
        while IFS='=' read -r rc_case rc_want; do
            rc_got="$(read -r DECISION TOUCHES_IOS_OR_SHARED GATE_UI_PLATFORMS <<< "$rc_case"; gate_project_conditions; echo "$RUN_IOS_STEPS")"
            if [ "$rc_got" = "$rc_want" ]; then st_ok "the iOS build steps ($rc_case): $rc_want"; else st_bad "the iOS build steps ($rc_case): $rc_got, want $rc_want"; fi
        done <<'CASES'
full false android ios=true
full false ios=true
full true=true
full false android=false
light true android ios=false
test-only true=false
CASES
        # P7. When gate wiring runs (gate_diff_has with GATE_WIRING_PATHS), on the same repository.
        # gw_due <branch> [<base>] [<decision>]: `due|<why>` or `skip|<why>`
        gw_due() {
            sc_git switch -q "$1" || return 1
            (
                REPO_ROOT="$sc"; BASE_REF="${2:-$sc_base}"; DECISION="${3:-full}"
                if gate_diff_has "can disconnect a check" "${GATE_WIRING_PATHS[@]}"; then echo "due|$GATE_DIFF_WHY"; else echo "skip|$GATE_DIFF_WHY"; fi
            )
        }
        gw_expect() { # gw_expect <why> <want> <gw_due arguments>
            local why="$1" want="$2"; shift 2
            sc_got="$(gw_due "$@")"
            if [ "$sc_got" = "$want" ]; then st_ok "gate wiring: $why"; else st_bad "gate wiring: $why: got $sc_got, want $want"; fi
        }
        # gw_branch <name> <from> <path>...: a branch with one commit per path
        gw_branch() { local p; sc_git switch -q -c "$1" "$2" || return 1; shift 2; for p in "$@"; do sc_commit "$p" || return 1; done; }
        local gw_path gw_n=0 gw_main="since the merge-base with origin/main" gw_tip="since the tip of feature/epic/wired"
        for gw_path in scripts/new.sh scripts/queue/deep/notes.txt config/workflow/project.json config/detekt/detekt.yml \
            .swiftlint.yml iosApp/.swiftlint.yml config/swiftlint.pin build.gradle.kts settings.gradle.kts \
            androidApp/app/build.gradle.kts data/build.gradle gradle.properties androidApp/gradle.properties gradle/libs.versions.toml; do
            gw_n=$((gw_n + 1))
            gw_branch "chore/trigger-$gw_n" main androidApp/app/First.kt "$gw_path" || st_bad "no scratch branch for $gw_path"
            gw_expect "a change of $gw_path runs it" "due|$gw_path changed $gw_main" "chore/trigger-$gw_n"
        done
        gw_branch chore/app-only main androidApp/app/A.kt iosApp/Packages/Route/B.swift domain/src/C.kt docs/a.md \
            docs/scripts/a.sh config/kover-floors.properties config/workflows/a.json androidApp/app/build.gradle.kts.md iosApp/x.swiftlint.yml \
            || st_bad "no scratch branch for an app-only diff"
        gw_expect "an app-only diff skips it" "skip|no changed file $gw_main can disconnect a check" chore/app-only
        sc_git switch -q -c chore/script-gone chore/trigger-1 && sc_git rm -q scripts/new.sh && sc_git commit -q -m gone
        gw_expect "a deleted script runs it" "due|scripts/new.sh changed $gw_main" \
            chore/script-gone "$(sc_git rev-parse chore/trigger-1)"
        sc_git switch -q -c chore/script-moved chore/trigger-1 && sc_git mv scripts/new.sh docs.sh && sc_git commit -q -m moved
        gw_expect "a script that moved out of its folder runs it" "due|scripts/new.sh changed $gw_main" \
            chore/script-moved "$(sc_git rev-parse chore/trigger-1)"
        gw_expect "a base that cannot be read runs it" "due|the diff cannot be read: git diff from no-such-ref failed" chore/app-only no-such-ref
        gw_expect "no merge-base runs it" "due|the diff cannot be read: no merge-base with origin/main" chore/app-only HEAD~1
        sc_got="$(mktemp() { return 1; }; gw_due chore/app-only)"
        if [ "$sc_got" = "due|the diff cannot be read: no temporary file" ]; then st_ok "gate wiring: no temporary file runs it"
        else st_bad "gate wiring: no temporary file: $sc_got"; fi
        # An epic subtask by its own diff: a sibling's merged script does not count, its own does, whatever the decision is.
        gw_branch feature/epic/wired main scripts/sibling.sh && gw_branch chore/wired-app feature/epic/wired androidApp/app/W.kt \
            && gw_branch chore/wired-light feature/epic/wired docs/w.md && gw_branch chore/wired-script feature/epic/wired scripts/own.sh \
            && gw_branch chore/unwired feature/epic/wired docs/u.md || st_bad "no scratch epic for gate wiring"
        gw_expect "an epic subtask that changes the app only skips it" "skip|no changed file $gw_tip can disconnect a check" chore/wired-app
        gw_expect "a light epic subtask is judged by its own diff too" "skip|no changed file $gw_tip can disconnect a check" chore/wired-light "$sc_base" light
        gw_expect "an epic subtask that changes a script runs it" "due|scripts/own.sh changed $gw_tip" chore/wired-script
        gw_expect "an ordinary branch with the same commits runs it" "due|scripts/sibling.sh changed $gw_main" chore/unwired
        gw_expect "the integration branch is judged by the diff to main" "due|scripts/sibling.sh changed $gw_main" feature/epic/wired

        # P9. When the second project runs (gate_second_project_due, with a list of method files of its own), on the same
        # repository: each kind of file, an app-only diff, a diff or a list that cannot be read, an epic subtask by its own diff.
        local sp_list="$ST_ROOT/method-list.txt" sp_n=0 sp_path sp_got sp_why="is a file of the method"
        printf '%s\n' '# the method' 'scripts/claude-hooks/' 'scripts/heavy-run.sh' '.claude/agents/' '.claude/skills/agent-loop/' \
            'scripts/notes.md' 'project scripts/app-check.sh' 'term-i gradle' 'excuse scripts/heavy-run.sh | gradle | a reason' > "$sp_list"
        # sp_due <branch> [<base>] [<list file>]: `due|<why>` or `skip|<why>`
        sp_due() {
            sc_git switch -q "$1" || return 1
            (
                REPO_ROOT="$sc"; BASE_REF="${2:-$sc_base}"
                gate_read_method_list "${3:-$sp_list}"
                if gate_second_project_due; then echo "due|$GATE_DIFF_WHY"; else echo "skip|$GATE_DIFF_WHY"; fi
            )
        }
        sp_expect() { # sp_expect <why> <want> <sp_due arguments>
            local why="$1" want="$2"; shift 2
            sp_got="$(sp_due "$@")"
            if [ "$sp_got" = "$want" ]; then st_ok "second project: $why"; else st_bad "second project: $why: got $sp_got, want $want"; fi
        }
        for sp_path in scripts/claude-hooks/new-hook.sh scripts/claude-hooks/deep/fixture.txt scripts/heavy-run.sh .claude/agents/worker.md \
            config/workflow/scope.json scripts/checks/second-project.sh scripts/checks/second-project-fixtures/web/app.js; do
            sp_n=$((sp_n + 1))
            gw_branch "chore/method-$sp_n" main androidApp/app/First.kt "$sp_path" || st_bad "no scratch branch for $sp_path"
            sp_expect "a change of $sp_path runs it" "due|$sp_path changed $gw_main" "chore/method-$sp_n"
        done
        gw_branch chore/app-only-method main androidApp/app/A.kt scripts/app-check.sh scripts/other.sh .claude/skills/agent-loop/SKILL.md \
            .claude/skills/agent-loop/topic.md scripts/notes.md scripts/claude-hooks.sh docs/a.md config/kover-floors.properties \
            || st_bad "no scratch branch for an app-only diff"
        sp_expect "an app-only diff, a project script and a skill's text skip it" "skip|no changed file $gw_main $sp_why" chore/app-only-method
        sp_expect "a base that cannot be read runs it" "due|the diff cannot be read: git diff from no-such-ref failed" chore/app-only-method no-such-ref
        sp_expect "no merge-base runs it" "due|the diff cannot be read: no merge-base with origin/main" chore/app-only-method HEAD~1
        sp_expect "a list of method files that cannot be read runs it" "due|the list of method files cannot be read: $SECOND_PROJECT_LIST" \
            chore/app-only-method "" "$ST_ROOT/no-such-list.txt"
        printf '%s\n' '# nothing' 'project scripts/app-check.sh' 'term-i gradle' > "$ST_ROOT/empty-list.txt"
        sp_expect "a list without a file runs it" "due|the list of method files cannot be read: $SECOND_PROJECT_LIST names no file" \
            chore/app-only-method "" "$ST_ROOT/empty-list.txt"
        gw_branch feature/epic/proof main scripts/heavy-run.sh && gw_branch chore/proof-app feature/epic/proof androidApp/app/P.kt \
            && gw_branch chore/proof-hook feature/epic/proof scripts/claude-hooks/own.sh || st_bad "no scratch epic for the second project"
        sp_expect "an epic subtask that changes the app only skips it" "skip|no changed file since the tip of feature/epic/proof $sp_why" chore/proof-app
        sp_expect "an epic subtask that changes a hook runs it" "due|scripts/claude-hooks/own.sh changed since the tip of feature/epic/proof" chore/proof-hook
        sp_expect "the integration branch is judged by the diff to main" "due|scripts/heavy-run.sh changed $gw_main" feature/epic/proof
        # Both steps of (w), with the gate's own lines: an app-only diff skips both with a reason, a list that cannot be read
        # runs both.
        gw_branch chore/app-only-plain main androidApp/app/Z.kt docs/z.md || st_bad "no scratch branch for an app-only diff without scripts"
        sp_got="$(sc_git switch -q chore/app-only-plain && (
            REPO_ROOT="$sc"; BASE_REF="$sc_base"; gate_read_method_list "$sp_list"
            run_step() { echo "run $1"; }; gate_skip() { echo "skip $1: $2"; }
            gate_diff_checks; SECOND_PROJECT_PROBLEM="the list of method files cannot be read: x"; gate_diff_checks) | tr '\n' '/')"
        if [ "$sp_got" = "skip gate wiring: no changed file $gw_main can disconnect a check/skip second project: no changed file $gw_main $sp_why/==> gate wiring: the list of method files cannot be read: x/run gate wiring/==> second project: the list of method files cannot be read: x/run second project/" ]; then
            st_ok "(w): an app-only diff skips both steps with a reason; a list of method files that cannot be read runs both"
        else st_bad "(w) with both steps: $sp_got"; fi
    else
        st_bad "no scratch repository for the subtask scope"
    fi
    # The sequence of a pass without the UI suites: every step but the two UI ones, recorded, no push marker.
    st_run full full true false false - ui-risk "" "" true "" "gate without the UI suites"
    if [ "$(st_steps ui-risk)" = "$(printf '%s' "$full" | sed 's/ui emulator free|//; s/Android UI tests|iOS UI tests|//')" ] \
        && [ "$(st_last ui-risk)" = "GATE_EXIT 0 HEAD $st_sha" ] && [ ! -e "$st_repo/.git/.pre-push-check-passed" ] \
        && grep -qx "$st_sha" "$st_repo/.git/.gate-passed-heads" 2>/dev/null \
        && grep -qF 'All required checks of the gate without the UI suites passed for epic subtask' "$ST_ROOT/ui-risk.out"; then
        st_ok "a subtask pass without the UI suites runs every other step, is recorded and writes no push marker"
    else st_bad "a subtask pass without the UI suites: $(st_steps ui-risk), $(st_last ui-risk)"; fi

    # P8. The record of a UI-test run: an iOS run with a selection is recorded with --selected, a full run without it,
    # and an Android run never with it (scripts/ui-flake.sh: a selected pass is never the pass of a flake). The runner gets
    # the step's log, next to which it keeps the simulator's or the device's log of a run that did not pass.
    local rec_out
    rec_out="$(
        run_limited() {
            echo "step log: ${TM_UI_STEP_LOG:-none}"
            printf "Test Case '-[TrailMetricsUITests.%s test_a]' passed (1.0 seconds).\n" LaunchUITests AccessibilityAuditUITests
        }
        gate_ui_flake_record() { echo "record: $*"; }
        GATE_STEP_LOG="$ST_ROOT/rec-step.log"
        GATE_UI_CLASSES="TrailMetricsUITests/LaunchUITests TrailMetricsUITests/AccessibilityAuditUITests"
        echo "sel-ios $(ui_tests_step "iOS UI tests" ios 1 true | grep '^record:')"
        echo "sel-android $(ui_tests_step "Android UI tests" android 1 true | grep '^record:')"
        GATE_UI_CLASSES=""
        echo "full-ios $(ui_tests_step "iOS UI tests" ios 1 true | grep '^record:')"
        echo "log-ios $(ui_tests_step "iOS UI tests" ios 1 true | grep '^step log:')"
        echo "log-android $(ui_tests_step "Android UI tests" android 1 true | grep '^step log:')"
    )"
    if grep -qx 'sel-ios record: --platform ios --result pass --log .* --context gate --selected' <<< "$rec_out"; then
        st_ok "an iOS run with a selection is recorded with --selected"
    else st_bad "an iOS run with a selection: $(printf '%s' "$rec_out" | grep '^sel-ios')"; fi
    if grep -qx 'sel-android record: --platform android --result pass --log .* --context gate' <<< "$rec_out"; then
        st_ok "an Android run is never recorded with --selected"
    else st_bad "an Android run during a selection: $(printf '%s' "$rec_out" | grep '^sel-android')"; fi
    if grep -qx 'full-ios record: --platform ios --result pass --log .* --context gate' <<< "$rec_out"; then
        st_ok "a full iOS run is recorded without --selected"
    else st_bad "a full iOS run: $(printf '%s' "$rec_out" | grep '^full-ios')"; fi
    if grep -qxF "log-ios step log: $ST_ROOT/rec-step.log" <<< "$rec_out" && grep -qxF "log-android step log: $ST_ROOT/rec-step.log" <<< "$rec_out"; then
        st_ok "both UI runners get the path of the step's log, where they keep the simulator's or the device's log"
    else st_bad "the step's log for the UI runners: $(printf '%s' "$rec_out" | grep '^log-')"; fi

    # P9. A step of the basic UI tests or of a selection fails when one of them did not run, although the runner ended green. bt_step <platform>
    # <what the runner prints, or the Android result file it writes>: `<exit code> <recorded result> <--selected or nothing>`.
    # An Android result file of an earlier run is there before each run.
    local bt_got bt_name bt_want bt_run bt_case="Test Case '-[TrailMetricsUITests"
    bt_step() {
        (
            GATE_STEP_LOG="$ST_ROOT/bt-step.log"
            GATE_UI_BASIC="android: a.B"$'\n'"android: a.C"$'\n'"ios: TrailMetricsUITests/B"$'\n'"ios: TrailMetricsUITests/C"
            GATE_UI_CLASSES=""
            case "$1" in
                selected)
                    set -- ios "$2"; GATE_UI_BASIC=""
                    GATE_UI_CLASSES="TrailMetricsUITests/B TrailMetricsUITests/RouteSpecScreenshotUITests" ;;
            esac
            ANDROID_UI_RESULTS="$ST_ROOT/bt-results"
            mkdir -p "$ANDROID_UI_RESULTS"
            echo '<testsuites><testcase classname="a.B"/><testcase classname="a.C"/></testsuites>' > "$ANDROID_UI_RESULTS/TEST-old.xml"
            run_limited() {
                if [ "$2" = android ]; then [ -z "$3" ] || printf '%s\n' "$3" > "$ANDROID_UI_RESULTS/TEST-new.xml"; else printf '%s\n' "$3"; fi
            }
            gate_ui_flake_record() { echo "$4 ${*##*gate}" > "$ST_ROOT/bt.record"; case "$*" in *--selected) echo "$4 selected" > "$ST_ROOT/bt.record" ;; esac; }
            ui_tests_step "UI tests" "$1" 1 "$1" "$2" > "$ST_ROOT/bt.out"
            echo "$? $(cat "$ST_ROOT/bt.record")"
        )
    }
    while IFS='=' read -r bt_want bt_name bt_run; do
        bt_got="$(bt_step "${bt_name%% *}" "$(printf '%b' "$bt_run")")"
        if [ "$bt_got" = "$bt_want" ]; then st_ok "basic UI tests, $bt_name: $bt_want"
        else st_bad "basic UI tests, $bt_name: $bt_got, wanted $bt_want: $(tr '\n' '/' < "$ST_ROOT/bt.out")"; fi
    done <<CASES
0 pass selected=ios with both classes passed=$bt_case.B test_a]' passed (1.0 seconds).\n$bt_case.C test_b]' passed (2.0 seconds).
1 fail selected=ios with one class that did not run=$bt_case.B test_a]' passed (1.0 seconds).
1 fail selected=ios with one class only skipped=$bt_case.B test_a]' passed (1.0 seconds).\n$bt_case.C test_b]' skipped (0.1 seconds).
1 fail selected=ios with a class of a longer name only=$bt_case.B test_a]' passed (1.0 seconds).\n$bt_case.CD test_b]' passed (2.0 seconds).
1 fail selected=ios with no test at all=Executed 0 tests, with 0 failures
0 pass selected=selected classes, the screenshot one skipped=$bt_case.B test_a]' passed (1.0 seconds).\n$bt_case.RouteSpecScreenshotUITests test_b]' skipped (0.1 seconds).
1 fail selected=selected classes, another one skipped=$bt_case.B test_a]' skipped (1.0 seconds).\n$bt_case.RouteSpecScreenshotUITests test_b]' skipped (0.1 seconds).
1 fail selected=selected classes, the screenshot one not started=$bt_case.B test_a]' passed (1.0 seconds).
0 pass selected=android with both classes passed=<testsuites><testsuite><testcase classname="a.B" name="x"/><testcase classname="a.C" name="y"/></testsuite></testsuites>
1 fail selected=android with one class that did not run=<testsuites><testcase classname="a.B" name="x"/></testsuites>
1 fail selected=android with one class only skipped=<testsuites><testcase classname="a.B" name="x"/><testcase classname="a.C" name="y"><skipped/></testcase></testsuites>
1 fail selected=android with a result file that cannot be read=<testsuites>
1 fail selected=android with only the results of an earlier run=
CASES
}
