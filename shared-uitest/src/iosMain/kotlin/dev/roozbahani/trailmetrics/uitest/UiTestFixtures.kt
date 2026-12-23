package dev.roozbahani.trailmetrics.uitest

import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.RoutePoint
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.model.UserProfile
import dev.roozbahani.trailmetrics.domain.tracking.StoredTrackingSession

/**
 * Fixed values every scenario's fakes return. No clock, no randomness: timestamps are constants
 * and activity ids come from a counter.
 */
internal object UiTestFixtures {
    /** The current location every scenario reports. */
    val start = Coordinates(latitude = 52.52, longitude = 13.405)

    /** About 2 km south of every seeded route. */
    val farFromEveryRoute = Coordinates(latitude = 52.496, longitude = 13.405)

    /** The saved user profile, so Start Tracking never asks for one. */
    val profile = UserProfile(weightKg = 70.0)

    /**
     * A small closed loop around [start], shaped like what `DirectionsRepositoryImpl` returns:
     * the decoded overview polyline from the start back to the start (coordinates at 1e-5
     * precision, `order` counting up from 0) and the summed leg distance.
     *
     * The second-to-last point is about 11 m from [start], so the walk (which stops there, see
     * `UiTestLocationRepository`) ends inside Tracking's 25 m completion radius and nearer to a
     * late route point than to the start: the first and last point share their coordinates, so a
     * location equal to them would resolve to index 0 when route progress jumps there at once.
     */
    val route = Route(
        points = listOf(
            Coordinates(52.52, 13.405),
            Coordinates(52.5209, 13.405),
            Coordinates(52.5218, 13.405),
            Coordinates(52.5218, 13.40648),
            Coordinates(52.5218, 13.40796),
            Coordinates(52.5209, 13.40796),
            Coordinates(52.52, 13.40796),
            Coordinates(52.52, 13.40517),
            Coordinates(52.52, 13.405)
        ).mapIndexed { index, coordinates -> RoutePoint(coordinates = coordinates, order = index) },
        distanceMeters = 800.0
    )

    /**
     * The length of [routeThroughPins]: "4.2 km" and, for Running at 10 km/h, "≈ 25 min", the values of
     * design/route/spec.md#route.routed.
     */
    const val ROUTE_THROUGH_PINS_DISTANCE_METERS = 4_200.0

    /**
     * The closed route of [UiTestScenario.RouteThroughPins]: [startPoint], the [waypoints] in order and [startPoint]
     * again, `order` counting up from 0, as `DirectionsRepositoryImpl` returns a loop, so the solid line joins the pins
     * the test placed (epic route-redesign D18). Its length is the fixed [ROUTE_THROUGH_PINS_DISTANCE_METERS].
     */
    fun routeThroughPins(startPoint: Coordinates, waypoints: List<Coordinates>): Route = Route(
        points = (listOf(startPoint) + waypoints + startPoint).mapIndexed { index, coordinates ->
            RoutePoint(coordinates = coordinates, order = index)
        },
        distanceMeters = ROUTE_THROUGH_PINS_DISTANCE_METERS
    )

    /** Id of the activity seeded in the scenarios that start with history. */
    const val SEEDED_ACTIVITY_ID = 1L

    private const val SEEDED_STARTED_AT_EPOCH_MILLIS = 1_760_000_000_000L
    private const val SEEDED_DURATION_MILLIS = 600_000L

    /** The one activity in a seeded history. */
    val seededActivity = ActivityRecord(
        id = SEEDED_ACTIVITY_ID,
        activityType = ActivityType.Running,
        startedAtEpochMillis = SEEDED_STARTED_AT_EPOCH_MILLIS,
        endedAtEpochMillis = SEEDED_STARTED_AT_EPOCH_MILLIS + SEEDED_DURATION_MILLIS,
        distanceMeters = route.distanceMeters,
        durationMillis = SEEDED_DURATION_MILLIS,
        averageSpeedMetersPerSecond = 1.33f,
        calories = 55.0,
        plannedRoutePoints = route.points.map { it.coordinates },
        actualPath = route.points.map { it.coordinates },
        snapshotFilePath = null
    )

    /** The seeded snapshot's file name in the Application Support directory ([UiTestScenario.HistoryWithSnapshot]). */
    const val SEEDED_SNAPSHOT_FILE_NAME = "uitest_history_snapshot.png"

    /**
     * The seeded activity's stored snapshot path: an absolute path in another app container, as a record saved
     * before a reinstall keeps it. Only its file name is resolved against the current Application Support directory
     * (`IosSnapshotFileDeleter.resolve`), so it shows the file [SEEDED_SNAPSHOT_FILE_NAME].
     */
    const val SEEDED_SNAPSHOT_STORED_PATH =
        "/var/mobile/Containers/Data/Application/00000000-0000-0000-0000-0000000000AA/Library/Application Support/" +
            SEEDED_SNAPSHOT_FILE_NAME

    /** The seeded activity of [UiTestScenario.HistoryWithSnapshot]: [seededActivity] with a stored snapshot path. */
    val seededActivityWithSnapshot = seededActivity.copy(snapshotFilePath = SEEDED_SNAPSHOT_STORED_PATH)

    /** A 24 by 16 pixel PNG of one green, the seeded snapshot's content. */
    const val SEEDED_SNAPSHOT_PNG_BASE64 =
        "iVBORw0KGgoAAAANSUhEUgAAABgAAAAQCAIAAACDRijCAAAAGklEQVR42mPQqzWiCmIYNWjUoFGDRg2iDAEA" +
            "ZtxLkNhn+AEAAAAASUVORK5CYII="

    /** The file of an activity's image in the Application Support directory ([UiTestScenario.HistoryOverTwoMonths]). */
    fun mapSnapshotFileName(activityId: Long): String = "uitest_history_map_$activityId.png"

    /** The planned route of the first of [activitiesOverTwoMonths]: about 1.5 km across, its corners off the path. */
    private val plannedOverTwoMonths = listOf(
        Coordinates(52.5200, 13.4050),
        Coordinates(52.5290, 13.4110),
        Coordinates(52.5270, 13.4230),
        Coordinates(52.5180, 13.4260),
        Coordinates(52.5140, 13.4140),
        Coordinates(52.5200, 13.4050)
    )

    /** The recorded path of each of [activitiesOverTwoMonths], cut in two segments by a Pause at [PAUSED_AT_INDEX]. */
    private val pathOverTwoMonths = listOf(
        Coordinates(52.5200, 13.4050),
        Coordinates(52.5240, 13.4060),
        Coordinates(52.5275, 13.4130),
        Coordinates(52.5265, 13.4200),
        Coordinates(52.5230, 13.4245),
        Coordinates(52.5185, 13.4235),
        Coordinates(52.5160, 13.4150),
        Coordinates(52.5190, 13.4070)
    )
    private const val PAUSED_AT_INDEX = 4

    /**
     * Newest first, the values of design/history/index.html, the times in UTC: Sun 20 Dec 09:14, Sat 12 Dec 14:02,
     * Fri 27 Nov 18:40 and Sun 15 Nov 2026 08:55. The third has no calories.
     */
    val activitiesOverTwoMonths = listOf(
        activityOverTwoMonths(
            id = 1L, startedAt = 1_797_758_040_000L, distanceMeters = 5_230.0, durationSeconds = 1_868L,
            calories = 412.0
        ).copy(plannedRoutePoints = plannedOverTwoMonths),
        activityOverTwoMonths(
            id = 2L, startedAt = 1_797_084_120_000L, distanceMeters = 21_400.0, durationSeconds = 3_891L,
            calories = 655.0
        ).copy(activityType = ActivityType.Cycling),
        activityOverTwoMonths(
            id = 3L, startedAt = 1_795_804_800_000L, distanceMeters = 2_810.0, durationSeconds = 2_302L,
            calories = null
        ).copy(activityType = ActivityType.Walking),
        activityOverTwoMonths(
            id = 4L, startedAt = 1_794_732_900_000L, distanceMeters = 7_020.0, durationSeconds = 2_650L,
            calories = 540.0
        ).copy(snapshotFilePath = null)
    )

    /** 2027-01-31 12:00 UTC: long enough after [activitiesOverTwoMonths] that Route shows no streak. */
    const val AFTER_TWO_MONTHS_EPOCH_MILLIS = 1_801_396_800_000L

    private const val MILLIS_PER_SECOND = 1_000L

    /** A run with an image and no planned route. */
    private fun activityOverTwoMonths(
        id: Long,
        startedAt: Long,
        distanceMeters: Double,
        durationSeconds: Long,
        calories: Double?
    ) = ActivityRecord(
        id = id,
        activityType = ActivityType.Running,
        startedAtEpochMillis = startedAt,
        endedAtEpochMillis = startedAt + durationSeconds * MILLIS_PER_SECOND,
        distanceMeters = distanceMeters,
        durationMillis = durationSeconds * MILLIS_PER_SECOND,
        averageSpeedMetersPerSecond = (distanceMeters / durationSeconds).toFloat(),
        calories = calories,
        plannedRoutePoints = emptyList(),
        actualPath = pathOverTwoMonths,
        snapshotFilePath = mapSnapshotFileName(id),
        actualPathSegmentStarts = listOf(PAUSED_AT_INDEX)
    )

    /** 2025-10-15 12:00 UTC: the wall clock of the streak scenarios. */
    const val STREAK_NOW_EPOCH_MILLIS = 1_760_529_600_000L

    private const val MILLIS_PER_DAY = 86_400_000L

    /** The days of the seeded chain, counted back from its last one: 5 active days with days off between them. */
    private val streakDaysBeforeLast = listOf(0, 2, 3, 8, 14)

    /** The history of a streak scenario: one activity on each day of the chain that ended [lastActiveDaysAgo]. */
    fun streakActivities(lastActiveDaysAgo: Int): List<ActivityRecord> =
        streakDaysBeforeLast.mapIndexed { index, days ->
            val startedAt = STREAK_NOW_EPOCH_MILLIS - (lastActiveDaysAgo + days) * MILLIS_PER_DAY
            seededActivity.copy(
                id = SEEDED_ACTIVITY_ID + index,
                startedAtEpochMillis = startedAt,
                endedAtEpochMillis = startedAt + SEEDED_DURATION_MILLIS
            )
        }

    /** Speed and accuracy of each walked location update (accurate enough to be used). */
    const val WALK_SPEED_METERS_PER_SECOND = 1.5f
    const val WALK_ACCURACY_METERS = 5f

    private const val PAUSED_SESSION_STARTED_AT_EPOCH_MILLIS = 1_760_100_000_000L
    private const val PAUSED_SESSION_ELAPSED_MILLIS = 300_000L
    private const val PAUSED_SESSION_DISTANCE_METERS = 400.0

    /** The Paused session stored in the scenario that restores one: the first three points of [route]. */
    val pausedSession = StoredTrackingSession(
        state = TrackingState.Paused(
            TrackingMetrics(
                elapsedMillis = PAUSED_SESSION_ELAPSED_MILLIS,
                lastUpdateElapsedRealtimeMillis = PAUSED_SESSION_ELAPSED_MILLIS,
                distanceMeters = PAUSED_SESSION_DISTANCE_METERS,
                path = route.points.take(3).map { it.coordinates }
            )
        ),
        activityType = ActivityType.Running,
        startedAtEpochMillis = PAUSED_SESSION_STARTED_AT_EPOCH_MILLIS
    )
}
