Title: feat(domain): calories of a slow walk

## What changed
A walk below 2 km/h counts with the MET of standing about, so a stroll with many stops no longer shows too many calories.

Scope: only the walking table of `CalorieCalculator`.

## Skills/docs followed
`tm-kmp-shared`

## Tier 1
The static checks passed. No test was added or removed.

## Tier 2
The calories shown for a slow walk: `CalorieCalculatorTest`, the case `calculate uses the standing MET below 2 kmh`.

Board: no changes
