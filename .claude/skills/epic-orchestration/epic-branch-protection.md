# Epic branch protection: none, and the pre-flight check

Read from `SKILL.md`, "Protection". The rule is there; this file holds the reasons and the check.

## Why there is no ruleset

The first version of this skill recommended a repository ruleset on `refs/heads/feature/epic/*` (a pull request required, four required checks, strict), so that subtask PRs
into the integration branch could not land red. The owner decided on 2026-11-19 that a subtask is not a PR (`running-an-epic.md`): the subtasks merge locally, the integration
branch is pushed once, and the one epic PR into `main` is guarded by `main`'s own protection. With the ruleset active, a fix pushed to the open epic PR after a red CI would be
refused, because the ruleset requires a pull request and passing checks for every update of the branch. So **no such ruleset may be active while an epic runs**. The owner deletes
it himself; the orchestrator never creates, edits or deletes a ruleset or a branch protection rule.

(The earlier ruleset had also been created with a check name that no job had any more, and without the required check (`project-profile`, `github.md`): a required name that no
job has blocks every PR for good. That risk is gone with the ruleset. It returns if a ruleset is ever made again: compare its required names with `required_checks` of
`config/workflow/project.json`, which `scripts/wait-for-checks.sh` reads, and with the job names in `ci.yml`.)

## Pre-flight check

Run by the orchestrator before it creates the integration branch (`running-an-epic.md`, step 1.5), as item 5 of
`scripts/epic/start-check.sh <slug>`. It reads the rulesets and changes nothing: the list of the repository's rulesets
(`gh api repos/<repo>/rulesets`) and each active one (`gh api repos/<repo>/rulesets/<id>`). A ruleset applies when its target
is `branch`, it is active, one of its `include` ref patterns matches `refs/heads/feature/epic/<slug>` (`~ALL`, or a GitHub ref
pattern where `**` crosses slashes and `*` does not) and none of its `exclude` patterns does, and it holds a rule of type
`pull_request`, `required_status_checks`, `update`, `required_linear_history` or `non_fast_forward`, a rule that could refuse a
push or a PR update.

The check passes (`CHECK 1.5 ok: RULESET none applies`) when no ruleset applies. One that applies is a stop (`START_CHECK STOP
a ruleset applies ...`, with its id, name and rule types): report the ruleset's id and name
and tell the owner to delete it (Settings, Rules). A ruleset for `main` or another pattern does not match and is not a stop.
