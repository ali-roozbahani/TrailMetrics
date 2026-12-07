package dev.roozbahani.trailmetrics.data.common

import android.content.pm.ApplicationInfo
import android.util.Log
import dev.roozbahani.trailmetrics.domain.util.Logger
import org.koin.android.ext.koin.androidContext
import org.koin.core.scope.Scope

/**
 * [Logger] on `android.util.Log`. [debug] writes only when [isDebuggable] (the app's `FLAG_DEBUGGABLE`): a
 * release build writes no debug line (owner decision of 2026-12-07). [error] always writes.
 */
class AndroidLogger(private val isDebuggable: Boolean) : Logger {
    override fun debug(tag: String, message: String) {
        if (isDebuggable) Log.d(tag, message)
    }

    override fun error(tag: String, message: String) {
        Log.e(tag, message)
    }
}

/** The flag comes from the application Koin has, so a release build (not debuggable) writes no debug line. */
actual fun Scope.createLogger(): Logger =
    AndroidLogger(isDebuggable = androidContext().applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0)
