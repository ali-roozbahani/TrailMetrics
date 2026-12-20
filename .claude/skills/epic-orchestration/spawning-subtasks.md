# Spawning subtask workers: waves, workers, isolation, what a worker is told

The section "Spawning subtask agents" of `SKILL.md` moved here, with "Waves", "Isolation" and "What a subtask agent is told", and was rewritten on 2026-11-19 for the run of `running-an-epic.md`: a subtask worker is an `implementer` that the orchestrator integrates, not an agent that opens its own PR. The sections keep their names where they existed, so a reference to `epic-orchestration`, "Waves" or "Isolation" is found here; "Workers" is new.

## Spawning subtask workers

### Waves

A subtask is **ready** when every id in its `depends_on` is **merged into the integration
branch** (a merge commit with its `Epic-Subtask:` trailer). A subtask that is built but not merged doesn't count: the dependent subtask must branch from
code that is already on the integration branch. The orchestrator starts a wave, meaning all
ready subtasks whose `allowed_paths` are pairwise disjoint, at most 2 workers at a time. It integrates the
wave's subtasks one at a time and merges each locally into the integration branch (`subtask-merge.md`); it
waits for nobody (`running-an-epic.md`, step 3). The next wave starts as soon as its `depends_on` are merged, not when a
whole wave is.

Before each wave, check disjointness mechanically, not by eye. For every pair in the
wave, list which tracked files match the entries of both (`scripts/epic/start-check.sh --plan <plan> --wave <id>,<id>...`, the
check of `running-an-epic.md`, step 1.4, on that set). If any file matches both, the
subtasks can't run in parallel. Tracked files alone can't catch two *new* files at the
same path, so also compare the new file paths the plan names.

### Workers

A worker is the `implementer` subagent (`.claude/agents/implementer.md`, `agent-loop`, "Subagents"). One worker per subtask; the orchestrator
integrates its commits. For each subtask of a wave, from the main clone with a clean tree:

1. `git switch -c <the subtask's branch> feature/epic/<slug>`. The branch is the plan's `branch`; it is local and is never pushed, and it stays checked out in the main clone
   until the worker's commits are taken.
2. `scripts/subagent/worktree.sh create <name> --from <the subtask's branch> --allow <path>... [<secrets file option>...]`, with `<name>` the subtask id in lower case
   (`s2`) and one `--allow` per `allowed_paths` entry: a file path as it is, `dir/**` as `dir/` (the trailing slash keeps a directory that does not exist yet a directory). A secrets file option (the `worktree_flag` of an entry of `secret_files` in `config/workflow/project.json`) as the subtask's tests need it (the link
   to that git-ignored file, never read or copied; `worktree.sh` header; this project's options: `project-profile`, "Git-ignored files"). It prints the task file's path.
3. Write the task file there with the Write tool (`subtask-prompt.md`), start the worker (Agent tool, `subagent_type: implementer`, prompt `TASK_FILE: <path>`),
   in the background when the wave has a second worker or other work waits. Its completion notice is handled as `running-an-epic.md`, step 3.7 says (a report
   "not delivered", or a worker "waiting on its own background work": read its output file at once; a scheduled fallback check before a turn ends).
4. On `STATUS: DONE`: `scripts/subagent/worktree.sh take <name>` (one at a time, in its own tool call, with the subtask's branch checked out and clean:
   to take the second worker's commits, `git switch` to its branch first). It also ends the worker's leftover processes (never the heavy-run lock holder, an emulator or a simulator, or a
   shared build daemon: `shared_daemons` in `config/workflow/project.json`) and prints a `processes:` line for each, which goes in the subtask's close note (`running-an-epic.md`, step 3.8). Read the diff of what came in against the plan's acceptance. Then run
   `scripts/pre-push-check.sh --static` on the subtask's branch, before the review: a finding goes back to the worker or is fixed as a commit before
   the review. The worker's test results are its claim; the gate reruns everything.
5. On `BLOCKED` or `NEEDS_CONTRACT_CHANGE`: the orchestrator decides within the plan. A file outside `allowed_paths`, or a change of the contract the plan
   fixes, is a plan defect: stop and report (`running-an-epic.md`, step 3.5). The orchestrator never widens a worker's allowed paths.
6. `scripts/subagent/worktree.sh remove <name>` once the commits are taken, then the integration steps: the branch brought up to the integration tip, the local review, the gate and the local merge (`subtask-merge.md`).

A subtask that is small (a few files, a plan line) may be done by the orchestrator itself, as `agent-loop`, "Subagents" says for any task; it
still stays inside `allowed_paths`, and is integrated like a worker's (`subtask-merge.md`).

When a subtask's `allowed_paths` name a script that the implementer guard reserves to the orchestrator (`scripts/pre-push-check.sh`, `scripts/wait-for-checks.sh` and the others of `scripts/subagent/guard.sh`'s list), the task file tells the worker to edit it with its file tools and leave it uncommitted, and the orchestrator stages it, runs its self-test and commits it in the worktree before the `take`, saying so in the commit message (owner decision of 2026-12-06; the guard is not opened for it).

### Isolation (read before running two workers at once)

Parallel workers need separate working trees: two agents on one checkout would switch branches under each other. The worktrees are those of
`scripts/subagent/worktree.sh`, under `<main clone>/.claude/worktrees/<name>`, each on its own local branch `chore/wt-<name>` that is never pushed. The
integration (take, review, gate, local merge) happens in the main clone, so **the gate never runs in a worktree** for an epic, which removes
the question of the pass marker per worktree (it is verified, see `worktree-isolation.md`, and not relied on here).

- **The orchestrator's session stays in the main clone** (owner decision of 2026-12-12). It never changes its directory into a worker's worktree, with no
  exception: it reads a worker's files by absolute path or with `git -C <worktree>`. The one exception to staying in the main clone is entering the
  review tree to start the reviewer, with the return to the main clone as the next tool call of its own after the reviewer's start (`pr-review`,
  "Orchestrator's part", step 2). A worker that runs meanwhile goes on: its guard judges its calls made while the session is in the
  review tree as if the session were in the main clone (`scripts/subagent/guard.sh`, header, "The review tree"). Why: Claude Code tells a session that has entered a linked worktree not to `cd` back to the repository root, while the
  review record, the gate, the local merge and the push all have to run there, so the run stops and asks the owner. It stopped #609 and the epic
  `theme-tokens`. The review tree is a repository of its own and gives no such instruction. If the session has entered a worktree anyway, it returns to the
  main clone, as a tool call of its own, before the next of those steps.
- **Resource contention.** Every subtask runs the gate without the UI suites, unless its plan marks it with a `ui_risk` (`plan-format.md`, "UI-risky subtasks"). The gate's heavy steps (the static checks, the unit tests, the coverage report and its verification, the builds, and a
  platform's own steps once the diff touches that platform or the shared layer: this project's, `project-profile`, `gate.md`) run unless `scripts/classify-changes.sh` decides
  `light`; that script, not this skill, says which changes are `light`. Since the heavy-run lock (`scripts/heavy-run.sh`, which the gate starts itself under)
  only one heavy run of a build tool goes at a time on this machine, whoever starts it: the others wait and say who they wait for. Workers therefore
  overlap their writing, not their gates or their test runs, and a wait is neither a failure nor a gate attempt. The cap is **2 concurrent workers**; the human
  can raise it.
- **Untracked local files don't come along.** The secrets file options of `worktree.sh create` (`worktree_flag` of `secret_files` in `config/workflow/project.json`) put symbolic links to those git-ignored files in
  the worktree. Never read, print, copy or commit them. A gate in the main clone has the real files.
- **Sequential is still fine** when a wave has one subtask or the machine cannot take two. The ordering, scoping and local-merge rules (`subtask-merge.md`) are the same either way.
- A worktree is removed after its commits are taken. The subtask's branch lives on until it is merged locally, then it is deleted.

Never work around a hook (for example by touching the gate marker by hand, or pushing from a command the hook's pattern doesn't match). That's a gate bypass, not a fix.

### What a subtask worker is told

The worker's prompt is one line, `TASK_FILE: <path>`; the task is the file (`subtask-prompt.md`): the subtask's title, its worktree, its `allowed_paths` verbatim with the files that hold a name it
removes, its acceptance verbatim, the contract, what to read, the tests to run and the commit trailer. Write the epic block into the file itself: a worker starts with no memory of the
planning conversation, and a hook blocks any command that merely contains the text of a push or of a PR creation, so a task is never spelled out in a command. The task file does not mention a PR: there is none for a subtask.

Don't pass `model` overrides or extra tools beyond the defaults unless the human asks.
