package dev.roozbahani.trailmetrics

import android.app.Application
import dev.roozbahani.trailmetrics.data.tracking.NotificationMetricTexts
import dev.roozbahani.trailmetrics.di.appModule
import dev.roozbahani.trailmetrics.format.MetricTextsNotificationAdapter
import org.junit.Test
import org.junit.runner.RunWith
import org.koin.android.ext.koin.androidContext
import org.koin.core.context.startKoin
import org.koin.core.context.stopKoin
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import kotlin.test.assertEquals
import kotlin.test.assertIs

/** The app's adapter of data's notification port: core-ui's formatter, for the application's locale at each call. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = Application::class) // not TrailMetricsApplication: it would start the real Koin
class NotificationMetricTextsAdapterTest {

    private val application: Application = RuntimeEnvironment.getApplication()

    @Test
    @Config(qualifiers = "en-rUS")
    fun `en-US gives miles`() {
        val adapter = MetricTextsNotificationAdapter(application)

        assertEquals("0.77 mi", adapter.distance(1234.0))
        assertEquals("42:10", adapter.elapsedTime(2_530_000L))
        assertEquals("6.3 mph", adapter.speed(2.8f))
        assertEquals("-- mph", adapter.speed(null))
    }

    @Test
    @Config(qualifiers = "en-rUS")
    fun `the locale is read at each call`() {
        // Built once, as Koin builds it at start; the region changes afterwards.
        val adapter = MetricTextsNotificationAdapter(application)
        assertEquals("0.77 mi", adapter.distance(1234.0))

        RuntimeEnvironment.setQualifiers("en-rIE")
        assertEquals("1.23 km", adapter.distance(1234.0))

        RuntimeEnvironment.setQualifiers("de-rDE")
        assertEquals("1,23 km", adapter.distance(1234.0))
    }

    @Test
    fun `the app module binds the port to the adapter`() {
        // A missing binding would otherwise surface only when a notification is built.
        val koin = startKoin {
            androidContext(application)
            modules(appModule)
        }.koin
        try {
            assertIs<MetricTextsNotificationAdapter>(koin.get<NotificationMetricTexts>())
        } finally {
            stopKoin()
        }
    }
}
