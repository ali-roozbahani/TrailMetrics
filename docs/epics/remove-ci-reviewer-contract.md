# Contract: removing the CI reviewer (queue 7, entry remove-ci-reviewer)

Owner decision of 2026-12-09: the CI reviewer (`.github/workflows/pr-review.yml`, check `Review — pr-reviewer`, artifact
`pr-review-report`, annotation verdicts) is removed. The local `pr-reviewer` subagent, its scripts
(`scripts/local-review-*.sh`, `scripts/review-task.sh`, `scripts/review-input-check.sh`), its hook and its recorded
verdict stay. Reason: its cost recurs (about 12 USD every 3 days); the local reviewer plus the chat review are enough.
This file is the contract of the change's two halves; it is deleted in the change's last commit.

## The merge conditions: six

1. The required CI check is green on the head SHA: `Repo tooling — policy checks and script self-tests` (name exactly).
   The Android and iOS builds do not run on a pull request other than an epic PR (unchanged text).
2. The PR head is a branch of this repository (`isCrossRepository` is `false`).
3. The author is `peter-christofer-bot`.
4. The local reviewer's recorded verdict for that SHA is `APPROVE`, and each `[important]` finding of the local report
   has a disposition in the PR description. (Old 5.)
5. The PR touches no protected path. (Old 6.)
6. The local gate passed on that head SHA: `scripts/queue/gate-evidence.sh <N>` prints `GATE_OK <SHA>` ... (Old 7.)

Every "seven" becomes "six"; every reference to old condition 5, 6 or 7 becomes 4, 5 or 6. Historical plans under
`docs/epics/` (other than this file), `LEARNINGS.md`, `CI_FLAKES.md` and `decisions-history.md` keep their numbers.

The Merge check comment:

```
Merge check

1. Required check green on <SHA>: yes|no
2. Head is a branch of this repository: yes|no
3. Author is peter-christofer-bot: yes|no
4. Local verdict APPROVE for <SHA>, each [important] disposed: yes|no
5. No protected path, or allowed_paths cover every changed path: yes|no
6. Local gate passed on <SHA>, quoted in Tier 1: yes|no

Merged: yes|no (<reason when no>)
```

## `scripts/wait-for-checks.sh` after the change

- `REQUIRED_CHECKS` holds the tooling check only.
- `--review-first` and `--review-acked` are gone; there is no `REVIEW_VERDICT`, `REVIEW_ACTION` or `REVIEW_DONE` line and
  no verdict reading.
- The wait right after a push: `scripts/wait-for-checks.sh --expect-head "$(git rev-parse HEAD)" <PR number>` (run in the
  background), ending in `ALL_GREEN`, `FAILED <names>[; still running: ...]`, `PENDING`, `TIMEOUT`, `SUPERSEDED` or
  `HEAD_NOT_ON_PR` as today. `--until-complete` and `--max-seconds` stay.

## Deleted files

`.github/workflows/pr-review.yml`; `scripts/read-ci-verdict.sh` and `scripts/read-ci-verdict-fixtures/`;
`scripts/check-pr-review-workflow.sh`, `.py` and `scripts/check-pr-review-workflow-fixtures/`;
`.claude/skills/tm-agent-loop/ci-report.md` (its merge-condition commands move into `merge.md`, "Checking the merge
conditions", renumbered).

## The PR description and its re-run rule

With no CI reviewer, nothing reads the PR description from a CI run: the rule that the description is final before the
push because "CI's reviewer reads it when its run starts" goes, and so does the re-trigger rule (closing and reopening, the
`edited` trigger). The description is still the local reviewer's `TASK` and is still final before the push (the local
review reads the draft), and `scripts/check-pr-description.sh --final` still runs before `gh pr create`.

## The local reviewer's instruction files

`scripts/local-review-prepare.sh` keeps checking out the review tree with the base branch's instruction files
(`.claude/`, `CLAUDE.md`, `.mcp.json`, `.github/CODEOWNERS`): a PR is not judged by rules it changes itself (owner decision
of 2026-12-07). Only the reason "as CI's reviewer gets them" goes.

## Who writes what

- Orchestrator: everything under `scripts/`, `.github/workflows/pr-review.yml`, `.github/CODEOWNERS`, and this file.
- Implementer: `.claude/skills/**`, `.claude/agents/**`, `CLAUDE.md` and `.github/workflows/ci.yml` (its header comment
  only, lines 1 to 10), and nothing else.
