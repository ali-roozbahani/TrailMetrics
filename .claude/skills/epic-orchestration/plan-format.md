# Epic plan: format and worked example

Read from `SKILL.md`, "The plan". The rules are there; this file holds the plan file's format. A worked example of this project's
plans (personal records on History) is in `project-profile`, `modules-and-epics.md`, "A worked example of a plan".

**A new kind of settings file needs a "checker first" PR.** A change that adds a new kind of file to `config/workflow/` is planned
as two PRs: first the one that teaches `scripts/check-workflow-config.sh` the new file, then the one that adds the file. The local
review's `config-changes` input runs the BASE commit's copy of that check (`scripts/local-review-prepare.sh`), and that copy refuses a
settings file it does not know, so the checker that knows the file must be on `main` before the PR that adds it. Why: F1
(`epic-start-check-script-and-plan-checks`) had to be split in the middle of its build into #675 (the checker) and F1, which cost two
owner decisions.

````markdown
# Epic: <title>

- **Slug:** <epic-slug>
- **Integration branch:** feature/epic/<epic-slug>
- **Goal:** <one paragraph: what the user can do when this lands>
- **Out of scope:** <explicit list>
- **Approved by:** <the owner's name> on <YYYY-MM-DD>, or <the owner's name>, <YYYY-MM-DD>; a reason may follow (see "Approved by")
- **Roadmap step:** <the step id of `docs/roadmap.md`, `P<n>` or `W<n>`, or "none">
- **Design ids:** <the folder names under `design/` it implements, or "none">
- **Board records:** <the records it is planned from, or "none">

## Subtasks

```yaml
- id: S1
  title: <imperative summary>
  branch: <feature|bugfix|chore>/<epic-slug>-<subtask-slug>
  skills: [<the skills the worker reads, e.g. the code skill of the layer and the testing skill>]
  depends_on: []
  gate_with: []   # the ids of subtasks whose interim state only works together with this one (see below); [] when none
  duties:         # the duties of the old owner that this subtask must cover (see "Responsibilities moved"); [] when it moves none
    - <duty>
  allowed_paths:
    - <a file path, or a directory as `dir/**`; no other wildcard: the start check (`running-an-epic.md`, step 1.4) stops the run on
      any other form, because `scripts/subagent/worktree.sh` takes a path or a directory and no glob>
  protected_edits:  # optional; only for protected files that a wide `dir/**` entry above reaches (see "Protected edits")
    - <exact file path>: <what changes in it>
  waive:            # optional; only for a path rule this subtask's paths reach and that does not hold for it (see "Path rules")
    <rule id>: <why the rule does not hold for this subtask>
  removes:          # required when the subtask removes or renames a name (see "Removed names"); left out when it removes none
    - name: "<a user-visible label, accessibility identifier, test tag, class name or file name>"
      kept:         # optional: files outside allowed_paths that keep the name, each with why
        - <exact file path>: <why it keeps the name>
  design: <UI subtasks: `design/<feature>/spec.md#<state-id>`, one or more, or "no design" (`design-folder`)>
  ui_risk: <none, or the reason why this subtask's own gate runs the UI tests (see "UI-risky subtasks")>
  acceptance:
    - <checkable statement>
  tier2: <the automated tests that cover the subtask's user-visible behavior, or the human
    check with its reason (`pr-workflow` Tier 2), or "none — <why>">
```

## Waves

- Wave 1: S1
- Wave 2: S2 ∥ S3   (disjoint: <one line on why>)

## Edge cases per platform (required when "Design ids" is not "none")

### <design id>

| Edge case | <platform id> | <platform id> |
|---|---|---|
| <the start of the edge case's text, as the spec writes it> | <subtask id(s)> | <subtask id(s), or `not on this platform: <the design's reason>`> |

## Responsibilities moved (required; "none" when no subtask moves one)

For each responsibility a subtask moves (state, a decision, a side effect, a timer, an outside resource) from one component or
layer to another: one block of the five questions below. Each answer is one line, `duty -> new owner -> proof`.

- **Responsibility:** <what moves> (old owner <A>, new owner <B>, subtask <id>)
- **1. Lifetime.** Does B live longer than A? If so, every event that ends or restarts what B holds (save, discard, restart, abandon,
  process death and restore) and who clears it in each: <event -> who clears it -> proof>
- **2. Ordering and timing.** What ordering, delay or batching did A provide as a side effect, and does anything depend on it? <duty -> B -> proof>
- **3. External resources.** What outside the code is alive because of this (a notification, a service, a listener, a location or
  sensor subscription, a file, a timer), and who releases it, in what order, on every exit path (normal, error, cancel, ended by the
  system)? <resource -> releaser and order -> proof>
- **4. Threads and contexts.** On which thread or dispatcher does the code that is now called run, and did the move change it? <call -> context before and after -> proof>
- **5. Exit paths.** Do all of them end in the same clean state? <path -> state -> proof>

A proof is a test by name, or, for behavior that only shows on a device or emulator (questions 2 to 4), repeated runs of the real
scenario that read the system's own state (the platform's notification list, its service list, its location clients: not only the
app's), with the number of runs and the count of failures reported (for example "36 runs, 0 failures"). An answer that
is not known is written as `open risk: <what is unknown>`, never left out. The subtask's `duties` list is these lines' duties: the
worker's brief carries it, and the local review asks whether the diff covers each (`pr-review`, item 16).

## Existing tests that pin behavior the epic removes (required; "none found" says how it was searched)

The plan lists the existing tests that assert behavior the epic changes or removes, found by what they assert, not only by tests that
name a changed symbol: search the tests for the behavior (the state a screen shows after an action, the sequence a fake records, the
count of calls), in every module and platform the epic touches. Then search for the tests that reach the changed default or behavior
through a shared helper (a test robot, a support function, a UI-test extension): first the helpers that set up the changed state, then
every caller of each helper, found by a search of the helper's name, in the same modules and platforms. A production file that uses the
changed default as a fallback is listed in the same way, with the subtask whose paths hold it. This project's example is in
`project-profile`, `modules-and-epics.md`, "Tests reached through a helper". Each entry: the test's full name, what it asserts, and
what happens to it (kept, changed in a named way, deleted with the reason). A red test that the plan did not name is a stop of the subtask
(`running-an-epic.md`, "3. The wave loop", step 4), so a test the plan does not name costs a stop. The first epic's example is in `LEARNINGS.md`. A test name the plan writes is the
name the test will have, or the plan marks it `(provisional)`; a test name that a platform compiles natively may not hold every
character (this project's case: `project-profile`, `modules-and-epics.md`).

## Skill lines the epic makes outdated (required; "none found" says how it was searched)

For each subtask, the lines of the skills (`.claude/skills/`) and of every `CLAUDE.md` that its change makes wrong, found by what
they say, not only by a name the subtask removes ("Removed names"): search them for the behavior, the screen, the class and the
flow that the subtask changes. Each entry: the file and the start of the line, the subtask, and what the line will say. The file is
in that subtask's `allowed_paths` (a protected one that only a wide `dir/**` entry reaches also in its `protected_edits`: "Protected
edits"), and the worker changes the line with the code; its task file lists it (`subtask-prompt.md`). Why: in the epic
of the Tracking redesign the review of a subtask found two such lines outside its paths, which cost a stop and an owner decision.

## Subtasks with an interim state

A subtask whose result only works together with another's (one half of a contract that is wrong until the other half lands) is listed in the other's `gate_with` and the other in its own: the plan gates them together
from the start, as one integration unit (the gate runs once on the combination, each is reviewed on its own and merged on the combination's gate result, the
earlier one first: `subtask-merge.md`, step 7). The first epic's example is in `LEARNINGS.md`. A plan that leaves the pair separate and finds out at the first
gate has paid a stop for it.

## UI-risky subtasks

A subtask's gate runs everything except the UI suites; the epic's final gate runs every one (owner decision of 2026-12-12,
`docs/epics/workflow-speed-and-rules.md`, W1). A break that only a UI test finds then appears at the end, after later subtasks were built
on it. `ui_risk: <reason>` marks a subtask where that would cost most, and its gate runs the UI tests its diff touches:

- it changes the app's start, the root view or the navigation;
- it changes a permission, a notification or another surface that the system shows for the app (this project's: `project-profile`,
  `tier2.md`);
- a later subtask builds on the screen it changes.

Otherwise write `ui_risk: none`. The gate reads the line from the plan on the integration branch, so a
subtask cannot change its own mark. Without the line, or when it cannot read the plan, it runs the UI tests. When two subtasks are gated together (`gate_with`), they run when either one is marked.

## Protected edits

A `dir/**` entry of `allowed_paths` is one of two kinds, decided by `.github/CODEOWNERS` (owner decision of 2026-12-20):

- **narrow**: `dir/` is one protected directory line of CODEOWNERS or lies inside one, no CODEOWNERS line lies below it, and it is
  not `.github/` or inside it (for example `config/workflow/**`, `scripts/lib/**`, `scripts/check-board-fixtures/**`);
- **wide**: any other `dir/**` that holds a protected file, tracked or named in the plan (for example `scripts/**`, `.claude/**`, and
  `.github/**` with every folder in it, where the workflows and their `secrets` references are).

A protected file that a subtask may change and that only a wide entry reaches is listed in its `protected_edits`, one exact file path
each with what changes in it. Listing it has the same effect as naming the file exactly in `allowed_paths`: the local review's
escalation for it is a note, not a stop (`subtask-merge.md`, step 5). A wide entry with no `protected_edits` is valid; its protected
files stay a stop.

What the line says changes in the file is a limit: the reviewer compares the file's diff with it, and a change beyond it stops the
subtask (`pr-review`, item 3; `subtask-merge.md`, step 5; owner decision of 2026-12-22). So write the whole change, not its topic:
"add the step `x` after `y` and its line in the header", not "wire the new step".

The start check refuses two files here, the ones the owner changes alone (`running-an-epic.md`, step 1.4). The gate's and the hooks'
own files may be listed: the owner's approval of the plan is enough for them (owner decision of 2026-12-22).

## Waves, as the start check reads them

Each wave is one line `- Wave <n>: <id> ∥ <id> ...`: the ids come first, separated by `∥` (or `||` or `,`), and anything after
them (a parenthesis, a note) is not read. A wave whose first word is no subtask id is a plan defect.

## The plan check before approval

`scripts/epic/start-check.sh --plan <the plan file>` runs the checks of `running-an-epic.md`, step 1.4, on the plan file before
it is approved, and the start check runs them again on `main`'s plan. A plan is shown for approval with no `DEFECT` line.

## Approved by

The start check (`running-an-epic.md`, step 1, item 2) reads the first line of `Approved by` and passes it only in this form:

- the owner's name first: `the owner` (any case), the owner's login (`owner_login` in `config/workflow/project.json`) or a name
  of `owner_names` in `config/workflow/plan-checks.json`;
- then ` on ` or `, `, then the date of the approval as `YYYY-MM-DD`, a real calendar date;
- then the end of the line, or a reason after a space or one of `:` `,` `.` `;` `(` `)`. For example `the owner on 2026-12-20`,
  `the owner, 2026-12-20, by merging the PR that adds this plan.` or `<name> on 2026-12-20: D1 to D9 as written`.

A line that holds a word that negates the approval is refused wherever the word stands, in any case: `not`, `never`, `pending`,
`until`, `unless`, `yet`, `to be`, `without`, `denied`, `withdrawn`, `revoked`, `rejected`, `unapproved`, `tbd`, and every word
that ends in `n't` (`hasn't`, `won't`). A reason leaves these words out; a word that only contains one (`notes`, `nothing`) is
no negation, and neither is `no`. Any other line is a stop: the plan waits for the owner.

## Path rules

A project can name, in `config/workflow/plan-checks.json`, folders whose change needs another entry in the same subtask's
`allowed_paths` (`path_rules`: `id`, `reaches`, `requires`, `why`; this project's: `project-profile`, `modules-and-epics.md`). A
subtask whose `allowed_paths` reach one of a rule's folders (an entry under it, or a `dir/**` that holds it) names the rule's
`requires` entry, or answers a false hit with a `waive:` block, the line `<rule id>: <reason>` under it (as in the template; the
flow form `{...}` is not read). A waiver with no reason, or for a
rule that does not exist, is a plan defect; every waiver is named in the start report (`WAIVED`). A project without the file has
no rule (`path rules: not configured`); a file that cannot be read, or has another form, is a stop.

## Removed names

Every user-visible label, accessibility identifier, test tag and class name that a subtask removes or renames (from its
acceptance and from "Existing tests" above) is one `removes:` item, and so is the file name of every file it moves, renames or
removes. The check searches the whole repository for it (tests of
every module, settings, scripts and their fixtures, skills and docs; the plan's own file aside): a file that holds it outside the
subtask's `allowed_paths` is a plan defect, unless its `kept:` lists the file with the reason. `--names` prints, for each name,
every file that holds it and whether it is inside the paths, kept or outside, so the author can name each hit before approval. A
file outside the code (a skill, a doc, a script, the board) that holds the name goes into the subtask's `allowed_paths` (a protected
one that only a wide `dir/**` entry reaches also into its `protected_edits`: "Protected edits"), and the worker changes it with the
code; its subtask's task file lists it (`subtask-prompt.md`).

## Edge cases per platform

The edge cases of a design are the list items under the `## Edge cases` heading of its `design/<id>/spec.md` (as in
`design/route/spec.md`), one per item. For each design that "Design ids" names, the plan has a table under `### <design id>` in
"Edge cases per platform": one row per edge case, its first cell the start of the item's text as the spec writes it (enough words
to tell it from the others), and one column per platform, headed with the platform's id from `platforms` in
`config/workflow/project.json`. Each cell names the subtask or subtasks that build the edge case on that platform, or says
`not on this platform: <the design's reason>`. An edge case with no row, a row that is no edge case of the spec, an empty cell or
an id that is no subtask is a plan defect.

## New permanent gate steps (required; "none" when no subtask adds one)

| Step | Runs (every gate, `--static`, or only for which diffs) | Forecast for one run |
|---|---|---|
| <script or step name> | <its trigger> | <time range> |

- Cost for an ordinary change and for a change that triggers it: <added minutes>.
- What the forecast rests on: <a measurement with its date, or "forecast" when the step does not exist yet>.
- When it does not run: <the skip line and its reason; a skipped step is not a pass>.
- The PR that adds the step reports the measured time next to this forecast.

## Acceptance coverage (optional)

| Goal criterion | Subtask | Check that proves it |
|---|---|---|
| <one criterion of the Goal> | <S1, S2, ...> | <the test by name, or the human check> |

## Re-plan trigger (optional)

- <the finding that means stop and write the plan again, and what the human is asked to decide>

## Epic-level Tier 2 (on the integrated branch before merge to main)

- <end-to-end behavior across every platform and the automated test that covers it>
- <human checks with their reasons, and the final smoke check>
````

The section "New permanent gate steps" (owner decision of 2026-12-16) follows the project's worked example of it
(`project-profile`, `modules-and-epics.md`, "A worked example of a plan"); `pr-workflow`, `gate-steps.md`, says the same for
a single task's plan.

The two optional sections ("Acceptance coverage" and "Re-plan trigger") may be left out: a plan without
them is valid. The table gives every criterion of the Goal a subtask and the check that proves it, so a
criterion that no subtask covers shows as an empty row. The trigger names what the orchestrator finds
while it works (a contract that has to change, a subtask that needs a path outside its `allowed_paths`, a
check that cannot be written) that sends the plan back to the human instead of being patched in the
subtasks.

A subtask that only uses a screen the app already routes to needs no path of the app's entry point or navigation. If a feature needs a
new screen route, that wiring is a separate subtask after the UI subtasks, or it goes into exactly one of them.
