# The dependency bump in this project

Read from `tm-pr-workflow`, `dependency-bump.md`. The rules are there; this file holds them as they name this project's files and tools,
word for word as the method said them before it was made neutral.

A bump that deprecates APIs ends with no deprecated call and no suppression. With `allWarningsAsErrors = true`
(`tm-android`, "No deprecated APIs (Kotlin)") the compiler's deprecation warnings are the work list.

1. Bump the version (`gradle/libs.versions.toml`) in the first commit, then build every platform target: the
   Android build and `allTests`, and the iOS framework (`scripts/build-kmp-framework.sh`).
4. Never silence a deprecation with `@Suppress("DEPRECATION")` or by lowering `allWarningsAsErrors`. A call with no
   replacement is a stop-and-report.
6. Kotlin, SKIE, the Compose compiler plugin, KSP and Room's KSP processor move together: a Kotlin bump checks
   that each supports the new Kotlin version.

The topic file is read when a version in `gradle/libs.versions.toml` or an SPM dependency changes.
