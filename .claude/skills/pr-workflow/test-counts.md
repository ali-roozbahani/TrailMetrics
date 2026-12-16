# Test counts for the PR description

Read from `commits-push-pr.md`, "PR description". The rules are there; this file holds how the counts of Tier 1 are taken. This
project's tasks, folders, log names and the commands that read them all at once are in `project-profile`, `test-counts.md`.

   - One count per module and test task: each module per test target and each test task the gate ran.
   - A count is read from the test results that the gate's own run left (a test-result file of the build tool, or the step's log
     under the gate's log folder, whose path the gate prints on each step's line), never from a run of a task that the gate did not run.
   - A UI suite has one count, for a PR that changes its tests, from the log of its step: the number in its last summary line. On an
     epic subtask, which runs no UI suite when its plan says `ui_risk: none`, and where otherwise a UI selection runs only the classes
     its changed feature maps to, that count covers those classes and no others, and Tier 1 says which classes it counted. A
     `test-only` run runs no UI suite.
   - **Before.** A before count is the same count read from a gate run on the base, when one is at hand. Without
     one, it is the after count minus the tests the diff adds plus the tests it removes (test functions or methods),
     and Tier 1 says that it was derived from the diff.
   - A step the gate skipped has no count: Tier 1 says the step was skipped instead of giving a number. A `light`
     run skips every test step of a platform; a `test-only` run skips the UI suites and runs the tests of the packages and modules
     it names and no others; a diff that touches no file of a platform's scope skips that platform's steps.
