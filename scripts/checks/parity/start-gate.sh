#!/usr/bin/env bash
# The start gate of the epic neutral-workflow ("Which gate judges a subtask" in its plan): the gate script as it is at the
# start commit runs its static checks on the current commit. Temporary: it goes with the epic's last subtask.
#
#   scripts/checks/parity/start-gate.sh <start commit>
#   scripts/checks/parity/start-gate.sh --self-test
#   --root <dir>   another repository (the self-test)
#
# In a scratch clone of HEAD (same branch name, the local feature/epic/ branches and refs/remotes/origin/main as here) the
# start commit's scripts lie in the untracked folder .reference/, and .reference/pre-push-check.sh --static is started
# through scripts/heavy-run.sh, with the real lock and the real HOME (Gradle needs its caches); its logs go to the
# temporary directory. Started without the lock the gate restarts itself as scripts/pre-push-check.sh, the newer version, so
# the tool proves from the content of the script the answering process really ran which version answered.
# The start commit's classifier and the current one are asked about the same diff too, in every mode the gate uses.
# local.properties is linked into the clone, never read, when it exists and ANDROID_HOME is not set: Android lint and
# detekt find the SDK through it. No other ignored file is needed by a static check.
#
# Last line: START_GATE <exit> START <sha> HEAD <sha>
# Exit: 0 the start gate passed and both classifiers agree, 1 a red start gate or two classifier answers, 2 another version
# answered, or it could not be run. Needs git and python3. Bash 3.2 compatible.
set -u

exec python3 -B "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/start_gate.py" "$@"
