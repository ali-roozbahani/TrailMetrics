#!/usr/bin/env bash
# The start check of an epic run becomes one command (epic-orchestration, running-an-epic.md, step 1, items 2 to 6), and the
# plan's checks one command for the plan's author before the owner approves it (plan-format.md).
#
#   scripts/epic/start-check.sh <slug>                  items 2 to 6 on origin/main's docs/epics/<slug>.md, in the step's
#                                                       order; run in the main clone after item 1 (fetch first)
#   scripts/epic/start-check.sh --plan <file> [--names] the plan checks (item 4 and those below) on a plan file in the
#                                                       working tree, before it is approved; --names also lists, for each
#                                                       name of `removes:`, every file that holds it
#   scripts/epic/start-check.sh --plan <file> --wave <id>,<id>...
#                                                       only the disjoint-paths check of item 4, on that set: the check of a
#                                                       wave's ready set during a run (running-an-epic.md, step 3.2)
#   scripts/epic/start-check.sh --acceptance <file> <id>
#                                                       read-only: `SLUG <slug>`, `BRANCH <branch>` and one
#                                                       `ACCEPTANCE <item>` line per acceptance item of subtask <id> of the
#                                                       plan <file>, read with the plan parser (no git, no settings), one
#                                                       `GATE_WITH <id> <branch>` line per other member of its integration
#                                                       unit (the transitive closure over gate_with, both directions); then
#                                                       `START_CHECK ok`. A file that cannot be read, no Slug header, yaml
#                                                       outside the subset, an id (or a gate_with id) not named or named
#                                                       twice, a branch not in its form, a gate_with that is no list or no
#                                                       acceptance items are a stop (exit 1); a wrong
#                                                       argument count or an id not [A-Za-z0-9_-]+ is a usage error (exit 2).
#                                                       scripts/local-review-gate.sh calls it (python3 -I) for the
#                                                       disposition `fixed in a later subtask of epic ...`
#   scripts/epic/start-check.sh --self-test             the cases of start-check.py in a scratch repository
#
# Item 4 (the plan can be run): the yaml block in the plan format's subset (anything else is a stop), unique ids, every
# depends_on and gate_with id a subtask, no cycle, the required fields; every branch <feature|bugfix|chore>/<slug>-<subtask>,
# distinct, not yet there locally or on origin (on a resume a report line); every allowed_paths entry a path or `dir/**`, no
# `..`, nothing under .git; ui_risk (missing: a report line); the skills exist; the paths of each wave disjoint on the
# tracked files and on the new files named; protected_edits (plan-format.md, "Protected edits"; a wide entry with none is a
# report line); the path rules of config/workflow/plan-checks.json (a missing file: `path rules: not configured`, and no
# rule; an unreadable or invalid one: a stop), each waiver a report line; the names of `removes:` that a file outside the
# subtask's allowed_paths and its `kept:` still holds; the edge cases of each linked design's spec.md, per platform; and a
# path in backticks in an acceptance line outside the subtask's allowed_paths (a report line, not a stop); and an epic whose
# diff will probably be too large for one review (a report line, not a stop).
#
# Output: `CHECK <item> ok: <line>` per item passed, `REPORT <line>` for the start report (waiting queue entries, NO_UI_RISK,
# WIDE_NO_PROTECTED_EDITS, WAIVED, ACCEPTANCE_PATH_OUTSIDE, LARGE_DIFF, BRANCH_EXISTS, the path rules), `DEFECT <what>` for each plan
# defect, and last `START_CHECK ok`, `START_CHECK STOP <what>` or `START_CHECK UNKNOWN <what>`.
# Exit: 0 ok, 1 stop (the first failed item; every defect of item 4 is listed), 2 usage, 4 a fact that could not be read
# (git, gh, the queue, the settings): never a pass.
# The logic is in start-check.py (python3 standard library). Bash 3.2 compatible.
set -uo pipefail
if ! command -v python3 >/dev/null 2>&1; then
    echo "start-check: python3 not found" >&2
    exit 4
fi
exec python3 -I "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/start-check.py" "$@"
