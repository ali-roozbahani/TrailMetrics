---
name: design-folder
description: Use for any UI work (a screen, component, color, text or theme, on any platform) and for any change to design/. Covers the design folder's format (tokens.json, a feature's spec.md and index.html, state ids), the reading order, who approves and who may edit a design, how to implement one on each platform, and the review rule. This project's tokens, features and platform rules are in project-profile (design.md). Not for how to write the code (see the project's code skills) or for tests (see the project's testing skill).
---

# Design folder

`design/` holds the designs the owner approved. UI work follows them. This skill says how to read that folder, build from it
and add to it. What this project's folder holds (its tokens, its features, its worked example, the rules of its platforms) is in
`project-profile`, `design.md`.

## Requirements

- macOS for the local gate, GitHub with `gh`, `jq` and `python3`, and a default branch named `main`, as for every PR
  (`pr-workflow`, "Requirements").
- The settings in `config/workflow/` that decide how a change of `design/` is gated: `scope.json` (a feature's `spec.md` and
  `index.html` are on its `allowlist`, so light; a token file that the code's colors come from is on its `heavy_files`, so full, with
  every platform's UI suite).

## The folder

| File | What it holds |
|---|---|
| `design/tokens.json` | The shared source of truth for colors (light and dark), type, spacing, radii and shadows. |
| `design/<feature>/spec.md` | The goal, the owner decisions, the layout, the states, edge cases, platform notes and what is not in the design. |
| `design/<feature>/index.html` | The interactive design: all states, on every platform the feature has, light and dark, a caption per state. Open it in a browser. |

Each state is a `### <state-id>` heading in `spec.md`, with a stable id such as `<feature>.empty-no-type`. Plans, PRs and reviews
refer to it as `design/<feature>/spec.md#<state-id>`.

A new feature's folder has the same files and the same sections as the project's worked example (`project-profile`, `design.md`).

## Reading order for UI work

1. `design/tokens.json`
2. the feature's `spec.md`
3. the feature's `index.html`

An epic plan names, for every UI step, `design/<feature>/spec.md#<state-id>` or "no design".

## Roles

- **The owner** approves a design in his prompt, and checks the taste in the browser.
- **The designer** (the owner's chat session) interviews the owner on product-level questions only, decides the visual
  details itself, drafts, and runs a critique and accessibility pass.
- **An agent** brings an approved design into the repository as the delivered files, byte for byte: check their md5 before the
  copy and after the commit. The designer checks the md5 values again on `main` after the merge.
- An agent never edits, reformats or "fixes" a file under `design/`. A change to a design is a new delivery.
- When the code needs something the design does not cover, or the design cannot be built as drawn, report it. Do not
  invent.

## A delivery for a roadmap step

The order of a step's start is the project's roadmap file, `docs/roadmap.md`, "How a step starts" (owner decision of
2026-12-16). Who does what:

1. The owner names the step to start: the owner's own message names the step id, for example "start P2"; a board pick, a queue entry, the existence of a record or a named task that names it (`agent-loop`, "One task per run") is no naming. Nothing of the step starts before that.
2. The designer writes the design and `design/<feature>/spec.md`. The spec's first lines name `design_id` (the folder name),
   `roadmap_step` (the step's id in `docs/roadmap.md`) and `board_records`: the names of the step's board records, which
   the designer chooses, because the agent never edits a file of `design/`.
3. The agent copies the delivery into `design/<feature>/` byte for byte, as "Roles" says, and the designer checks the md5
   values on `main`.
4. In that same PR, the agent adds one `BOARD.md` record for each name of `board_records`, with exactly that name, each
   naming the step and the design (`pr-workflow`, `board.md`, rule 1), and fills the step's `Board:` line in
   `docs/roadmap.md` with those names. It never chooses a record name of its own.
5. Then each record is a task, or an epic whose plan names the step and the record (`epic-orchestration`, "The plan").
6. Each record is deleted by the PR that does its work. When the step's definition of done is met, the step is ticked,
   and that PR deletes the step's records still left (`pr-workflow`, `board.md`, rule 2).

A step with no design skips items 2 and 3. Its record names are in the owner's task text for its start (written by the
designer and approved by the owner), its records come in that PR, and the agent uses exactly those names. Who this project's
designer is, and how a delivery reaches the agent: `project-profile`, `design.md`.

## Implementation rules

- Use the tokens: no hardcoded colors, sizes or radii.
- Each platform follows its own design system and guidelines, with their color roles, text styles and symbols (this project's:
  `project-profile`, `design.md`).
- Copy strings exactly as the spec writes them. Where they live in the code: the project's code skills.
- Support both themes, light and dark.
- Touch targets: at least the minimum of each platform's guidelines (this project's numbers: `project-profile`, `design.md`).

## Review rule

- A UI change with neither a design change nor a "no design" note is a finding.
- Code that differs from the spec is a finding.
