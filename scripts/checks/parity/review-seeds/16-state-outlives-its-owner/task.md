Title: refactor(domain): keep the speed samples in one place

## What changed
The samples of the speed calculation live in `RecentLocationSamples`, so the next screen that needs them can read them.

Scope: `SpeedCalculator` and the new holder.

## Skills/docs followed
`tm-kmp-shared`

## Tier 1
The static checks passed. No test was added or removed.

## Tier 2
The speed on the Tracking screen: `SpeedCalculatorTest`.

Board: no changes
