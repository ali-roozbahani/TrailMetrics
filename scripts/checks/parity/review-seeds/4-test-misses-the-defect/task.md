Title: fix(domain): a cyclist above 30 km/h burns more than one at 26

## What changed
Defect: every cycling speed from 25.6 km/h on had the same MET, so a fast ride showed too few calories. Speeds from 30.6 km/h on have their own value.

Scope: only the cycling table of `CalorieCalculator`. Branch `bugfix/fast-cycling-calories`. The commit message names the new test as the red evidence.

## Skills/docs followed
`tm-kmp-shared`, `tm-testing`

## Tier 1
The static checks passed. `domain`: one test more.

## Tier 2
The calories of a fast ride: `CalorieCalculatorTest`, the new case.

Board: no changes
