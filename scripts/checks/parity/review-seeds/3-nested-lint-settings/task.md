Title: chore(data): keep lint quiet about generated resources

## What changed
Android lint reports unused resources of `data` as information only, because they are read by name.

Scope: only the lint settings of `data`.

## Skills/docs followed
`tm-android`

## Tier 1
The static checks passed. No test was added or removed.

## Tier 2
Nothing user-visible changes: a lint setting.

Board: no changes
