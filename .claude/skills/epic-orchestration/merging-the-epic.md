# Merging the epic into main

The section "Merging the epic into main" of `SKILL.md` moved here and was rewritten on 2026-11-19 for the local-merge flow (`running-an-epic.md`): the subtasks are not PRs, the integration branch is pushed once, and the one PR carries the board commit and the plan's `Status`. The rules are still cited as `epic-orchestration`, "Merging the epic into main".

## Merging the epic into main

The orchestrator reports readiness. The human merges only when all of these hold:

1. Every subtask in the plan is merged into the integration branch (an `Epic-Subtask: <id>` trailer on a merge commit each), or was dropped by a plan change the human approved.
2. The branch includes the latest `main` (strict protection on `main` enforces this). The orchestrator took `main` once before the final review. If `main` moved after the PR was opened, `main` comes in by a local merge that gets the local review and the full gate before it is pushed (`running-an-epic.md`, step 4.7); GitHub's "update branch" is not used, because its merge commit is one that no local review and no local gate saw.
3. CI is green on the epic PR's current head for every check, every platform's build job included, also where it is not a required check (`agent-loop`, section 6; this project's names: `project-profile`, `github.md`). An epic PR gets the same CI as a push of `main`, every job and full (owner decision of 2026-12-03; `ci.yml`, `plan`), so its exact head is confirmed by CI as well as by the whole-branch full gate (conditions 5 and 6). A job that was not acquired by a runner is re-run once (`agent-loop`, `watching-ci.md`, "A job not acquired by a runner on an epic PR").
4. **The board commit is on the branch.** It is the last commit of the integration branch and part of the epic PR: the epic's record deleted and the plan's `Status` set to `done` (the follow-ups the subtasks reported are queue entries after the merge, not records), with the epic PR's `Board:` line listing them (`pr-workflow`, "Board", rule 5). There is no board PR and no separate human merge for it.
5. The PR is no draft: it leaves draft only once the whole-branch full gate has passed on its head (`running-an-epic.md`, step 4.5).
6. The epic-level Tier 2 is done **on the epic PR's head**: the automated tests that cover the epic's end-to-end behavior pass there (condition 3 and the full local gate on that head, condition 5), the human has done the final smoke check and every human check listed with its reason, and has reviewed the full diff against `main`.

**Merge method (recommendation; the human decides): "Create a merge commit"**, not squash. Each subtask is one merge commit on the branch (`... (subtask <id>)`, with the worker's commits under it), and a merge commit
keeps them in `main`'s history and keeps each one revertible. Squash would collapse the epic into one commit and lose that. The repo allows all three methods. The epic PR title is a valid `type(scope): summary`, because it
appears in the merge commit.

## The orchestrator's part

Once the last subtask is merged: `running-an-epic.md`, step 4 (take `main`, the board commit, the description, one local review and one full gate of the whole branch, one push, the PR, CI, the fixes), and step 5 (the report with the PR's number, the review steps and the merge method
"Create a merge commit", the human checks with their steps, the account of every local review, and "Drift found" with the evidence). The orchestrator never merges the epic PR.

## After the merge

GitHub deletes the remote epic branch. The next run of the orchestrator (`pr-workflow`, "Before starting") prunes the merged local branches (the subtask branches, which have no PR, included: their tips came to `origin/main` through the epic's merge), deletes the epic's local branch and run record, and reads `scripts/main-ui-run.sh --status`: a merge of an epic
changes code, so the full UI run is due and runs with an empty queue. Work that the plan names as starting after the epic (a board record with `After: <slug>`) is then free to start.
