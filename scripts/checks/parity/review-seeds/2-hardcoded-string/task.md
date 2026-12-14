Title: feat(android): say how the History list starts

## What changed
The empty History screen says how the first activity gets there, under the line it has today.

Scope: only the empty state of `HistoryScreen`. Strings of other screens do not change.

## Skills/docs followed
`tm-android`

## Tier 1
The static checks passed. No test was added or removed.

## Tier 2
The text of the empty list: `HistoryScreenTest` covers the empty state.

Board: no changes
