#!/usr/bin/env bash
# Roadmap link check: the links between docs/roadmap.md, the design specs, the board records and the epic plans, both
# ways (docs/roadmap.md, "How the links work"). A step of pre-push-check.sh's repo checks, next to the board check.
#
#   scripts/check-roadmap-links.sh              check (exit 0 = OK, 1 = a link is missing or points to nothing, or a
#                                               source cannot be read; 2 = usage or an internal error)
#   scripts/check-roadmap-links.sh --self-test  run the cases in scripts/check-roadmap-links-fixtures/
#
# The logic is in check-roadmap-links.py (python3 standard library), which reads BOARD.md with check-board.py's parser.
set -uo pipefail

if ! command -v python3 >/dev/null 2>&1; then
    echo "check-roadmap-links: python3 not found" >&2
    exit 2
fi
exec python3 "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/check-roadmap-links.py" "$@"
