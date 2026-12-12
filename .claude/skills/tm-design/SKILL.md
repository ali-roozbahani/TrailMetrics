---
name: tm-design
description: Use for any UI work in TrailMetrics (a screen, component, color, text or theme, on Android or iOS) and for any change to design/. Covers the design folder's format (tokens.json, a feature's spec.md and index.html, state ids), the reading order, who approves and who may edit a design, how to implement one on each platform, and the review rule. Not for how to write the code (see tm-android, tm-ios) or for tests (see tm-testing).
---

# TrailMetrics design

`design/` holds the designs the owner approved. UI work follows them. This skill says how to read that folder, build from it
and add to it.

## The folder

| File | What it holds |
|---|---|
| `design/tokens.json` | The shared source of truth for colors (light and dark), type, spacing, radii and shadows. |
| `design/<feature>/spec.md` | The goal, the owner decisions, the layout, the states, edge cases, platform notes and what is not in the design. |
| `design/<feature>/index.html` | The interactive design: all states, Android and iOS, light and dark, a caption per state. Open it in a browser. |

Each state is a `### <state-id>` heading in `spec.md`, with a stable id such as `route.empty-no-type`. Plans, PRs and reviews
refer to it as `design/<feature>/spec.md#<state-id>`.

`design/route/` is the worked example: a new feature's folder has the same files and the same sections.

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
  copy and after the commit.
- An agent never edits, reformats or "fixes" a file under `design/`. A change to a design is a new delivery.
- When the code needs something the design does not cover, or the design cannot be built as drawn, report it. Do not
  invent.

## Implementation rules

- Use the tokens: no hardcoded colors, sizes or radii.
- Android: Material 3 and its color roles.
- iOS: the Human Interface Guidelines, with system text styles and SF Symbols.
- Copy strings exactly as the spec writes them. Where they live in the code: `tm-android`, "Compose"; `tm-ios`, "Strings".
- Support both themes, light and dark.
- Touch targets: at least 48 dp on Android and 44 pt on iOS.

## Review rule

- A UI change with neither a design change nor a "no design" note is a finding.
- Code that differs from the spec is a finding.
