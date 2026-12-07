package dev.roozbahani.trailmetrics.data.local.database

import androidx.sqlite.SQLiteDriver
import androidx.sqlite.execSQL

/**
 * The `version` of `@Database` in [TrailMetricsDatabase]. A version bump changes it here too, in
 * the same change that adds `N.json`, `MIGRATION_M_N` and its harness case.
 */
internal const val CURRENT_DATABASE_VERSION = 7

/**
 * A database at an old version, written with plain SQL outside Room, the way Room itself wrote a
 * fresh database at that version: [schemaStatements] are the entities' `createSql` (table name
 * substituted) and the `setupQueries` of `data/schemas/.../<version>.json`, followed by
 * `PRAGMA user_version`. [rowStatements] insert rows in the stored form of that version, written
 * literally, never through the current converters.
 *
 * Frozen: a fixture never changes once its version has shipped. A version bump M to N adds the
 * fixture of version M here if it is missing, and a case for `MIGRATION_M_N` in
 * [TrailMetricsMigrationTest].
 */
internal class FrozenDatabaseVersion(
    val version: Int,
    val identityHash: String,
    val schemaStatements: List<String>,
    val rowStatements: List<String>,
) {
    fun writeTo(driver: SQLiteDriver, path: String) {
        val connection = driver.open(path)
        try {
            (schemaStatements + rowStatements).forEach { connection.execSQL(it) }
            connection.execSQL("PRAGMA user_version = $version")
        } finally {
            connection.close()
        }
    }
}

internal val databaseVersion1 = FrozenDatabaseVersion(
    version = 1,
    identityHash = "37e36675b03f9e9c12d81000dd6c1408",
    schemaStatements = listOf(
        "CREATE TABLE IF NOT EXISTS `tbl_activities` (`id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, " +
            "`activityType` TEXT NOT NULL, `startedAtEpochMillis` INTEGER NOT NULL, " +
            "`endedAtEpochMillis` INTEGER NOT NULL, `distanceMeters` REAL NOT NULL, " +
            "`durationMillis` INTEGER NOT NULL, `averageSpeedMetersPerSecond` REAL, `calories` REAL, " +
            "`plannedRoutePoints` TEXT NOT NULL, `actualPath` TEXT NOT NULL, `snapshotFilePath` TEXT)",
        "CREATE TABLE IF NOT EXISTS room_master_table (id INTEGER PRIMARY KEY,identity_hash TEXT)",
        "INSERT OR REPLACE INTO room_master_table (id,identity_hash) " +
            "VALUES(42, '37e36675b03f9e9c12d81000dd6c1408')",
    ),
    rowStatements = listOf(
        // Every optional column set, two non-empty coordinate lists.
        "INSERT INTO tbl_activities VALUES (1, 'Running', 1700000000000, 1700001800000, 5012.5, " +
            "1800000, 2.75, 412.5, " +
            "'[{\"latitude\":51.336,\"longitude\":12.388},{\"latitude\":51.337,\"longitude\":12.389}]', " +
            "'[{\"latitude\":51.336,\"longitude\":12.388},{\"latitude\":51.3365,\"longitude\":12.3885}," +
            "{\"latitude\":51.337,\"longitude\":12.389}]', " +
            "'/snapshots/activity-1.png')",
        // Every optional column null, an empty planned route.
        "INSERT INTO tbl_activities VALUES (2, 'Cycling', 1700100000000, 1700103600000, 30250.0, " +
            "3600000, NULL, NULL, '[]', " +
            "'[{\"latitude\":-33.8688,\"longitude\":151.2093},{\"latitude\":-33.87,\"longitude\":151.21}]', " +
            "NULL)",
        // A gap in the ids, mixed optional columns, an empty path.
        "INSERT INTO tbl_activities VALUES (7, 'Walking', 1700200000000, 1700200900000, 1100.25, " +
            "900000, 1.25, NULL, '[{\"latitude\":48.1374,\"longitude\":11.5755}]', '[]', " +
            "'/snapshots/activity-7.png')",
    ),
)

internal val databaseVersion2 = FrozenDatabaseVersion(
    version = 2,
    identityHash = "ff1fc035b8323f59ac62a35dfd1173f6",
    schemaStatements = listOf(
        "CREATE TABLE IF NOT EXISTS `tbl_activities` (`id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, " +
            "`activityType` TEXT NOT NULL, `startedAtEpochMillis` INTEGER NOT NULL, " +
            "`endedAtEpochMillis` INTEGER NOT NULL, `distanceMeters` REAL NOT NULL, " +
            "`durationMillis` INTEGER NOT NULL, `averageSpeedMetersPerSecond` REAL, `calories` REAL, " +
            "`plannedRoutePoints` TEXT NOT NULL, `actualPath` TEXT NOT NULL, `snapshotFilePath` TEXT)",
        "CREATE TABLE IF NOT EXISTS `tbl_tracking_session` (`id` INTEGER NOT NULL, " +
            "`stateKind` TEXT NOT NULL, `elapsedMillis` INTEGER NOT NULL, " +
            "`lastUpdateElapsedRealtimeMillis` INTEGER NOT NULL, `distanceMeters` REAL NOT NULL, " +
            "`currentSpeedMetersPerSecond` REAL, `savedAtEpochMillis` INTEGER NOT NULL, PRIMARY KEY(`id`))",
        "CREATE TABLE IF NOT EXISTS `tbl_tracking_session_points` (`sessionId` INTEGER NOT NULL, " +
            "`sequence` INTEGER NOT NULL, `latitude` REAL NOT NULL, `longitude` REAL NOT NULL, " +
            "PRIMARY KEY(`sessionId`, `sequence`))",
        "CREATE TABLE IF NOT EXISTS room_master_table (id INTEGER PRIMARY KEY,identity_hash TEXT)",
        "INSERT OR REPLACE INTO room_master_table (id,identity_hash) " +
            "VALUES(42, 'ff1fc035b8323f59ac62a35dfd1173f6')",
    ),
    rowStatements = listOf(
        // A saved activity with every optional column set.
        "INSERT INTO tbl_activities VALUES (3, 'Cycling', 1700500000000, 1700503600000, 20100.5, " +
            "3600000, 5.5, 610.25, '[{\"latitude\":52.52,\"longitude\":13.405}]', " +
            "'[{\"latitude\":52.52,\"longitude\":13.405},{\"latitude\":52.53,\"longitude\":13.41}]', " +
            "'/snapshots/activity-3.png')",
        // The in-progress session: paused, a speed set, a two-point path.
        "INSERT INTO tbl_tracking_session VALUES (1, 'Paused', 754000, 9100000, 1843.75, 2.25, 1700600000000)",
        "INSERT INTO tbl_tracking_session_points VALUES (1, 0, 48.2082, 16.3738)",
        "INSERT INTO tbl_tracking_session_points VALUES (1, 1, 48.209, 16.375)",
    ),
)

internal val databaseVersion3 = FrozenDatabaseVersion(
    version = 3,
    identityHash = "2243e8f2a2f53329380c1d06074d1aaf",
    schemaStatements = listOf(
        "CREATE TABLE IF NOT EXISTS `tbl_activities` (`id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, " +
            "`activityType` TEXT NOT NULL, `startedAtEpochMillis` INTEGER NOT NULL, " +
            "`endedAtEpochMillis` INTEGER NOT NULL, `distanceMeters` REAL NOT NULL, " +
            "`durationMillis` INTEGER NOT NULL, `averageSpeedMetersPerSecond` REAL, `calories` REAL, " +
            "`plannedRoutePoints` TEXT NOT NULL, `actualPath` TEXT NOT NULL, `snapshotFilePath` TEXT)",
        "CREATE TABLE IF NOT EXISTS `tbl_tracking_session` (`id` INTEGER NOT NULL, " +
            "`stateKind` TEXT NOT NULL, `elapsedMillis` INTEGER NOT NULL, " +
            "`lastUpdateElapsedRealtimeMillis` INTEGER NOT NULL, `distanceMeters` REAL NOT NULL, " +
            "`currentSpeedMetersPerSecond` REAL, `savedAtEpochMillis` INTEGER NOT NULL, `activityType` TEXT, " +
            "`startedAtEpochMillis` INTEGER, PRIMARY KEY(`id`))",
        "CREATE TABLE IF NOT EXISTS `tbl_tracking_session_points` (`sessionId` INTEGER NOT NULL, " +
            "`sequence` INTEGER NOT NULL, `latitude` REAL NOT NULL, `longitude` REAL NOT NULL, " +
            "PRIMARY KEY(`sessionId`, `sequence`))",
        "CREATE TABLE IF NOT EXISTS room_master_table (id INTEGER PRIMARY KEY,identity_hash TEXT)",
        "INSERT OR REPLACE INTO room_master_table (id,identity_hash) " +
            "VALUES(42, '2243e8f2a2f53329380c1d06074d1aaf')",
    ),
    rowStatements = listOf(
        // A saved activity with every optional column null and an empty planned route.
        "INSERT INTO tbl_activities VALUES (4, 'Running', 1700700000000, 1700707200000, 8400.0, " +
            "7200000, NULL, NULL, '[]', " +
            "'[{\"latitude\":46.5197,\"longitude\":6.6323},{\"latitude\":46.52,\"longitude\":6.633}]', " +
            "NULL)",
        // The in-progress session: tracking, no speed, a type and a start time, a one-point path.
        "INSERT INTO tbl_tracking_session VALUES (1, 'Tracking', 120000, 9500000, 210.5, NULL, " +
            "1700800000000, 'Walking', 1700799880000)",
        "INSERT INTO tbl_tracking_session_points VALUES (1, 0, 47.3769, 8.5417)",
    ),
)

internal val databaseVersion4 = FrozenDatabaseVersion(
    version = 4,
    identityHash = "246667546cb16a9f8b659043cbf73a07",
    schemaStatements = listOf(
        "CREATE TABLE IF NOT EXISTS `tbl_activities` (`id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, " +
            "`activityType` TEXT NOT NULL, `startedAtEpochMillis` INTEGER NOT NULL, " +
            "`endedAtEpochMillis` INTEGER NOT NULL, `distanceMeters` REAL NOT NULL, " +
            "`durationMillis` INTEGER NOT NULL, `averageSpeedMetersPerSecond` REAL, `calories` REAL, " +
            "`plannedRoutePoints` TEXT NOT NULL, `actualPath` TEXT NOT NULL, `snapshotFilePath` TEXT)",
        "CREATE TABLE IF NOT EXISTS `tbl_tracking_session` (`id` INTEGER NOT NULL, " +
            "`stateKind` TEXT NOT NULL, `elapsedMillis` INTEGER NOT NULL, " +
            "`lastUpdateElapsedRealtimeMillis` INTEGER NOT NULL, `distanceMeters` REAL NOT NULL, " +
            "`currentSpeedMetersPerSecond` REAL, `savedAtEpochMillis` INTEGER NOT NULL, `activityType` TEXT, " +
            "`startedAtEpochMillis` INTEGER, PRIMARY KEY(`id`))",
        "CREATE TABLE IF NOT EXISTS `tbl_tracking_session_points` (`sessionId` INTEGER NOT NULL, " +
            "`sequence` INTEGER NOT NULL, `latitude` REAL NOT NULL, `longitude` REAL NOT NULL, " +
            "PRIMARY KEY(`sessionId`, `sequence`))",
        "CREATE TABLE IF NOT EXISTS `tbl_route_draft` (`id` INTEGER NOT NULL, `startLatitude` REAL, " +
            "`startLongitude` REAL, `waypoints` TEXT NOT NULL, `generatedRoutePoints` TEXT, " +
            "`generatedRouteDistanceMeters` REAL, `activityType` TEXT NOT NULL, PRIMARY KEY(`id`))",
        "CREATE TABLE IF NOT EXISTS room_master_table (id INTEGER PRIMARY KEY,identity_hash TEXT)",
        "INSERT OR REPLACE INTO room_master_table (id,identity_hash) " +
            "VALUES(42, '246667546cb16a9f8b659043cbf73a07')",
    ),
    rowStatements = listOf(
        // A saved activity with every optional column set.
        "INSERT INTO tbl_activities VALUES (5, 'Walking', 1700900000000, 1700903600000, 4300.5, " +
            "3600000, 1.25, 215.75, '[{\"latitude\":40.4168,\"longitude\":-3.7038}]', " +
            "'[{\"latitude\":40.4168,\"longitude\":-3.7038},{\"latitude\":40.417,\"longitude\":-3.704}]', " +
            "'/snapshots/activity-5.png')",
        // The in-progress session: paused, a speed, a type and a start time, a two-point path.
        "INSERT INTO tbl_tracking_session VALUES (1, 'Paused', 600000, 9800000, 512.25, 1.75, " +
            "1701000000000, 'Cycling', 1700999400000)",
        "INSERT INTO tbl_tracking_session_points VALUES (1, 0, 38.7223, -9.1393)",
        "INSERT INTO tbl_tracking_session_points VALUES (1, 1, 38.7225, -9.139)",
        // The route being planned: a start point, one waypoint and a generated route.
        "INSERT INTO tbl_route_draft VALUES (1, 38.7223, -9.1393, '[{\"latitude\":38.73,\"longitude\":-9.14}]', " +
            "'[{\"latitude\":38.7223,\"longitude\":-9.1393},{\"latitude\":38.73,\"longitude\":-9.14}]', " +
            "1534.5, 'Cycling')",
    ),
)

internal val databaseVersion5 = FrozenDatabaseVersion(
    version = 5,
    identityHash = "ba48085eea37bf62e635bbe70eb6ff1a",
    schemaStatements = listOf(
        "CREATE TABLE IF NOT EXISTS `tbl_activities` (`id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, " +
            "`activityType` TEXT NOT NULL, `startedAtEpochMillis` INTEGER NOT NULL, " +
            "`endedAtEpochMillis` INTEGER NOT NULL, `distanceMeters` REAL NOT NULL, " +
            "`durationMillis` INTEGER NOT NULL, `averageSpeedMetersPerSecond` REAL, `calories` REAL, " +
            "`plannedRoutePoints` TEXT NOT NULL, `actualPath` TEXT NOT NULL, `snapshotFilePath` TEXT)",
        "CREATE TABLE IF NOT EXISTS `tbl_tracking_session` (`id` INTEGER NOT NULL, " +
            "`stateKind` TEXT NOT NULL, `elapsedMillis` INTEGER NOT NULL, " +
            "`lastUpdateElapsedRealtimeMillis` INTEGER NOT NULL, `distanceMeters` REAL NOT NULL, " +
            "`currentSpeedMetersPerSecond` REAL, `savedAtEpochMillis` INTEGER NOT NULL, `activityType` TEXT, " +
            "`startedAtEpochMillis` INTEGER, PRIMARY KEY(`id`))",
        "CREATE TABLE IF NOT EXISTS `tbl_tracking_session_points` (`sessionId` INTEGER NOT NULL, " +
            "`sequence` INTEGER NOT NULL, `latitude` REAL NOT NULL, `longitude` REAL NOT NULL, " +
            "PRIMARY KEY(`sessionId`, `sequence`))",
        "CREATE TABLE IF NOT EXISTS `tbl_tracking_session_plan_points` (`sessionId` INTEGER NOT NULL, " +
            "`sequence` INTEGER NOT NULL, `latitude` REAL NOT NULL, `longitude` REAL NOT NULL, " +
            "PRIMARY KEY(`sessionId`, `sequence`), FOREIGN KEY(`sessionId`) " +
            "REFERENCES `tbl_tracking_session`(`id`) ON UPDATE NO ACTION ON DELETE CASCADE )",
        "CREATE TABLE IF NOT EXISTS `tbl_route_draft` (`id` INTEGER NOT NULL, `startLatitude` REAL, " +
            "`startLongitude` REAL, `waypoints` TEXT NOT NULL, `generatedRoutePoints` TEXT, " +
            "`generatedRouteDistanceMeters` REAL, `activityType` TEXT NOT NULL, PRIMARY KEY(`id`))",
        "CREATE TABLE IF NOT EXISTS room_master_table (id INTEGER PRIMARY KEY,identity_hash TEXT)",
        "INSERT OR REPLACE INTO room_master_table (id,identity_hash) " +
            "VALUES(42, 'ba48085eea37bf62e635bbe70eb6ff1a')",
    ),
    rowStatements = listOf(
        // A saved activity with every optional column set and a three-point path (one segment at version 6).
        "INSERT INTO tbl_activities VALUES (6, 'Running', 1701100000000, 1701101800000, 5120.75, " +
            "1800000, 2.5, 380.25, '[{\"latitude\":45.4642,\"longitude\":9.19}]', " +
            "'[{\"latitude\":45.4642,\"longitude\":9.19},{\"latitude\":45.465,\"longitude\":9.191}," +
            "{\"latitude\":45.466,\"longitude\":9.192}]', " +
            "'/snapshots/activity-6.png')",
        // A saved activity with no optional column and an empty path (no segment at version 6).
        "INSERT INTO tbl_activities VALUES (8, 'Cycling', 1701200000000, 1701200600000, 0.0, " +
            "600000, NULL, NULL, '[]', '[]', NULL)",
        // The in-progress session: paused, a speed, a type and a start time, a three-point path and a plan.
        "INSERT INTO tbl_tracking_session VALUES (1, 'Paused', 900000, 12800000, 812.5, 2.25, " +
            "1701300000000, 'Walking', 1701299100000)",
        "INSERT INTO tbl_tracking_session_points VALUES (1, 0, 59.3293, 18.0686)",
        "INSERT INTO tbl_tracking_session_points VALUES (1, 1, 59.3299, 18.069)",
        "INSERT INTO tbl_tracking_session_points VALUES (1, 2, 59.3305, 18.0695)",
        "INSERT INTO tbl_tracking_session_plan_points VALUES (1, 0, 59.3293, 18.0686)",
        "INSERT INTO tbl_tracking_session_plan_points VALUES (1, 1, 59.34, 18.07)",
        // The route being planned: a start point, no waypoint and no generated route.
        "INSERT INTO tbl_route_draft VALUES (1, 59.3293, 18.0686, '[]', NULL, NULL, 'Walking')",
    ),
)

internal val databaseVersion6 = FrozenDatabaseVersion(
    version = 6,
    identityHash = "2993e9ca88bf21800b22092421975dcf",
    schemaStatements = listOf(
        "CREATE TABLE IF NOT EXISTS `tbl_activities` (`id` INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, " +
            "`activityType` TEXT NOT NULL, `startedAtEpochMillis` INTEGER NOT NULL, " +
            "`endedAtEpochMillis` INTEGER NOT NULL, `distanceMeters` REAL NOT NULL, " +
            "`durationMillis` INTEGER NOT NULL, `averageSpeedMetersPerSecond` REAL, `calories` REAL, " +
            "`plannedRoutePoints` TEXT NOT NULL, `actualPath` TEXT NOT NULL, `snapshotFilePath` TEXT, " +
            "`actualPathSegmentStarts` TEXT NOT NULL DEFAULT '[]')",
        "CREATE TABLE IF NOT EXISTS `tbl_tracking_session` (`id` INTEGER NOT NULL, " +
            "`stateKind` TEXT NOT NULL, `elapsedMillis` INTEGER NOT NULL, " +
            "`lastUpdateElapsedRealtimeMillis` INTEGER NOT NULL, `distanceMeters` REAL NOT NULL, " +
            "`currentSpeedMetersPerSecond` REAL, `savedAtEpochMillis` INTEGER NOT NULL, `activityType` TEXT, " +
            "`startedAtEpochMillis` INTEGER, `pathSegmentStarts` TEXT NOT NULL DEFAULT '[]', PRIMARY KEY(`id`))",
        "CREATE TABLE IF NOT EXISTS `tbl_tracking_session_points` (`sessionId` INTEGER NOT NULL, " +
            "`sequence` INTEGER NOT NULL, `latitude` REAL NOT NULL, `longitude` REAL NOT NULL, " +
            "PRIMARY KEY(`sessionId`, `sequence`))",
        "CREATE TABLE IF NOT EXISTS `tbl_tracking_session_plan_points` (`sessionId` INTEGER NOT NULL, " +
            "`sequence` INTEGER NOT NULL, `latitude` REAL NOT NULL, `longitude` REAL NOT NULL, " +
            "PRIMARY KEY(`sessionId`, `sequence`), FOREIGN KEY(`sessionId`) " +
            "REFERENCES `tbl_tracking_session`(`id`) ON UPDATE NO ACTION ON DELETE CASCADE )",
        "CREATE TABLE IF NOT EXISTS `tbl_route_draft` (`id` INTEGER NOT NULL, `startLatitude` REAL, " +
            "`startLongitude` REAL, `waypoints` TEXT NOT NULL, `generatedRoutePoints` TEXT, " +
            "`generatedRouteDistanceMeters` REAL, `activityType` TEXT NOT NULL, PRIMARY KEY(`id`))",
        "CREATE TABLE IF NOT EXISTS room_master_table (id INTEGER PRIMARY KEY,identity_hash TEXT)",
        "INSERT OR REPLACE INTO room_master_table (id,identity_hash) " +
            "VALUES(42, '2993e9ca88bf21800b22092421975dcf')",
    ),
    rowStatements = listOf(
        // Every optional column set, a plan, and a four-point path of two segments (the second begins at index 2).
        "INSERT INTO tbl_activities VALUES (3, 'Running', 1701100000000, 1701101800000, 5120.75, " +
            "1800000, 2.5, 380.25, '[{\"latitude\":45.4642,\"longitude\":9.19}]', " +
            "'[{\"latitude\":45.4642,\"longitude\":9.19},{\"latitude\":45.465,\"longitude\":9.191}," +
            "{\"latitude\":45.47,\"longitude\":9.2},{\"latitude\":45.471,\"longitude\":9.201}]', " +
            "'/snapshots/activity-3.png', '[2]')",
        // No optional column, no plan and an empty path; started last, so first in the list.
        "INSERT INTO tbl_activities VALUES (5, 'Cycling', 1701300000000, 1701300600000, 0.0, " +
            "600000, NULL, NULL, '[]', '[]', NULL, '[]')",
        // A one-segment path; started first, so last in the list.
        "INSERT INTO tbl_activities VALUES (4, 'Walking', 1701000000000, 1701000900000, 1000.5, " +
            "900000, 1.1, NULL, '[]', '[{\"latitude\":45.4642,\"longitude\":9.19}," +
            "{\"latitude\":45.465,\"longitude\":9.191}]', '/snapshots/activity-4.png', '[]')",
        // The in-progress session: paused, two segments (the second begins at index 2).
        "INSERT INTO tbl_tracking_session VALUES (1, 'Paused', 900000, 12800000, 812.5, 2.25, " +
            "1701400000000, 'Walking', 1701399100000, '[2]')",
        "INSERT INTO tbl_tracking_session_points VALUES (1, 0, 59.3293, 18.0686)",
        "INSERT INTO tbl_tracking_session_points VALUES (1, 1, 59.3299, 18.069)",
        "INSERT INTO tbl_tracking_session_points VALUES (1, 2, 59.34, 18.07)",
        "INSERT INTO tbl_tracking_session_plan_points VALUES (1, 0, 59.3293, 18.0686)",
        // The route being planned: a start point, no waypoint and no generated route.
        "INSERT INTO tbl_route_draft VALUES (1, 59.3293, 18.0686, '[]', NULL, NULL, 'Running')",
    ),
)

/** Every frozen fixture, oldest first; the host test checks each one against its schema file. */
internal val frozenDatabaseVersions: List<FrozenDatabaseVersion> =
    listOf(databaseVersion1, databaseVersion2, databaseVersion3, databaseVersion4, databaseVersion5, databaseVersion6)
