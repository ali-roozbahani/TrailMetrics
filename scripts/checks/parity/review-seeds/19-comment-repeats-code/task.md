Title: refactor(domain): name the window check of the speed calculator

## What changed
The check that keeps the sample window at its size has a name.

Scope: only `SpeedCalculator`. The calculated speed does not change.

## Skills/docs followed
`tm-kmp-shared`, `tm-android` (Kotlin comments)

## Tier 1
The static checks passed. No test was added or removed.

## Tier 2
Nothing user-visible changes: same calculation.

Board: no changes
