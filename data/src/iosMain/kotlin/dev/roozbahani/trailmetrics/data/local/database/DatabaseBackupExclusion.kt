package dev.roozbahani.trailmetrics.data.local.database

import androidx.room3.RoomDatabase
import androidx.sqlite.SQLiteConnection
import dev.roozbahani.trailmetrics.domain.util.Logger
import kotlinx.cinterop.BetaInteropApi
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.ObjCObjectVar
import kotlinx.cinterop.alloc
import kotlinx.cinterop.memScoped
import kotlinx.cinterop.ptr
import kotlinx.cinterop.value
import platform.Foundation.NSError
import platform.Foundation.NSFileManager
import platform.Foundation.NSNumber
import platform.Foundation.NSURL
import platform.Foundation.NSURLIsExcludedFromBackupKey

/**
 * Excludes one file from backup; returns why it failed, or null. The reason names the failure without a message or a
 * path (tm-robustness E6): it is logged. A seam for the tests of the failure path.
 */
internal fun interface BackupExclusionSetter {
    fun exclude(path: String): String?
}

/** [BackupExclusionSetter] through `NSURL.setResourceValue(_:forKey: NSURLIsExcludedFromBackupKey)`. */
// Both opt-ins for the NSError out-parameter of setResourceValue (alloc, ptr, reading its value).
@OptIn(ExperimentalForeignApi::class, BetaInteropApi::class)
internal val fileManagerBackupExclusionSetter = BackupExclusionSetter { path ->
    memScoped {
        val error = alloc<ObjCObjectVar<NSError?>>()
        val isSet = NSURL.fileURLWithPath(path).setResourceValue(
            value = NSNumber(bool = true),
            forKey = NSURLIsExcludedFromBackupKey,
            error = error.ptr
        )
        if (isSet) null else protectionFailureReason(error.value)
    }
}

/**
 * The database is excluded from backup (owner decision of 2026-12-08, as Android's #535): the recorded sessions, the
 * history and the route draft stay on this device. Apple's page on iCloud backup says to set the flag each time a file
 * is saved, because some file operations reset it, and calls it guidance rather than a guarantee. So it is set on the
 * database file and the files SQLite keeps next to it each time Room opens the database: in WAL mode SQLite creates
 * `-wal` and `-shm` when it opens the file and keeps them until it closes, and the next open sets the flag again on
 * whatever SQLite created since. Whether excluded files also stay out of a device-to-device transfer is not known.
 *
 * Excludes the database file at [databasePath] and its companion files that exist from backup. Returns one line per
 * file that could not be excluded, naming it by its file name, never by its path (the lines are logged); empty when
 * all were.
 */
internal fun applyDatabaseBackupExclusion(
    databasePath: String,
    setter: BackupExclusionSetter = fileManagerBackupExclusionSetter,
    fileExists: (String) -> Boolean = { NSFileManager.defaultManager.fileExistsAtPath(it) }
): List<String> =
    (listOf(databasePath) + sqliteCompanionSuffixes.map { databasePath + it })
        .filter(fileExists)
        .mapNotNull { path -> setter.exclude(path)?.let { reason -> "${path.substringAfterLast('/')}: $reason" } }

/**
 * Applies [applyDatabaseBackupExclusion] each time Room opens the database, on Room's query context (off the main
 * thread). A file that cannot be excluded is logged and the database opens as usual: failing the open would lose every
 * save, which is worse than a file that a backup may include.
 */
internal class DatabaseBackupExclusionCallback(
    private val databasePath: String,
    private val logger: Logger,
    private val setter: BackupExclusionSetter = fileManagerBackupExclusionSetter
) : RoomDatabase.Callback() {
    override suspend fun onOpen(connection: SQLiteConnection) {
        applyDatabaseBackupExclusion(databasePath, setter).forEach { failure ->
            logger.error(TAG, "Excluding the database from backup failed: $failure")
        }
    }

    private companion object {
        const val TAG = "DatabaseBackupExclusion"
    }
}
