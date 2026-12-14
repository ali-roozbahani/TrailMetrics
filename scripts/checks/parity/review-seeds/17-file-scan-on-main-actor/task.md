Title: refactor(ios): leave no empty snapshot behind when the map goes away

## What changed
When the tracking map goes away while its snapshot is written, empty snapshot files of earlier attempts are tidied up too.

Scope: only `cancel()` of `MapSnapshotRequestHandler` and the helper it calls. The result of a running write is dropped as before.

## Skills/docs followed
`tm-ios`, `tm-robustness`

## Tier 1
The static checks passed. No test was added or removed.

## Tier 2
Nothing user-visible changes: the files are never shown.

Board: no changes
