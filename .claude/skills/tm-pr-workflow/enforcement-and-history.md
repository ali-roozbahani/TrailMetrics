# Where enforcement and history differ from the rules

Read from `SKILL.md`, "Where enforcement and history differ from the rules". The rules are there; this file holds what the repo, CI and
history actually do, as recorded. What this project's GitHub settings, CI jobs and history are, as the owner read them, is in
`project-profile`, `github.md` (word for word as this file held it before the method was made neutral).

What a project records here, and where this one has it:

- **Branch protection and the repository's settings**, as the owner read them from GitHub (the bot's token cannot read them): whether
  a pull request, approvals, code-owner review and an up-to-date branch are required, whether an administrator may bypass, the required
  checks (`required_checks` in `config/workflow/project.json`), whether GitHub deletes a merged PR's branch. A PR that touches an owned
  path in `.github/CODEOWNERS` can't merge without the code owner's approval when code-owner review is required.
- **The protected-paths check runs in the gate and in CI** (a step of CI's tooling job).
- **The gate is a Claude Code hook, not a git hook.** It is a `PreToolUse` hook, so it
  only gates pushes made from a Claude Code session. A push from a terminal skips it.
- **CI doesn't mirror the gate exactly.** Which jobs run on a push of `main`, on a pull request, on an epic PR and on
  `workflow_dispatch`, which of them are classified light, full or one-platform from their own diff
  (`scripts/classify-changes.sh --github`), and what a platform's build job runs that the gate skips for a diff outside its scope.
  The UI suites run in the gate and in the full UI run on `main` (`scripts/main-ui-run.sh`), when the project's CI does not run them.
- **Where CI's push trigger runs.** A branch that CI's push trigger does not name gets CI only once its PR is open; a full run of such
  a branch is `workflow_dispatch`, started by hand (`gh workflow run CI --ref <branch>`). A dispatch run is read by the owner, not by
  `scripts/main-ci-status.sh` (which reads push runs only), and does not count for the agent's self-acknowledgement of a
  runner-not-acquired red run (`tm-pr-workflow`, "Before starting").
- **The repository's history before these rules**: commit types, PR descriptions and branch prefixes used before the rules, commits
  that reached `main` without a PR, and how this skill's readings (the Boundaries list, the retry budget) came about.
