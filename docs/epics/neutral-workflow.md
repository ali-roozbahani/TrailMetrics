# Epic: Make the agent workflow project-neutral

- **Slug:** neutral-workflow
- **Integration branch:** feature/epic/neutral-workflow
- **Goal:** Every reusable part of the workflow (the method skills, the agents, the hooks, the queue, the gate, the epic
  orchestration, the design folder format) works without a TrailMetrics name, path or assumption. What is specific to this app
  sits in one place, `config/workflow/`, two project skills and the app's own check scripts. A small second project in the
  self-tests runs the same files with its own configuration. For this repository every check decides what it decides today.
- **Out of scope:** packaging, `plugin.json`, a marketplace and the import skill (after the first release); product code;
  `.github/workflows/` except names in comments; `.claude/settings.json`; another host than GitHub, another system than macOS for
  the local gate, another default branch than `main` (they become documented requirements); new checks of the app; faster gates.
- **Approved by:** the owner, 2026-12-14, by merging the PR that adds this plan (`/docs/epics/` is a protected path).
- **Status:** proposed
- **Source:** the owner's task of 2026-12-14, and the plugin research of the same day. It started from no board record and
  resolves none.
- **Exception:** `epic-orchestration`, "Epic or single task?", says that a gate or skills change is not an epic. That
  this one is an epic is the owner's decision, for this epic only (O4). The rule itself does not change.

## Owner decisions of 2026-12-14

- **O1. When.** The epic runs now, before the first release build is prepared. No release build is made while it is open.
- **O2. Names.** The four new skill names are `agent-loop`, `pr-workflow`, `pr-review` and `design-folder`.
- **O3. Auto mode.** The owner adds the two new paths to his auto-mode rule himself, before S2 ("The owner's step before S2").
- **O4. An epic.** The exception to "a gate or skills change is not an epic" is his, for this epic only.
- **O5. Strength.** The verification stays as strong as now, or stronger. A change that makes a check weaker needs his approval first.
- **O6. The second project** of S9 stays on this machine: no new remote repository and no new service.

## Owner decisions during the run (2026-12-14)

- **O7. Three files added to `allowed_paths`, each with a limit.** The plan's own acceptance needs them, and the first version of the plan did not list them.
  - `scripts/checks/gate-wiring.sh` in S2 and S9: only new table lines may be added; no existing line is removed or changed. Why it is needed: the
    script fails for a gate step that has no planted violation in its table, and both subtasks add a repo check.
  - `scripts/main-ui-run.sh` and `scripts/ui-flake.sh` in S3: only the self-test setup may change. Why it is needed: their self-tests copy the
    classifier into a scratch project, which from S3 on also needs the classifier's rule file.
- **O8. One start gate difference is accepted, for the rest of this epic.** S2 makes `scripts/lib/**` a heavy script, as its acceptance asks, and
  `start-gate.sh` compares the whole answers of both classifiers, so it exits 1 whenever the diff holds `scripts/lib/project-config.sh`. The
  difference is accepted only when all three hold:
  1. the old gate's own checks are green;
  2. the only differing line is the one that moves `scripts/lib/project-config.sh` from a light to a heavy script, never from heavy to light;
  3. the overall decision is the same in every mode.

  Anything else stops the run as before. The final report lists every run that used O8.

## Owner decisions during the run (2026-12-15)

S9's worker found that the gate cannot run a second project, and that 26 method files still name this app (`NEEDS_CONTRACT_CHANGE`).
The owner changed the plan; the edits these subtasks name to `scripts/pre-push-check.sh`, `scripts/claude-hooks/*`,
`config/workflow/**`, `scripts/lib/**` and the six sibling scripts below are approved.

- **D12. S9a, before S9.** The gate takes the project from the current directory's git tree, and its sibling scripts from the
  script's own folder: `scripts/pre-push-check.sh`, `scripts/check-full-clone.sh`, `scripts/checks/self-tests.sh`,
  `scripts/checks/scripts-index.sh`, `scripts/review-input-check.sh`, `scripts/rerun-failed-once.sh`, `scripts/cancel-head-ci.sh`.
  Conditions: outside a git tree it fails closed; the gate record still binds to the exact repository and HEAD, and a record from
  another checkout is still refused (shown); in this repository old and new decisions have 0 differences; `gate-wiring.sh` passes
  without any change (O7); the second-project cases pass 30 of 30. Its own review and gate. Then S9's commits are taken in.
- **D13. S9b, after S9a, and the excuse rule.** The method files with an app term (26 on S9's branch, one excuse line each) are
  listed, each with its term and class: (a) it affects behavior (a path, name or command used at run time), or (b) prose or an
  example only. Every (a) is fixed by moving the term to `config/workflow/` or `project-profile`. A (b) may stay as an excuse only
  with a written reason; the excuses are one explicit list, named in the final report, and `check-neutral.sh` still fails on any
  term outside it, shown with a planted case. This replaces "the check fails on any term" for class (b) only. S9b shares files with
  S9a, so it runs after it. O7 still holds for `scripts/checks/gate-wiring.sh`: an (a) term there that can only be moved by
  changing an existing line stops the run for the owner.
- **D14. Four deviations of S9 accepted**, on two conditions: `neutral-files.txt` may hold more kinds of lines than paths, but an
  unknown kind of line fails the check; fixtures are not scanned; a history sentence is excused only when it records a source or
  a date, never when it carries an instruction; emulator and simulator are not counted as app terms.
- **D15. The five (b) excuses of S9b accepted** under D13: `scripts/check-skill-rule-changes.py`, `scripts/skill-changes-digest.sh`,
  `scripts/main-ui-run.sh`, `scripts/ui-flake.sh`, `scripts/queue/watch-prs.sh`, all self-test data, each with its written reason, in
  one explicit list; `check-neutral.sh` still fails on any term outside it.
- **D16. The (a) files of S9b.** `scripts/check-board.py` drops the `.gradle` skip folder, with no key (a test shows nothing changes
  inside a git tree). Five keys are added to `config/workflow/`, to the schema in `scripts/check-workflow-config.py` and to the reader
  `scripts/lib/project-config.sh`: `not_yet_tracked_patterns` (check-protected-paths.py), `classifier_checks` (classify-changes.sh),
  `worktree_leftover_dirs` and `kept_processes` (subagent/worktree.sh), `self_test_groups` (checks/self-tests.sh). Each is required in
  the schema (an empty list is allowed): a missing key is an unreadable setting and the gate stays red. The platform list of
  `checks/self-tests.sh` moves to a fixed method path under `config/workflow/`, no key. This project's values reproduce today's
  behavior exactly (parity 0 differences); the second project gets its own values and passes; a planted case shows that removing a
  key turns the gate red. `scripts/epic/keep-device-log.sh` leaves the method list and goes into the one explicit list of this
  project's files, with its reason.
- **D17. `scripts/checks/gate-wiring.sh`**: no existing line changes (O7 stands). It goes into the same list of this project's files:
  its violation table is this project's data. A queue entry, on hold, `gate-wiring-table-as-project-data`, for the plugin split.
- **D18. The fixtures get the five keys.** S9b's allowed paths gain the 15 fixture files of the check-workflow-config,
  classify-changes, main-ci-status and wait-for-checks self-tests (not `wait-for-checks-fixtures/settings-malformed/project.json`, which
  is malformed on purpose); the inline settings of the self-tests are in its paths already. They get the five keys (empty lists, except
  where a test needs values); D16 stands: the keys are required. No other line of any fixture changes; every self-test keeps its cases
  and passes; the "key removed" planted cases go only into the check-workflow-config fixtures. S9's second-project fixture gets the
  keys on S9's branch.
- **D19. The platform list stays** at `scripts/checks/self-tests.list`; nothing moves, `check-heavy-scripts` and `ci.yml` are not touched.
  Only the platform groups of `checks/self-tests.sh` go to the key `self_test_groups`. (This replaces the move of D16.)
- **D20. config-changes for added keys.** When the base's copy of the settings check fails only because the head adds keys the base
  does not know, `scripts/local-review-prepare.sh` writes one line `key added: <key>` per added key, and each escalates under item 20
  of the review. The fallback applies only when the unknown keys are the sole failure; any other failure still gives NO_VERDICT. Only
  the unknown keys are set aside: the base's check still runs on every other setting, so a changed value of an existing key is still
  judged. Planted cases in the script's self-test: an added key escalates; an added key with a weakened existing value is still
  caught; a failure of the base's check for another reason still gives NO_VERDICT. S9b's allowed paths gain
  `scripts/local-review-prepare.sh`.
- **D21. S9b accepted with the five keys; the review skill learns the `key added` lines in S10.** S9b is accepted at 7a48f7a6 with
  `not_yet_tracked_patterns`, `classifier_checks`, `worktree_leftover_dirs`, `kept_processes` and `self_test_groups` at today's
  values, if its full gate and full parity run are green. S10 (whose allowed paths already hold the review skill under its old and new
  name) adds to the review skill: the reviewer names every added key with its value, compares it with the behavior it replaced, and
  says whether it loosens anything. That text is a commit of its own, which S10's rename proof sets aside. Then the queue entry
  `pr-review-names-key-added-lines` is dropped.
- **D22. S9b's parity differences accepted**: the 80 differences of the guard area, all from the reworded block message at
  `scripts/subagent/guard.sh:348`, with every allow or block decision unchanged and no ERROR line. Any other parity difference stops
  the run.
- **D23. S9's review finding is fixed in S10**: `.claude/skills/tm-pr-workflow/gate-steps.md` and `.claude/skills/project-profile/gate.md`
  list the neutral check and the second-project step, and S10 checks every skill page that lists or describes the gate's steps against
  the real gate. The disposition is the queue entry `gate-steps-pages-list-new-steps`, which S10 closes.
- **D24. S10's mechanical rename may use tools**: `git mv` and one substitution command per name pair, each quoted with its file list
  in the hand-back; the byte-for-byte reverse proof must pass. Every other edit stays Write and Edit only; any other use of `sed -i`,
  heredocs or low-level git is a deviation to report.
- **D25. S10 accepted; the two remaining `TM_` names rejected**: the five settings lines of S10's review are accepted (in
  `config/workflow/neutral-files.txt`, the four old method folder lines, listed again under the new names, and the line
  `project scripts/checks/parity/`, removed with the harness). The [important] finding on the two remaining `TM_` names is rejected:
  `scripts/checks/gate-wiring.sh:257` works because line 199 exports both names, and O7 forbids changing the file;
  `CI_FLAKES.md:105` is a history line.
- The list of this project's files and the excuses are lines of S9's `config/workflow/neutral-files.txt` (S9's file), set when S9
  continues. The move of the platform list removes `scripts/checks/self-tests.list`, so S9b's allowed paths name that file too (the
  owner named the two others).

## The three layers

| Layer | What is in it | Where |
|---|---|---|
| Method (neutral) | the method skills, the agents, the hooks, the queue, the review, the gate's engine, the classifier's engine, the epic and subagent scripts | `.claude/skills/{agent-loop,pr-workflow,pr-review,epic-orchestration,design-folder}`, `.claude/agents`, `scripts/` |
| Project settings | identities, required checks, platforms, secrets files, scope rules, the gate's project steps | `config/workflow/` |
| Project knowledge | module map, seams and hotspots, coverage ratchets, the app's review items, `tm-android`, `tm-ios`, `tm-kmp-shared`, `tm-testing`, `tm-robustness`, the app's `check-*` scripts | `.claude/skills/project-profile`, `.claude/skills/project-review`, the `tm-*` skills, `scripts/check-*` |

Paths under `scripts/` stay where they are, so `.claude/settings.json`, `ci.yml`'s steps and the owner's habits keep working. A
method script finds its sibling scripts from its own location and the project from git, so it also runs from another folder.

## Contract (S2 fixes it, the others only read it)

- `config/workflow/project.json`: `name`, `owner_login`, `bot_login`, `workspace`, `state_dir`, `reviewer_agent`, `worker_agent`,
  `required_checks`, `platforms` (id, label, CI build job, UI suite command, limit key), `secret_files` (path, worktree flag),
  `shared_daemons`, `open_skill_folders`.
- `config/workflow/scope.json`: the classifier's ordered rules (allowlist, heavy scripts, heavy files, UI scope, CI platform, test
  scope, UI selection). `config/workflow/gate-steps.sh`: the project's steps, one function per gate group.
- `scripts/lib/project-config.sh` is the only reader. **Fail closed:** a missing file, a missing key, an empty list that may not be
  empty or an unreadable value stops a hook, the gate and the queue, and makes the classifier answer `full` and `both`.
- Nothing in `config/` is on the light allowlist, so a change of these files is always a full gate and a full CI run.
- State: this repository keeps its paths under `~/agent-workspace`. Another project gets its own state folder. The heavy-run lock
  stays one per machine, for all projects.

## The owner's step before S2

Today's rule in `~/.claude/settings.json` names the gate script, the project settings and the hook scripts. Part of what they decide moves to
two new folders, so the owner adds one line for them. The agent never edits that file.

1. Open `~/.claude/settings.json` and find `autoMode`, then its list `soft_deny`.
2. Put a comma after the last entry of that list, and add this line below it, before the closing `]`:

   ```json
   "Edits to config/workflow/** or scripts/lib/** in ali-roozbahani/TrailMetrics — these hold the Tier 1 gate's steps, scope rules and settings, and the code that reads them; same boundary as scripts/pre-push-check.sh, not to be touched as a side effect"
   ```

3. Keep every other entry, `"$defaults"` included.
4. Run `jq '.autoMode.soft_deny' ~/.claude/settings.json` and show the output to the agent. It has to list the new line. An error means a comma is
   missing.
5. Start a new session.

S2 does not start before the agent has seen that output. The line blocks the epic's own edits too, unless the owner's words name them, so the
start sentence names them:

> run the epic `neutral-workflow`; the edits that its plan names to scripts/pre-push-check.sh, scripts/claude-hooks/*, config/workflow/** and
> scripts/lib/** are approved

## Which gate judges a subtask

**No subtask is judged by its own version of the gate alone.** Three versions are used:

- **The start gate:** `scripts/pre-push-check.sh` as it is on the commit the integration branch is created from. The run record names the commit. It
  stays the same for the whole epic.
- **The own gate:** the version on the subtask's branch. `merge-subtask.sh` needs its recorded pass, as in every epic.
- **The tip's tools:** the integration branch is checked out when a subtask is merged, so `merge-subtask.sh` and the review check it calls are the
  versions from before that subtask.

| Subtask | Changes | Judged by |
|---|---|---|
| S1, S7, S8 | no gate file | the own gate, which equals the tip's |
| S2 | two new steps; the classifier's heavy list | the start gate `--static`, then the own gate; the start classifier decides light or full |
| S3 | the classifier | the start gate `--static`, then the own gate; the start classifier decides light or full, and the new one has to give the same answer |
| S4 | the gate itself, and the three scripts that read it | the start gate `--static`, then the own gate; the parity run compares every step, command and order |
| S5 | the push and review hooks, the review scripts | the own gate (no gate file changes); the tip's review check; the start hooks and the new hooks have to answer the recorded commands alike |
| S6 | the lock, the merge script and the queue | the own gate (no gate file changes), started under a copy of the tip's `heavy-run.sh`; merged by the tip's `merge-subtask.sh` |
| S9 | the project's step file and the gate self-test's expected list | the start gate `--static`, then the own gate |
| S10 | names in all of them | the start gate with the same table of names applied, `--static`, then the own gate; the byte-for-byte proof |
| The whole branch | everything | the own gate in full with both UI suites, the start gate `--static`, and CI, whose steps in `ci.yml` do not change; before the push, the start hooks and the new hooks both have to allow it |

- **Both have to be green.** When the two disagree, that is a parity difference and a stop, never a choice of the better answer. The one exception is O8.
- **How the start gate judges a newer tree.** In a scratch clone of the subtask's commit it lies in the untracked folder `.reference/` and is
  started through `scripts/heavy-run.sh`. Tried on 2026-12-14: all static checks ran in 73 s, judged by the old version. Started without the lock it restarts itself
  as `scripts/pre-push-check.sh`, which is the new version, so the tool of S1 also checks which version answered.
- **What it does not do.** It runs no long step. The subtask's own gate runs those once, and the parity run shows that their commands are the same.
- The reviewer is not affected: it always judges by the base branch's rules, so by `main`'s at the end.

## The second project stays on this machine

`second-project.sh` makes the project in a temporary folder, with a local bare repository as its remote and a fake `gh`, and deletes both at the end.
It creates no remote repository, uses no account, no network and no new service, and costs nothing. It runs as a step of the local gate and not in CI. Only
the script and its small fixture files are in this repository.

## What the new permanent steps cost

S1 and S9 add three steps that stay in the gate. `check-neutral.sh` is a repo check. The other two form a group of their own after the static
checks, in the full gate and not in `--static`, so a commit pays for them once and a worker's `--static` gets no slower.

| Step | Runs | Forecast for one run |
|---|---|---|
| `check-neutral.sh` | in every gate and every `--static`, light ones too; its self-test also in CI | under 5 s |
| `gate-wiring.sh` | only when the diff has a file that can disconnect a check: `scripts/**`, `config/workflow/**`, `config/detekt/**`, the SwiftLint settings and pin, a Gradle build file or the version catalog | 1.5 to 2.5 min |
| `second-project.sh` | only when the diff has a method script, a hook, an agent file, a file of `config/workflow/` or the second project's own files | 0.5 to 1.5 min |

- **An ordinary app change:** under 5 s more. **A change of the method:** 2 to 4 min more. The two full gates of 2026-12-13 took 16.5 and 19 min.
- **What the forecast rests on** (measured in a fresh clone on 2026-12-14): the 14 repo checks one by one 8 s, Android lint 30 s, detekt 15 s, SwiftLint under
  1 s, one text scan of the skills and scripts 0.1 s, and 91 s for the full self-tests of the eight scripts whose main path the second project runs once.
  The steps do not exist yet, so the totals are a forecast.
- **`gate-wiring.sh` has the wider trigger** because an app check, a lint setting or a build file can disconnect a check as well as a method file can.
- **Fail safe:** when the diff or the list of method files cannot be read, both run. An epic subtask is judged by its own diff, as for its other scopes. When one of
  them does not run, the gate prints a `skip` line with the reason; a skipped step is not a pass.
- A change of a skill's text alone starts neither: no step of them reads it. `check-neutral.sh` does.
- **In this epic:** `gate-wiring.sh` runs in about eight gates and `second-project.sh` in about three, so about 15 to 25 min in all. The report takes it off the saved time.

## Verification: as strong as now, or stronger

**Weaker by design: nothing.** A finding during the run that some check must become weaker is a stop for the owner.

| # | Where strength could be lost | What prevents it | Compared with today |
|---|---|---|---|
| V1 | Lists that decide checks move from protected scripts into settings files | `/config/workflow/` and `/scripts/lib/` in CODEOWNERS; always full; fail closed | equal |
| V2 | Somebody shortens a list or drops a step in a settings file | `scripts/check-workflow-config.sh --base` lists every removed step, added light path, removed heavy entry, secret, required check or changed owner; the base's copy computes it; the reviewer escalates each | **stronger** |
| V3 | The owner's auto-mode rule names `scripts/pre-push-check.sh` and `scripts/claude-hooks/*`, not the new files | the owner adds both folders before S2 starts (O3) | equal only with the owner's step: **without it, weaker** |
| V4 | The changed gate checks itself | "Which gate judges a subtask": the start gate judges too; CI's own step list in `ci.yml` does not change and is the independent check | equal |
| V5 | A step is in the list but no longer wired | a planted violation per repo check and static check must stop the gate; a permanent gate step that runs whenever a file that can disconnect a check changed | **stronger** |
| V6 | Tools that read the gate's text find nothing after the split and pass | `check-heavy-scripts`, `check-ios-scope` and `check-room-schema` move to the new files in the same subtask and fail when they find no step | equal |
| V7 | A rule is lost when a skill is split | the rule ledger: every rule sentence of the base is found word for word, or with a listed name change, after the split | **stronger** |
| V8 | The reviewer sees the app's items less clearly in a second skill | both skills are preloaded; seeded defects are reviewed before and after the split | equal, measured |
| V9 | TrailMetrics terms creep back | `scripts/check-neutral.sh` in every gate | **stronger** |

## Subtasks

```yaml
- id: S1
  title: Pin today's decisions before anything changes
  branch: chore/neutral-workflow-baseline
  skills: [tm-pr-workflow, tm-testing]
  depends_on: []
  gate_with: []
  duties: []
  allowed_paths:
    - scripts/checks/parity/**
    - scripts/checks/gate-wiring.sh
    - scripts/checks/self-tests-tooling.list
    - scripts/README.md
  design: no design
  ui_risk: none
  acceptance:
    - "parity/compare.sh <start commit> compares the working tree with the start commit, byte for byte: the classifier in its six modes over every first-parent commit of main and over every tracked file; the gate's ordered step names and commands for every mix of decision, scope, subtask and static pass; the push, review and branch hooks and the worker guard over the recorded commands; queue.sh next over the recorded queue files."
    - "Run against the unchanged tree it prints 0 differences; with one planted change per area it names that change."
    - "parity/start-gate.sh <start commit> runs the start gate's --static on the current commit as 'Which gate judges a subtask' says, and fails when another version answered. parity/start-hooks.sh does the same for the push and review hooks. Each has a case with a planted newer version."
    - "gate-wiring.sh plants one violation per repo check and static check in a scratch copy and fails when the gate does not stop on it. It is permanent; S2 connects it to the gate. Its measured time is in the hand-back."
    - "parity/rule-ledger.sh lists the rule sentences of every skill and CLAUDE.md file at the start commit and reports each one that is not found later."
    - "parity/review-seeds/ holds one seeded diff per project-specific review item and two per neutral item, with the expected finding."
  tier2: none - no user-visible behavior

- id: S2
  title: Add the project settings, their reader and their check
  branch: chore/neutral-workflow-config
  skills: [tm-pr-workflow]
  depends_on: [S1]
  gate_with: []
  duties: []
  allowed_paths:
    - config/workflow/project.json
    - scripts/lib/project-config.sh
    - scripts/check-workflow-config.sh
    - scripts/check-workflow-config.py
    - scripts/check-workflow-config-fixtures/**
    - scripts/pre-push-check.sh
    - scripts/classify-changes.sh
    - scripts/checks/gate-wiring.sh
    - scripts/checks/self-tests-tooling.list
    - scripts/README.md
    - .github/CODEOWNERS
  design: no design
  ui_risk: none
  acceptance:
    - "The contract above, with a fixture for every way it can be missing, empty or malformed; each one fails closed."
    - "check-workflow-config.sh --base prints one line per weakening (V2) and none for a neutral edit; a gate step runs it."
    - "The reader is on the heavy script list. CODEOWNERS owns /config/workflow/, /scripts/lib/ and the new check."
    - "gate-wiring.sh is a gate step with the trigger of 'What the new permanent steps cost', in a group after the static checks and not in --static. Gate self-test cases: each kind of trigger, an app-only diff that skips it with a reason, an unreadable diff that runs it, an epic subtask judged by its own diff."
    - "Parity: 0 differences, apart from the two added gate steps, which the comparison names."
    - "O7: scripts/checks/gate-wiring.sh only gets new table lines; no existing line is removed or changed."
  tier2: none - no user-visible behavior

- id: S3
  title: Let the classifier read its rules from the project settings
  branch: chore/neutral-workflow-classifier
  skills: [tm-pr-workflow]
  depends_on: [S2]
  gate_with: []
  duties:
    - "an unreadable rule file answers full and both, as a failed file list does today"
  allowed_paths:
    - scripts/classify-changes.sh
    - scripts/classify-changes-fixtures/**
    - config/workflow/scope.json
    - scripts/main-ui-run.sh
    - scripts/ui-flake.sh
  design: no design
  ui_risk: none
  acceptance:
    - "classify-changes.sh names no module, platform or file of this app; the rules and their reasons are in scope.json."
    - "Every existing fixture passes unchanged. Parity over all commits and all tracked files: 0 differences."
    - "New fixtures: a missing, empty and malformed rule file; a project with one platform; a project with none."
    - "O7: in scripts/main-ui-run.sh and scripts/ui-flake.sh only the self-test setup changes."
  tier2: none - no user-visible behavior

- id: S4
  title: Split the gate into an engine and the project's steps
  branch: chore/neutral-workflow-gate
  skills: [tm-pr-workflow, tm-testing]
  depends_on: [S3]
  gate_with: []
  duties:
    - "Room's stale schema output is cleared before the first Gradle step"
    - "the iOS secrets file and the stray emulator are checked before the long steps"
    - "the test-only framework is built last, so the next normal build makes the production one"
    - "the simulator and device logs of a failed UI step are kept"
  allowed_paths:
    - scripts/pre-push-check.sh
    - config/workflow/gate-steps.sh
    - scripts/check-heavy-scripts.sh
    - scripts/check-heavy-scripts.py
    - scripts/check-ios-scope.sh
    - scripts/check-ios-scope.py
    - scripts/check-ios-scope-fixtures/**
    - scripts/check-room-schema.sh
    - scripts/check-room-schema.py
    - scripts/check-room-schema-fixtures/**
  design: no design
  ui_risk: none
  acceptance:
    - "The engine keeps the group order, the stop at the first failure, the static pass, the review precondition, the running note, the narrowed passes and the records. It names no Gradle, Xcode or app path."
    - "A missing step function, an empty group that the settings do not declare empty, or a step file that cannot be read stops the gate before any step."
    - "Parity: the same steps, commands and order in every case. gate-wiring.sh passes."
    - "V6: each of the three readers fails on a gate with no steps (one fixture each)."
  tier2: none - no user-visible behavior

- id: S5
  title: Take names and paths out of the hooks, the review scripts and the worker tools
  branch: chore/neutral-workflow-hooks
  skills: [tm-pr-workflow]
  depends_on: [S2]
  gate_with: []
  duties: []
  allowed_paths:
    - scripts/claude-hooks/**
    - scripts/subagent/**
    - scripts/local-review-gate.sh
    - scripts/local-review-gate-fixtures/**
    - scripts/local-review-prepare.sh
    - scripts/local-review-record-verdict.sh
    - scripts/review-task.sh
    - scripts/review-input-check.sh
  design: no design
  ui_risk: none
  acceptance:
    - "Reviewer and worker names, workspace, secrets files and shared daemons come from the settings. An unreadable setting blocks the push and the worker's call."
    - "The reviewer's name is matched exactly, also in the form <plugin>:<name>; any other agent is never recorded as a reviewer."
    - "guard.sh can also run as a session-wide hook that acts on the worker only (a plugin ignores hooks in an agent's own file). This repository keeps today's wiring."
    - "The review input gets a config-changes file, made with the base's copy of the check; without it the answer is NO_VERDICT."
    - "Parity over the recorded commands: 0 differences."
  tier2: none - no user-visible behavior

- id: S6
  title: Take names and paths out of the queue, the CI readers and the epic tools
  branch: chore/neutral-workflow-queue
  skills: [tm-pr-workflow]
  depends_on: [S2]
  gate_with: []
  duties: []
  allowed_paths:
    - scripts/queue/**
    - scripts/epic/**
    - scripts/dev/clean-agent-workspace.sh
    - scripts/heavy-run.sh
    - scripts/wait-for-checks.sh
    - scripts/wait-for-checks-fixtures/**
    - scripts/main-ci-status.sh
    - scripts/main-ci-status-fixtures/**
    - scripts/main-ui-run.sh
    - scripts/ui-flake.sh
    - scripts/check-board.py
    - scripts/check-protected-paths.py
    - scripts/check-skill-rule-changes.py
  design: no design
  ui_risk: none
  acceptance:
    - "Bot, owner, required checks, build jobs, platforms, UI suites and open skill folders come from the settings; an unreadable setting never reads as green, merged or allowed."
    - "Two projects on one machine do not share a queue, a review record or an acknowledged CI run, and do share the heavy-run lock (a self-test with two projects)."
    - "This repository's state files keep their paths: the queue, the acknowledged run and the last UI run read the same before and after."
    - "Existing fixtures pass unchanged; parity: 0 differences."
  tier2: none - no user-visible behavior

- id: S7
  title: Separate the app's review items from the review method
  branch: chore/neutral-workflow-review-skill
  skills: [tm-pr-review]
  depends_on: [S5]
  gate_with: []
  duties:
    - "every one of the nineteen items is still asked, under the same number"
  allowed_paths:
    - .claude/skills/tm-pr-review/**
    - .claude/skills/project-review/**
    - .claude/agents/**
  design: no design
  ui_risk: none
  acceptance:
    - "The app's items (Room, SKIE and @Throws, Swift main actor, Kotlin and Swift comments, the area skills) are in project-review; the method keeps their numbers and points to them. The reviewer preloads both."
    - "A new item: each line of config-changes is an escalation."
    - "The seeded diffs are reviewed twice before and twice after, with the new files started headless from a scratch tree. Every seeded defect found before is found after. These runs are evidence only and are never recorded as a verdict."
    - "Rule ledger: 0 lost sentences. The three agents' texts name no app; the models and tools do not change."
  tier2: none - no user-visible behavior

- id: S8
  title: Separate the project's facts from the workflow skills
  branch: chore/neutral-workflow-method-skills
  skills: [tm-pr-workflow, tm-agent-loop, tm-design]
  depends_on: [S4, S5, S6]
  gate_with: []
  duties: []
  allowed_paths:
    - .claude/skills/tm-pr-workflow/**
    - .claude/skills/tm-agent-loop/**
    - .claude/skills/epic-orchestration/**
    - .claude/skills/tm-design/**
    - .claude/skills/project-profile/**
    - CLAUDE.md
  design: no design
  ui_risk: none
  acceptance:
    - "project-profile holds the module map, the seams and hotspots, the gate's steps, the coverage ratchets, the reasons for a human check, the required checks and the owner's settings as read from GitHub. The method skills point to it and give neutral examples."
    - "Rule ledger: 0 lost sentences; every changed one is listed with old and new text in the PR."
    - "epic-orchestration no longer says that the pattern has never been run. tm-design describes the folder format; this app's tokens and features are in project-profile."
    - "Each method skill states its requirements: macOS, GitHub with gh, jq, python3, a main branch."
  tier2: none - no user-visible behavior

- id: S9a
  title: Let the gate take the project from git (D12)
  branch: chore/neutral-workflow-project-from-git
  skills: [tm-pr-workflow, tm-testing]
  depends_on: [S4, S5, S6, S7, S8]
  gate_with: []
  duties:
    - "the gate's record binds to the exact repository and HEAD; a record from another checkout is refused"
  allowed_paths:
    - scripts/pre-push-check.sh
    - scripts/check-full-clone.sh
    - scripts/checks/self-tests.sh
    - scripts/checks/scripts-index.sh
    - scripts/review-input-check.sh
    - scripts/rerun-failed-once.sh
    - scripts/cancel-head-ci.sh
  design: no design
  ui_risk: none
  acceptance:
    - "D12: each script takes the project from the current directory's git tree and its sibling scripts from its own folder; outside a git tree it fails closed."
    - "D12: the gate record binds to the exact repository and HEAD; a record from another checkout is refused (a self-test case)."
    - "D12: in this repository old and new decisions have 0 differences (parity); gate-wiring.sh passes without any change (O7)."
    - "D12: the second-project cases of S9's scripts/checks/second-project.sh pass 30 of 30 on this subtask's tree."
  tier2: none - no user-visible behavior

- id: S9b
  title: Take this app's terms out of the method files, or excuse them with a reason (D13)
  branch: chore/neutral-workflow-app-terms
  skills: [tm-pr-workflow, tm-testing]
  depends_on: [S9a]
  gate_with: []
  duties: []
  allowed_paths:
    - .claude/skills/epic-orchestration/decisions-history.md
    - .claude/skills/epic-orchestration/running-an-epic.md
    - .claude/skills/tm-pr-workflow/gate-steps.md
    - .claude/skills/tm-pr-workflow/SKILL.md
    - .claude/skills/project-profile/**
    - config/workflow/**
    - scripts/check-board.py
    - scripts/check-full-clone.sh
    - scripts/check-ci-triggers.py
    - scripts/check-protected-paths.py
    - scripts/check-skill-rule-changes.py
    - scripts/checks/gate-wiring.sh
    - scripts/checks/self-tests.sh
    - scripts/ci/pr-base.sh
    - scripts/classify-changes.sh
    - scripts/epic/keep-device-log.sh
    - scripts/heavy-run.sh
    - scripts/main-ci-status.sh
    - scripts/main-ui-run.sh
    - scripts/pre-push-check.sh
    - scripts/queue/watch-prs.sh
    - scripts/run-limited.sh
    - scripts/scrub-env.sh
    - scripts/skill-changes-digest.sh
    - scripts/subagent/guard.sh
    - scripts/subagent/worktree.sh
    - scripts/ui-flake.sh
    - scripts/wait-for-checks.sh
    - scripts/check-workflow-config.py
    - scripts/lib/project-config.sh
    - scripts/local-review-prepare.sh
    - scripts/check-workflow-config-fixtures/cases.txt
    - scripts/check-workflow-config-fixtures/project/project.json
    - scripts/check-workflow-config-fixtures/reader-cases.tsv
    - scripts/classify-changes-fixtures/rules/no-platform/project.json
    - scripts/classify-changes-fixtures/rules/one-platform/project.json
    - scripts/classify-changes-fixtures/rules/three-platforms/project.json
    - scripts/main-ci-status-fixtures/project.json
    - scripts/main-ci-status-fixtures/head-green-one-platform-project/project.json
    - scripts/main-ci-status-fixtures/head-green-other-job-name-is-unknown/project.json
    - scripts/main-ci-status-fixtures/recent-no-platforms/project.json
    - scripts/main-ci-status-fixtures/recent-three-platforms/project.json
    - scripts/wait-for-checks-fixtures/project.json
    - scripts/wait-for-checks-fixtures/two-required-checks-green/project.json
    - scripts/wait-for-checks-fixtures/two-required-checks-second-missing/project.json
    - scripts/wait-for-checks-fixtures/two-required-checks-second-red/project.json
  design: no design
  ui_risk: none
  acceptance:
    - "D13: a list of the 26 files, each with its terms and class (a) or (b). Every (a) is fixed: the term moves to config/workflow/ or project-profile."
    - "D13: every remaining (b) term is one excuse with a written reason; the excuses are one explicit list."
    - "D13: S9's check-neutral.sh, run on this subtask's tree with that list, passes, and fails on a planted term outside the list."
    - "O7: scripts/checks/gate-wiring.sh only gets new table lines; an (a) term there that needs an existing line changed stops the run for the owner."
    - "D16: the five keys in config/workflow, required in the schema (empty list allowed) and read by the reader; this project's values give parity 0 differences; removing a key turns the gate red (a planted case); check-board.py without .gradle changes nothing inside a git tree (a test); the platform list stays at scripts/checks/self-tests.list (D19); the 15 fixtures get the five keys and nothing else (D18)."
  tier2: none - no user-visible behavior

- id: S9
  title: Prove it with a second project and keep it neutral
  branch: chore/neutral-workflow-proof
  skills: [tm-pr-workflow, tm-testing]
  depends_on: [S4, S5, S6, S7, S8, S9a, S9b]
  gate_with: []
  duties: []
  allowed_paths:
    - scripts/check-neutral.sh
    - scripts/checks/second-project.sh
    - scripts/checks/second-project-fixtures/**
    - config/workflow/neutral-files.txt
    - config/workflow/gate-steps.sh
    - scripts/pre-push-check.sh
    - scripts/checks/gate-wiring.sh
    - scripts/checks/self-tests-tooling.list
    - scripts/README.md
    - .github/CODEOWNERS
  design: no design
  ui_risk: none
  acceptance:
    - "second-project.sh builds a small project in a temporary folder on this machine, with a local bare repository as its remote (other name, other accounts, one platform called web, no Gradle, no Xcode), points it at the method files from a folder outside it, with a fake gh, and runs: a green and a red gate, a review record, a blocked and an allowed push, two queue entries, a worker stopped outside its paths, and one epic subtask merged locally."
    - "neutral-files.txt lists every method file. check-neutral.sh fails on a term of this app in one of them, and on a method script that the list lacks. One planted term per kind is found."
    - "check-neutral.sh runs in every gate. second-project.sh runs with the trigger of 'What the new permanent steps cost', with the same self-test cases as S2's. The measured time of each is in the hand-back."
    - "second-project.sh is a step of the local gate and not of CI. It makes no network call: the run passes with the network tools replaced by ones that fail."
    - "The design folder format is checked on the second project's own folder."
    - "O7: scripts/checks/gate-wiring.sh only gets new table lines; no existing line is removed or changed."
  tier2: none - no user-visible behavior

- id: S10
  title: Give the method its neutral names
  branch: chore/neutral-workflow-names
  skills: [tm-pr-workflow]
  depends_on: [S9]
  gate_with: []
  duties: []
  allowed_paths:
    - .claude/skills/tm-agent-loop/**
    - .claude/skills/tm-pr-workflow/**
    - .claude/skills/tm-pr-review/**
    - .claude/skills/tm-design/**
    - .claude/skills/agent-loop/**
    - .claude/skills/pr-workflow/**
    - .claude/skills/pr-review/**
    - .claude/skills/design-folder/**
    - .claude/skills/epic-orchestration/**
    - .claude/skills/project-profile/**
    - .claude/skills/project-review/**
    - .claude/agents/explorer.md
    - .claude/agents/implementer.md
    - .claude/agents/pr-reviewer.md
    - .claude/skills/tm-android/SKILL.md
    - .claude/skills/tm-android/kotlin-conventions.md
    - .claude/skills/tm-ios/SKILL.md
    - .claude/skills/tm-ios/strings-and-accessibility.md
    - .claude/skills/tm-kmp-shared/SKILL.md
    - .claude/skills/tm-kmp-shared/room-schema.md
    - .claude/skills/tm-robustness/SKILL.md
    - .claude/skills/tm-testing/SKILL.md
    - .claude/skills/tm-testing/android-instrumented-rules.md
    - .claude/skills/tm-testing/xcuitest-rules.md
    - .github/CODEOWNERS
    - .github/workflows/ci.yml
    - CI_FLAKES.md
    - CLAUDE.md
    - LEARNINGS.md
    - config/ios-package-coverage-floors.properties
    - config/workflow/gate-steps.sh
    - config/workflow/neutral-files.txt
    - config/workflow/project.json
    - config/workflow/scope.json
    - docs/architecture/OVERVIEW.md
    - docs/performance/ios-ci-job-duration.md
    - docs/performance/ios-cold-start.md
    - docs/performance/ios-first-map-frame.md
    - docs/performance/ios-tracking-2h.md
    - docs/quality/comment-style-survey.md
    - docs/quality/ios-coverage.md
    - docs/release/android-play-console.md
    - scripts/README.md
    - scripts/android-ui-tests.sh
    - scripts/cancel-head-ci.sh
    - scripts/check-board.py
    - scripts/check-design-tokens.py
    - scripts/check-neutral.sh
    - scripts/check-pr-description.sh
    - scripts/check-protected-paths.py
    - scripts/check-room-schema.py
    - scripts/check-skill-rule-changes-fixtures/front-matter-added-in-new-file/stdout
    - scripts/check-skill-rule-changes-fixtures/front-matter-edited/stdout
    - scripts/check-skill-rule-changes-fixtures/front-matter-removed-with-deleted-file/stdout
    - scripts/check-skill-rule-changes-fixtures/front-matter-renamed-out-of-folder/stdout
    - scripts/check-skill-rule-changes-fixtures/front-matter-unclosed-counts-whole-rest/stdout
    - scripts/check-skill-rule-changes.py
    - scripts/check-skill-rule-changes.sh
    - scripts/check-workflow-config-fixtures/**
    - scripts/check-workflow-config.py
    - scripts/check-workflow-config.sh
    - scripts/check-workflow-guard.sh
    - scripts/checks/gate-wiring.sh
    - scripts/checks/parity/**
    - scripts/checks/second-project-fixtures/**
    - scripts/checks/second-project.sh
    - scripts/checks/self-tests-tooling.list
    - scripts/classify-changes-fixtures/light-scripts-and-skills/changes
    - scripts/claude-hooks/block-branch-create-while-merged-branches.sh
    - scripts/claude-hooks/block-git-push.sh
    - scripts/claude-hooks/require-local-review.sh
    - scripts/dev/clean-agent-workspace.sh
    - scripts/epic/check-report.sh
    - scripts/epic/keep-device-log.sh
    - scripts/epic/merge-subtask.sh
    - scripts/filter-xcode-log.sh
    - scripts/heavy-run.sh
    - scripts/ios-ui-tests.sh
    - scripts/lib/project-config.sh
    - scripts/local-review-gate.sh
    - scripts/local-review-prepare.sh
    - scripts/local-review-record-verdict.sh
    - scripts/main-ci-status.sh
    - scripts/main-ui-run.sh
    - scripts/perf/cold-start-compare.sh
    - scripts/perf/ios-tracking-2h.sh
    - scripts/post-pr-comment.sh
    - scripts/pre-push-check.sh
    - scripts/prune-merged-branches.sh
    - scripts/queue/gate-evidence.sh
    - scripts/queue/local-verdict-for-head.sh
    - scripts/queue/merge-only-check.sh
    - scripts/queue/queue.sh
    - scripts/rerun-failed-once.sh
    - scripts/review-input-check.sh
    - scripts/review-task.sh
    - scripts/scrub-env.sh
    - scripts/subagent/guard.sh
    - scripts/subagent/worktree.sh
    - scripts/ui-flake.sh
    - scripts/wait-for-checks.sh
  design: no design
  ui_risk: none
  acceptance:
    - "tm-agent-loop, tm-pr-workflow, tm-pr-review and tm-design become agent-loop, pr-workflow, pr-review and design-folder; the TM_ variables of the method scripts become WF_ (those the app's own tests read stay). Nothing else changes."
    - "The parity tools of this subtask and of the whole branch are taken from S9's merge commit, outside the repository. Proof: replacing the names back gives the parent commit's files byte for byte, apart from the removal of scripts/checks/parity/."
    - "ci.yml changes in comments only. Plans under docs/epics/ keep the old names; project-profile has the table of old and new names. BOARD.md gets the new names in the orchestrator's board commit, since a subtask never edits it."
    - "The last parity run, before the harness is removed: 0 differences apart from the names and the added checks."
    - "D21: the review skill says how the reviewer handles each `key added` line of config-changes: it names the key and its value, compares it with the behavior it replaced, and says whether it loosens anything; in a commit of its own, set aside by the rename proof. Then the queue entry pr-review-names-key-added-lines is dropped."
    - "D23: .claude/skills/tm-pr-workflow/gate-steps.md and .claude/skills/project-profile/gate.md list the gate's steps `neutral check` (repo checks) and `second project` (group w); every skill page that lists or describes the gate's steps agrees with the real gate (config/workflow/gate-steps.sh, scripts/pre-push-check.sh); in a commit of its own, set aside by the rename proof. Then the queue entry gate-steps-pages-list-new-steps is dropped."
  tier2: none - no user-visible behavior
```

## Waves

- Wave 1: S1
- Wave 2: S2
- Wave 3: S3 ∥ S5   (the classifier vs the hooks, review and worker scripts)
- Wave 4: S4 ∥ S6   (the gate and its readers vs the queue, CI and epic scripts)
- Wave 5: S7 ∥ S8   (the review skill and the agents vs the other method skills)
- Wave 6: S9 (stopped 2026-12-15, NEEDS_CONTRACT_CHANGE; D12 to D14)
- Wave 6a: S9a
- Wave 6b: S9b (shares files with S9a)
- Wave 6c: S9 again (its commits brought up to the tip; its excuse list as S9b leaves it, D13 and D14)
- Wave 7: S10

## Responsibilities moved

- **Responsibility:** which checks run for a diff (old owner the classifier's and the gate's code, new owner `config/workflow/` read by them; S3, S4)
- **1. Lifetime.** none: both are read from the checked-out commit at each start -> the reader -> the parity run
- **2. Ordering and timing.** the order of the steps and the two clean-up duties of S4 -> the engine's group order and `gate-steps.sh` -> the gate self-test's expected list, `check-room-schema` self-test
- **3. External resources.** the lock, the emulator, the simulator, the running note -> unchanged owner, the engine -> the gate and heavy-run self-tests
- **4. Threads and contexts.** the self-tests run in parallel workers that now read the settings -> read once before they start -> 10 parallel runs, failures counted
- **5. Exit paths.** an unreadable setting -> stop before any step, no marker, no record -> the fixtures of S2 and S4
- **Responsibility:** who counts as reviewer and worker (old owner the hooks' code, new owner the settings; S5)
- **1. to 5.** the same commit's settings; no order, resource or thread; an unreadable name blocks -> the hook self-tests

## Existing tests that pin behavior the epic removes

Searched: every script that reads the gate, the classifier, `ci.yml` or the self-test lists as text.

- `check-ios-scope.sh --self-test` reads the iOS path block from the gate: changed in S4 to read it where it moves, same cases.
- `check-room-schema.sh --self-test` checks the clean-up line's place in the gate: changed in S4, same order asserted.
- `check-heavy-scripts.sh --self-test` writes gates with DECISION and RUN_IOS_STEPS blocks: changed in S4 to the new form, every case kept.
- `pre-push-check.sh --self-test`, the expected step order: kept; two steps added in S2 and two in S9.
- `check-protected-paths`, `check-skill-rule-changes` and `classify-changes` fixtures name method skills: names only, S10.

## Acceptance coverage

| Goal criterion | Subtask | Check that proves it |
|---|---|---|
| No app name, path or assumption in the method | S3 to S8, S10 | `check-neutral.sh` |
| The app's part is in one place | S2, S7, S8 | `neutral-files.txt` and the settings check |
| It runs in another project | S9 | `second-project.sh` |
| This repository's checks decide the same | all | the parity run, `gate-wiring.sh`, the rule ledger, the seeded reviews, CI with unchanged steps |

## Re-plan trigger

- A parity difference that cannot be removed, or any check that has to become weaker.
- A rule sentence that cannot be kept in meaning when its project part moves out.
- A subtask that needs `.claude/settings.json`, a step of `ci.yml` or product code.
- The start gate and a subtask's own gate disagree.
- A key of the settings contract that has to change after S3 or S5 has started.

## The saved time, as the report measures it

Fixed before the run, so the number is not chosen afterwards.

- **W1 and W2 (no UI suites in a subtask's gate):** for each subtask gate, the start commit's `classify-changes.sh --ui-scope` against the
  merge-base with `main` says whether the old rules would have run a suite. Saved = those suites x the suite's time in this epic's own final gate. Derived.
- **W3 (static pass not repeated):** the time of each static run that a gate relied on. Measured.
- **W4 (final gate and CI together):** the minutes in which both ran. Measured.
- **Minus the cost:** rework for a break that only the final gate's UI suites found, and CI runs spent on a red gate. Measured.
- **Minus the new steps:** the time of `check-neutral.sh`, `gate-wiring.sh` and `second-project.sh` in every gate of the epic, read from the gate's own step lines. Measured.
- The gates of `theme-tokens` (138 min for six subtasks, UI suites about 18 min each) are named as context, not as the baseline.
- **Forecast:** S2, S3, S4, S6, S9 and S10 are full gates under the old rules, so about 110 min from W1, about 10 to 15 min from W3 and up to 23 min from W4.

## The added gate time, as the report measures it

- For each of the three steps: the number of runs, the median and the longest time, and the total over the epic, from the gate's step lines, next to the forecast.
- The added time of one full gate, measured for both cases: the final gate, where all three run, and one gate of a commit that changes app code only, made in a
  scratch clone after the last subtask with `gate-wiring.sh` and `second-project.sh` skipped.
- When the median of the two long steps together is over 4 min, or an app-only gate gets more than 5 s slower, the report says why and proposes what to do. Nothing
  is cut to meet the forecast: a check that gets shorter is the owner's decision (O5).

## Epic-level Tier 2

- Nothing user-visible changes. The final gate and CI run everything on the epic's head, both UI suites included.
- A check that no test before the merge can make, because Claude Code loads agents and skills at the start of a session and the reviewer reads the
  base branch's rules: in the first new session after the merge the agent starts a worker that tries a path outside its own, tries a
  push without a review, and runs one review. Each has to be stopped or recorded as today. A failure is the first queue entry.
