package dev.roozbahani.trailmetrics.core.map

import android.content.pm.ApplicationInfo
import android.os.StrictMode

/**
 * Takes the app's StrictMode thread policy off this thread in a debug build and leaves the one every app has, which
 * ends the app on a network call on the main thread. The VM policy (leaks) stays. A release build is not changed.
 *
 * The Maps SDK is called through binder transactions inside the process, and StrictMode copies the violations it has
 * gathered into each one and back, a longer stack trace every time: after one disk read on the main thread, each
 * camera move got slower until the map stood still for seconds.
 */
internal fun endMainThreadReports(applicationInfo: ApplicationInfo) {
    if (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE == 0) return
    StrictMode.setThreadPolicy(StrictMode.ThreadPolicy.Builder().detectNetwork().penaltyDeathOnNetwork().build())
}
