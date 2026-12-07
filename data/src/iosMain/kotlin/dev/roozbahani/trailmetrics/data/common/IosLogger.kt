package dev.roozbahani.trailmetrics.data.common

import dev.roozbahani.trailmetrics.domain.util.Logger
import org.koin.core.scope.Scope
import platform.Foundation.NSLog

class IosLogger : Logger {
    override fun debug(tag: String, message: String) {
        NSLog("[$tag] $message")
    }

    override fun error(tag: String, message: String) {
        NSLog("[$tag] error: $message")
    }
}

actual fun Scope.createLogger(): Logger = IosLogger()
