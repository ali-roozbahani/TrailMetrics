Title: fix(domain): no speed of zero from two equal points

## What changed
Defect: two samples at the same place gave a speed of 0 instead of none, so the screen showed 0 while the first fixes came in. A distance of zero now gives no speed.

Scope: only `SpeedCalculator.calculateFromWindow`. Branch `bugfix/speed-from-equal-points`.

## Skills/docs followed
`tm-kmp-shared`, `tm-testing`

## Tier 1
The static checks passed. No test was added or removed.

## Tier 2
The speed on the Tracking screen: `SpeedCalculatorTest`.

Board: no changes
