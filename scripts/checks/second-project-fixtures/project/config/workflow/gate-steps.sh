# shellcheck shell=bash
# shellcheck disable=SC2034,SC2154 # the gate sets and reads these variables
# The gate's steps of the second project (scripts/checks/second-project.sh): its own checks only, with the commands of the
# project. Each step names itself in LANTERN_STEPS, so the run shows which steps really ran.

GATE_EMPTY_GROUPS="gate_pre_long_checks gate_diff_checks gate_builds gate_ui_tests"
GATE_LIGHT_TEXT="no changed file can affect the page or its tests: the tests are skipped"

gate_project_start() { :; }
gate_project_scope() { :; }
gate_project_subtask_scope() { :; }
gate_project_conditions() { :; }
gate_static_conditions() { echo page; }
gate_read_test_scope() { return 1; }
gate_static_taken_over() { :; }
gate_scope_report() { echo "Page checks required: true"; }
gate_branch_reports() { :; }
gate_test_only_report() { :; }

gate_repo_checks() {
    run_step "lantern lint" scripts/check-lantern.sh lint
}

gate_static_checks() {
    if [ "$DECISION" = full ]; then
        run_step "lantern format" scripts/check-lantern.sh format
    fi
}

gate_pre_long_checks() { :; }
gate_diff_checks() { :; }

gate_unit_tests() {
    if [ "$DECISION" = full ]; then
        run_step "lantern tests" tests/run.sh
    fi
}

gate_builds() { :; }
gate_ui_tests() { :; }
