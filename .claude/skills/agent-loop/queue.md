# The PR queue in the agent loop

Detail of `SKILL.md`, section 9. The queue's own rules (statuses, order, no limit on open entries, what each
`next` line means) are in the header of `scripts/queue/queue.sh`; the scripts named here say in
their headers what they read and print. This file says how the loop uses them.

`add` and `set` run under a lock on the queue file (`<queue file>.lock`): two of them at once, from
two sessions, wait for each other instead of losing one update, and one that cannot get the lock in
30 seconds refuses (exit 1; run it again). `show` and `next` need no lock.

Only the orchestrator (the main agent) runs `queue.sh`, the watch and the review scripts: an
`implementer` subagent is refused them by its guard hook (`SKILL.md`, "Subagents").

## What goes in

- **The task's own PR** is the queue's first entry: once its branch is committed and its PR
  description drafted, `scripts/queue/queue.sh add <slug> --branch <branch> --task <file> --kind agent|owner`
  and, once `--static` has passed on that commit ("The cycle", `BUILD`), `set <slug> status=ready`; it is then pushed when `next` says `PUSH`, like any entry. Add
  the follow-ups one at a time as they are found, and read the `next:` line that `add` and `set`
  print: after the first entry is `ready` it is `PUSH`, so the first PR is pushed before any
  follow-up is built (in the C3 dry run all four entries were built first and the first PR waited
  36 minutes).
- **Every entry carries its task text**, so a session that did not queue it can build it: `add` needs
  `--task <file>` (or `--task -` for stdin) and refuses without a text, an empty one included. The text
  is kept in `tasks/<slug>.md` next to the queue file and printed by `queue.sh task <slug>`. Write it as
  the task template asks (what to do, its scope, when it is done).
- **Every follow-up and drift the agent can do** (`pr-workflow`, "Board", rule 1) is an entry
  of its own: `add <slug> --branch <type>/<slug> --task <file> [--after <parent slug>] [--kind owner]`.
  `--after` only when it needs the parent's change; `--kind owner` when its PR will touch a
  protected path or needs the owner's review, or the entry waits for a question to the owner. The slug is its name in the parent's PR description
  (`(queue: <slug>)`) until its PR exists.
- **An `[important]` reviewer finding the agent will fix in a PR of its own** is such an entry: `add`
  it first, then dispose the finding as `queued <slug>` (`pr-review`, "Orchestrator's part",
  step 5). The push gate accepts the disposition only for a slug that is an entry of the queue
  file and not dropped; it does not check that the entry fixes the finding.
- **No limit on open entries** (owner decision of 2026-11-27). The agent works through related tasks
  with a free hand: every follow-up it can do, found while building a task or in its review, is added
  to the end of the queue with `add`, however many entries are open. An entry comes only from what the
  work or its review found, never from browsing for work (the board, the code, other records); the task's
  own PR, named or picked with `check-board.sh --next`, is the exception.
- **A follow-up that needs the owner is still an entry** (`pr-workflow`, "Board", rule 1): `--kind owner`, at
  the end of the queue, with the question and one recommended option in the report; the rest of the queue goes on,
  and the entry is built after the owner answers. `kind owner` and the report carry it.
- **Waiting for the owner** (owner decision of 2026-12-19): an owner entry that the owner holds, or that waits for an
  answer of the owner, before its PR is opened, has the status `waiting`. It is set only on the owner's explicit word,
  recorded in the entry's log: `queue.sh set <slug> status=waiting owner_word='<the owner's sentence, or its date and
  source>'` (the log is a section `## Queue log` at the end of the entry's task text). `queue.sh` refuses it for an agent
  entry and for an entry that has a PR or a status other than `planned`, `building` or `ready`. An entry that already has
  a branch can wait (owner decision of 2026-12-28); why: on that day the open question of one built entry held up two ready
  entries behind it for a night. Its branch stays, and `BUILD` goes on from it. A waiting
  entry, and an entry that comes after one, is never named by `next` for BUILD, PUSH or HOLD; when nothing else is open,
  `next` prints `WAIT <slug> #- owner`. When the owner answers or says go, the entry goes back with `queue.sh set <slug>
  status=planned owner_word='<the answer or go>'` and is started at once, one entry at a time, never in a batch:
  `queue.sh` refuses the way back unless `next` then prints `BUILD <slug>`; when it refuses, finish what it names, then set
  it back. `queue.sh waiting` lists the waiting entries.
- **An answered question ends `kind owner`.** When the owner has answered and the question was the entry's only
  reason for `kind owner`, run `queue.sh set <slug> kind=agent` at once: before it is built, or, for an entry
  already built or pushed, when the answer comes (an entry added before this rule included). It is then an
  ordinary entry: the agent merges its PR when the six conditions of section 8 hold, like any other. An entry
  whose PR touches a protected path keeps `kind owner`, and a PR whose local review is not `APPROVE` has a "no"
  in its Merge check; both are handed to the owner as before. Why: #445 waited for the owner after the
  owner's answer, with all six conditions "yes", because its entry still said `owner`.
- **Reserved by the owner** (owner decision of 2027-01-02): when the owner wants to test or merge the PR of an agent entry in
  person, run `queue.sh set <slug> kind=owner owner_word='<the owner's sentence, or its date and source>'` at once. It works for
  any open entry, a pushed one included, but for one that an open agent entry comes after, and the word goes into the entry's log. The entry keeps its branch and its state and
  sorts behind the agent entries, so they do not wait for the owner's test. The agent never merges it: its PR is handed over like
  that of any owner entry, and when all six conditions hold, the last line of its Merge check says "no" with the owner's word. It
  becomes an agent entry again only on the owner's word (`kind=agent owner_word='...'`; `queue.sh` refuses it without), so neither
  the rule above nor the one on the final diff below applies to it. Why: on 2027-01-01 such an entry had to be dropped and added
  again under another name.
- **Not in the queue:** an owner decision or design the owner opened, an epic, a finding of an
  owner-opened sweep, a flake escalated at count 3 and the records of a roadmap step. Those get a `BOARD.md` record
  instead. An epic run
  does not use the queue either: its subtasks are not PRs (they merge locally into the integration branch) and its one PR
  is opened at the end of the run, so none is an entry, and an epic starts only when the queue is `DONE` or waits for the owner alone
  (`epic-orchestration`, `running-an-epic.md`, "The queue and the epic"). A
  change under `.github/workflows/` is an entry like any other (the owner merges its PR), except the two
  cases the owner pushes (`SKILL.md`, section 5): a change to `pr-review.yml` (removed on 2026-12-09; the guard's case
  stays until the owner removes it) and one that adds a reference to `secrets`.
- `kind` is decided when the entry is added, from the change it is expected to make, and **decided again from the diff
  that is finally pushed**, once the PR's checks are done and before its Merge check: when that diff touches no protected
  path (`scripts/check-protected-paths.sh --base "$(git merge-base HEAD origin/main)"` prints `unprotected`) and the local
  reviewer's verdict for the head is not `ESCALATE_TO_HUMAN`, an owner entry whose owner question (if it had one) is
  answered becomes an agent entry (`queue.sh set <slug> kind=agent`), and the agent merges it when the six conditions of
  section 8 hold. Why: #578 was queued as an owner entry for an expected Gradle change, ended as Markdown only, and
  waited for the owner for no reason (owner decision of 2026-12-09). The other changes after `add` are `kind=agent` for an
  answered question and `kind=owner` for an entry that the owner reserves (both above). A pushed agent entry whose Merge check has a "no"
  (an `ESCALATE_TO_HUMAN`, a protected path found late) is handed to the owner like an owner entry;
  nothing else is pushed until the owner merges or closes it.

## The cycle

Repeat until `next` prints `DONE`, or the owner wait below runs out, or a stop condition of
`SKILL.md` holds. Each time: `scripts/queue/queue.sh next`, then do what its first line says.

`next` also reads `main`'s recent push runs once (entry 425). A `MAIN_RED <run line>` line after the answer is an
unacknowledged red run of `main`, with a `MAIN_RED_HINT` line: stop before the next push and handle it as at the start of
a task (`pr-workflow`, "Before starting"). A `MAIN_UNKNOWN <reason>` line says the runs could not be read: report it; it
blocks nothing by itself. `scripts/wait-for-checks.sh` prints the same lines when a wait ends, before its last line.

Every `add` and `set` ends with `next: <line>`, the answer `next` would give after that change.
Act on it: the scripts decide the order, not the plan you made earlier.

- `BUILD <slug>`: read its task with `queue.sh task <slug>`, then `set <slug> status=building`. Create its branch from the local `main`, or,
  for an entry with a parent, from the parent's local branch; an entry that already has a branch (it was `waiting`) goes on from that branch. Do the work as sections 2 and 3 say
  (code skills, sweep, board, protected paths), commit, draft its PR description with a line
  `Follow-up of #<parent PR>` under "What changed", then
  run `scripts/pre-push-check.sh --static` on the committed branch and fix what it finds, each fix a new commit and a new run.
  An entry is marked ready only after `--static` has passed on its last commit (`STATIC_EXIT 0 HEAD <sha>`; owner decision of
  2026-12-22: entry 464 was marked ready without it, and a check that fails in seconds stopped it only at its push). Then
  `set <slug> status=ready`. No local review and no full gate yet: they run once, at `PUSH`, where `--static` runs again on
  the commit that is reviewed.
- `FINISH_BUILD <slug>`: the entry was left `building` (an earlier session, an interruption; its task is
  `queue.sh task <slug>`). Check
  out its branch, read what is committed, finish it as for `BUILD`.
- `PUSH <slug>`: check out its branch, `git fetch origin`, and when the branch is behind
  `origin/main` (always for an entry with a parent, which is pushed only after the parent's merge),
  `git merge origin/main --no-edit` in its own tool call (a merge commit, which needs no attribution
  trailer because the squash merge drops it; never a rebase). Resolve a conflict
  by keeping both changes' intent. Then `--static`, the local review (section 4), the full gate (section 5; that order, and why), the
  push and `gh pr create --base main --title "<PR title>" --body-file <file>`, then `set <slug> status=pushed pr=<N>`. When the PR opens,
  put `(#<N>)` in place of `(queue: <slug>)` in the parent's description (`scripts/set-pr-body.sh
  <parent PR> <parent draft>`, also when the parent is merged). Then watch it (section 6).
- `WAIT <slug> #- owner`: nothing is pushed and every open entry waits for the owner (`waiting`, or after a waiting
  entry): report them (`queue.sh waiting`) and end the run as at `DONE`.
- `WAIT <slug> #<N> <kind>`: nothing is left to build. While the PR's own checks run, the wait is
  section 6 (`scripts/wait-for-checks.sh`). Otherwise, and for every PR handed to the owner, run
  `scripts/queue/watch-prs.sh --wait` as a background command (`run_in_background`, timeout above
  180 minutes) and act on the events it prints.
- `HOLD <slug> after <parent>`: the parent was dropped. When the entry still makes sense on its
  own, add it again under a new slug without `--after` and drop the old one; otherwise drop it.
  Either way, name it in the report.
- `DONE`: the queue is empty; the run ends with the report.

While a background wait runs you do not end your turn; you may take `BUILD` and `FINISH_BUILD`
actions meanwhile, never `PUSH` or a merge.

## Recording events

Every change of an entry's state goes into the queue file with `queue.sh set` at once, before the
next action. The file is the only state a later session gets (besides GitHub).

| Event                                            | Record                                  |
| ------------------------------------------------ | --------------------------------------- |
| build started / finished                         | `status=building` / `status=ready`      |
| PR opened                                        | `status=pushed pr=<N>`                  |
| merged (by the agent, or `MERGED` from the watch)| `status=merged`                         |
| `CLOSED` (closed unmerged), or abandoned         | `status=dropped`                        |

`set <slug> status=dropped` is refused while an open entry comes after `<slug>` (dropping it would hold that
entry; a merged PR is `status=merged`, not dropped). Drop the dependant or re-point it first, or give
`--force` (`queue.sh set <slug> --force status=dropped`) when the owner decided that.

`set ... status=merged` and `status=dropped` also run the workspace cleaner and print its summary line
before the `next:` line, so the workspace is cleaned as the queue goes (`SKILL.md`, "Preconditions"). It
keeps state and every file an open entry uses, so it is safe in the middle of the queue.

Events of `watch-prs.sh --wait` that do not change the status are acted on:

- `CHECKS_DONE green|red`: sections 6 and 8 for that PR (failed jobs, merge conditions).
- `BEHIND #<N>`: `main` moved outside the queue (the owner merged something). Check out the PR's branch,
  `git fetch origin` and `git merge origin/main --no-edit` (its own tool call), then `--static`, the local review and the gate
  of the new head, the Tier 1 line for it (`set-pr-body.sh`), and the push; watch it as section 6 says. Never GitHub's branch update: the head it makes has no local gate, so merge
  condition 6 is "no" for
  it, and where the platforms' builds do not run on a queue PR (this project's CI, owner decision of 2026-11-30; only an epic PR gets
  them: `project-profile`, `github.md`) nothing else checks that head.
- `HEAD_MOVED #<N>`: someone else changed the branch. The new head has no local gate and no local review: stop
  for that PR and report.
- `TIMEOUT`: the owner wait ran out (below). `NONE_OPEN`: nothing to watch; run `next` again.

## Merge, hand-over and the read of main

- **Merge.** After the PR's checks are done (section 6), decide the entry's kind again from the pushed diff ("What goes
  in", `kind`), then check the six conditions of section 8 for its head SHA; `scripts/queue/watch-prs.sh --once` must show `behind=0` for it (otherwise
  `BEHIND` above). All "yes" and the read of `main` below clean: merge with the command of
  section 8, post the Merge check comment, `set <slug> status=merged`. An entry that is still `kind owner`
  is handed over instead (Merge check `Merged: no (owner entry)`).
- **Hand-over.** Any condition "no": post the Merge check comment for the head SHA (a fresh one
  after every new head), leave the entry `pushed`, and go on with `next`. That PR stays pushed and
  holds the queue: `next` answers `BUILD`, `FINISH_BUILD` or `WAIT`, never `PUSH`, until it is merged.
- **The next PR is pushed only after the previous one is merged** (owner decision of 2026-11-26).
  While a PR waits for the owner, build the next entries locally (`BUILD`, `FINISH_BUILD`) and push
  none of them. When the watch prints `MERGED` for it: `set <slug> status=merged`, sync with `main`
  (`git fetch --prune origin && git switch main && git pull --ff-only`), then at `PUSH` merge `main`
  into the entry, review and gate once, and push. A `CLOSED` is recorded as `dropped` (refused while an
  entry comes after it: re-point or drop that entry first, as "Recording events" says; then `HOLD` above).
  Why: #387 was pushed while #386 still waited for the owner, and the queue
  could not record #387 as merged afterwards (its entry said dropped).
- **The push hook.** The rule does not depend on following `next`: `scripts/claude-hooks/require-local-review.sh`
  asks `scripts/queue/queue.sh may-push <branch>` for every branch a `git push` writes or a `gh pr create`
  opens a PR from, and blocks the command on `REFUSE`. An entry's branch is allowed when `next` prints
  `PUSH <slug>` (its first push and its PR) or the entry is `pushed` (a new commit for its open PR: a CI fix,
  a local merge after `BEHIND`). A branch that is no entry (a task outside the queue, an epic branch) is
  not affected. A block is
  not worked around: build the entry, wait for the merge, push at `PUSH`.
- **Owner PRs stay current.** Owner entries are pushed last, when everything ahead is merged, and
  one PR of the queue is pushed at a time, so the agent's own merges never leave an owner PR behind
  `main`. Only a merge outside the queue can (`BEHIND` above); after the local merge, post a fresh Merge
  check comment.
- **The read of `main` right before each merge.** The queue does not wait for the push run of a
  merge commit, the agent's or the owner's: `main` requires branches to be up to date, so the tree
  that lands is the tree the local gate tested on the PR's head (merge condition 6). Where the platforms' builds do not run on a queue PR, a full push run of `main` is the
  first CI build of the platforms' code, so a red run there is a
  regression or the runner shortage; a light push run (a merge of docs, skills or tooling) builds none, a
  one-platform run (`<platform id>-only`) builds one, and neither verifies anything older (`pr-workflow`, "Before starting"). Each merge has its own push run (never cancelled), so a red run names its
  commit, and the next entry merges `origin/main` and runs the full gate before it is pushed, which builds the
  previous merge again. Before every merge (and before the start of a task, as
  `pr-workflow`, "Before starting" says) take one instant, non-blocking read:

  ```bash
  scripts/main-ci-status.sh --recent 5
  ```

  `unacknowledged-red=0`: merge. A run still `running` is not a reason to wait, and a cancelled run (`unverified`,
  exit 5) is reported with what verifies it and is not a stop (`pr-workflow`, "Before starting"). An unacknowledged
  red run, or a read that fails (exit 4): stop everything (no push, no merge, no build) and report
  it as `pr-workflow`, "Before starting" says; only the owner's "go on" acknowledges it, except the
  runner-not-acquired case that section names, which the agent acknowledges itself.
- **A red run of `main`: the fix or the revert.** After the owner's "go on" for a red run that is not the
  runner shortage (it runs `scripts/main-ci-status.sh --ack <run id>`), the fix or the revert of that run is the
  next PR of the queue, an agent entry added first with exactly this command:

  ```bash
  scripts/queue/queue.sh add main-ci-red-<run id> --branch bugfix/main-ci-red-<run id> --first --kind agent --task <file>
  ```

  `--first` puts it before every open agent entry (`queue.sh`, header); a PR already pushed keeps its place
  and is merged or handed over first. The task text names the run, its failed job and step, the merge
  commit, and the choice:
  - **fix**: the reproducing test first (the failed CI step is a gate step), red on the merged code, then the fix;
  - **revert**: `git revert <merge commit>` on the entry's branch (its own tool call), when the cause is not
    found, or the fix does not pass the gate, within the gate's 2 counted fix attempts (`pr-workflow`, "Retry budget").
    The owner may name the choice in his "go on".
  Either PR has no build CI, like every PR: the gate on its exact head (merge condition 6) and `main`'s next push
  run are its proof.

## The owner wait

When the pushed PR is handed to the owner and nothing is left to build (the next action is `WAIT` on
it, and its Merge check is posted), the run waits for it with `watch-prs.sh --wait` (default 180 minutes;
that is the run's maximum wait). A `MERGED` is recorded, `main` is synced, and the run goes on with `next`
(the hand-over above). On `TIMEOUT` the run ends with the report, which hands the waiting PR over as below, followed by the entries not pushed yet and what each waits for, and the one line with the recent
status of `main` that `SKILL.md`, "Report" asks for.

**How a PR is handed to the owner** (owner decision of 2026-12-12). The owner merges in the GitHub web UI. So the report, and the PR's
description, give:

- the PR number with its link;
- the review steps: what to read, and what to try on a device, if anything;
- the merge method: **Squash and merge**, unless the PR says otherwise (an epic PR does: "Create a merge commit").

Never a `gh pr merge` command. The command in `merge.md` is for the agent's own merges.

**Never push to a PR that has been handed over without telling the owner** (owner decision of 2026-12-13): the new head
SHA, what changed and why, and that a review of the old head no longer covers it. Why: the web UI merges the head it
shows and does not notice that it moved after the owner's review.

## A new session

A session never continues from memory. It starts with `pr-workflow`, "Before starting", then
`scripts/queue/queue.sh show`, `scripts/queue/watch-prs.sh --once` and `queue.sh next`. Where the
file and GitHub disagree, GitHub wins: a PR merged or closed meanwhile is recorded (`set`) first.
A `building` entry is finished (`FINISH_BUILD`). A run that finds open entries continues them
before it starts a new task; the new task's PR then enters the same queue.

A session also ends when its context runs low (every way a run ends: `SKILL.md`, "One task per run").
It then finishes the current entry (the one being built is committed and `ready`, or the pushed one reaches its Merge check), sends
the report, and leaves every other entry in the queue file as it is; the next session continues them
from the file.

## The report

The shape of `SKILL.md`, "Report" (Done, Not done, Not verified, then the Workflow review), with one line per queue entry of
the run under Done or Not done: slug, PR, and what it ended as: `merged <merge sha>`, `handed to
the owner` (with its review steps and merge method, "The owner wait"), `dropped` (why), or `not pushed` (its status and what it
waits for).

## The full UI run on main

Moved word for word from `SKILL.md`, section 9 (the bullet that was there). The rule is unchanged; it is still cited as `agent-loop`, section 9.

- **The full UI run on main** (owner decision of 2026-11-15). When `queue.sh next` prints `DONE`, before the
  final report, with the clone on a clean, pulled `main`, run `scripts/main-ui-run.sh --auto`. The script
  decides, not you: it keeps the SHA of the last full run of both platforms' UI suites and runs only when `main`
  has code changes since (the classifier's `--ui-scope` is not `none`) or no run is recorded; a docs-only
  history prints `NOT_DUE`. It does not run a platform's whole suite again that already passed on the same files (owner
  decision of 2026-12-25): the gate of the last merged PR ran all of it, not a selection, and passed, and `main`'s files are
  identical to the files it tested, but for files on the list `config/main-ui-reuse-paths.txt`, the paths that cannot affect the
  build or any test (owner decision of 2027-01-02): one other file changed since, and the full run is made. The script decides that
  from the gate's records, never you; on any doubt the suite runs, and a
  suite the gate does not run (a Release smoke test) always runs. Its output says what did not run again: the report repeats it. It
  runs the suites like the gate does (same runners, pins, limits, no retry),
  records the result, and on a red keeps the logs and adds the queue entry `main-ui-red-<sha>`: that entry is
  the first of the queue, and `queue.sh next` says what to do (a `bugfix/` PR through the gate). A line "missed by the selection" in
  a red run names a class that a PR's gate left out, and the PR: the report says it, and the fix's PR adds the class to the list of the feature
  that broke it (`ui_selection` of `config/workflow/scope.json`). When it also says that the selection is switched off, the owner decides
  (`scripts/ui-selection-misses.sh --on` only on the owner's word). A run that was
  due when a session ended is shown by `scripts/main-ui-run.sh --status` at the start of the next task
  (`pr-workflow`, "Before starting"): run `--auto` then if the queue is empty. Before a release (a tag, a
  store build) run `scripts/main-ui-run.sh --release`: it runs when due and exits 0 only when the full run of
  the current `main` is green. Nothing in this repository releases yet, so the release step must call it.
