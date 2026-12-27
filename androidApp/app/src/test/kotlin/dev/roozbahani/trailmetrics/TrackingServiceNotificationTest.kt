package dev.roozbahani.trailmetrics

import android.app.Application
import android.app.Notification
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ActivityInfo
import android.os.SystemClock
import dev.roozbahani.trailmetrics.core.testing.FakeClock
import dev.roozbahani.trailmetrics.core.testing.FakeLocationRepository
import dev.roozbahani.trailmetrics.core.testing.FakeLogger
import dev.roozbahani.trailmetrics.core.testing.FakeTrackingServiceLauncher
import dev.roozbahani.trailmetrics.core.testing.FakeTrackingSessionStore
import dev.roozbahani.trailmetrics.data.tracking.StopTrackingAuthorization
import dev.roozbahani.trailmetrics.data.tracking.TrackingService
import dev.roozbahani.trailmetrics.data.tracking.OffMainLazy
import dev.roozbahani.trailmetrics.di.appModule
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.usecase.UpdateTrackingStateUseCase
import dev.roozbahani.trailmetrics.domain.util.Logger
import dev.roozbahani.trailmetrics.domain.util.SpeedCalculator
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.koin.android.ext.koin.androidContext
import org.koin.core.context.startKoin
import org.koin.core.context.stopKoin
import org.koin.dsl.module
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.android.controller.ServiceController
import org.robolectric.annotation.Config
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/** The tracking notification the real [TrackingService] posts: its body and its Stop button. */
@OptIn(ExperimentalCoroutinesApi::class) // the test dispatchers have no stable replacement
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = Application::class) // not TrailMetricsApplication: it would start the real Koin
class TrackingServiceNotificationTest {

    private val application: Application = Robolectric.buildActivity(MainActivity::class.java).get().application

    private val scheduler = TestCoroutineScheduler()

    private val locationRepository = FakeLocationRepository()

    private lateinit var manager: TrackingSessionManager

    @Before
    fun setUp() {
        val launcherActivity = ComponentName(application.packageName, MainActivity::class.java.name)
        shadowOf(application.packageManager).run {
            addOrUpdateActivity(
                ActivityInfo().apply {
                    packageName = launcherActivity.packageName
                    name = launcherActivity.className
                }
            )
            addIntentFilterForActivity(
                launcherActivity,
                IntentFilter(Intent.ACTION_MAIN).apply { addCategory(Intent.CATEGORY_LAUNCHER) }
            )
        }
        manager = TrackingSessionManager(
            locationRepository = locationRepository,
            updateTrackingStateUseCase = UpdateTrackingStateUseCase(),
            trackingServiceLauncher = FakeTrackingServiceLauncher(),
            speedCalculator = SpeedCalculator(),
            clock = FakeClock(),
            logger = FakeLogger(),
            trackingSessionStore = FakeTrackingSessionStore(),
            scope = CoroutineScope(SupervisorJob() + UnconfinedTestDispatcher(scheduler))
        )
        manager.start(Coordinates(47.0, 8.0), ActivityType.Running)
        startKoin {
            // The app's own binding of the notifications' metric texts (appModule), on this application's resources.
            androidContext(application)
            modules(
                appModule,
                module {
                    single { manager }
                    single { OffMainLazy(lazyOf(manager), UnconfinedTestDispatcher()) }
                    single<Logger> { FakeLogger() }
                }
            )
        }
    }

    // The services a test started: destroyed before Koin stops.
    private val startedServices = mutableListOf<ServiceController<TrackingService>>()

    @After
    fun tearDown() {
        startedServices.forEach { it.destroy() }
        stopKoin()
    }

    private fun foregroundNotification(): Notification {
        val controller = Robolectric.buildService(TrackingService::class.java, Intent()).create()
        startedServices += controller
        controller.get().onStartCommand(Intent(), 0, 1)
        return assertNotNull(shadowOf(controller.get()).lastForegroundNotification)
    }

    @Test
    fun `tapping the notification's body opens the app on the live session`() {
        val tap = shadowOf(assertNotNull(foregroundNotification().contentIntent)).savedIntent

        assertEquals(TrackingService.ACTION_OPEN_TRACKING, tap.action)
        assertEquals(application.packageName, tap.component?.packageName)
    }

    @Test
    fun `the body's intent is not the Stop and carries no secret`() {
        val tap = shadowOf(assertNotNull(foregroundNotification().contentIntent)).savedIntent

        assertFalse(tap.action == TrackingService.ACTION_STOP_TRACKING)
        assertFalse(StopTrackingAuthorization.isAuthorized(tap))
    }

    @Test
    fun `the Stop button still carries the Stop action and the secret`() {
        val stop = foregroundNotification().actions.single { it.title == "Stop" }
        val intent = shadowOf(stop.actionIntent).savedIntent

        assertEquals(TrackingService.ACTION_STOP_TRACKING, intent.action)
        assertTrue(StopTrackingAuthorization.isAuthorized(intent))
    }

    @Test
    fun `the posted notification shows the title, the setting-up text and its channel's name`() {
        val notification = foregroundNotification()

        assertEquals("TrailMetrics", notification.extras.getString(Notification.EXTRA_TITLE))
        // onStartCommand posts its first foreground notification for TrackingState.Idle: the setting-up text.
        assertEquals("Setting up...", notification.extras.getCharSequence(Notification.EXTRA_TEXT)?.toString())
        val channel = application.getSystemService(NotificationManager::class.java)
            .getNotificationChannel(notification.channelId)
        assertEquals("Tracking", assertNotNull(channel).name.toString())
    }

    // What the service posted while observing the session (not the first, setting-up, foreground one).
    private fun observedNotification(): Notification {
        val controller = Robolectric.buildService(TrackingService::class.java, Intent()).create()
        startedServices += controller
        controller.get().onStartCommand(Intent(), 0, 1)
        shadowOf(android.os.Looper.getMainLooper()).idle()
        return postedNotification()
    }

    private fun postedNotification(): Notification {
        val notificationManager = application.getSystemService(NotificationManager::class.java)
        return assertNotNull(shadowOf(notificationManager).getNotification(TRACKING_NOTIFICATION_ID))
    }

    @Test
    fun `tracking state uses the chronometer from the elapsed time`() {
        // The first fix, where the recorded time starts, comes at elapsed-realtime 0 (FakeClock); the notification is
        // read at a later time.
        locationRepository.emit(
            LocationUpdate.Success(Coordinates(47.0, 8.0), speedMetersPerSecond = null, accuracyMeters = null)
        )
        SystemClock.setCurrentTimeMillis(1_000_000L) // the elapsed-realtime clock is frozen; the wall clock runs
        val before = System.currentTimeMillis()
        val notification = observedNotification()
        val after = System.currentTimeMillis()

        val elapsed = SystemClock.elapsedRealtime() // 0 recorded + the time since the last update at 0
        assertTrue(notification.extras.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER))
        assertTrue(notification.extras.getBoolean(Notification.EXTRA_SHOW_WHEN, true))
        assertTrue(notification.`when` in (before - elapsed)..(after - elapsed))
        assertTrue(notification.extras.getCharSequence(Notification.EXTRA_TEXT).toString().startsWith("Tracking · "))
    }

    @Test
    fun `the chronometer is not shown while the session waits for its first fix, and runs from that fix on`() {
        SystemClock.setCurrentTimeMillis(1_000_000L) // the wait: the wall clock runs, no fix has come
        val waiting = observedNotification()
        assertFalse(waiting.extras.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER), "a chronometer without a fix")
        assertTrue(waiting.extras.getCharSequence(Notification.EXTRA_TEXT).toString().startsWith("Tracking · "))

        locationRepository.emit(
            LocationUpdate.Success(Coordinates(47.0, 8.0), speedMetersPerSecond = null, accuracyMeters = null)
        )
        shadowOf(android.os.Looper.getMainLooper()).idle()

        val recording = postedNotification()
        assertTrue(recording.extras.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER), "no chronometer after the fix")
    }

    @Test
    fun `paused state has no chronometer`() {
        manager.pause()
        val notification = observedNotification()

        assertFalse(notification.extras.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER))
        assertTrue(notification.extras.getCharSequence(Notification.EXTRA_TEXT).toString().startsWith("Paused · "))
    }

    @Test
    @Config(qualifiers = "en-rUS")
    fun `the paused notification shows miles in en-US`() {
        manager.pause()
        val notification = observedNotification()

        // No fix yet: the distance is zero, in miles with two decimals; the frozen clock gives no elapsed time.
        val text = notification.extras.getCharSequence(Notification.EXTRA_TEXT).toString()
        assertEquals("Paused · 0.00 mi · 00:00", text)
    }

    private companion object {
        const val TRACKING_NOTIFICATION_ID = 1
    }
}
