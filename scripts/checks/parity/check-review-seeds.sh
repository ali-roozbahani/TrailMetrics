#!/usr/bin/env bash
# The seeded review diffs of the epic neutral-workflow (scripts/checks/parity/review-seeds/): small changes with exactly one
# planted defect each, reviewed before and after the review skill is split (S7). Temporary: they go with the epic's last
# subtask.
#
#   scripts/checks/parity/check-review-seeds.sh <start commit>   every seed is complete, well-formed and applies to the commit
#   scripts/checks/parity/check-review-seeds.sh --self-test      the form of the committed seeds, and the cases of the check
#
# A seed is a folder `<item number>-<slug>/` (the item of the reviewer's checklist it is about) with
#   change.patch   the diff, for `git apply` on the start commit
#   task.md        the PR description the reviewer gets as TASK; it does not tell the defect
#   expected.txt   `item:`, `severity:` (blocking, important or escalate: the class the skill gives it), `file:` (the file the
#                  finding names; `task.md` for a defect of the description) and `find:` (what has to be found, one line)
# Two seeds per neutral item and one per item about this app (PROJECT_ITEMS in review_seeds.py).
#
# The patches are checked in an index of their own: nothing is applied and nothing is written to the repository.
# Last line: REVIEW_SEEDS <n> seeds, <n> problems, commit <sha>
# Exit: 0 no problem, 1 a problem, 2 it could not be checked. Needs git and python3. Bash 3.2 compatible.
set -u

exec python3 -B "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/review_seeds.py" "$@"
