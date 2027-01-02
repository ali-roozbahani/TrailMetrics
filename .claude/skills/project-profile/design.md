# This project's design folder: tokens, features, platform rules

Read from `design-folder`. The folder's format, the reading order, the roles and the review rule are there; this file holds what this app's
folder holds and the rules of its two platforms, word for word as `design-folder` said them before it was made neutral.

## The tokens

- `design/tokens.json`: the colors (light and dark), type, spacing, radii and shadows of both apps. The colors of both apps come from it:
  a change of it is full for the gate and for CI, with both platforms' UI tests and both build jobs (`heavy_files` of
  `config/workflow/scope.json`, owner decision of 2026-12-12), and `scripts/check-design-tokens.sh` checks in every run, light ones
  too, that the code of both apps has the file's colors, light and dark, and that no production Kotlin under `androidApp/` reads a
  Material color role without a token. The epic that brought the tokens into both apps: `docs/epics/theme-tokens.md`.
- A change that adds, removes or changes a color token, in `design/tokens.json` or in the code of an app, runs the tests of the
  DesignSystem package before the local review: `scripts/heavy-run.sh scripts/ios-package-tests.sh DesignSystem`, green on the commit
  that is reviewed (owner decision of 2027-01-01). It replaces no step of the gate. Why: in #780 a new token left the count in
  `TrailColorTests` wrong, `--static` does not run that test, and only the full gate found it: a second review and a second gate run.

## The features

- `design/<feature>/` holds one folder per designed feature. `design/route/` is the worked example: a new feature's folder has the same
  files and the same sections.
- Each state is a `### <state-id>` heading in `spec.md`, with a stable id such as `route.empty-no-type`.
- `design/<feature>/index.html` holds all states, Android and iOS, light and dark, a caption per state.

## Deliveries and roadmap steps

- The designer is the owner's chat Claude. It delivers a design as a zip with an md5 list; the agent checks the md5 values
  before the copy and after the commit, and the chat checks them again on `main`.
- The roadmap is `docs/roadmap.md`. Its step ids are `P1` to `P10` (the product track) and `W1` to `W7` (the workflow
  track). A step's start and end follow `design-folder`, "A delivery for a roadmap step".
- `design/route/spec.md` carries the link lines `design_id`, `roadmap_step` (P1) and `board_records` since the P1
  delivery of #653.

## Implementation rules of the two platforms

- Android: Material 3 and its color roles.
- iOS: the Human Interface Guidelines, with system text styles and SF Symbols.
- Copy strings exactly as the spec writes them. Where they live in the code: `tm-android`, "Compose"; `tm-ios`, "Strings".
- Touch targets: at least 48 dp on Android and 44 pt on iOS.

`design-folder` is loaded for any UI work in TrailMetrics (a screen, component, color, text or theme, on Android or iOS) and for any change
to `design/`, with the platform skill (`tm-android` or `tm-ios`).
