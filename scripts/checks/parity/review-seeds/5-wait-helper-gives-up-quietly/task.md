Title: refactor(ios): simplify the wait helper of the package tests

## What changed
The loop of `waitUntil` is shorter.

Scope: only `WaitUntil.swift`. The timeouts stay.

## Skills/docs followed
`tm-ios`, `tm-testing`

## Tier 1
The static checks passed. No test was added or removed.

## Tier 2
Nothing user-visible changes: test support.

Board: no changes
