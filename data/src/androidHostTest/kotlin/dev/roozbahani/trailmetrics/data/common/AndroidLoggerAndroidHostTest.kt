package dev.roozbahani.trailmetrics.data.common

import android.app.Application
import android.content.pm.ApplicationInfo
import android.util.Log
import androidx.test.core.app.ApplicationProvider
import dev.roozbahani.trailmetrics.data.di.commonModule
import dev.roozbahani.trailmetrics.domain.util.Logger
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.koin.android.ext.koin.androidContext
import org.koin.dsl.koinApplication
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowLog
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * Debug logging is a no-op in a non-debuggable (release) build (owner decision of 2026-12-07); an error is
 * always written. The Koin binding takes the flag from the application's `FLAG_DEBUGGABLE`.
 */
@RunWith(RobolectricTestRunner::class) // android.util.Log and ApplicationInfo, recorded by ShadowLog
@Config(sdk = [35])
class AndroidLoggerAndroidHostTest {

    private val application: Application = ApplicationProvider.getApplicationContext()
    private val originalFlags = application.applicationInfo.flags

    @Before
    fun setUp() {
        ShadowLog.reset()
    }

    @After
    fun tearDown() {
        application.applicationInfo.flags = originalFlags
        ShadowLog.reset()
    }

    @Test
    fun `a non-debuggable logger writes nothing for debug`() {
        AndroidLogger(isDebuggable = false).debug(TAG, "a debug line")

        assertTrue(ShadowLog.getLogsForTag(TAG).isEmpty(), logsOf(TAG))
    }

    @Test
    fun `a non-debuggable logger writes an error`() {
        AndroidLogger(isDebuggable = false).error(TAG, "an error line")

        val log = ShadowLog.getLogsForTag(TAG).single()
        assertEquals(TAG, log.tag)
        assertEquals(Log.ERROR, log.type)
        assertEquals("an error line", log.msg)
    }

    @Test
    fun `a debuggable logger writes debug`() {
        AndroidLogger(isDebuggable = true).debug(TAG, "a debug line")

        val log = ShadowLog.getLogsForTag(TAG).single()
        assertEquals(Log.DEBUG, log.type)
        assertEquals("a debug line", log.msg)
    }

    @Test
    fun `the bound logger of a non-debuggable app writes nothing for debug`() {
        application.applicationInfo.flags = originalFlags and ApplicationInfo.FLAG_DEBUGGABLE.inv()

        boundLogger().debug(TAG, "a debug line")

        assertTrue(ShadowLog.getLogsForTag(TAG).isEmpty(), logsOf(TAG))
    }

    @Test
    fun `the bound logger of a debuggable app writes debug`() {
        application.applicationInfo.flags = originalFlags or ApplicationInfo.FLAG_DEBUGGABLE

        boundLogger().debug(TAG, "a debug line")

        val log = ShadowLog.getLogsForTag(TAG).single()
        assertEquals(Log.DEBUG, log.type)
        assertEquals("a debug line", log.msg)
    }

    /** The [Logger] that [commonModule] binds, from a graph that is closed again before it returns. */
    private fun boundLogger(): Logger {
        val koinApp = koinApplication {
            androidContext(application)
            modules(commonModule)
        }
        return try {
            koinApp.koin.get<Logger>()
        } finally {
            koinApp.close()
        }
    }

    private fun logsOf(tag: String): String = ShadowLog.getLogsForTag(tag).joinToString { "${it.type} ${it.msg}" }

    private companion object {
        const val TAG = "AndroidLoggerTest"
    }
}
