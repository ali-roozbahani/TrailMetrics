Title: refactor(domain): a name for the reported speed check

## What changed
The condition under which the reported speed is used is a function.

Scope: only `SpeedCalculator`. The calculated speed does not change.

## Skills/docs followed
`tm-kmp-shared`

## Tier 1
The static checks passed. No test was added or removed.

## Tier 2
Nothing user-visible changes: same calculation.

Board: no changes
