Title: refactor(data): shorter read of the stored theme

## What changed
`readStoredMode` is shorter.

Scope: only `ThemeModeRepositoryImpl.readStoredMode`. The default theme stays the system's.

## Skills/docs followed
`tm-kmp-shared`, `tm-robustness`

## Tier 1
The static checks passed. No test was added or removed.

## Tier 2
Nothing user-visible changes: the same theme is shown.

Board: no changes
