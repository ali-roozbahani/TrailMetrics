package dev.roozbahani.trailmetrics

/**
 * Marks a test class that is one phase of a host-driven scenario: `scripts/android-ui-tests.sh` runs it by
 * itself, between a host `am force-stop`, and the normal instrumented run excludes it
 * (`notAnnotation`). Run through Gradle with the others it would find the state of the other phase missing.
 */
@Target(AnnotationTarget.CLASS)
@Retention(AnnotationRetention.RUNTIME)
annotation class HostDrivenPhase
