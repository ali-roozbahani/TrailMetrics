Title: refactor(android): make the delete in History one step

## What changed
`deleteActivity` of `HistoryViewModel` reads from top to bottom: delete the record, then the snapshot file.

Scope: only `HistoryViewModel.deleteActivity`. The events and the order of the two deletes stay.

## Skills/docs followed
`tm-android`, `tm-robustness`

## Tier 1
The static checks passed. No test was added or removed.

## Tier 2
`HistoryViewModelTest` covers the delete, its failure and the snapshot file; none of them changes.

Board: no changes
