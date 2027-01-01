# PR description: the headings added when they apply

Moved word for word from `SKILL.md`, then `commits-push-pr.md`, "PR description" (from "Add these when they apply" to "Corrections"). The rules are unchanged; `commits-push-pr.md` keeps the list of headings.

Add these when they apply. Recent PRs use them consistently:

- **Reviewer findings**: present when a reviewer report (local or CI) has an `[important]` finding,
  a `[blocking]` one that was fixed, or a `[note]` that is not a plain fact. One line per `[important]` finding, with its disposition:
  `fixed in <sha>` | `board record <slug>` | `queued <slug>` | `rejected: <reason a human can
  check>` | `fixed in a later subtask of epic <slug> subtask <id>: <phrase>` (an epic subtask only) (`pr-review`,
  "Orchestrator's part", step 5); a fixed `[blocking]` finding is listed with its fix commit. One line per judged note, `note: fixed in <sha>` or
  `note: skipped, <reason>` (step 6 there).
- **Responsibilities moved**: present when the change moves state, a decision, a side effect, a timer or an outside resource from one component or layer to another: the five questions and their one-line answers (`duty -> new owner -> proof`) of `epic-orchestration`, `plan-format.md`, "Responsibilities moved"; `pr-review`, item 16, checks the diff against them.
- **Performance**: present when the project's measurement check calls for a measurement (`project-profile`, "Performance"): each
  result with its numbers, or why none was needed.
- **Assumptions**: every place the docs were ambiguous and the call you made (see
  Boundaries).
- **Follow-ups (out of scope, not changed)**: problems found but deliberately left out of this
  PR because they are of another subject, over the sweep's bound, need a human decision, or
  break a boundary. Say what the fix would be and why it is left.
- **Drift found (not fixed)**: docs that disagree with code this task didn't change (see
  "Docs follow the code you changed" under Boundaries).
- In both, each bullet ends with where the item went ("Board", rule 1): `(#<n>)` for its PR,
  `(queue: <slug>)` while its queued PR does not exist yet (replaced by the number once it
  opens, also on a merged PR), or `(board: <slug>)` for its `BOARD.md` record. A bullet with
  none of them breaks rule 1.
- **Doc links**: present when the PR adds a file under `docs/`: one line per new file, `<path>: linked from <skill file>`
  or `<path>: no link, <reason>` (`SKILL.md`, Boundaries, "A new doc is reachable from a skill").
- **Workflow map**: present when the PR changes a skill of the workflow, an agent file, a hook, a script of the gate, the review, the
  queue or an epic, or CI: one line, `updated: <what>` or `not affected: <reason>` (`SKILL.md`, Boundaries, "The workflow map follows
  the workflow").
- **Method files list**: present when the PR adds a line to the list of method files (`gate-steps.md`, the neutral check): every
  added line, word for word.
- **Board**: always, as one line: `Board: +slug-a, +slug-b, -slug-c`, or `Board: no changes`.
- **Corrections**: if an earlier PR stated something wrong, correct it explicitly (see
  #34's "Correction to #33").
