#!/usr/bin/env bash
# iOS scope self-test: runs what decides whether the gate runs its iOS steps, the block of
# scripts/pre-push-check.sh that reads the branch's changed files (between the markers
# `# >>> changed files: ... (begin) >>>` and `# <<< changed files: ... (end) <<<`) and then the
# iOS scope block of config/workflow/gate-steps.sh (`# >>> iOS scope: ... (begin) >>>` to
# `# <<< iOS scope: ... (end) <<<`), taken from the committed files, in scratch git
# repositories, one case per fixture in scripts/check-ios-scope-fixtures/, and checks that
# every BUILD_FILES entry of scripts/build-kmp-framework.sh matches the block's filter. It fails
# when a block is not found and when the steps file has no step. Gate and CI step.
#
#   scripts/check-ios-scope.sh --self-test                  the committed scripts/pre-push-check.sh,
#                                                           config/workflow/gate-steps.sh and
#                                                           scripts/build-kmp-framework.sh
#   scripts/check-ios-scope.sh --self-test --script <file>  another copy of the gate script
#   scripts/check-ios-scope.sh --self-test --steps <file>   another copy of the steps file
#   scripts/check-ios-scope.sh --self-test --build-script <file>
#                                                           another copy of the build script
#
# The logic is in check-ios-scope.py (python3 standard library, present on macOS and
# ubuntu-latest). The block runs with the bash and git found on PATH; without python3, bash or
# git the self-test fails.
set -uo pipefail

if ! command -v python3 >/dev/null 2>&1; then
    echo "check-ios-scope: FAILED, python3 not found (needed to run the self-test)" >&2
    exit 2
fi
exec python3 "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/check-ios-scope.py" "$@"
