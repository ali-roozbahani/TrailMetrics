package dev.roozbahani.trailmetrics.uitest

import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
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

    /** The planned route of [plannedSession]: a loop of 2.4 km. */
    private val plannedSessionRoute = listOf(
        Coordinates(52.5125, 13.3470),
        Coordinates(52.5131, 13.3502),
        Coordinates(52.5136, 13.3535),
        Coordinates(52.5141, 13.3568),
        Coordinates(52.5143, 13.3596),
        Coordinates(52.5129, 13.3608),
        Coordinates(52.5112, 13.3612),
        Coordinates(52.5101, 13.3588),
        Coordinates(52.5097, 13.3560),
        Coordinates(52.5099, 13.3530),
        Coordinates(52.5105, 13.3505),
        Coordinates(52.5113, 13.3486),
        Coordinates(52.5120, 13.3475),
        Coordinates(52.5125, 13.3470)
    )

    /** 1.8 km of [plannedSessionRoute], up to 50 m beside it, so that a map shows both lines. */
    private val plannedSessionPath = listOf(
        Coordinates(52.51250, 13.34700),
        Coordinates(52.51278, 13.34872),
        Coordinates(52.51299, 13.35063),
        Coordinates(52.51316, 13.35222),
        Coordinates(52.51344, 13.35360),
        Coordinates(52.51379, 13.35513),
        Coordinates(52.51410, 13.35680),
        Coordinates(52.51409, 13.35801),
        Coordinates(52.51402, 13.35899),
        Coordinates(52.51338, 13.35940),
        Coordinates(52.51283, 13.36030),
        Coordinates(52.51205, 13.36087),
        Coordinates(52.51120, 13.36120),
        Coordinates(52.51073, 13.35967),
        Coordinates(52.51033, 13.35828),
        Coordinates(52.51017, 13.35702),
        Coordinates(52.50986, 13.35590),
        Coordinates(52.50984, 13.35450),
        Coordinates(52.50990, 13.35300),
        Coordinates(52.50995, 13.35275)
    )

    /** The Paused run of [UiTestScenario.RestoredPlannedSession]: 1.8 km in 10:53, 9.9 km/h. */
    val plannedSession = StoredTrackingSession(
        state = TrackingState.Paused(
            TrackingMetrics(
                elapsedMillis = 653_000L,
                lastUpdateElapsedRealtimeMillis = 653_000L,
                distanceMeters = 1_796.4,
                path = plannedSessionPath
            )
        ),
        activityType = ActivityType.Running,
        startedAtEpochMillis = PAUSED_SESSION_STARTED_AT_EPOCH_MILLIS,
        plannedRoute = plannedSessionRoute
    )

    private val plannedSessionAhead = Coordinates(52.51002, 13.35245)

    /**
     * The fixes of the first and of the second Resume of [plannedSession]: 22 m on, and then the 460 m to 10 m before
     * the route's end. They come at once, which on top of 10:53 is still a believable average (12.5 km/h).
     */
    val plannedSessionFixes: List<List<LocationUpdate.Success>> = listOf(
        listOf(plannedSessionPath.last(), Coordinates(52.50998, 13.35260), plannedSessionAhead).map(::stepAtOnce),
        (listOf(plannedSessionAhead) + plannedSessionRoute.subList(10, 13) + Coordinates(52.51242, 13.34708)).map {
            // Further apart than any accuracy explains: with one, they would be impossible jumps.
            stepAtOnce(it).copy(accuracyMeters = null)
        }
    )

    /** The fixes of the first Resume of [plannedSession] when it leaves its route to the north, up to 80 m from it. */
    val plannedSessionFixesOffRoute: List<List<LocationUpdate.Success>> = listOf(
        listOf(
            plannedSessionPath.last(),
            Coordinates(52.50999, 13.35260),
            Coordinates(52.51013, 13.35255),
            Coordinates(52.51028, 13.35248),
            Coordinates(52.51043, 13.35241),
            Coordinates(52.51058, 13.35234),
            Coordinates(52.51066, 13.35212),
            Coordinates(52.51074, 13.35190)
        ).map(::stepAtOnce)
    )

    /**
     * A fix whose speed the card shows, and which is recorded without time since the one before when it is 10 to 20 m
     * from it: the session takes what is further than the accuracy for a jump and what is nearer than half of it for
     * noise.
     */
    private fun stepAtOnce(coordinates: Coordinates) = LocationUpdate.Success(
        coordinates = coordinates,
        speedMetersPerSecond = PLANNED_SESSION_SPEED_METERS_PER_SECOND,
        accuracyMeters = 20f
    )

    private const val PLANNED_SESSION_SPEED_METERS_PER_SECOND = 2.8f
}
