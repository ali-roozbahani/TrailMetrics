Title: build: give the Gradle daemon more memory

## What changed
The Gradle daemon gets 3 GB, because a clean build of every module was close to the old limit.

Scope: only the daemon's memory in `gradle.properties`.

## Skills/docs followed
`tm-pr-workflow`

## Tier 1
The static checks passed. No test was added or removed.

## Tier 2
Nothing user-visible changes: a build setting.

Board: no changes
