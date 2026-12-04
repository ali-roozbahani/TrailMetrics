package dev.roozbahani.trailmetrics.data.common

import android.util.Log
import dev.roozbahani.trailmetrics.domain.util.Logger

class AndroidLogger : Logger {
    override fun debug(tag: String, message: String) {
        Log.d(tag, message)
    }

    override fun error(tag: String, message: String) {
        Log.e(tag, message)
    }
}

actual fun createLogger(): Logger = AndroidLogger()
