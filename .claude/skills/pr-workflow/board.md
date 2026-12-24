# Board

Moved word for word from `SKILL.md`, "Board". The rules are unchanged; they are still cited as `pr-workflow`, "Board", rule N.

`BOARD.md` at the repo root is the backlog of what the agent does not do on its own: epics, owner
decisions or designs the owner opened, findings of an owner-opened sweep, flakes at count 3 and the records of a
roadmap step (rule 1).
A follow-up found while a task is done is a PR of the local queue (`agent-loop`, section 9), not a
record, also when it needs the owner. A record exists only while its item is open. Its header gives the record format, including `Order` (unique
integer, ascending = do first, across all sections) and the optional `After` (slugs that must
be gone from the board first). `scripts/check-board.sh` enforces the format; it is the first
step of the gate and of CI's `tooling` job.

0. **Picking work.** An agent started without a named task takes the record that
   `scripts/check-board.sh --next` prints. If that record is an epic (or a
   record that the project plans like one: `project-profile`, "Board"), it starts with the plan under `docs/epics/` for the human to
   approve, not with code. An epic whose approved plan is on `main` is run only on the owner's
   command "run the epic `<slug>`" (`epic-orchestration`, "The command"). A record of a roadmap step is taken only once
   the owner has named the step to start (`agent-loop`, section 1: the owner's own message names the step id, for example "start P2"; a board pick, a queue entry, the existence of a record or a named task that names it is no naming: `agent-loop`, "One task per run").
1. **Add.** Everything this PR leaves for later that the sweep ("Docs follow the code you
   changed") does not fix goes somewhere, in every run, whether or not the task came from the
   board. A same-subject item within the bound is fixed, never left. Of the rest:
   - **A follow-up found while a task is done never becomes a record.** It is a queue entry at the
     end of the queue and a PR of its own (`agent-loop`, section 9). The agent decides it itself
     when it can. When it needs the owner (a product behavior, a cost, a protected path, something
     that cannot be undone), the entry is added with `--kind owner`, the question goes into the
     report with one recommended option and its reason, the rest of the queue goes on, and the entry
     is built after the owner answers (owner agreement of 2026-11-29). An entry whose only reason was the
     question then becomes an agent entry (`agent-loop`, `queue.md`, "An answered question ends `kind owner`").
   - **A `BOARD.md` record, in the same PR**, only for: an owner decision or design the owner
     opened; an epic; a finding of an owner-opened sweep (rule 4); a flake escalated
     at count 3 ("Flake log"; a runner-not-acquired failure never is); and the records of a roadmap step, added in the
     PR that brings the step's design into `design/` (or, for a step with no design, the PR the owner names for its
     start), with exactly the names of the spec's `board_records`, or, for a step with no design, of the owner's task
     text for its start (`design-folder`, "A delivery for a roadmap step"). Such a record carries the link fields
     `Roadmap step`, `Design ids` and, once planned, `Epic` (`BOARD.md`'s header), whose form `check-board.sh` checks.
     An `[important]` reviewer finding not fixed in the PR is deferred as
     `queued <slug>` (a queue entry and a PR of its own, the push hook checks that the entry exists)
     or, when it is one of the items above, as `board record <slug>`.
     Each record states that one-line reason in its Problem; a record whose only reason is
     that the agent could do it breaks this rule. The human decides when it is done, not
     whether it is recorded.
   - This rule does not turn existing records into entries; they stay records until resolved.
   Each item is listed under "Follow-ups (out of scope, not changed)" or "Drift found (not
   fixed)" with its PR, queue entry or record ("PR description"). Every new record gets an
   `Order` and, only if it truly can't start before another record is done, an `After`.
2. **Delete.** When the task starts from a board record, delete that record in the PR that
   does the work, as its own commit (`chore(board): remove <slug>`).
   A PR closed unmerged never deletes it from `main`. A record of a roadmap step is deleted the same way, by the PR
   that does its work. The PR that ticks the step in `docs/roadmap.md` (`- [x]`, with the merge commit or PR next to
   it), once its definition of done is met, deletes only the step's records that are still on the board. If the work only partly resolves
   the record, narrow its Problem/Done when instead. If the record is obsolete, delete it
   and say why in the PR. The same commit removes the slug from every other record's
   `After` and from every board mention in the skills and docs, or `check-board.sh` fails. It also
   removes or rewords the slug wherever else it is named (`CI_FLAKES.md`, `LEARNINGS.md`, any file):
   `check-board.sh --base` (the gate passes the merge-base; CI's pull_request run fetches the base)
   fails on every file that still names the slug of a record deleted since the base.
   A mention in a historical plan under `docs/epics/` stays as written: the check only prints
   a notice for it.
   A record of a roadmap step stays named in its own step's `Board:` line in `docs/roadmap.md` and in
   its own design's `board_records` line (`design/<id>/spec.md`), which the agent does not change for one
   record: the check only prints a notice for that name in that position, when the deleted record's
   `Roadmap step` or `Design ids` named that step or design (owner decision of 2026-12-17). The same name
   anywhere else, also elsewhere on those two lines, still fails.
   A record can have the name of its design's folder. The path form `design/<name>/` of a design folder that exists, and
   the `design_id` line in the header of that design's own `spec.md` when the deleted record's `Design ids` named the
   design, are then no mention of the record (owner decisions of 2026-12-24); every other mention still fails.
3. **Report.** The PR description gets one line: `Board: +slug-a, +slug-b, -slug-c`, or
   `Board: no changes`.
4. **No board-only PRs.** Never open a PR just to update the board. The human or planner
   passes items found outside a PR into the next task's prompt; add them in that PR. The
   only exception is a sweep PR: a PR that changes
   only `BOARD.md` is allowed when every record it adds has `Source: sweep <skill>`, the
   `<skill>` of each is on the "Open sweeps" line below, and its description says under
   "What changed" that the owner's sweep task names it. The reviewer checks the Source lines
   and that sentence; nothing else about such a PR is exempt. The owner removes a name from
   the line when its stage is done, and sets the line to `none` when the sweep ends.
   Open sweeps (the owner edits this line, in a protected PR): none.
5. **Epics.** A subtask of an epic is not a PR and never edits `BOARD.md`, because parallel subtasks
   would conflict on it (this overrides rule 1 for them). It lists drift and follow-ups in the run
   record of the epic. Once every subtask is merged into the integration branch, the orchestrator makes
   **one** board commit, the last commit of the branch, which is part of the epic PR. It is not a plan
   subtask (not in the plan, no `allowed_paths`). It deletes the epic's own record if the epic started
   from one, sets the plan's `Status` to `done`, and the epic PR's `Board:` line lists those changes. The
   follow-ups the subtasks reported are queue entries after the epic is merged (rule 1), owner ones with
   their question. An epic record points to its plan under `docs/epics/`.
6. **Leave other records alone.** Don't delete or rewrite a record you aren't resolving.
   Never rename or renumber a slug. The one exception: a PR may change the `Order` of other
   records only to make room for an insertion, and says so under "What changed".

New slugs are kebab-case, unique in the file and descriptive (never a counter), so two
PRs can't create the same one. A new record goes in the section for its type, at the
position its `Order` gives it (records in a section are sorted by `Order`).
