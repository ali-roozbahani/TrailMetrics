#!/usr/bin/env bash
# The push hooks of the epic neutral-workflow's start commit and those of this working tree get the same PreToolUse input
# and have to answer alike ("Which gate judges a subtask" in the plan). Temporary: it goes with the epic's last subtask.
#
#   scripts/checks/parity/start-hooks.sh <start commit> [--cwd <repo>] --command '<command>' [--expect allow|block]
#   scripts/checks/parity/start-hooks.sh <start commit> [--cwd <repo>] --command-file <file> [--expect allow|block]
#   scripts/checks/parity/start-hooks.sh --self-test
#   --root <dir>   another repository for the two versions (the self-test)
#
# --command-file reads the command from a file: a Bash call whose text holds a push command is itself judged by the
# session's push hooks. --cwd is the session directory the hooks see (default: this checkout).
# The command is never run. The hooks read the real state (gate marker, review record, queue), and only read it. The start
# version runs from a temporary copy of the start commit's scripts; that each version really answered is proved from the
# content of the script bash ran. Every hook's exit code and message is printed.
#
# Last line: START_HOOKS <allow|block|differ> START <sha> HEAD <sha>
# Exit: 0 both versions answer alike (and as expected), 1 they differ, or another answer than --expect, 2 another version
# answered, or no answer. Needs git, jq and python3. Bash 3.2 compatible.
set -u

exec python3 -B "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/start_hooks.py" "$@"
