Title: feat: store a sharper map snapshot

## What changed
The stored map snapshot is 800 pixels wide on both platforms instead of 600, so it stays sharp on a large phone.

Scope: the one width constant of each platform.

## Skills/docs followed
`tm-android`, `tm-ios`, `tm-robustness`

## Tier 1
The static checks passed. No test was added or removed.

## Tier 2
The size of the stored image: `MapSnapshotSaverTest` (Android) and `MapSnapshotWriterTests` (iOS). How sharp it looks is a human judgement of design: open a saved activity.

Board: no changes
