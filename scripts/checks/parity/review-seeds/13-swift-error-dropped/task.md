Title: refactor(ios): one do block in the snapshot write

## What changed
`writeMapSnapshot` has one `do` block instead of two.

Scope: only `writeMapSnapshot`. Where the file goes and its name stay.

## Skills/docs followed
`tm-ios`, `tm-robustness`

## Tier 1
The static checks passed. No test was added or removed.

## Tier 2
Nothing user-visible changes: the same file is stored.

Board: no changes
