package dev.roozbahani.trailmetrics.uitest

import dev.roozbahani.trailmetrics.data.common.SystemClock
import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.ActivitySummary
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.MapViewMode
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.ThemeMode
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.model.TravelMode
import dev.roozbahani.trailmetrics.domain.model.UserProfile
import dev.roozbahani.trailmetrics.domain.model.toSummary
import dev.roozbahani.trailmetrics.domain.repository.ActivityHistoryRepository
import dev.roozbahani.trailmetrics.domain.repository.CompassRepository
import dev.roozbahani.trailmetrics.domain.repository.DirectionsRepository
import dev.roozbahani.trailmetrics.domain.repository.LocationRepository
import dev.roozbahani.trailmetrics.domain.repository.MapViewModeRepository
import dev.roozbahani.trailmetrics.domain.repository.ThemeModeRepository
import dev.roozbahani.trailmetrics.domain.repository.UserProfileRepository
import dev.roozbahani.trailmetrics.domain.route.RouteDraftStore
import dev.roozbahani.trailmetrics.domain.route.StoredRouteDraft
import dev.roozbahani.trailmetrics.domain.tracking.StoredTrackingSession
import dev.roozbahani.trailmetrics.domain.tracking.TrackingServiceLauncher
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionStore
import dev.roozbahani.trailmetrics.domain.util.Clock
import dev.roozbahani.trailmetrics.domain.util.LocalTimeZone
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.cinterop.BetaInteropApi
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.FlowCollector
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.getAndUpdate
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.flow.updateAndGet
import platform.Foundation.NSApplicationSupportDirectory
import platform.Foundation.NSData
import platform.Foundation.NSFileManager
import platform.Foundation.NSURL
import platform.Foundation.NSUserDomainMask
import platform.Foundation.create
import platform.Foundation.writeToFile

/**
 * Reports [UiTestFixtures.start] as the current location. The update stream stays open like a
 * real GPS stream; when [walksRoute], it first emits one update per route point, in order, up to the second-to-last
 * one (the last point has the start's coordinates, which route progress cannot tell from index 0). With an [issue], it
 * emits [ISSUE_UPDATES] unavailable updates (a location issue) and records the issue in [controls], when and with which
 * fixes [UiTestLocationIssue] says. When [holdsWalkUntilRelease], the walk waits for
 * [UiTestControls.releaseHeldCalls] first (through the scenario's held call), so a test chooses when the route ends.
 * With [onlyFix], it emits that one fix. With [fixesPerCollection], the first collection emits the first list, the next
 * one the second, and a collection after the last list nothing. Fixes far apart that come at once say nothing of their
 * accuracy: with one, the session takes the second for an impossible jump and does not record it.
 */
internal class UiTestLocationRepository(
    private val walksRoute: Boolean,
    private val controls: UiTestControls,
    private val issue: UiTestLocationIssue? = null,
    private val holdsWalkUntilRelease: Boolean = false,
    private val onlyFix: Coordinates? = null,
    private val fixesPerCollection: List<List<Coordinates>>? = null
) : LocationRepository {
    private val collections = MutableStateFlow(0)

    override suspend fun getCurrentLocation(): Result<Coordinates> = Result.success(UiTestFixtures.start)

    override fun observeLocationUpdates(): Flow<LocationUpdate> = flow {
        val collection = collections.getAndUpdate { it + 1 }
        when (issue) {
            UiTestLocationIssue.AfterTheFirstFix -> {
                emit(fixAt(UiTestFixtures.route.points[1].coordinates))
                emitIssueOnceReleased()
                emit(fixAt(UiTestFixtures.route.points[2].coordinates, accuracyMeters = null))
            }
            UiTestLocationIssue.InsteadOfTheFirstFix ->
                if (collection == 0) {
                    emitIssueOnceReleased()
                } else {
                    emit(fixAt(UiTestFixtures.route.points[1].coordinates))
                }
            null -> Unit
        }
        onlyFix?.let { emit(fixAt(it)) }
        fixesPerCollection?.getOrNull(collection)?.forEach {
            emit(fixAt(it, UiTestFixtures.PLANNED_SESSION_SPEED_METERS_PER_SECOND))
        }
        if (walksRoute) {
            if (holdsWalkUntilRelease) controls.awaitReleaseIfHeld(UiTestHeldCall.Save)
            UiTestFixtures.route.points.dropLast(1).forEach { point ->
                emit(fixAt(point.coordinates, accuracyMeters = null))
            }
        }
        awaitCancellation()
    }

    private suspend fun FlowCollector<LocationUpdate>.emitIssueOnceReleased() {
        controls.awaitReleaseIfHeld(UiTestHeldCall.Save)
        repeat(ISSUE_UPDATES) { emit(LocationUpdate.Unavailable(RouteError.LocationUnavailable())) }
        controls.markLocationIssueReported()
    }

    private fun fixAt(
        coordinates: Coordinates,
        speedMetersPerSecond: Float = UiTestFixtures.WALK_SPEED_METERS_PER_SECOND,
        accuracyMeters: Float? = UiTestFixtures.WALK_ACCURACY_METERS
    ) = LocationUpdate.Success(
        coordinates = coordinates,
        speedMetersPerSecond = speedMetersPerSecond,
        accuracyMeters = accuracyMeters
    )

    private companion object {
        /** TrackingSessionManager reports a location issue after this many unavailable updates in a row. */
        const val ISSUE_UPDATES = 3
    }
}

/** Starts and stops nothing: no background location, no Live Activity. */
internal class UiTestTrackingServiceLauncher : TrackingServiceLauncher {
    override fun start() = Unit

    override fun stop() = Unit
}

/**
 * Returns [stored] (null for every scenario but the ones with a saved session), after the hold of the
 * scenario that holds the read, and keeps nothing else,
 * so no UI test opens the Room database through the session store. A save throws as [sessionStore] says.
 */
internal class UiTestTrackingSessionStore(
    private val controls: UiTestControls,
    private val stored: StoredTrackingSession? = null,
    private val sessionStore: UiTestSessionStore = UiTestSessionStore.Empty
) : TrackingSessionStore {
    private val hasSavedTracking = MutableStateFlow(false)

    override suspend fun save(session: StoredTrackingSession) {
        if (session.state is TrackingState.Tracking) hasSavedTracking.value = true
        val fails = when (sessionStore) {
            UiTestSessionStore.Empty, UiTestSessionStore.StoresPausedSession,
            UiTestSessionStore.StoresPlannedSession -> false
            UiTestSessionStore.StoresPausedSessionAndFailsAtStop ->
                hasSavedTracking.value && session.state is TrackingState.Paused
            UiTestSessionStore.FailsEverySave -> true
            UiTestSessionStore.FailsSavesAfterLocationIssue -> controls.hasReportedLocationIssue
            // A scenario on the production store never builds this fake (UiTestModule's sessionStoreOf).
            UiTestSessionStore.ProductionReplacedByPausedSession, UiTestSessionStore.ProductionAsStored,
            UiTestSessionStore.ProductionCleared -> false
        }
        check(!fails) { "UI test: the session store cannot write" }
    }

    override suspend fun load(): StoredTrackingSession? {
        controls.awaitReleaseIfHeld(UiTestHeldCall.Load)
        return stored
    }

    override suspend fun clear() = Unit
}

/** Keeps nothing, so every UI test starts with an empty plan and none opens the Room database. */
internal class UiTestRouteDraftStore : RouteDraftStore {
    override suspend fun save(draft: StoredRouteDraft) = Unit

    override suspend fun load(): StoredRouteDraft? = null

    override suspend fun clear() = Unit
}

/**
 * Ignores the waypoints and returns [UiTestFixtures.route], counting requests and completions; the first request
 * of a scenario with [UiTestScenario.firstDirectionsHasNoConnection] fails with [RouteError.NoConnection]. A scenario
 * with [UiTestScenario.directionsFollowPins] gets the route through the request's own points instead
 * ([UiTestFixtures.routeThroughPins]).
 */
internal class UiTestDirectionsRepository(
    private val scenario: UiTestScenario,
    private val controls: UiTestControls
) : DirectionsRepository {
    override suspend fun getClosedRoute(
        startPoint: Coordinates,
        waypoints: List<Coordinates>,
        travelMode: TravelMode
    ): Result<Route> {
        controls.countDirectionsRequest()
        controls.awaitReleaseIfHeld(UiTestHeldCall.Directions)
        controls.countDirectionsCompleted()
        if (scenario.firstDirectionsHasNoConnection && controls.directionsRequestCount == 1) {
            return Result.failure(RouteError.NoConnection(IllegalStateException("UI test: offline")))
        }
        if (scenario.directionsFollowPins) {
            return Result.success(UiTestFixtures.routeThroughPins(startPoint, waypoints))
        }
        return Result.success(UiTestFixtures.route)
    }
}

/**
 * Keeps the history in a [MutableStateFlow], so [observeActivities] reflects saves and deletes
 * at once. A save assigns the next id from a counter and appends the record; a delete removes
 * the record and counts even if the id is already gone, unless the scenario fails deletes. The first save of a scenario
 * with [UiTestScenario.firstSaveFails] throws and adds nothing.
 */
internal class UiTestActivityHistoryRepository(
    private val scenario: UiTestScenario,
    private val controls: UiTestControls
) : ActivityHistoryRepository {
    private val activities = MutableStateFlow(
        scenario.streakLastActiveDaysAgo?.let { UiTestFixtures.streakActivities(it) } ?: when {
            scenario.seedsSnapshot -> listOf(UiTestFixtures.seededActivityWithSnapshot)
            scenario.seedsTwoMonths -> UiTestFixtures.activitiesOverTwoMonths
            scenario.seedsHistory -> listOf(UiTestFixtures.seededActivity)
            else -> emptyList()
        }
    )
    private val isNextSaveFailing = MutableStateFlow(scenario.firstSaveFails)
    private val lastId = MutableStateFlow(activities.value.maxOfOrNull { it.id } ?: 0L)

    init {
        if (scenario.seedsSnapshot) writeSeededSnapshotFile()
        if (scenario.seedsTwoMonths) writeMapSnapshotFiles(UiTestFixtures.activitiesOverTwoMonths)
    }

    @Throws(Exception::class, CancellationException::class)
    override suspend fun saveActivity(activity: ActivityRecord): Long {
        controls.awaitReleaseIfHeld(UiTestHeldCall.Save)
        if (isNextSaveFailing.getAndUpdate { false }) throw UiTestSaveFailedException()
        val id = lastId.updateAndGet { it + 1 }
        activities.update { it + activity.copy(id = id) }
        controls.countSave()
        return id
    }

    override fun observeActivities(): Flow<List<ActivitySummary>> =
        activities.map { records -> records.map { it.toSummary() } }

    @Throws(Exception::class, CancellationException::class)
    override suspend fun getActivity(id: Long): ActivityRecord? = activities.value.firstOrNull { it.id == id }

    @Throws(Exception::class, CancellationException::class)
    override suspend fun deleteActivity(id: Long) {
        controls.awaitReleaseIfHeld(UiTestHeldCall.Delete)
        if (scenario.failsDelete) throw UiTestDeleteFailedException()
        activities.update { list -> list.filterNot { it.id == id } }
        controls.countDelete()
    }
}

/** Holds [initialProfile] from the start: a saved profile, so Start Tracking never asks for one, or none. */
internal class UiTestUserProfileRepository(initialProfile: UserProfile?) : UserProfileRepository {
    private val profile = MutableStateFlow(initialProfile)

    @Throws(Exception::class, CancellationException::class)
    override suspend fun getUserProfile(): UserProfile? = profile.value

    @Throws(Exception::class, CancellationException::class)
    override suspend fun saveUserProfile(userProfile: UserProfile) {
        profile.value = userProfile
    }
}

/**
 * Starts at [ThemeMode.System], already read, and keeps a chosen theme for this launch only. Storing [unstorableTheme]
 * throws and leaves the theme, as a failed write of the production repository does.
 */
internal class UiTestThemeModeRepository(private val unstorableTheme: ThemeMode? = null) : ThemeModeRepository {
    private val _themeMode = MutableStateFlow<ThemeMode?>(ThemeMode.System)
    override val themeMode: StateFlow<ThemeMode?> = _themeMode.asStateFlow()

    @Throws(Exception::class, CancellationException::class)
    override suspend fun setThemeMode(mode: ThemeMode) {
        if (mode == unstorableTheme) throw UiTestThemeWriteFailedException()
        _themeMode.value = mode
    }
}

/** Starts at [MapViewMode.TwoD], already read, and keeps a chosen view for this launch only. */
internal class UiTestMapViewModeRepository : MapViewModeRepository {
    private val _mapViewMode = MutableStateFlow<MapViewMode?>(MapViewMode.TwoD)
    override val mapViewMode: StateFlow<MapViewMode?> = _mapViewMode.asStateFlow()

    @Throws(Exception::class, CancellationException::class)
    override suspend fun setMapViewMode(mode: MapViewMode) {
        _mapViewMode.value = mode
    }
}

/** The failure of storing [UiTestScenario.unstorableTheme]. */
internal class UiTestThemeWriteFailedException :
    Exception("UI test scenario FailedThemeWrite: the theme was not stored")

/** The failure of the first save of a scenario with [UiTestScenario.firstSaveFails]. */
internal class UiTestSaveFailedException : Exception("UI test scenario FailedSavesAtStop: the activity was not saved")

/** The failure of every delete in [UiTestScenario.FailedDelete]. */
internal class UiTestDeleteFailedException : Exception("UI test scenario FailedDelete: delete failed")

/**
 * Writes the seeded snapshot ([UiTestFixtures.SEEDED_SNAPSHOT_PNG_BASE64]) as
 * [UiTestFixtures.SEEDED_SNAPSHOT_FILE_NAME] in the current Application Support directory, replacing an earlier
 * launch's file. A failure stops the launch: a scenario that cannot seed its file would make the UI test's red mean
 * nothing.
 */
@OptIn(BetaInteropApi::class) // NSData's base64 initializer
internal fun writeSeededSnapshotFile() {
    val encoded = UiTestFixtures.SEEDED_SNAPSHOT_PNG_BASE64
    val data = checkNotNull(NSData.create(base64EncodedString = encoded, options = 0u)) {
        "The seeded snapshot is not valid base64"
    }
    writeSnapshotFile(data, UiTestFixtures.SEEDED_SNAPSHOT_FILE_NAME)
}

/** Writes [UiTestMapImage] under the snapshot name of each of [activities] with one, as [writeSeededSnapshotFile]. */
internal fun writeMapSnapshotFiles(activities: List<ActivityRecord>) {
    val image = UiTestMapImage.png()
    activities.mapNotNull { it.snapshotFilePath }.forEach { fileName -> writeSnapshotFile(image, fileName) }
}

@OptIn(ExperimentalForeignApi::class) // createDirectoryAtPath takes the error out-parameter
private fun writeSnapshotFile(data: NSData, fileName: String) {
    val directory = (NSFileManager.defaultManager.URLsForDirectory(NSApplicationSupportDirectory, NSUserDomainMask)
        .firstOrNull() as? NSURL)?.path
    checkNotNull(directory) { "No Application Support directory for the seeded snapshot" }
    NSFileManager.defaultManager.createDirectoryAtPath(
        directory,
        withIntermediateDirectories = true,
        attributes = null,
        error = null
    )
    check(data.writeToFile("$directory/$fileName", atomically = true)) {
        "The seeded snapshot $fileName could not be written"
    }
}

/** The wall clock stands at [nowEpochMillis]; elapsed time is the real one. */
internal class UiTestFixedClock(private val nowEpochMillis: Long) : Clock by SystemClock() {
    override fun nowMillis(): Long = nowEpochMillis
}

internal object UiTestUtcTimeZone : LocalTimeZone {
    override fun utcOffsetMillisAt(epochMillis: Long): Long = 0L
}

/** A phone without a compass, as the simulator is: 3D turns with the direction of travel. */
internal class UiTestCompassRepository : CompassRepository {
    override fun observeHeading(near: Coordinates): Flow<Double?> = flowOf(null)
}
