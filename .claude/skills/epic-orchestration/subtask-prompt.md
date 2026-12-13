# Subtask task file (what a worker is told)

Read from `spawning-subtasks.md`, "What a subtask worker is told". The rules are there; this file holds the template. It replaces the earlier template, which was a standard task prompt with an Epic block for an agent that opened its own PR: a worker is an `implementer` and gets the task as a file with the headings `.claude/agents/implementer.md` defines (`Goal`, `Worktree`, `Allowed paths`, `Contract`, `Read first`, `Tests to run`, `Commit trailer`), and a missing heading is `BLOCKED`.

The orchestrator runs `scripts/pre-push-check.sh --static` again right after `take`, before the review (`spawning-subtasks.md`, "Workers", step 4).

The orchestrator writes the file with the Write tool at the path `scripts/subagent/worktree.sh create` printed, and starts the worker with the prompt `TASK_FILE: <path>` and nothing else.

```
# Task: <subtask title> (epic <epic-slug>, subtask <id>)

## Goal
<the subtask's title and acceptance criteria, verbatim from the plan>
Out of scope: <the epic's out-of-scope list and anything subtask-specific>
Epic: docs/epics/<epic-slug>.md in your worktree (read it; subtask <id>).
depends_on: <ids>, already merged into the integration branch: <what they added that you use>
Parallel sibling(s) this wave: <ids and their allowed paths>. Do not touch those paths.

## Worktree
Path: <absolute worktree path>
Branch: <chore/wt-name>
Started from: <the subtask's branch> at <sha that create printed>

## Allowed paths
<the plan's allowed_paths, verbatim, one per line; a worker writes only inside them. If the task cannot be done inside them, or the contract has to change:
STATUS: NEEDS_CONTRACT_CHANGE with the file and why. The plan changes only with the owner's approval.>

## Contract
<the interfaces and signatures the plan fixes (the epic's design section), which the worker implements against and does not change>
Duties of the old owner, for a subtask that moves a responsibility (the plan's `duties` for this subtask, with each one's proof line):
<duty -> new owner -> proof, one per line; "none" when the subtask moves nothing>. Cover each in your commits and say in your hand-back where each is
covered; a duty you cannot cover inside the allowed paths is `NEEDS_CONTRACT_CHANGE`, and one you find that the list lacks is reported, not skipped.

## Read first
- Skills: tm-pr-workflow (commits), <the code skills of the plan's `skills`>
- Reference implementation: <path>
- <anything else>

## Tests to run
<for a subtask that changes Kotlin or Swift, first: `scripts/heavy-run.sh scripts/pre-push-check.sh --static` (the gate's repo checks, self-tests, detekt, Android lint and SwiftLint; not a gate pass). Fix what it finds before you hand back.>
<then the module's tests the subtask's tier2 names, through scripts/heavy-run.sh, e.g. `scripts/heavy-run.sh ./gradlew :domain:allTests`>
<and what the gate runs that a module's tests do not: for a Koin definition, `:shared:allTests` (the graph check, `KoinGraphAndroidTest`); for code in a module with a Kover floor, `:<module>:koverVerify`. In the session-ended epic, S3's list had neither (nor detekt) and its first full gate found all three.>
<for a subtask that adds or changes a UI test: that class alone, e.g. `scripts/heavy-run.sh scripts/ios-ui-tests.sh --tests TrailMetricsUITests/<Class>`. Its gate may run no UI suite, so this is its only run before the epic's final gate. Say in the hand-back which class ran and its result.>
Red test first, where the plan says so: run the test on the unfixed code, see it fail for the right reason, and put the test's name and its failure message in the commit message.
No wait loop without a deadline (`until` or `while` with `pgrep`, `ps`, `sleep`, `kill -0` or a file check, in any form), and no waiting for another process by
polling: heavy commands run in the foreground through scripts/heavy-run.sh, which waits for the lock itself (implementer.md, "Waiting").

## Commit trailer
<the attribution trailer the session specifies>
```

The branch the orchestrator integrates is the plan's `branch` (the subtask's branch), never the worktree's `chore/wt-...` branch: `worktree.sh take` brings the commits into it, and `subtask-merge.md` takes it from there. No PR is opened for a subtask.
