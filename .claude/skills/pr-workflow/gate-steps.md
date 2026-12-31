# Tier 1: what the gate does, bullet by bullet

Moved from `SKILL.md`, "Tier 1: the local gate" (the bullets from "`light` or full" to "Reviewer verdict"). The rules are unchanged; `SKILL.md` keeps their headline.
The gate is two files: the engine, `scripts/pre-push-check.sh` (the arguments, the review precondition, the lock, the decision, the order of
the groups, the stop at the first failure, the static pass, the notes and the records; its header is the description), and the project's
steps, `config/workflow/gate-steps.sh` (one function per group). The classifier's rules are `config/workflow/scope.json`. What this
project's steps are, with the tools they name, is in `project-profile`, `gate.md`, "The steps, bullet by bullet".

- **`light`, `test-only` or full.** `scripts/classify-changes.sh` decides, from the rules of `config/workflow/scope.json`. `light` means
  no changed file can affect a platform's build or its tests: the files of its `allowlist` (docs, skills and agent files, CODEOWNERS,
  the tooling scripts under `scripts/`), except the scripts on its `heavy_scripts` list (the ones a CI build or test step starts, the
  classifier, CI's helpers) and, for the gate only, its `gate_only_heavy_scripts` list (the gate and the scripts only it runs, so CI
  calls them light and the gate calls them full), and except the files of `heavy_files`; each entry's reason is its `reason`.
  The project's heavy-scripts check (a gate step, and run first by the CI classification; its name is in `project-profile`, `gate.md`) fails when a script that a build or test step
  runs is not on the list (and when a CI step runs a gate-only one): add it to `heavy_scripts`. On `light` the gate skips the build and
  test steps of every platform; the checks that need no build, among them the coverage floor checks, still run. A full run adds a
  platform's own steps when the committed diff touches that platform's or the shared code, or when the gate cannot read the diff.
  A skipped step is not a pass: the PR's Tier 1 says which steps ran and why the rest did not.
  `test-only` (`scripts/classify-changes.sh --test-scope`: every changed file is a test source) runs the tests of that package or
  module, with the static checks the step file keeps on for them and the coverage verification, and skips the builds and the UI
  suites. Its exceptions and the full gate for any other path or a mixed diff are in `test_scope` of `config/workflow/scope.json`. An
  epic subtask is classified for `test-only`, for the UI scope and for the project's own scope from the integration tip it was brought
  up to (`subtask-merge.md`, step 6), and its narrowed pass writes no push marker.
- **Self-test of a new script.** Its `--self-test` goes on one of the two lists the gate and CI read
  (`scripts/checks/self-tests.sh` reads both): group `tooling` (CI's tooling job) on
  `scripts/checks/self-tests-tooling.list`, which `scripts/classify-changes.sh` treats as light, so
  a PR of tooling scripts and their registration stays light; a platform's group on
  the other list, the platform list (a heavy file; its path is in `project-profile`, `gate.md`), when the script tests things of that platform only. Never into a
  build job that does not run what the script tests; a job's name states what the job runs. `scripts/checks/self-tests.sh --check` fails
  on a script that has a self-test and is on neither list, and on another group in the tooling list.
- **A new self-test case that can flake runs 5 times before the push that carries it** (owner decision of 2026-12-21). When a new or changed
  case of a script's `--self-test` compares two runs with each other, or depends on time, order, random values or ids (a commit's
  SHA is one), run the self-test of that file 5 times, one run after another, before every push whose commits add or
  change such a case: the branch's first push and any later one (a fix after a review or a red CI run). All 5 must be green.
  Only the self-tests of the files with such a case are repeated, not the group's. A red run is a defect of the case: fix it and
  run the 5 again, never push on "it passed the next time". The PR's Tier 1 names the file and the 5 results. These runs come on
  top of the gate, which still runs every self-test. Why: a case that compared two workspaces named by commit SHA failed about half
  the time, one green gate run did not show it, and only CI did.
- **A new permanent gate step.** A task or epic that adds one states, in its plan and before any edit, when the step runs
  (every gate, `--static`, or only for which diffs), its forecast time for one run, and what the forecast rests on (a
  measurement with its date, or "forecast" when the step does not exist yet); the owner approves the plan with them
  (owner decision of 2026-12-16). An epic plan has its section for it (`epic-orchestration`, `plan-format.md`, "New
  permanent gate steps"); a single task's plan, the file the owner approves, carries the same table. The PR that adds
  the step reports the measured time next to the forecast.
- **The self-tests run in parallel.** The gate runs a group's script self-tests up to 8 at once
  (`WF_GATE_SELF_TEST_JOBS`, 1 for one after another), each with its own log, and prints one summary line per
  group. After a failure it starts no further self-test, waits for the running ones, prints the failure block
  of each one that failed and stops on the first failed in list order. A self-test that runs in parallel checks its output with
  `grep -Fq <text> <files>`, never with `cat <files> | grep -q` under `pipefail` (grep exits at its match, cat gets SIGPIPE under
  load, and the check turns false: `project-profile`, `gate.md`).
- **A shallow clone.** The gate's first check, `scripts/check-full-clone.sh`, stops the gate before any
  step when the clone is shallow (CI's checkout is exempt); the fix is `git fetch --unshallow`. No
  script fetches at depth in a full clone: `scripts/check-board.py` and `scripts/ci/pr-base.sh` do it
  only when the checkout is already shallow, so setting CI's variables by hand is safe.
- **A failing step** (a timeout of a UI-test step counts) fails the gate and stops it: no later step
  runs, a failing script self-test included. The gate prints the step's failure block and `Gate stopped
  after "<step>". Fix it and run the gate again. Do not push.` Fix it within the "Retry budget"
  (`retry-budget.md`): a stop in the repo checks, self-tests or static checks is not a counted attempt, a
  stop in a test, build or later step is. A step after it did not run, so it is neither passed nor failed.
- **Order: cheapest first, across every platform** (the header of `scripts/pre-push-check.sh` has the groups,
  `config/workflow/gate-steps.sh` the steps of each, and its `gate_expected_steps` the exact list the gate's self-test pins):
  (a) the repo checks and script self-tests, (b) the static checks of every platform, then the checks before the long steps, (w) the
  diff checks, (c) the unit tests of every platform, (d) coverage verify and the builds, (e) the UI suites. A step never runs before
  one it depends on. Before the long steps the gate stops on problems of the machine (a missing git-ignored file a build needs, a
  dedicated device already in use: this project's two are in `project-profile`, `gate.md`); such a check never ends a device.
- **The settings check and the diff checks.** A step of (a) checks the project's settings in `config/workflow/`
  (`scripts/check-workflow-config.sh --validate`, then `--base <merge-base>`, in every gate and every `--static`; in this project the
  step `workflow config`): invalid settings or no merge-base fail it, and a setting that became weaker prints a `WEAKER ...` line, which
  does not fail the step and is for the reviewer (`config-changes` in the review input). That input runs the BASE commit's copy of
  the check, which refuses a settings file it does not know, so a task that adds a new kind of file to `config/workflow/` is two PRs:
  first the one that teaches the check the file, then the one that adds it (`epic-orchestration`, `plan-format.md`, "checker first").
  Another step of (a), in every gate and every `--static` too, keeps the method neutral (`scripts/check-neutral.sh`; in this project
  the step `neutral check`): it fails on a term of this project in a method file, and on a method script that the list of method files
  (`config/workflow/neutral-files.txt`) lacks. The agent may add a line to that list without asking, only for a new script that it
  creates itself, and the PR description names every line added (`pr-description-extras.md`; owner decision of 2026-12-30). A line
  for an existing script, a changed or removed line and a `term` or `excuse` line still need the owner's word.
  Group (w) holds the checks that only a change of certain files calls for (`gate_diff_has` in the engine): `gate wiring`
  (`scripts/checks/gate-wiring.sh`, which plants one violation per repo check and static check in a scratch copy and fails when the gate
  does not stop on it) runs when the branch's own diff has a file that can disconnect a check (`GATE_WIRING_PATHS` in
  `config/workflow/gate-steps.sh`), and then `second project` (`scripts/checks/second-project.sh`, which runs the method's files in a
  small project of another kind in a temporary folder) runs when that diff has a file of the method (`SECOND_PROJECT_PATHS`, read from
  the list of method files without the skills' text), each whatever the decision is, a light gate included; otherwise a `skip` line
  says why. A diff that cannot be read runs them, and a list of method files that cannot be read runs both; an epic subtask is judged
  by its own diff since its integration tip, and they never run in `--static` (nor in CI).
- **No UI suite on an epic subtask.** An epic subtask's gate (found as for `test-only`) runs no UI suite when its plan says
  `ui_risk: none` (`epic-orchestration`, `plan-format.md`, "UI-risky subtasks"). A marked subtask, a missing line or an unreadable plan
  runs the suites the UI scope names. It is a narrowed pass: no push marker. The integration branch and every ordinary branch are not affected.
- **UI selection.** When the UI suite of the platform the step file names (`GATE_UI_SELECT_PLATFORM`) runs on the gate of an epic subtask or of
  an ordinary branch, `scripts/classify-changes.sh --ui-select` maps the changed paths to that suite's classes (`ui_selection` of
  `config/workflow/scope.json`, with the classes that are in every selection). A changed UI-test class runs, and a file that cannot affect that
  platform's UI tests does not count. Any other path, and a diff that mixes a mapped and an unmapped path, runs the full suite; no other platform's
  suite is narrowed. The UI step fails when a selected class did not run. An epic's integration branch runs the full suite. A subtask's pass is
  narrowed and writes no push marker; an ordinary branch's pass allows a push, and Tier 1 names the classes the gate left out (its `left-out:` lines).
  Every UI-test class has to be in a list, or the gate fails. A class that the selection missed is reported by the full UI run on `main`; two misses in
  30 days switch the selection off until the owner decides (`scripts/ui-selection-misses.sh`). This is a rule, not a lock: never run `--on`, or change its state in another way, without the owner's word.
- **Basic UI tests for a diff of only the gate's own files.** On an ordinary branch whose every changed file is a gate script, tooling or a
  setting that `ui_basic` of `config/workflow/scope.json` lists (or has the UI scope `none`), `scripts/classify-changes.sh --ui-basic` names
  a few tests for every platform. Each UI step then runs these tests only and fails when one of them did not run and pass; the pass allows a push.
  A script that runs the UI tests, any path that is not listed, an epic subtask, an epic's integration branch and an unusable answer are
  not basic. Tier 1 names the tests that ran.
- **`--static`.** `scripts/pre-push-check.sh --static` runs only the repo checks, the self-tests and the
  static checks, with the gate's commands, under the same lock, and stops at the first failure. It is
  not a gate pass: its last line is `STATIC_EXIT <n> HEAD <sha>`, and neither the
  push hook, `scripts/gate-result.sh` nor `scripts/epic/merge-subtask.sh` accepts it. A pass on a clean tree
  is noted in the git dir, and the full gate of exactly the same commit, base and scope in the same checkout then
  skips these checks and says so, with the time and the logs of that run (owner decision of 2026-12-12). It does so
  only when the log folder the note names ends that run with `STATIC_EXIT 0 HEAD <sha>` for the same commit (the last
  line of its `static-exit.log`, owner decision of 2026-12-13). Run
  `--static` right before the review and change nothing in between, or the full gate runs them again. Tier 1 says
  that they ran in `--static`. The worker may run it, through `scripts/heavy-run.sh`, and nothing else of the gate.
- **Secrets.** Never pass a secret on a build tool's command line when the tool echoes its arguments: the gate's log filter hides only
  the lines it knows. The project's secrets files (`secret_files` in `config/workflow/project.json`) are git-ignored; when the gate
  stops because one is missing, never read, print, create or commit it: stop and report.
- **One heavy run at a time.** The gate starts itself under `scripts/heavy-run.sh`, the machine-wide lock for the build tools' runs:
  when another heavy run is going, the gate prints who it waits for and starts when that run ends. Any other build or test command the
  agent starts goes through `scripts/heavy-run.sh <command>` too (two at once took twice as long each: `project-profile`, `gate.md`). A
  wait is not a failure and not an attempt.
- **Coverage.** The coverage verification fails the gate when a module or package is below its floor; see "Coverage ratchet"
  (`SKILL.md`). A floor check against the base runs in every classification.
- **Reviewer verdict.** Every push needs the local reviewer's verdict for HEAD recorded first, `light` or full, docs-only or not. The
  full gate refuses to start without it and prints it again at its end, and the push hook refuses a push (exit 2) unless the record is
  `APPROVE` or `ESCALATE_TO_HUMAN` for HEAD; "no review verdict recorded" means you have not run it: go back. A second hook,
  `scripts/claude-hooks/require-local-review.sh`, also blocks `git push` and `gh pr create` unless the reviewer's own report for the
  commit that would be pushed (the pushed ref resolved to a SHA: `git push origin other:branch` needs the review of `other`) allows it;
  "Push and PR" (`commits-push-pr.md`) says how to satisfy it. The same hook blocks a push or PR of a queue entry's branch that
  `scripts/queue/queue.sh may-push` refuses (`agent-loop`, `queue.md`, "The push hook"). A terminal push by the human is not seen by
  the hook, unchanged. When to run it and record it (after the last commit and `--static`, before the full gate, again after every new
  commit) is in `pr-review`, "Orchestrator's part". The full gate itself refuses to start without an `APPROVE` or `ESCALATE_TO_HUMAN`
  verdict for HEAD; the order and its reason are in `agent-loop`, section 5.
