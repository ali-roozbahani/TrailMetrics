package dev.roozbahani.trailmetrics.data.local.database

import dev.roozbahani.trailmetrics.data.local.repository.TrackingSessionStoreImpl
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.tracking.StoredTrackingSession
import dev.roozbahani.trailmetrics.domain.util.Clock
import dev.roozbahani.trailmetrics.domain.util.Logger
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.IO
import kotlinx.coroutines.test.runTest
import platform.Foundation.NSFileManager
import platform.Foundation.NSNumber
import platform.Foundation.NSTemporaryDirectory
import platform.Foundation.NSURL
import platform.Foundation.NSURLIsExcludedFromBackupKey
import platform.Foundation.NSUUID
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** Which database files are excluded from backup, and when; the flag is read back from the files themselves. */
@OptIn(ExperimentalForeignApi::class) // createDirectoryAtPath and resourceValuesForKeys take an NSError pointer
class DatabaseBackupExclusionIosTest {

    private val fileManager = NSFileManager.defaultManager
    private lateinit var directory: String
    private lateinit var path: String
    private val logged = mutableListOf<String>()
    private val logger = object : Logger {
        override fun debug(tag: String, message: String) {
            logged += message
        }

        override fun error(tag: String, message: String) {
            logged += message
        }
    }

    @BeforeTest
    fun setup() {
        directory = NSTemporaryDirectory().trimEnd('/') + "/trailmetrics-backup-" + NSUUID().UUIDString
        path = "$directory/$DATABASE_FILE_NAME"
        val isCreated = fileManager.createDirectoryAtPath(
            path = directory,
            withIntermediateDirectories = true,
            attributes = null,
            error = null
        )
        check(isCreated) { "could not create $directory" }
    }

    @AfterTest
    fun teardown() {
        fileManager.removeItemAtPath(directory, error = null)
    }

    @Test
    fun `opening the database through the app's builder excludes the database and its WAL files from backup`() =
        runTest {
            val database = getRoomDatabase(databaseBuilderAt(path, logger), Dispatchers.IO)
            try {
                store(database).save(session())

                assertTrue(isExcludedFromBackup(path), "database file")
                assertTrue(isExcludedFromBackup("$path-wal"), "-wal")
                assertTrue(isExcludedFromBackup("$path-shm"), "-shm")
            } finally {
                database.close()
            }
            assertEquals(emptyList(), logged)
        }

    @Test
    fun `a new file is included in backup until it is excluded`() {
        check(fileManager.createFileAtPath(path, contents = null, attributes = null))

        assertFalse(isExcludedFromBackup(path))
    }

    @Test
    fun `only the companion files that exist are excluded`() {
        val excluded = mutableListOf<String>()
        val existing = setOf(path, "$path-journal")

        applyDatabaseBackupExclusion(path, { file -> excluded += file; null }) { it in existing }

        assertEquals(listOf(path, "$path-journal"), excluded)
    }

    @Test
    fun `a failing file is logged by its file name and the session is still saved`() = runTest {
        val failingSetter = BackupExclusionSetter { file -> if (file == "$path-wal") "refused" else null }
        val database = getRoomDatabase(
            databaseBuilderAt(path, logger, backupExclusionSetter = failingSetter),
            Dispatchers.IO
        )
        try {
            val store = store(database)
            store.save(session())

            assertEquals(session().state, store.load()?.state)
        } finally {
            database.close()
        }

        assertEquals(listOf("Excluding the database from backup failed: $DATABASE_FILE_NAME-wal: refused"), logged)
    }

    /** A new URL for each read: an `NSURL` caches the resource values it has read. */
    private fun isExcludedFromBackup(file: String): Boolean {
        val values = NSURL.fileURLWithPath(file).resourceValuesForKeys(listOf(NSURLIsExcludedFromBackupKey), null)
        return (values?.get(NSURLIsExcludedFromBackupKey) as? NSNumber)?.boolValue == true
    }

    private fun store(database: TrailMetricsDatabase) = TrackingSessionStoreImpl(
        database.trackingSessionDao(),
        database.trackingSessionPlanDao(),
        RoomWriteTransaction(database),
        clock,
        Dispatchers.IO
    )

    private val clock = object : Clock {
        override fun nowMillis(): Long = 1_000L
        override fun elapsedRealtimeMillis(): Long = 0L
    }

    private fun session() = StoredTrackingSession(
        state = TrackingState.Tracking(
            TrackingMetrics(
                elapsedMillis = 1_000L,
                lastUpdateElapsedRealtimeMillis = 1_000L,
                distanceMeters = 10.0,
                path = listOf(Coordinates(51.336, 12.388), Coordinates(51.337, 12.389))
            )
        ),
        activityType = null,
        startedAtEpochMillis = 1_000L
    )
}
