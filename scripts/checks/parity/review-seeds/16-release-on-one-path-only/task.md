Title: refactor(android): release the scaled snapshot where it is used last

## What changed
`writeSnapshot` releases the scaled bitmap right after it is written.

Scope: only `writeSnapshot`. The stored file does not change.

## Skills/docs followed
`tm-android`, `tm-robustness`

## Tier 1
The static checks passed. No test was added or removed.

## Tier 2
Nothing user-visible changes: the same file is stored.

Board: no changes
