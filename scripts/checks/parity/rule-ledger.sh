#!/usr/bin/env bash
# Rule ledger of the epic neutral-workflow: every rule sentence of the skills, the CLAUDE.md files and the agents' files at
# the start commit is found in the working tree, word for word, in whichever of those files. Temporary: it goes with the
# epic's last subtask.
#
#   scripts/checks/parity/rule-ledger.sh <start commit> [--renames <file>]
#   scripts/checks/parity/rule-ledger.sh --self-test
#   --root <dir>   another repository (the self-test)
#
# A rule sentence is what scripts/check-skill-rule-changes.py OF THE START COMMIT takes for one (its rule words, its split into
# sentences), on the joined lines of a paragraph or a list item. It is found when its words stand next to each other in one file, whatever the line breaks.
# --renames <file>: `<old><TAB><new>` lines (`#` comments), applied in order to a sentence that was not found before it is
# searched again; one found only that way is printed as `RENAMED <file>:<line>: <old text>  ->  <new text>`.
#
# Output: `LOST <old file>:<line>: <sentence>` per lost sentence, last line `LEDGER <found> found, <lost> lost of <total>`.
# Exit: 0 nothing lost, 1 a lost sentence, 2 it could not be compared. Needs git and python3. Bash 3.2 compatible.
set -u

exec python3 -B "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/rule_ledger.py" "$@"
