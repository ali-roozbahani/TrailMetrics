package dev.roozbahani.trailmetrics.uitest.testsupport

// TEST SUPPORT ONLY. These types exist so Swift unit tests (iosApp/Packages/*/Tests) can
// build real Kotlin coroutine values for their fakes. Production code, Kotlin or Swift,
// must not use them.
//
// Why they're needed: the XCFramework exports no Kotlin flow or scope factory, and Swift
// can't implement one itself. A Flow written in Swift crashes on its first emission
// ("Flow invariant is violated: Emission from another coroutine"), because Kotlin requires
// emissions from the collecting coroutine and a call from Swift always runs in a new one.
// Likewise, a `suspend fun ...: Result<T>` implemented in Swift must hand Kotlin a boxed
// kotlin.Result, which isn't exported, so a Swift fake can't build one. Returning the
// plain value crashes with "ClassCastException: ... cannot be cast to kotlin.Result".
// They live in :shared-uitest, so only the test-only variant of the XCFramework holds them, never
// the production one (scripts/check-production-framework.sh). A second Kotlin framework can't
// share types with the first, so the Swift package tests link that variant.

import dev.roozbahani.trailmetrics.data.common.KeyValueStorage
import dev.roozbahani.trailmetrics.data.user.UserProfileRepositoryImpl
import dev.roozbahani.trailmetrics.domain.repository.UserProfileRepository
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.asFlow
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.flow
import kotlin.coroutines.CoroutineContext

/**
 * A cold [Flow] that emits [values] in order, then completes. Each collection starts over.
 *
 * A class rather than a generic function so Swift keeps the element type, e.g.
 * `SkieSwiftFlow<[ActivityRecord]>(SkieKotlinFlow(SwiftTestFlow<NSArray>(values: lists)))`.
 */
class SwiftTestFlow<T>(values: List<T>) : Flow<T> by values.asFlow()

/**
 * Like [SwiftTestFlow], but after emitting [values] it fails with an [IllegalStateException]
 * instead of completing, standing in for a failing repository flow (e.g. Room's).
 */
class SwiftFailingTestFlow<T>(values: List<T>) : Flow<T> by flow({
    emitAll(values.asFlow())
    error("SwiftFailingTestFlow failure")
})

/**
 * A [CoroutineScope] with the same context production gives `TrackingSessionManager` on
 * both platforms (`SupervisorJob() + Dispatchers.Default`, see CommonTrackingModule), for
 * constructing it in Swift tests. Call [cancel] when the test ends.
 */
class SwiftTestScope : CoroutineScope {
    /** For a use case that production gives the default dispatcher: Swift cannot name `Dispatchers`. */
    val dispatcher: CoroutineDispatcher = Dispatchers.Default

    override val coroutineContext: CoroutineContext = SupervisorJob() + dispatcher

    fun cancel() {
        coroutineContext.cancel()
    }
}

/**
 * Builds the boxed `kotlin.Result` a Swift fake returns from a Kotlin `suspend` method
 * declared as returning `Result<T>` (SKIE shows it to Swift as `async throws -> Any?`),
 * e.g. `SwiftTestResult.shared.failure(exception: RouteErrorMissingLocationPermission())`.
 *
 * The return type is `Any?` on purpose: it forces Kotlin to box the `Result` value class,
 * which is the representation the calling Kotlin code casts back to.
 */
object SwiftTestResult {
    fun success(value: Any?): Any? = Result.success(value)

    /** A failed `Result`; `getOrThrow()` on it rethrows [exception]. */
    fun failure(exception: Throwable): Any? = Result.failure<Any?>(exception)
}

/**
 * Real repositories for the Swift tests that need one: the production framework does not export
 * the `data` module, so Swift cannot construct them.
 */
object SwiftTestRepositories {
    /**
     * The real `UserProfileRepositoryImpl` on the app's `NSUserDefaults` storage (key `user_profile`),
     * running on `Dispatchers.Default`. A Swift fake cannot throw the typed
     * `StoredUserProfileUnreadableException` (SKIE wraps what a Swift class throws), so a test that
     * needs a stored profile that cannot be decoded writes a broken string into `NSUserDefaults` and
     * reads it through this repository.
     */
    fun userProfileRepositoryOnUserDefaults(): UserProfileRepository =
        UserProfileRepositoryImpl(KeyValueStorage(), Dispatchers.Default)
}
