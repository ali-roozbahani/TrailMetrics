#!/usr/bin/env bash
# Fails when the iOS targets disagree on their version: every MARKETING_VERSION in
# iosApp/TrailMetrics.xcodeproj/project.pbxproj must have the same value, and every CURRENT_PROJECT_VERSION too, so
# the app and its Live Activity widget always carry the same version and build number (docs/release/ios-release-build.md;
# both Info.plist files read these settings since #550). Text check, run by the gate and by CI's tooling job.
#
#   scripts/check-ios-version-settings.sh [<project.pbxproj>]   check the project file (default: the checkout's)
#   scripts/check-ios-version-settings.sh --self-test           the cases below, on scratch project files
#
# A failure names the setting and two values that differ, as `<setting>: '<a>' differs from '<b>'`. A file with no
# value of a setting fails too (a project that sets none has no version to agree on).
# Exit 0 agree, 1 a disagreement or a missing setting, 2 usage or an unreadable file. bash 3.2 compatible.
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SETTINGS="MARKETING_VERSION CURRENT_PROJECT_VERSION"

check() { # <file>: prints one line per problem; returns 1 on a problem, 2 when the file cannot be read
    local file="$1" setting values first other problem=0
    [ -r "$file" ] || { echo "cannot read $file"; return 2; }
    for setting in $SETTINGS; do
        values="$(sed -n "s/^[[:space:]]*$setting = \\(.*\\);[[:space:]]*\$/\\1/p" "$file" | sed 's/^"\(.*\)"$/\1/')"
        if [ -z "$values" ]; then
            echo "$setting: no value in $file"; problem=1; continue
        fi
        first="$(printf '%s\n' "$values" | head -1)"
        other="$(printf '%s\n' "$values" | grep -vxF -- "$first" | head -1)"
        if [ -n "$other" ]; then
            echo "$setting: '$first' differs from '$other'"; problem=1
        fi
    done
    return $problem
}

self_test() {
    local work failed=0 out rc
    work="$(mktemp -d)" || return 1
    trap 'rm -rf "$work"' RETURN
    t() { # name wanted-exit wanted-fragment file
        out="$(check "$4")"; rc=$?
        if [ "$rc" = "$2" ] && { [ -z "$3" ] || printf '%s' "$out" | grep -qF -- "$3"; }; then echo "ok   $1"
        else echo "FAIL $1: exit $rc, output: $out"; failed=1; fi
    }
    printf '\t\t\t\tCURRENT_PROJECT_VERSION = 7;\n\t\t\t\tMARKETING_VERSION = 1.0.0;\n\t\t\t\tCURRENT_PROJECT_VERSION = 7;\n\t\t\t\tMARKETING_VERSION = 1.0.0;\n' > "$work/agree"
    t "every value the same: exit 0" 0 "" "$work/agree"
    printf '\t\t\t\tCURRENT_PROJECT_VERSION = 7;\n\t\t\t\tMARKETING_VERSION = 1.0.0;\n\t\t\t\tCURRENT_PROJECT_VERSION = 8;\n\t\t\t\tMARKETING_VERSION = 1.0.0;\n' > "$work/build"
    t "a build number differs: exit 1 with both values" 1 "CURRENT_PROJECT_VERSION: '7' differs from '8'" "$work/build"
    printf '\t\t\t\tMARKETING_VERSION = 1.0.0;\n\t\t\t\tCURRENT_PROJECT_VERSION = 7;\n\t\t\t\tMARKETING_VERSION = "1.1.0";\n\t\t\t\tCURRENT_PROJECT_VERSION = 7;\n' > "$work/version"
    t "a version differs, one value quoted: exit 1 with both values" 1 "MARKETING_VERSION: '1.0.0' differs from '1.1.0'" "$work/version"
    printf '\t\t\t\tMARKETING_VERSION = "1.0.0";\n\t\t\t\tMARKETING_VERSION = 1.0.0;\n\t\t\t\tCURRENT_PROJECT_VERSION = 7;\n' > "$work/quoted"
    t "a quoted and an unquoted equal value agree" 0 "" "$work/quoted"
    printf '\t\t\t\tMARKETING_VERSION = 1.0.0;\n' > "$work/missing"
    t "no build number at all: exit 1" 1 "CURRENT_PROJECT_VERSION: no value" "$work/missing"
    t "an unreadable file: exit 2" 2 "cannot read" "$work/none"
    out="$(check "$ROOT/iosApp/TrailMetrics.xcodeproj/project.pbxproj")"; rc=$?
    [ "$rc" = 0 ] && echo "ok   the checkout's project agrees" || { echo "FAIL the checkout's project: $out"; failed=1; }
    [ "$failed" = 0 ] && echo "check-ios-version-settings self-test: all cases passed" && return 0
    echo "check-ios-version-settings self-test: failed" >&2
    return 1
}

case "${1:-}" in
    --self-test) [ $# -eq 1 ] || { echo "usage: $0 [<project.pbxproj>] | --self-test" >&2; exit 2; }; self_test; exit $? ;;
    -*) echo "usage: $0 [<project.pbxproj>] | --self-test" >&2; exit 2 ;;
esac
[ $# -le 1 ] || { echo "usage: $0 [<project.pbxproj>] | --self-test" >&2; exit 2; }
check "${1:-$ROOT/iosApp/TrailMetrics.xcodeproj/project.pbxproj}"
