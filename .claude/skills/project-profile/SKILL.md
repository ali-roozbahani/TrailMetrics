---
name: project-profile
description: Use with pr-workflow, agent-loop, epic-orchestration and design-folder whenever one of them points here for a fact of this project (TrailMetrics) — its accounts and repository, its modules and their boundaries, the natural seams and hotspots of its epics, its gate's steps in words, its coverage ratchets and test counts, the reasons for a human check that name a tool or a device, its required checks, CI jobs and GitHub settings as the owner read them, its dependency bump, its design tokens and features, its git-ignored files. Holds no workflow rule of its own; the rules are in the method skills.
---

# This project's profile (TrailMetrics)

The method skills (`pr-workflow`, `agent-loop`, `epic-orchestration`, `design-folder`) hold the rules in words that fit any project.
This skill holds what is true for this project only, and the sentences of those skills that named it, word for word as they were
before the method was made neutral (epic `docs/epics/neutral-workflow.md`, S8), so that no rule was lost. Where a sentence here and a
sentence of a method skill say the same rule, they say it with the same force: this one names this project's tool or path.

What is data is in `config/workflow/` and is not repeated here as a list: `project.json` (`name`, `owner_login`, `bot_login`,
`workspace`, `state_dir`, `reviewer_agent`, `worker_agent`, `required_checks`, `platforms` with each one's `ci_build_job` and
`ui_suites`, `secret_files` with each one's `worktree_flag`, `shared_daemons`, `open_skill_folders`, `not_yet_tracked_patterns`, `classifier_checks`,
`worktree_leftover_dirs`, `kept_processes`, `self_test_groups`), `scope.json` (the classifier's
`allowlist`, `heavy_scripts`, `gate_only_heavy_scripts`, `heavy_files`, `ui_scope`, `ci_platform`, `test_scope`, `ui_selection`, `ui_basic`, each
entry with its `reason`) and `gate-steps.sh` (the gate's steps, one function per group).

## Topic files

| File | Read it when |
|---|---|
| `gate.md` | a method skill points to this project's gate: its steps in words, its tools' rules, its coverage ratchets (Kover, the iOS packages), its cost |
| `test-counts.md` | the PR's Tier 1 gives test counts: this project's tasks, folders and the commands that read them |
| `tier2.md` | a PR lists a human check: what no automated test can observe in this app, and the test targets it does not have yet |
| `github.md` | the required checks, the build jobs, CI's triggers, branch protection and the repository's settings as the owner read them, this repository's history before the rules |
| `modules-and-epics.md` | a task crosses modules, or an epic is planned or run: the module map's place, the boundaries, the seams and hotspots, a worked example of a plan, a worker's tests, the epic run on this machine |
| `dependency-bump.md` | a version in `gradle/libs.versions.toml` or an SPM dependency changes |
| `design.md` | UI work: this app's tokens, its designed features and the rules of its two platforms |
| `history.md` | a method rule's example names a PR of this repository |

## Accounts and repository

- The repository is `ali-roozbahani/TrailMetrics` on GitHub; the owner is `ali-roozbahani` (`owner_login`), the agent pushes as
  `peter-christofer-bot` (`bot_login`), and the clone is `~/agent-workspace/TrailMetrics`. The workspace and the state folder are both
  `~/agent-workspace` (`workspace`, `state_dir`): the gate's logs (`gate-logs/`), the acknowledged CI run (`main-ci-ack`), the queue, the
  PR description drafts (`pr-body-<slug>.md`) and the epics' run records (`epics/<slug>/`) are there.
- The machine token has the `repo` scope; it has no `read:org` (so `gh pr edit` and `gh pr view --json reviewRequests` fail) and no
  `workflow` scope, and it cannot read the branch protection settings (`github.md`).
- The reviewer agent is `pr-reviewer`, the worker agent `implementer` (`.claude/agents/`).

The sentences of the method skills that named them, word for word:

```bash
gh api user --jq .login          # must print peter-christofer-bot
cd ~/agent-workspace/TrailMetrics
```

- `gh` must be logged in as an account with write
  access to `ali-roozbahani/TrailMetrics`; check `gh auth status` if `gh` fails.
- `--ack` stores the highest acknowledged run id in
  `~/agent-workspace/main-ci-ack` and never lowers it.
- Draft it at `~/agent-workspace/pr-body-<slug>.md` before the local review.
- When it fails, do not push and do not split the change to get around it: write the change as a patch file (`git format-patch` of the commit,
  or a `git diff` of the file) in `~/agent-workspace/`, and hand it to the owner with one line saying what it
  does and which file it touches.
- The description of an open PR (the `Reviewer findings` added after the reviews, any later change) is set from the draft with `scripts/set-pr-body.sh <PR number> <draft>`: `gh pr edit` needs the `read:org` scope, which the machine token lacks.

## The method skills as this project described them

The method's names before and after the epic neutral-workflow (its subtask S10). Plans under `docs/epics/` keep the old names.

| Old name | New name |
|---|---|
| `tm-agent-loop` | `agent-loop` |
| `tm-pr-workflow` | `pr-workflow` |
| `tm-pr-review` | `pr-review` |
| `tm-design` | `design-folder` |
| `TM_<NAME>` of a method script | `WF_<NAME>` (the `TM_` variables of the app's tests and of this project's own scripts stay) |

The front matter of `pr-workflow` as it was, word for word (the skill's description now names no app):

```yaml
name: tm-pr-workflow
description: Use for every TrailMetrics task that will end in a commit, push or PR — creating the branch, running the Tier 1 local gate (scripts/pre-push-check.sh), the 2-attempt retry budget, commit message and PR title format, what the PR description must contain, Tier 2 (the automated test for each user-visible behavior, or a human check with its reason), and the standing boundaries (files not to touch as a side effect, no new dependencies, no module-boundary crossing, stating assumptions, following the task's reference pattern). Not for how to write the code itself (see tm-android, tm-ios, tm-kmp-shared, tm-testing) or for planning multi-agent epics.
```

The epic PR's description, with this project's run record folder, as `epic-orchestration`, `running-an-epic.md`, step 4.3 said it:

3. **Draft the epic PR's description** at `~/agent-workspace/epics/<slug>/keep-pr-body.md`: first line `Title: feat(<scope>): <the epic's one-line summary>` (a valid `type(scope): summary`; it appears in the merge commit), What changed per subtask (the merge commits), Skills/docs followed (the union), Tier 1, Tier 2 (the plan's epic-level Tier 2, with the human checks and their steps), Assumptions, Follow-ups and Drift (each ending `(queue: <slug>)`), a "For the owner" part with the notes of the local reviews that escalated, `Reviewer findings`, and the `Board:` line.

## Before starting

- Read `docs/architecture/OVERVIEW.md`, the `README.md` of every module the task touches,
  and `LEARNINGS.md` for known KMP/Xcode/Gradle gotchas.
- Load the code skill(s) for the modules touched (`tm-kmp-shared`, `tm-android`, `tm-ios`,
  `tm-testing`) as well as this one, and `tm-robustness` for any Kotlin or Swift change.

## Skills

- The code skills: `tm-kmp-shared` (domain, data, core, shared, and changes that cross platforms; it lists the module boundaries),
  `tm-android`, `tm-ios`, `tm-testing` (the testing stack, "Bugfixes: red test first"), `tm-robustness` (any Kotlin or Swift change).
  `project-review` holds this app's review items, which the reviewer reads with `pr-review`.
- The Markdown files of the five reference skills (`tm-ios`, `tm-android`, `tm-kmp-shared`, `tm-testing`,
  `tm-robustness`) are not protected (their folders have ownerless lines in CODEOWNERS; `scripts/check-protected-paths.py`
  leaves a file there open when its name ends in `.md` and protects any other file there, a script, a binary or a
  settings file), so an agent may edit them in a task that calls for it; the reviewer judges that diff like any other, and the
  rule-change signal (`pr-review` item 10) escalates any removed or rewritten rule line.
- The local reviewer enforces exactly that (`pr-review`, item 4; a missing test or
  missing evidence is blocking), and `tm-testing`, "Bugfixes: red test first", says the same.
- Never add a third-party dependency (Gradle, SPM or otherwise) unless the task's Scope
  names it. If the task can't be done without one, stop and say so. #34 hit this and
  reported it rather than adding `sqlite-bundled`'s JVM artifact.
- A third-party project's `gradlew`, scripts, build files and plugins are code. Run or build them only in a
  scratch clone, and only after reading them.

## Commits and PRs of this project

- Scopes in use: a module or platform (`android`, `ios`, `domain`, `data`, `shared`,
  `core`, `route`) or an area (`ci`, `hooks`, `skills`, `learnings`). Omit the scope
  only when the change really spans everything.
- **Skills/docs followed**: e.g. `tm-kmp-shared`, `tm-robustness`, `tm-testing`, `pr-workflow`.

## Git-ignored files

- The iOS secrets config, `iosApp/TrailMetrics/Secrets.xcconfig` (README "iOS", step 2; it holds the Maps key), and `local.properties`
  (the Android SDK path and the Maps key) are the `secret_files`. `scripts/subagent/worktree.sh create` links them into a worker's
  worktree with `--ios` and `--android` (their `worktree_flag`), without reading them. The gate stops before its long steps when the iOS
  steps are due and the iOS secrets config is missing (`gate.md`).
- A run whose gate will run the iOS steps needs the git-ignored iOS secrets config (README
  "iOS", step 2) in the clone.
- The gate reads **committed** changes only. The hooks match on command text, so pass long text through a file (`git commit -F`, `--body-file`); the deny rules match the whole command text too (a command never names `local.properties`, `.env` or `Secrets.xcconfig`).
- **The deny rules match the whole command text too.** `.claude/settings.json` denies a Bash command whose
  text matches a pattern such as `*local.properties*`, `*.env*` or `*Secrets.xcconfig*`, and the text is
  everything in the command: a heredoc body, an `echo`, an inline commit message or PR body, not only a path
  argument. A note or draft that merely names one of those files is denied the same way (the Maps key is read
  from `local.properties`, so a board record or a PR text names it).
- `scripts/subagent/worktree.sh create <name> --from <task branch> --allow <path>... [--ios]
   [--android]` (the worktree starts from the committed tip; `--ios` and `--android` link the
   git-ignored secrets configs without reading them).

## Board

- Today no record of `BOARD.md` is planned like an epic. The last one, the Figma design system record, was deleted at the
  owner's request on 2026-12-16.

## Workflow map

The map of the workflow has three parts, which say the same and change together (the rule: `pr-workflow`, Boundaries, "The workflow map
follows the workflow"):

- `docs/workflow/workflow-map.svg`: the picture, edited by hand as text. Its step numbers are those of the page.
- `docs/workflow/workflow-map.md`: every step with what it does, where it goes back or stops, and the file that holds its rule.
- `README.md`, "How it is built": the picture and a short text.

It says "Human", never "You", and has no animation (owner decision of 2026-12-31). Chat Claude's reading of the diff before the owner merges
(step 12) is the owner's practice: the map shows it although no rule says it. After a change of the picture, look at it rendered,
light and dark (a browser follows `prefers-color-scheme`), and show the owner both.

## Performance

`scripts/perf/measure-scope.sh --base <merge-base>` is this project's measurement check, and `docs/performance/README.md`, "When to
measure", says what it measures and how; the gate prints its answer as a report only (`gate_branch_reports`).

- First `scripts/perf/measure-scope.sh --base "$(git merge-base HEAD origin/main)"`: when it calls for a measurement, make it now, as
  `docs/performance/README.md`, "When to measure" says, so that a slowdown is found before the review and the gate.
- **Performance**: present when `scripts/perf/measure-scope.sh` calls for a measurement: each result with its numbers, or why none was needed
  (`docs/performance/README.md`, "When to measure").
