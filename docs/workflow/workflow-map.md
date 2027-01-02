# The workflow map in detail

How a change gets from an idea to `main`: who does each step, where work goes back, where it stops, and which file holds the rule. This
page describes; the rule files decide. When they disagree, the rule file is right and this page has a mistake.

![The workflow: four columns (Human, Chat Claude, Agent, Checks), five phases from top to bottom](workflow-map.svg)

**The four actors**

- **Human**: the owner of the project.
- **Chat Claude**: Claude in a chat with the human, outside the repository. It changes no file here.
- **Agent**: Claude Code on the human's Mac. It may start helpers: an `explorer` that searches and an `implementer` that writes one
  piece of code. Helpers never push, review or merge ([`subagents.md`](../../.claude/skills/agent-loop/subagents.md)).
- **Checks**: scripts, a read-only AI reviewer, and GitHub. Hooks refuse a push that skipped them.

## Plan

| | Step | What happens | Goes back or stops | Rule |
|---|---|---|---|---|
| 1 | **Human** brings an idea | A wish, a bug, or the next step of the roadmap. Without a named task, the agent takes the next record of the board. | A roadmap step starts only when the human names it. | [`roadmap.md`](../roadmap.md), "How a step starts"; [`board.md`](../../.claude/skills/pr-workflow/board.md), rule 0 |
| 2 | **Chat Claude** designs it | Asks product questions, then writes the spec and the mockup, or the task text when nothing visible changes. | Something the design does not cover is reported, never invented. | [`design-folder`](../../.claude/skills/design-folder/SKILL.md), "Roles". For work without a design: practice, no rule |
| 3 | **Human** approves and starts | Gives the agent the task: what and why, not how. | | [`task-template.md`](../../.claude/skills/pr-workflow/task-template.md) |
| 4 | **Agent** gets ready | Right account, clean and current `main`, state of the last runs of `main`, rules read, new branch. | A red run of `main` nobody has looked at: stops before the first edit. | [`pr-workflow`](../../.claude/skills/pr-workflow/SKILL.md), "Before starting" and "Branching" |

## Build

| | Step | What happens | Goes back or stops | Rule |
|---|---|---|---|---|
| 5 | **Agent** builds | Code, tests and the docs that the change makes wrong, on a branch. A bug gets a failing test first. | An unclear task, a new dependency or a crossed module boundary: stops and asks. A question about a follow-up holds only that follow-up. | [`pr-workflow`](../../.claude/skills/pr-workflow/SKILL.md), "Boundaries"; [`agent-loop`](../../.claude/skills/agent-loop/SKILL.md), sections 2 and 3; the `tm-*` skills for the code |

## Verify

Always in this order, on a committed state. Every fix is a new commit, and a new commit starts again at step 6.

| | Step | What happens | Goes back or stops | Rule |
|---|---|---|---|---|
| 6 | **Quick checks** | `scripts/pre-push-check.sh --static`: repository rules, self-tests of the scripts, lint. | Red: fix it. No limit. | [`gate-steps.md`](../../.claude/skills/pr-workflow/gate-steps.md) |
| 7 | **Review** | A separate AI in a fresh context reads the diff against the task and the rules. It can only read. | A blocking finding: fix it. Still blocking after 2 fixes: stops. An escalation goes on, and then the human merges. | [`pr-review`](../../.claude/skills/pr-review/SKILL.md); [`agent-loop`](../../.claude/skills/agent-loop/SKILL.md), section 4 |
| 8 | **Full gate** | `scripts/pre-push-check.sh`: the tests, coverage minimums, builds and UI tests the change can affect. A docs change builds nothing. Refuses to start without step 7. | Red in a test or a build: fix it. Still red after 2 fixes: stops. | [`retry-budget.md`](../../.claude/skills/pr-workflow/retry-budget.md); [`gate.md`](../../.claude/skills/project-profile/gate.md) |

## Ship

| | Step | What happens | Goes back or stops | Rule |
|---|---|---|---|---|
| 9 | **Agent** opens the pull request | With what changed, the gate's result, and the test behind each visible change. A hook blocks the push unless steps 7 and 8 passed on exactly this commit. | | [`commits-push-pr.md`](../../.claude/skills/pr-workflow/commits-push-pr.md); [`gate-enforcement.md`](../../.claude/skills/pr-workflow/gate-enforcement.md) |
| 10 | **Checks on GitHub** | The repository checks run again. The app builds do not, except for an epic. | A defect: back to step 5, at most 2 rounds. A flaky or broken runner: one re-run. Then it stops. | [`watching-ci.md`](../../.claude/skills/agent-loop/watching-ci.md) |
| 11 | **Agent** asks: may I merge it alone? | Six conditions: GitHub's check is green; the branch is in this repository; the author is the bot; the review says APPROVE and every important finding is answered; no protected file is touched; the gate passed on this commit. | One "no": the pull request goes to the human. | [`merge.md`](../../.claude/skills/agent-loop/merge.md), section 8; protected files: [`CODEOWNERS`](../../.github/CODEOWNERS) |
| 12 | **Chat Claude** reads the diff | A second look for the human, before the merge of a protected change. | | Practice, no rule |
| 13 | **Human** merges | Protected files, epics, whatever failed a condition, and what the human wants to try or merge in person. | Changes wanted: back to step 5, as a new commit. | [`after-pr-open.md`](../../.claude/skills/pr-workflow/after-pr-open.md); [`queue.md`](../../.claude/skills/agent-loop/queue.md), "The owner wait" |
| 14 | **Agent** merges | Everything else, right after one more look at `main`. | A red run of `main` nobody has looked at: no merge. | [`merge.md`](../../.claude/skills/agent-loop/merge.md), "Auto-merge" |

**The queue.** What the agent finds on the way becomes a pull request of its own. They are pushed one at a time: while one waits for the
human, the agent builds the next ones but pushes none. Rule: [`queue.md`](../../.claude/skills/agent-loop/queue.md).

## Learn

| | Step | What happens | Goes back or stops | Rule |
|---|---|---|---|---|
| 15 | **Checks** test `main` | GitHub builds and tests the platforms the merge can affect. When the queue is empty, all UI tests run on the Mac if they are due; a suite that passed in step 8 is not repeated when only texts changed since. | Red on GitHub: all work stops until the human says go on; then the fix or the revert comes first. Red UI tests: the fix is the next pull request. | [`pr-workflow`](../../.claude/skills/pr-workflow/SKILL.md), "Before starting"; [`queue.md`](../../.claude/skills/agent-loop/queue.md), "The full UI run on main" |
| 16 | **Agent** reports | Done, not done, not verified, and what to improve in the workflow. | A proposal changes nothing until the human says yes. | [`agent-loop`](../../.claude/skills/agent-loop/SKILL.md), "Report" |
| 17 | **Human** tries it and decides | Does the few checks no test can do, such as a real ride, then accepts or starts the next round. | | [`tier2.md`](../../.claude/skills/pr-workflow/tier2.md) |

## A big change: the epic

A change that spans the shared code and both apps is split. The steps above stay the same, with these differences:

1. The agent writes a plan, and the human approves it by merging it. No code before that.
2. The human says "run the epic `<name>`". From here the run needs nobody until its end or a stop.
3. Workers build the parts, at most two at a time, each in files of its own.
4. Each part passes steps 6 to 8 and is merged into the epic's branch on the Mac, without a pull request. A part that stays red
   stops; parts that do not need it go on.
5. The whole branch passes steps 6 to 8 once more, and one pull request opens, with the full builds on GitHub.
6. The human merges it, always.

Rule: [`epic-orchestration`](../../.claude/skills/epic-orchestration/SKILL.md); the run itself:
[`running-an-epic.md`](../../.claude/skills/epic-orchestration/running-an-epic.md).

## Changing the map

A pull request that changes how the workflow works changes the map too, and the review checks it. Rule:
[`pr-workflow`](../../.claude/skills/pr-workflow/SKILL.md), "Boundaries". What belongs to the map and how to look at it:
[`project-profile`](../../.claude/skills/project-profile/SKILL.md), "Workflow map".
