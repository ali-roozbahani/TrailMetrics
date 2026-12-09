#!/usr/bin/env bash
# iOS (Swift) package coverage: each package's logic-file line coverage against its floor in
# config/ios-package-coverage-floors.properties, and the ratchet of that file (floors only go up, like
# config/kover-floors.properties). The plan and the reasons: docs/quality/ios-coverage.md.
#
#   scripts/check-ios-coverage.sh [--repo <dir>] --base <ref>                    the floors file against <ref>
#   scripts/check-ios-coverage.sh [--repo <dir>] --results <dir> [<Package>...]  the xccov JSON reports in <dir>
#   scripts/check-ios-coverage.sh --self-test                                     the fixtures in
#                                                                                 scripts/check-ios-coverage-fixtures/
#
# --base needs no Xcode (the gate in every classification, CI's tooling job). --results reads
# <dir>/<Package>.json, written by `xcrun xccov view --report --json` after the package tests (the gate's
# "iOS package coverage" step, CI's ios-build job), and prints each package's numbers and floor on every
# run. Exit 0 pass, 1 a violation, 2 a usage, git or file error (never a pass). The logic is in
# check-ios-coverage.py (python3 standard library, present on macOS and ubuntu-latest).
set -uo pipefail

if ! command -v python3 >/dev/null 2>&1; then
    echo "check-ios-coverage: python3 not found" >&2
    exit 2
fi
exec python3 "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/check-ios-coverage.py" "$@"
