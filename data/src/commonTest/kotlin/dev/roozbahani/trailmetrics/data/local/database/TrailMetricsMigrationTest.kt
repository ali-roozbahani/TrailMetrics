@file:OptIn(ExperimentalCoroutinesApi::class) // the test dispatchers have no stable replacement

package dev.roozbahani.trailmetrics.data.local.database

import androidx.sqlite.SQLiteDriver
import dev.roozbahani.trailmetrics.data.local.dao.ActivityDao
import dev.roozbahani.trailmetrics.data.local.entity.ActivityEntity
import dev.roozbahani.trailmetrics.data.local.entity.ActivitySummaryRow
import dev.roozbahani.trailmetrics.data.local.entity.RouteDraftEntity
import dev.roozbahani.trailmetrics.data.local.entity.TrackingSessionEntity
import dev.roozbahani.trailmetrics.data.local.entity.TrackingSessionPointEntity
import dev.roozbahani.trailmetrics.data.local.mapper.toDomain
import dev.roozbahani.trailmetrics.data.local.repository.RouteDraftStoreImpl
import dev.roozbahani.trailmetrics.data.local.repository.TrackingSessionStoreImpl
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.RoutePoint
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.route.StoredRouteDraft
import dev.roozbahani.trailmetrics.domain.tracking.StoredTrackingSession
import dev.roozbahani.trailmetrics.domain.util.Clock
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runTest
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertNull

/**
 * Migration harness. Each case writes a database file at an old version outside Room (a
 * [FrozenDatabaseVersion]), opens it through the app's builder pipeline and migration list
 * ([appMigrations]), and asserts every field of every row at the current version.
 *
 * Each platform subclass supplies the drivers and the file location: Android host tests use the
 * platform SQLite through Robolectric (the app's bundled driver has no host library), iOS uses
 * the app's bundled driver through the app's own `getRoomDatabase`.
 *
 * A migration M to N adds the fixture of version M to [frozenDatabaseVersions] if it is missing,
 * and one case named for `MIGRATION_M_N` that opens that fixture and asserts every row,
 * including the values the migration gives the new or changed columns.
 */
abstract class TrailMetricsMigrationTest {

    /** Writes the frozen fixtures: the platform's plain SQLite, without Room. */
    protected abstract val fixtureDriver: SQLiteDriver

    /** Creates an empty directory for this test's database file and returns its path. */
    protected abstract fun createDatabaseDirectory(): String

    /** Opens the database at [path] through the app's builder pipeline and migration list. */
    protected abstract fun openWithAppPipeline(path: String): TrailMetricsDatabase

    /** Removes the directory from [createDatabaseDirectory] with everything in it. */
    protected abstract fun deleteDatabaseDirectory(directory: String)

    private lateinit var directory: String
    private lateinit var databasePath: String

    @BeforeTest
    fun createDirectory() {
        directory = createDatabaseDirectory()
        databasePath = "$directory/$DATABASE_FILE_NAME"
    }

    @AfterTest
    fun deleteDirectory() {
        deleteDatabaseDirectory(directory)
    }

    @Test
    fun `the app's migrations lead from version 1 to the current version without a gap`() {
        val reached = appMigrations.sortedBy { it.startVersion }.fold(1) { version, migration ->
            assertEquals(version, migration.startVersion, "no migration starts at version $version")
            migration.endVersion
        }
        assertEquals(CURRENT_DATABASE_VERSION, reached)
    }

    @Test
    fun `MIGRATION_1_2 keeps every row and stores user_version 2`() = runTest {
        val rows = openAndReadAll(databaseVersion1)

        assertEquals(version1RowsAtCurrentVersion, rows)
        assertEquals(CURRENT_DATABASE_VERSION, storedUserVersion())
    }

    @Test
    fun `MIGRATION_1_2 adds the empty session tables the store can write and read`() = runTest {
        databaseVersion1.writeTo(fixtureDriver, databasePath)
        val database = openWithAppPipeline(databasePath)
        try {
            val dao = database.trackingSessionDao()
            assertNull(dao.getSession())
            assertEquals(0, dao.countPoints())

            val state = TrackingState.Paused(
                TrackingMetrics(
                    elapsedMillis = 5_000,
                    lastUpdateElapsedRealtimeMillis = 7_000,
                    distanceMeters = 12.5,
                    path = listOf(Coordinates(1.0, 2.0), Coordinates(3.0, 4.0)),
                    currentSpeedMetersPerSecond = null
                )
            )
            val store = TrackingSessionStoreImpl(
                dao,
                database.trackingSessionPlanDao(),
                RoomWriteTransaction(database),
                FixedClock,
                UnconfinedTestDispatcher()
            )
            val session = StoredTrackingSession(state, ActivityType.Running, 1_700_299_000_000)
            store.save(session)
            assertEquals(session, store.load())
        } finally {
            database.close()
        }
    }

    @Test
    fun `MIGRATION_2_3 keeps the activity and the session and gives the session no type or start time`() = runTest {
        databaseVersion2.writeTo(fixtureDriver, databasePath)
        val database = openWithAppPipeline(databasePath)
        try {
            assertEquals(version2Activity, database.activityDao().getById(version2Activity.id))
            val dao = database.trackingSessionDao()
            assertEquals(
                TrackingSessionEntity(
                    id = 1,
                    stateKind = "Paused",
                    elapsedMillis = 754_000,
                    lastUpdateElapsedRealtimeMillis = 9_100_000,
                    distanceMeters = 1843.75,
                    currentSpeedMetersPerSecond = 2.25f,
                    savedAtEpochMillis = 1_700_600_000_000,
                    activityType = null,
                    startedAtEpochMillis = null,
                ),
                dao.getSession()
            )
            assertEquals(
                listOf(
                    TrackingSessionPointEntity(1, 0, 48.2082, 16.3738),
                    TrackingSessionPointEntity(1, 1, 48.209, 16.375),
                ),
                dao.getPoints()
            )

            val store = TrackingSessionStoreImpl(
                dao,
                database.trackingSessionPlanDao(),
                RoomWriteTransaction(database),
                FixedClock,
                UnconfinedTestDispatcher()
            )
            val loaded = store.load()
            assertEquals(null, loaded?.activityType)
            assertEquals(null, loaded?.startedAtEpochMillis)
            val resumed = StoredTrackingSession(checkNotNull(loaded).state, ActivityType.Walking, 1_700_599_000_000)
            store.save(resumed)
            assertEquals(resumed, store.load())
        } finally {
            database.close()
        }
        assertEquals(CURRENT_DATABASE_VERSION, storedUserVersion())
    }

    @Test
    fun `MIGRATION_3_4 keeps the activity and the session and adds an empty route draft table the store can use`() =
        runTest {
            databaseVersion3.writeTo(fixtureDriver, databasePath)
            val database = openWithAppPipeline(databasePath)
            try {
                assertEquals(listOf(version3Activity), database.activityDao().allRows())
                assertEquals(version3Activity, database.activityDao().getById(version3Activity.id))
                val sessionDao = database.trackingSessionDao()
                assertEquals(
                    TrackingSessionEntity(
                        id = 1,
                        stateKind = "Tracking",
                        elapsedMillis = 120_000,
                        lastUpdateElapsedRealtimeMillis = 9_500_000,
                        distanceMeters = 210.5,
                        currentSpeedMetersPerSecond = null,
                        savedAtEpochMillis = 1_700_800_000_000,
                        activityType = "Walking",
                        startedAtEpochMillis = 1_700_799_880_000,
                    ),
                    sessionDao.getSession()
                )
                assertEquals(listOf(TrackingSessionPointEntity(1, 0, 47.3769, 8.5417)), sessionDao.getPoints())

                val draftDao = database.routeDraftDao()
                assertNull(draftDao.get())
                val store = RouteDraftStoreImpl(draftDao, UnconfinedTestDispatcher())
                val draft = StoredRouteDraft(
                    startPoint = Coordinates(47.3769, 8.5417),
                    waypoints = listOf(RoutePoint(Coordinates(47.38, 8.55), 0)),
                    generatedRoute = null,
                    activityType = ActivityType.Cycling
                )
                store.save(draft)
                assertEquals(draft, store.load())
            } finally {
                database.close()
            }
            assertEquals(CURRENT_DATABASE_VERSION, storedUserVersion())
        }

    @Test
    fun `MIGRATION_4_5 keeps every row and adds an empty plan table the store can use`() =
        runTest {
            databaseVersion4.writeTo(fixtureDriver, databasePath)
            val database = openWithAppPipeline(databasePath)
            try {
                assertEquals(listOf(version4Activity), database.activityDao().allRows())
                val sessionDao = database.trackingSessionDao()
                assertEquals(
                    TrackingSessionEntity(
                        id = 1,
                        stateKind = "Paused",
                        elapsedMillis = 600_000,
                        lastUpdateElapsedRealtimeMillis = 9_800_000,
                        distanceMeters = 512.25,
                        currentSpeedMetersPerSecond = 1.75f,
                        savedAtEpochMillis = 1_701_000_000_000,
                        activityType = "Cycling",
                        startedAtEpochMillis = 1_700_999_400_000,
                    ),
                    sessionDao.getSession()
                )
                assertEquals(
                    listOf(
                        TrackingSessionPointEntity(1, 0, 38.7223, -9.1393),
                        TrackingSessionPointEntity(1, 1, 38.7225, -9.139),
                    ),
                    sessionDao.getPoints()
                )
                assertEquals(
                    RouteDraftEntity(
                        id = 1,
                        startLatitude = 38.7223,
                        startLongitude = -9.1393,
                        waypoints = listOf(Coordinates(38.73, -9.14)),
                        generatedRoutePoints = listOf(Coordinates(38.7223, -9.1393), Coordinates(38.73, -9.14)),
                        generatedRouteDistanceMeters = 1534.5,
                        activityType = ActivityType.Cycling,
                    ),
                    database.routeDraftDao().get()
                )

                // The stored session has no plan; the store reads it as empty and then keeps one.
                assertEquals(0, database.trackingSessionPlanDao().count())
                val store = TrackingSessionStoreImpl(
                    sessionDao,
                    database.trackingSessionPlanDao(),
                    RoomWriteTransaction(database),
                    FixedClock,
                    UnconfinedTestDispatcher()
                )
                val stored = checkNotNull(store.load())
                assertEquals(emptyList(), stored.plannedRoute)
                val plan = listOf(Coordinates(38.7223, -9.1393), Coordinates(38.73, -9.14), Coordinates(38.74, -9.15))
                val withPlan = stored.copy(plannedRoute = plan)
                store.save(withPlan)
                assertEquals(withPlan, store.load())
            } finally {
                database.close()
            }
            assertEquals(CURRENT_DATABASE_VERSION, storedUserVersion())
        }

    @Test
    fun `MIGRATION_5_6 keeps every row and gives every activity and the stored session one segment`() =
        runTest {
            databaseVersion5.writeTo(fixtureDriver, databasePath)
            val database = openWithAppPipeline(databasePath)
            try {
                val activityDao = database.activityDao()
                val activities = activityDao.allRows()
                assertEquals(version5ActivitiesAtVersion6, activities)
                activities.forEach { assertEquals(it, activityDao.getById(it.id)) }
                val records = activities.map { it.toDomain() }
                assertEquals(
                    listOf(emptyList(), listOf(version5ActivityPath)),
                    records.map { it.actualPathSegments }
                )

                val sessionDao = database.trackingSessionDao()
                assertEquals(
                    TrackingSessionEntity(
                        id = 1,
                        stateKind = "Paused",
                        elapsedMillis = 900_000,
                        lastUpdateElapsedRealtimeMillis = 12_800_000,
                        distanceMeters = 812.5,
                        currentSpeedMetersPerSecond = 2.25f,
                        savedAtEpochMillis = 1_701_300_000_000,
                        activityType = "Walking",
                        startedAtEpochMillis = 1_701_299_100_000,
                        pathSegmentStarts = emptyList(),
                    ),
                    sessionDao.getSession()
                )
                assertEquals(
                    version5SessionPath.mapIndexed { index, point ->
                        TrackingSessionPointEntity(1, index, point.latitude, point.longitude)
                    },
                    sessionDao.getPoints()
                )
                assertEquals(
                    RouteDraftEntity(
                        id = 1,
                        startLatitude = 59.3293,
                        startLongitude = 18.0686,
                        waypoints = emptyList(),
                        generatedRoutePoints = null,
                        generatedRouteDistanceMeters = null,
                        activityType = ActivityType.Walking,
                    ),
                    database.routeDraftDao().get()
                )

                assertVersion5SessionIsOneSegmentAndKeepsTwo(database)
            } finally {
                database.close()
            }
            assertEquals(CURRENT_DATABASE_VERSION, storedUserVersion())
        }

    /**
     * The stored session of databaseVersion5, migrated, loads through the store as one segment with its plan, and
     * keeps two segments once saved with them.
     */
    private suspend fun assertVersion5SessionIsOneSegmentAndKeepsTwo(database: TrailMetricsDatabase) {
        val store = TrackingSessionStoreImpl(
            database.trackingSessionDao(),
            database.trackingSessionPlanDao(),
            RoomWriteTransaction(database),
            FixedClock,
            UnconfinedTestDispatcher()
        )
        val stored = checkNotNull(store.load())
        val paused = assertIs<TrackingState.Paused>(stored.state)
        assertEquals(listOf(version5SessionPath), paused.metrics.pathSegments)
        assertEquals(listOf(Coordinates(59.3293, 18.0686), Coordinates(59.34, 18.07)), stored.plannedRoute)
        val resumedPoint = Coordinates(59.335, 18.075)
        val withTwoSegments = stored.copy(
            state = TrackingState.Paused(
                paused.metrics.copy(path = version5SessionPath + resumedPoint, pathSegmentStarts = listOf(3))
            )
        )
        store.save(withTwoSegments)
        val reloaded = assertIs<TrackingState.Paused>(checkNotNull(store.load()).state)
        assertEquals(listOf(version5SessionPath, listOf(resumedPoint)), reloaded.metrics.pathSegments)
    }

    @Test
    fun `MIGRATION_6_7 keeps every row and indexes the start time the list sorts by`() = runTest {
        databaseVersion6.writeTo(fixtureDriver, databasePath)
        val database = openWithAppPipeline(databasePath)
        try {
            val activityDao = database.activityDao()
            assertEquals(version6ActivitiesAtVersion7, activityDao.allRows())
            assertEquals(
                version6ActivitiesAtVersion7.map {
                    ActivitySummaryRow(
                        it.id, it.activityType, it.startedAtEpochMillis, it.distanceMeters, it.durationMillis,
                        it.calories, it.snapshotFilePath
                    )
                },
                activityDao.observeSummaries().first()
            )

            val sessionDao = database.trackingSessionDao()
            assertEquals(
                TrackingSessionEntity(
                    id = 1,
                    stateKind = "Paused",
                    elapsedMillis = 900_000,
                    lastUpdateElapsedRealtimeMillis = 12_800_000,
                    distanceMeters = 812.5,
                    currentSpeedMetersPerSecond = 2.25f,
                    savedAtEpochMillis = 1_701_400_000_000,
                    activityType = "Walking",
                    startedAtEpochMillis = 1_701_399_100_000,
                    pathSegmentStarts = listOf(2),
                ),
                sessionDao.getSession()
            )
            assertEquals(
                listOf(
                    TrackingSessionPointEntity(1, 0, 59.3293, 18.0686),
                    TrackingSessionPointEntity(1, 1, 59.3299, 18.069),
                    TrackingSessionPointEntity(1, 2, 59.34, 18.07),
                ),
                sessionDao.getPoints()
            )
            assertEquals(
                RouteDraftEntity(
                    id = 1,
                    startLatitude = 59.3293,
                    startLongitude = 18.0686,
                    waypoints = emptyList(),
                    generatedRoutePoints = null,
                    generatedRouteDistanceMeters = null,
                    activityType = ActivityType.Running,
                ),
                database.routeDraftDao().get()
            )
        } finally {
            database.close()
        }
        assertEquals(CURRENT_DATABASE_VERSION, storedUserVersion())
        assertEquals(listOf("index_tbl_activities_startedAtEpochMillis"), activityIndexNames())
    }

    /**
     * Every activity row, newest start first: the ids through the list query, each row then read whole by id, as
     * the list query reads no path.
     */
    private suspend fun ActivityDao.allRows(): List<ActivityEntity> =
        observeSummaries().first().map { assertNotNull(getById(it.id)) }

    /** The names of the indexes SQLite holds on `tbl_activities`, outside Room. */
    private fun activityIndexNames(): List<String> {
        val connection = fixtureDriver.open(databasePath)
        try {
            val statement = connection.prepare(
                "SELECT name FROM sqlite_master WHERE type = 'index' AND tbl_name = 'tbl_activities' " +
                    "AND sql IS NOT NULL ORDER BY name"
            )
            try {
                val names = mutableListOf<String>()
                while (statement.step()) names += statement.getText(0)
                return names
            } finally {
                statement.close()
            }
        } finally {
            connection.close()
        }
    }

    /**
     * Writes [fixture] to the file, opens it through the app's pipeline (which runs the app's
     * migrations), and returns every row through the DAO, newest first, each also read by id.
     */
    private suspend fun openAndReadAll(fixture: FrozenDatabaseVersion): List<ActivityEntity> {
        fixture.writeTo(fixtureDriver, databasePath)
        val database = openWithAppPipeline(databasePath)
        try {
            val dao = database.activityDao()
            val rows = dao.allRows()
            rows.forEach { assertEquals(it, dao.getById(it.id)) }
            return rows
        } finally {
            database.close()
        }
    }

    private object FixedClock : Clock {
        override fun nowMillis(): Long = 1_700_300_000_000
        override fun elapsedRealtimeMillis(): Long = 0L
    }

    private fun storedUserVersion(): Int {
        val connection = fixtureDriver.open(databasePath)
        try {
            val statement = connection.prepare("PRAGMA user_version")
            try {
                statement.step()
                return statement.getInt(0)
            } finally {
                statement.close()
            }
        } finally {
            connection.close()
        }
    }

    // The activity rows of databaseVersion6 at version 7, newest start first: unchanged, the index adds no column.
    private val version6ActivitiesAtVersion7 = listOf(
        ActivityEntity(
            id = 5,
            activityType = ActivityType.Cycling,
            startedAtEpochMillis = 1_701_300_000_000,
            endedAtEpochMillis = 1_701_300_600_000,
            distanceMeters = 0.0,
            durationMillis = 600_000,
            averageSpeedMetersPerSecond = null,
            calories = null,
            plannedRoutePoints = emptyList(),
            actualPath = emptyList(),
            snapshotFilePath = null,
            actualPathSegmentStarts = emptyList(),
        ),
        ActivityEntity(
            id = 3,
            activityType = ActivityType.Running,
            startedAtEpochMillis = 1_701_100_000_000,
            endedAtEpochMillis = 1_701_101_800_000,
            distanceMeters = 5120.75,
            durationMillis = 1_800_000,
            averageSpeedMetersPerSecond = 2.5f,
            calories = 380.25,
            plannedRoutePoints = listOf(Coordinates(45.4642, 9.19)),
            actualPath = listOf(
                Coordinates(45.4642, 9.19),
                Coordinates(45.465, 9.191),
                Coordinates(45.47, 9.2),
                Coordinates(45.471, 9.201),
            ),
            snapshotFilePath = "/snapshots/activity-3.png",
            actualPathSegmentStarts = listOf(2),
        ),
        ActivityEntity(
            id = 4,
            activityType = ActivityType.Walking,
            startedAtEpochMillis = 1_701_000_000_000,
            endedAtEpochMillis = 1_701_000_900_000,
            distanceMeters = 1000.5,
            durationMillis = 900_000,
            averageSpeedMetersPerSecond = 1.1f,
            calories = null,
            plannedRoutePoints = emptyList(),
            actualPath = listOf(Coordinates(45.4642, 9.19), Coordinates(45.465, 9.191)),
            snapshotFilePath = "/snapshots/activity-4.png",
            actualPathSegmentStarts = emptyList(),
        ),
    )

    // The activity row of databaseVersion2 as the app reads it at the current version.
    private val version2Activity =
        ActivityEntity(
            id = 3,
            activityType = ActivityType.Cycling,
            startedAtEpochMillis = 1_700_500_000_000,
            endedAtEpochMillis = 1_700_503_600_000,
            distanceMeters = 20100.5,
            durationMillis = 3_600_000,
            averageSpeedMetersPerSecond = 5.5f,
            calories = 610.25,
            plannedRoutePoints = listOf(Coordinates(52.52, 13.405)),
            actualPath = listOf(Coordinates(52.52, 13.405), Coordinates(52.53, 13.41)),
            snapshotFilePath = "/snapshots/activity-3.png"
        )

    // The path of databaseVersion5's first activity, and of its stored session.
    private val version5ActivityPath =
        listOf(Coordinates(45.4642, 9.19), Coordinates(45.465, 9.191), Coordinates(45.466, 9.192))
    private val version5SessionPath =
        listOf(Coordinates(59.3293, 18.0686), Coordinates(59.3299, 18.069), Coordinates(59.3305, 18.0695))

    // The activity rows of databaseVersion5 as the app reads them at version 6, newest first: no segment starts.
    private val version5ActivitiesAtVersion6 = listOf(
        ActivityEntity(
            id = 8,
            activityType = ActivityType.Cycling,
            startedAtEpochMillis = 1_701_200_000_000,
            endedAtEpochMillis = 1_701_200_600_000,
            distanceMeters = 0.0,
            durationMillis = 600_000,
            averageSpeedMetersPerSecond = null,
            calories = null,
            plannedRoutePoints = emptyList(),
            actualPath = emptyList(),
            snapshotFilePath = null,
            actualPathSegmentStarts = emptyList(),
        ),
        ActivityEntity(
            id = 6,
            activityType = ActivityType.Running,
            startedAtEpochMillis = 1_701_100_000_000,
            endedAtEpochMillis = 1_701_101_800_000,
            distanceMeters = 5120.75,
            durationMillis = 1_800_000,
            averageSpeedMetersPerSecond = 2.5f,
            calories = 380.25,
            plannedRoutePoints = listOf(Coordinates(45.4642, 9.19)),
            actualPath = version5ActivityPath,
            snapshotFilePath = "/snapshots/activity-6.png",
            actualPathSegmentStarts = emptyList(),
        ),
    )

    // The activity row of databaseVersion4 as the app reads it at the current version.
    private val version4Activity =
        ActivityEntity(
            id = 5,
            activityType = ActivityType.Walking,
            startedAtEpochMillis = 1_700_900_000_000,
            endedAtEpochMillis = 1_700_903_600_000,
            distanceMeters = 4300.5,
            durationMillis = 3_600_000,
            averageSpeedMetersPerSecond = 1.25f,
            calories = 215.75,
            plannedRoutePoints = listOf(Coordinates(40.4168, -3.7038)),
            actualPath = listOf(Coordinates(40.4168, -3.7038), Coordinates(40.417, -3.704)),
            snapshotFilePath = "/snapshots/activity-5.png"
        )

    // The activity row of databaseVersion3 as the app reads it at the current version.
    private val version3Activity =
        ActivityEntity(
            id = 4,
            activityType = ActivityType.Running,
            startedAtEpochMillis = 1_700_700_000_000,
            endedAtEpochMillis = 1_700_707_200_000,
            distanceMeters = 8400.0,
            durationMillis = 7_200_000,
            averageSpeedMetersPerSecond = null,
            calories = null,
            plannedRoutePoints = emptyList(),
            actualPath = listOf(Coordinates(46.5197, 6.6323), Coordinates(46.52, 6.633)),
            snapshotFilePath = null
        )

    // The rows of databaseVersion1 as the app reads them at the current version, newest first.
    private val version1RowsAtCurrentVersion = listOf(
        ActivityEntity(
            id = 7,
            activityType = ActivityType.Walking,
            startedAtEpochMillis = 1_700_200_000_000,
            endedAtEpochMillis = 1_700_200_900_000,
            distanceMeters = 1100.25,
            durationMillis = 900_000,
            averageSpeedMetersPerSecond = 1.25f,
            calories = null,
            plannedRoutePoints = listOf(Coordinates(48.1374, 11.5755)),
            actualPath = emptyList(),
            snapshotFilePath = "/snapshots/activity-7.png",
        ),
        ActivityEntity(
            id = 2,
            activityType = ActivityType.Cycling,
            startedAtEpochMillis = 1_700_100_000_000,
            endedAtEpochMillis = 1_700_103_600_000,
            distanceMeters = 30250.0,
            durationMillis = 3_600_000,
            averageSpeedMetersPerSecond = null,
            calories = null,
            plannedRoutePoints = emptyList(),
            actualPath = listOf(Coordinates(-33.8688, 151.2093), Coordinates(-33.87, 151.21)),
            snapshotFilePath = null,
        ),
        ActivityEntity(
            id = 1,
            activityType = ActivityType.Running,
            startedAtEpochMillis = 1_700_000_000_000,
            endedAtEpochMillis = 1_700_001_800_000,
            distanceMeters = 5012.5,
            durationMillis = 1_800_000,
            averageSpeedMetersPerSecond = 2.75f,
            calories = 412.5,
            plannedRoutePoints = listOf(Coordinates(51.336, 12.388), Coordinates(51.337, 12.389)),
            actualPath = listOf(
                Coordinates(51.336, 12.388),
                Coordinates(51.3365, 12.3885),
                Coordinates(51.337, 12.389),
            ),
            snapshotFilePath = "/snapshots/activity-1.png",
        ),
    )
}
