#!/usr/bin/env bash
# The project's settings in config/workflow/: do they have the right form, do they fit the repository, and is one of them
# weaker than on a base commit? The gate asks both against the merge base with origin/main; a reviewer asks the second one
# with the base's copy of this script, so a diff cannot weaken the check that judges it.
#
#   scripts/check-workflow-config.sh [--root <dir>] --validate     every settings file has the right form, and
#                                                                  project.json fits the repository
#   scripts/check-workflow-config.sh [--root <dir>] --base <ref>   one line per weakening since <ref> on stdout:
#                                                                  WEAKER <file>: <what>: <old> -> <new>
#   scripts/check-workflow-config.sh --self-test                   the cases in scripts/check-workflow-config-fixtures/
#
# Stdout of --base holds WEAKER lines and nothing else; every other message is on stderr. What counts as weaker, and how a
# new settings file joins, is in the docstring of check-workflow-config.py.
#
# The project is the git repository of the current directory, or of <dir>; its working tree is judged, uncommitted changes
# included. The script finds its own parts (check-workflow-config.py, lib/project-config.sh) next to itself, so a copy of
# them from another commit judges with that commit's rules:
# `<copy>/scripts/check-workflow-config.sh --root <newer tree> --base <ref>`.
#
# Exit: 0 (--base: with or without WEAKER lines, which are for the reviewer), 1 a settings file is missing, invalid or
# does not fit, 2 a usage error or nothing could be compared. A caller treats 1 and 2 as a failure, never as a pass.
set -uo pipefail

if ! command -v python3 >/dev/null 2>&1; then
    echo "check-workflow-config: python3 not found" >&2
    exit 2
fi
exec python3 "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/check-workflow-config.py" "$@"
