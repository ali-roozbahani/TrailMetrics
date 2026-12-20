# The merge conditions, auto-merge and after-merge cleanup

Moved word for word from `SKILL.md`, section 8 and the sections "Auto-merge" and "After-merge cleanup". The rules are unchanged; they are still cited as `agent-loop`, section 8, "Merge conditions", "Auto-merge" and "After-merge cleanup". Section 7, the reading of the verdict of a review check in CI, was removed with that check (owner decision of 2026-12-09).

## 8. Merge conditions

Once the checks are done, check each one, in order, for the PR's current head SHA. All must
hold:

1. The required CI checks are green on the head SHA: `required_checks` of `config/workflow/project.json` (names
   exactly; this project's: `project-profile`, `github.md`). Where the platforms' builds do not
   run on a pull request other than an epic PR, which the agent never merges (this project's CI), their proof before the merge is
   condition 6, and `main`'s push run is their first CI run when it is full (a light
   push run, for a diff no build can depend on, skips them, and a one-platform push run skips the other platforms').
2. The PR head is a branch of this repository (`isCrossRepository` is `false`).
3. The author is the bot account (`bot_login` in `config/workflow/project.json`).
4. The local reviewer's recorded verdict for that SHA is `APPROVE`, and each `[important]`
   finding of the local report has a disposition in the PR description.
5. The PR touches no protected path.
6. The local gate passed on that head SHA: `scripts/queue/gate-evidence.sh <N>` prints `GATE_OK <SHA>`. It holds when
   the SHA is in the clone's `.gate-passed-heads` (the gate appends each commit it passes) and the description's
   Tier 1 quotes the gate's last line `GATE_EXIT 0 HEAD <SHA>`. A head the gate did not pass, such as one that
   GitHub's branch update made, is "no": the queue brings `main` into a PR by a local merge, review and gate
   (`queue.md`, `BEHIND`).

A `rejected: <reason>` for an `[important]` finding needs a reason that shows the finding is
wrong, not only that the task did not ask for it; otherwise the disposition is `fixed in <sha>`,
`queued <slug>` (the agent fixes it in a queue entry and a PR of its own, `queue.sh add` first),
`board record <slug>` (only for the reasons of `pr-workflow`, "Board", rule 1) or, in an epic subtask's review,
`fixed in a later subtask of epic <slug> subtask <id>: <phrase>` (`epic-orchestration`, `subtask-merge.md`, step 5).

### Checking the merge conditions

The commands that read each condition, for the head SHA `$SHA` of PR `$N`:

```bash
gh api "repos/{owner}/{repo}/commits/$SHA/check-runs?filter=latest" \
  --jq '.check_runs[] | select(.name == "<a name of required_checks>") | [.name, .status, .conclusion] | @tsv'
gh pr view "$N" --json isCrossRepository,author,headRefOid,baseRefName,state
cat "$(git rev-parse --path-format=absolute --git-path .review-verdict)"   # "<SHA> APPROVE"
git fetch origin
# condition 5, PR against main:
scripts/check-protected-paths.sh --base "$(git merge-base origin/main "$SHA")"
# condition 6, in the clone that ran the gate:
scripts/queue/gate-evidence.sh "$N"   # "GATE_OK <SHA>"
```

For a pending or given review on GitHub, read `mergeStateStatus` (`gh pr view <N> --json mergeStateStatus`;
`BLOCKED` while a required code owner review is pending), the reviews list
(`gh api repos/{owner}/{repo}/pulls/<N>/reviews`) and the requested reviewers
(`gh api repos/{owner}/{repo}/pulls/<N>/requested_reviewers`). Never `gh pr view --json reviewRequests`
(it needs `read:org`, which the machine token lacks) and never rely on `reviewDecision`
(`gh pr view <N> --json reviewDecision`): it stays empty when the required approval count is 0, before and after a
code owner approves. GraphQL works for the machine token (`repo` scope): `gh api graphql`, `gh pr view --json` with
repository fields, `gh pr list`, `gh pr checks` and `gh pr ready` all work (tried 2026-11-12). Refused are the fields
that need `read:org`, such as `reviewRequests`. The scripts read GitHub through REST by design, not because GraphQL is
refused.

The base is the merge-base with `origin/main`. Run the protected-path check with the PR branch
checked out at `$SHA`. If every condition holds, the merge command is:

```bash
gh pr merge <N> --squash --match-head-commit <SHA> --subject "<PR title> (#<N>)" --body ""
```

`--subject` and the empty `--body` make the commit on `main` the PR title only, as the
human's squash merge does. Then post the "Merge check" comment with the result
("Auto-merge") and, if the PR merged, do the after-merge cleanup in the same run.

The epic PR into `main` is merged by the human, in the GitHub web UI with "Create a merge commit" ("Never";
`epic-orchestration`, `merging-the-epic.md`). If the epic touches a protected
path, the human also approves the PR on GitHub (Decision 5). The subtasks of an epic are not PRs and
have no Merge check: they are merged locally (`epic-orchestration`, `running-an-epic.md`); the epic PR gets
the Merge check like any PR, and its condition 5 is "no" when the plan or another protected file is in it.


## Auto-merge

Once the conditions of section 8 are checked and, when all six are "yes", the merge command
has run, post one PR comment on every PR, including PRs that touch a protected path
(for a PR against `main`, condition 5 is then "no"), with `scripts/post-pr-comment.sh <N> <file>`:

```
Merge check

1. Required check green on <SHA>: yes|no
2. Head is a branch of this repository: yes|no
3. Author is <bot_login>: yes|no
4. Local verdict APPROVE for <SHA>, each [important] disposed: yes|no
5. No protected path, or allowed_paths cover every changed path: yes|no
6. Local gate passed on <SHA>, quoted in Tier 1: yes|no

Merged: yes|no (<reason when no>)
```

`scripts/post-pr-comment.sh` posts it with `gh pr comment`, reads the PR's comments through the REST API to see that a comment with exactly that
text exists, posts it through the REST API when it does not, and fails (exit 1) when neither left it: a post is never taken on trust (in one run
`gh pr comment` printed nothing and posted nothing). Its exit code 1 is a stop for that PR, not a comment that exists.

The reason after "no" is the condition that is "no", or the first line of the merge
command's refusal. The agent runs the merge command in section 8 only when all six are "yes".
When any condition is "no", the comment is posted without a merge attempt and the PR is handed to
the human, who merges; the PR stays pushed, and the queue builds the next entries locally but
pushes none until the owner has merged it (section 9). A refused merge is handled the same way.


## After-merge cleanup

Right after the agent's own merge, or at the start of the next run (Decision 6): check that
`gh pr view <N> --json state` prints `MERGED`, then do the steps of `pr-workflow`,
"Before starting", which delete the merged local branch and prune.

The queue does not wait for `main`'s push run of the merge commit. `main` requires branches to be
up to date, so the tree that lands is the tree CI tested; a red run on `main` is a flake or
infrastructure, and the next PR's own CI covers the same code. Instead, right before each merge,
read `main` once, without waiting (`queue.md`, "Merge, hand-over and the read of main"); the
start-of-task read of `pr-workflow`, "Before starting" stays as it is.
