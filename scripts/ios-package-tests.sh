#!/usr/bin/env bash
# The tests of the named iOS packages with coverage, then each package's logic-file coverage against its floor in
# config/ios-package-coverage-floors.properties: what the gate's steps "KMP XCFramework (test-only variant)", "iOS package tests"
# and "iOS package coverage" do (config/workflow/gate-steps.sh, gate_unit_tests), for the packages a change touches. For a worker,
# before it hands back (project-profile, modules-and-epics.md, "A worker's tests"), so that a floor missed or a test missing is
# found there and not in the gate. It replaces no step of the gate.
#
#   scripts/heavy-run.sh scripts/ios-package-tests.sh <Package>...   from the root of the checkout, through the lock
#   scripts/ios-package-tests.sh --self-test                         a scratch tree with stand-ins for xcodebuild and xcrun
#
# Results: build/ios-package-coverage/<Package>.xcresult and .json. Exit 0 all passed, 1 a failed test, a missing report or a
# coverage below its floor, 2 a usage error (no package, an unknown one, or one with no Tests/): never a pass.
set -uo pipefail

usage() { echo "usage: ios-package-tests.sh <Package>... | --self-test${1:+ ($1)}" >&2; exit 2; }

run_packages() {
    local name sim status=0 out="$PWD/build/ios-package-coverage" filter="$PWD/scripts/filter-xcode-log.sh"
    [ "$#" -gt 0 ] || usage "no package named"
    for name in "$@"; do
        case "$name" in '' | -* | */* | .*) usage "not a package name: '$name'" ;; esac
        [ -f "iosApp/Packages/$name/Package.swift" ] || usage "no iosApp/Packages/$name/Package.swift"
        [ -d "iosApp/Packages/$name/Tests" ] || usage "$name has no Tests/"
    done
    # xcodebuild prints its environment, so nothing runs without the filter.
    [ -x "$filter" ] || { echo "ios-package-tests: $filter is missing or not executable" >&2; return 1; }
    sim="$(xcrun simctl list devices available iPhone | grep -oE '[0-9A-F]{8}-([0-9A-F]{4}-){3}[0-9A-F]{12}' | tail -1)"
    [ -n "$sim" ] || { echo "ios-package-tests: no available iPhone simulator" >&2; return 1; }
    mkdir -p "$out" || return 1
    # The package tests link the test-only variant of the framework.
    scripts/build-kmp-framework.sh --variant uitest || return 1
    for name in "$@"; do
        echo "--- $name: xcodebuild test"
        rm -rf "$out/$name.xcresult" "$out/$name.json"
        (cd "iosApp/Packages/$name" && xcodebuild test -scheme "$name" -destination "platform=iOS Simulator,id=$sim" \
            -skipMacroValidation -enableCodeCoverage YES -resultBundlePath "$out/$name.xcresult" \
            CODE_SIGNING_ALLOWED=NO 2>&1 | "$filter") || { echo "--- $name: FAILED"; status=1; }
        xcrun xccov view --report --json "$out/$name.xcresult" >"$out/$name.json" \
            || { echo "--- $name: no coverage report from xccov"; status=1; }
    done
    scripts/check-ios-coverage.sh --results "$out" "$@" || status=1
    return "$status"
}

self_test() {
    local here tmp tree fails=0
    here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    tmp="$(mktemp -d)" || return 1
    # shellcheck disable=SC2064 # the path of now
    trap "rm -rf '$tmp'" EXIT
    tree="$tmp/tree"
    mkdir -p "$tmp/bin" "$tree/scripts" "$tree/iosApp/Packages/Alpha/Tests" "$tree/iosApp/Packages/Bare"
    touch "$tree/iosApp/Packages/Alpha/Package.swift" "$tree/iosApp/Packages/Bare/Package.swift"
    cp "$here/ios-package-tests.sh" "$here/filter-xcode-log.sh" "$tree/scripts/"
    printf '#!/bin/sh\necho "framework $*" >>"$CALLS"\nexit "${FRAMEWORK_EXIT:-0}"\n' >"$tree/scripts/build-kmp-framework.sh"
    printf '#!/bin/sh\necho "coverage $1 $3" >>"$CALLS"\nexit "${COVERAGE_EXIT:-0}"\n' >"$tree/scripts/check-ios-coverage.sh"
    printf '#!/bin/sh\necho "tests ${PWD##*/} $*" >>"$CALLS"\necho "    export SECRET\\\\=value"\necho "Test run"\nexit "${TESTS_EXIT:-0}"\n' >"$tmp/bin/xcodebuild"
    cat >"$tmp/bin/xcrun" <<'EOF'
#!/bin/sh
case "$1" in
    simctl) [ -n "${NO_SIM:-}" ] || echo "    iPhone (01234567-89AB-CDEF-0123-456789ABCDEF) (Shutdown)" ;;
    xccov) echo '{}'; exit "${XCCOV_EXIT:-0}" ;;
esac
EOF
    chmod +x "$tmp/bin/"* "$tree/scripts/"*
    # one <name> <exit> <calls: first words, joined> <VAR=value or -> <argument>...
    one() {
        local name="$1" want="$2" calls="$3" var="$4" rc got
        shift 4
        [ "$var" != - ] || var=UNUSED=1
        : >"$tmp/calls"
        (cd "$tree" && env PATH="$tmp/bin:$PATH" CALLS="$tmp/calls" "$var" scripts/ios-package-tests.sh "$@") >"$tmp/out" 2>&1
        rc=$?
        got="$(cut -d' ' -f1 "$tmp/calls" | tr '\n' ' ')"
        if [ "$rc" = "$want" ] && [ "$got" = "$calls" ] && ! grep -q SECRET "$tmp/out"; then
            echo "ok   $name"
        else
            echo "FAIL $name: exit $rc (wanted $want), calls '$got' (wanted '$calls')"; sed 's/^/     /' "$tmp/out"; fails=$((fails + 1))
        fi
    }
    one "a package passes: framework, tests, coverage" 0 "framework tests coverage " - Alpha
    grep -q -- "-enableCodeCoverage YES" "$tmp/calls" || { echo "FAIL the tests run with coverage"; fails=$((fails + 1)); }
    grep -q "coverage --results Alpha" "$tmp/calls" || { echo "FAIL the floor check names the package"; fails=$((fails + 1)); }
    one "a failed test fails, the coverage is still printed" 1 "framework tests coverage " TESTS_EXIT=65 Alpha
    one "a coverage below its floor fails" 1 "framework tests coverage " COVERAGE_EXIT=1 Alpha
    one "no coverage report fails" 1 "framework tests coverage " XCCOV_EXIT=1 Alpha
    one "a failed framework build stops" 1 "framework " FRAMEWORK_EXIT=1 Alpha
    one "no simulator stops" 1 "" NO_SIM=1 Alpha
    one "no package is a usage error" 2 "" -
    one "an unknown package is a usage error, before any run" 2 "" - Alpha Nope
    one "a package with no Tests/ is a usage error" 2 "" - Bare
    one "a path is a usage error" 2 "" - ../Alpha
    [ "$fails" -eq 0 ] || { echo "ios-package-tests.sh self-test: $fails failed"; return 1; }
    echo "ios-package-tests.sh self-test: all passed"
}

case "${1:-}" in
    --self-test) [ "$#" -eq 1 ] || usage; self_test ;;
    *) run_packages "$@" ;;
esac
