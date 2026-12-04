package dev.roozbahani.trailmetrics.domain.util

interface Logger {
    fun debug(tag: String, message: String)

    /** A failure the app recovers from but that should not go unnoticed in a log (Android `Log.e`, iOS `NSLog`). */
    fun error(tag: String, message: String)
}
