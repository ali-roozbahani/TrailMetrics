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

**Names this subtask removes**
<this subtask's `NAME <id>` lines of `scripts/epic/start-check.sh --plan <the plan file> --names`, one per line, or "none" when its
`removes:` is empty. A file marked `inside` still holds a name you remove or rename, skills, docs, scripts and the board included:
change it in your commits, so that no file inside your paths keeps the old name. A file marked `kept` keeps the name for the reason the
plan gives: leave it.>

**Skill lines this subtask makes outdated**
<this subtask's entries of the plan's section "Skill lines the epic makes outdated", one per line: the file, the start of the line and what
it will say; or "none". Change each line in the commit that changes the code it describes.>

## Contract
<the interfaces and signatures the plan fixes (the epic's design section), which the worker implements against and does not change>
Duties of the old owner, for a subtask that moves a responsibility (the plan's `duties` for this subtask, with each one's proof line):
<duty -> new owner -> proof, one per line; "none" when the subtask moves nothing>. Cover each in your commits and say in your hand-back where each is
covered; a duty you cannot cover inside the allowed paths is `NEEDS_CONTRACT_CHANGE`, and one you find that the list lacks is reported, not skipped.

## Read first
- Skills: pr-workflow (commits), <the code skills of the plan's `skills`>
- Reference implementation: <path>
- <anything else>

## Tests to run
<for a subtask that changes code, first: the checks of its own files only, the linters on the modules or packages it changes and the self-test of each script it changes (this project's commands: `project-profile`, `modules-and-epics.md`, "A worker's tests"). Fix what they find before you hand back. Not `scripts/pre-push-check.sh --static`: the orchestrator runs that once, after `take`.>
<every command in backticks, exactly as the worker runs it after `cd <Worktree> && `: after a first block the guard allows only these as tests (`implementer.md`, "After a first block").>
<then the module's tests the subtask's tier2 names, through scripts/heavy-run.sh, e.g. `scripts/heavy-run.sh <the build tool's test task of the module>`>
<and what the gate runs that a module's tests do not: the check of the dependency-injection graph for a new definition, the coverage verification for code in a module with a floor (this project's tasks, and the epic whose first full gate found all three: `project-profile`, `modules-and-epics.md`, "A worker's tests").>
<for a subtask that adds or changes a UI test: that class alone, through `scripts/heavy-run.sh` and the platform's UI suite command (`ui_suites` in `config/workflow/project.json`) with a selection of the class. Its gate may run no UI suite, so this is its only run before the epic's final gate. Say in the hand-back which class ran and its result.>
Red test first, where the plan says so: run the test on the unfixed code, see it fail for the right reason, and put the test's name and its failure message in the commit message.
No wait loop without a deadline (`until` or `while` with `pgrep`, `ps`, `sleep`, `kill -0` or a file check, in any form), and no waiting for another process by
polling: heavy commands run in the foreground through scripts/heavy-run.sh, which waits for the lock itself (implementer.md, "Waiting").

## Commit trailer
<the attribution trailer the session specifies>
```

The branch the orchestrator integrates is the plan's `branch` (the subtask's branch), never the worktree's `chore/wt-...` branch: `worktree.sh take` brings the commits into it, and `subtask-merge.md` takes it from there. No PR is opened for a subtask.
