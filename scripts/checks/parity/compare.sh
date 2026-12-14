#!/usr/bin/env bash
# Parity run of the epic neutral-workflow (docs/epics/neutral-workflow.md): does this working tree decide what the start
# commit decided? The classifier, the gate, the hooks, the worker guard and the queue of both versions get the same
# recorded cases, and every answer is compared as text. Temporary: it goes with the epic's last subtask.
#
#   scripts/checks/parity/compare.sh <start commit> [--area classifier|gate|hooks|guard|queue]... [--tree <dir>]
#                                    [--queue-file <file>]... [--commands <file>]... [--expect-added-step <name>]...
#   scripts/checks/parity/compare.sh --self-test
#
#   --area               only this area (repeatable; default all five)
#   --tree <dir>         compare that directory (a checkout, or a plain copy with a planted change) instead of this checkout
#   --queue-file <file>  one more queue file for the queue area; it is copied, never written
#   --commands <file>    more recorded commands, in the format of scripts/checks/parity/commands.txt
#   --expect-added-step <name>   a gate step that was added on purpose: taken out of the comparison, printed once as
#                        `ADDED gate step: <name>`; one that never appears, run or skipped, is an error
#   --root <dir>, --quick        the repository that has the start commit (default: this one), and a reduced set of cases:
#                        for the self-test only, a --quick run is no parity run
#
# The working tree is what git would commit: uncommitted and untracked files count, ignored ones do not.
#   classifier  its six modes over the file list of every first-parent commit and over every tracked file of the start
#               commit (--files), and --base and --github on real commits (push, pull request, epic pull request, no usable
#               before commit)
#   gate        the whole script on real branches (decision x platform scope x branch kind x static pass), with a gate_exec
#               that records the step and its words and runs nothing: steps, commands, order, skip lines, exit code and the
#               records in the git dir. A self-test that only this tree lists is printed as `ADDED self-test: <name>`
#   hooks       the push hooks, the branch hook and the SubagentStop record over the recorded commands, in scratch checkouts
#   guard       the worker guard over the recorded tool calls and commands
#   queue       next, show and may-push over the recorded queue files
#
# Output: one line per difference, `DIFF <area>: <case>: <what>` with both values; `ERROR <area>: ...` for a case that gave
# no answer; last line `PARITY <n> differences (<cases> cases)`. Progress and times go to stderr.
# Exit: 0 no difference, 1 differences, 2 could not compare (no answer from a side, an area without a case, usage).
#
# It runs copies only, in a temporary directory that it deletes: own HOME, queue, review records, logs and lock; a fake gh
# first on PATH; no network; no Gradle, Xcode, emulator or simulator. Needs git, jq, perl and python3. Bash 3.2 compatible.
set -u

exec python3 -B "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/compare.py" "$@"
