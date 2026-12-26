package dev.roozbahani.trailmetrics.data.tracking

import android.app.Notification
import android.app.NotificationManager
import android.app.Service
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ActivityInfo
import android.os.Looper
import androidx.test.core.app.ApplicationProvider
import dev.roozbahani.trailmetrics.data.fakes.FakeClock
import dev.roozbahani.trailmetrics.data.fakes.FakeLocationRepository
import dev.roozbahani.trailmetrics.data.fakes.FakeLogger
import dev.roozbahani.trailmetrics.data.fakes.FakeTrackingServiceLauncher
import dev.roozbahani.trailmetrics.data.fakes.FakeTrackingSessionStore
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.tracking.StoredTrackingSession
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.usecase.UpdateTrackingStateUseCase
import dev.roozbahani.trailmetrics.domain.util.Logger
import dev.roozbahani.trailmetrics.domain.util.SpeedCalculator
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runTest
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.koin.core.context.startKoin
import org.koin.core.context.stopKoin
import org.koin.core.module.Module
import org.koin.dsl.module
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.android.controller.ServiceController
import org.robolectric.annotation.Config
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * The real [TrackingService], built by Robolectric, on a real [TrackingSessionManager] made of fakes, bound in a Koin
 * started for each test (stopped after it).
 */
@OptIn(ExperimentalCoroutinesApi::class) // the test dispatchers have no stable replacement
open class TrackingServiceHostFixture {

    protected val context: Context = ApplicationProvider.getApplicationContext()
    protected val notificationManager: NotificationManager = context.getSystemService(NotificationManager::class.java)
    protected val scheduler = TestCoroutineScheduler()
    protected val managerScope = CoroutineScope(SupervisorJob() + UnconfinedTestDispatcher(scheduler))
    protected val store = FakeTrackingSessionStore()
    protected val fakeLogger = FakeLogger()
    protected val metricTexts = FakeNotificationMetricTexts(distanceText = "850 m", elapsedTimeText = "01:00")

    protected val locationRepository = FakeLocationRepository()

    protected val manager = TrackingSessionManager(
        locationRepository = locationRepository,
        updateTrackingStateUseCase = UpdateTrackingStateUseCase(),
        trackingServiceLauncher = FakeTrackingServiceLauncher(),
        speedCalculator = SpeedCalculator(),
        clock = FakeClock(),
        logger = fakeLogger,
        trackingSessionStore = store,
        scope = managerScope
    )

    // The services a test built: destroyed before Koin stops, so no collector outlives the graph.
    protected val services = mutableListOf<ServiceController<TrackingService>>()

    @Before
    fun setUp() {
        registerLauncherActivity()
    }

    @After
    fun tearDown() {
        services.forEach { it.destroy() }
        stopKoin()
        managerScope.cancel()
    }

    protected fun startGraph(extra: Module = module {}) {
        startKoin {
            modules(
                module {
                    single { OffMainLazy(lazyOf(manager), UnconfinedTestDispatcher(scheduler)) }
                    single<Logger> { fakeLogger }
                    single<NotificationMetricTexts> { metricTexts }
                },
                extra
            )
        }
    }

    // The launcher Activity of the app module, which the notifications' intents target.
    protected fun registerLauncherActivity() {
        val launcherActivity = ComponentName(context.packageName, "${context.packageName}.MainActivity")
        shadowOf(context.packageManager).run {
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
    }

    protected fun createdService(): ServiceController<TrackingService> =
        Robolectric.buildService(TrackingService::class.java).create().also { services += it }

    /** Starts the service as the launcher does (with an intent) or as the system restarts it (with none). */
    protected fun ServiceController<TrackingService>.startCommand(intent: Intent?): Int {
        val result = get().onStartCommand(intent, 0, 1)
        shadowOf(Looper.getMainLooper()).idle()
        return result
    }

    protected fun posted(id: Int): Notification? = shadowOf(notificationManager).getNotification(id)

    protected fun Notification.text(): String? = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()

    protected fun postPlaceholder(id: Int) {
        notificationManager.notify(id, Notification.Builder(context, "placeholder").build())
    }

    protected fun metrics(distanceMeters: Double) = TrackingMetrics(
        elapsedMillis = 60_000L,
        lastUpdateElapsedRealtimeMillis = 60_000L,
        distanceMeters = distanceMeters,
        path = listOf(Coordinates(47.0, 8.0))
    )

    protected companion object {
        // TrackingService's private NOTIFICATION_ID and CHANNEL_ID.
        const val NOTIFICATION_ID = 1
        const val CHANNEL_ID = "tracking_channel"
    }
}

/** The service's channel, its foreground notification and the updates of it, its Stop action and its teardown. */
@OptIn(ExperimentalCoroutinesApi::class) // the test dispatchers have no stable replacement
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class TrackingServiceAndroidHostTest : TrackingServiceHostFixture() {

    @Test
    fun `creating the service creates the tracking channel`() {
        startGraph()

        createdService()

        val channel = assertNotNull(notificationManager.getNotificationChannel(CHANNEL_ID))
        assertEquals("Tracking", channel.name.toString())
        assertEquals(NotificationManager.IMPORTANCE_LOW, channel.importance)
    }

    @Test
    fun `a start with an intent goes foreground, removes the restart notice and is sticky`() {
        startGraph()
        postPlaceholder(TrackingService.RESTORED_NOTIFICATION_ID)
        val controller = createdService()

        val result = controller.startCommand(Intent())

        assertEquals(Service.START_STICKY, result)
        val shadow = shadowOf(controller.get())
        assertEquals(NOTIFICATION_ID, shadow.lastForegroundNotificationId)
        val foreground = assertNotNull(shadow.lastForegroundNotification)
        assertEquals("TrailMetrics", foreground.extras.getString(Notification.EXTRA_TITLE))
        assertEquals(CHANNEL_ID, foreground.channelId)
        assertTrue(foreground.flags and Notification.FLAG_ONGOING_EVENT != 0)
        assertNull(posted(TrackingService.RESTORED_NOTIFICATION_ID))
    }

    @Test
    fun `the notification follows the session's state`() {
        startGraph()
        val controller = createdService()
        controller.startCommand(Intent())
        assertEquals("Setting up...", posted(NOTIFICATION_ID)?.text())

        manager.start(Coordinates(47.0, 8.0), ActivityType.Running)
        // The recorded time, and with it the chronometer, starts at the first fix.
        locationRepository.emit(
            LocationUpdate.Success(Coordinates(47.0, 8.0), speedMetersPerSecond = null, accuracyMeters = null)
        )
        shadowOf(Looper.getMainLooper()).idle()

        val tracking = assertNotNull(posted(NOTIFICATION_ID))
        assertEquals("Tracking · 850 m", tracking.text())
        assertTrue(tracking.extras.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER))

        manager.pause()
        shadowOf(Looper.getMainLooper()).idle()

        val paused = assertNotNull(posted(NOTIFICATION_ID))
        assertEquals("Paused · 850 m · 01:00", paused.text())
        assertFalse(paused.extras.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER))
    }

    @Test
    fun `the Stop action opens the app with the authorized stop action, the body with the open action`() {
        startGraph()
        val controller = createdService()
        controller.startCommand(Intent())
        val notification = assertNotNull(shadowOf(controller.get()).lastForegroundNotification)

        val stop = notification.actions.single()
        assertEquals("Stop", stop.title.toString())
        val stopIntent = shadowOf(stop.actionIntent).savedIntent
        assertEquals(TrackingService.ACTION_STOP_TRACKING, stopIntent.action)
        assertTrue(StopTrackingAuthorization.isAuthorized(stopIntent))
        assertEquals("${context.packageName}.MainActivity", stopIntent.component?.className)

        val body = shadowOf(assertNotNull(notification.contentIntent)).savedIntent
        assertEquals(TrackingService.ACTION_OPEN_TRACKING, body.action)
        assertFalse(StopTrackingAuthorization.isAuthorized(body))
    }

    @Test
    fun `the service starts the bound session-ended notifier on the manager`() = runTest(scheduler) {
        val notifierScope = CoroutineScope(SupervisorJob() + UnconfinedTestDispatcher(scheduler))
        val notifier = SessionEndedNotifier(context, fakeLogger, metricTexts, notifierScope)
        startGraph(module { single { notifier } })
        manager.start(Coordinates(47.0, 8.0), ActivityType.Running)
        createdService().startCommand(Intent())

        // The notifier removes its notification when the session leaves Finished: only a started one sees that.
        manager.stop()
        manager.clearSession()

        assertEquals(SessionEndedRemovalOutcome.Removed, notifier.lastRemovalOutcome)
        notifierScope.cancel()
    }

    @Test
    fun `destroying the service removes the tracking notification and keeps the restart notice`() {
        startGraph()
        val controller = createdService()
        controller.startCommand(Intent())
        postPlaceholder(NOTIFICATION_ID)
        postPlaceholder(TrackingService.RESTORED_NOTIFICATION_ID)

        controller.destroy()
        services -= controller

        assertNull(posted(NOTIFICATION_ID))
        assertNotNull(posted(TrackingService.RESTORED_NOTIFICATION_ID))
    }

    @Test
    fun `binding is not supported`() {
        startGraph()

        assertNull(createdService().get().onBind(Intent()))
    }
}

/** A restart with no intent: each [RestartEffects] the service implements. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class TrackingServiceRestartAndroidHostTest : TrackingServiceHostFixture() {

    @Test
    fun `a restart with nothing stored stops the service and leaves no notification`() {
        startGraph()
        val controller = createdService()

        val result = controller.startCommand(null)

        assertEquals(Service.START_STICKY, result)
        val shadow = shadowOf(controller.get())
        assertTrue(shadow.isStoppedBySelf)
        assertTrue(shadow.isForegroundStopped)
        assertNull(posted(TrackingService.RESTORED_NOTIFICATION_ID))
    }

    @Test
    fun `a restart with a paused session leaves the paused notice and stops`() {
        store.stored = StoredTrackingSession(TrackingState.Paused(metrics(850.0)), ActivityType.Running, 0L)
        startGraph()
        val controller = createdService()

        controller.startCommand(null)

        val notice = assertNotNull(posted(TrackingService.RESTORED_NOTIFICATION_ID))
        assertEquals("Paused - 850 m, tap to continue", notice.text())
        assertEquals(listOf(850.0), metricTexts.distancesAsked)
        assertTrue(notice.flags and Notification.FLAG_AUTO_CANCEL != 0)
        val shadow = shadowOf(controller.get())
        assertTrue(shadow.isStoppedBySelf)
        assertTrue(shadow.isForegroundStopped)
    }

    @Test
    fun `a restart whose restore fails leaves the restore-failed notice and stops`() {
        store.loadFailure = IllegalStateException("unreadable")
        startGraph()
        val controller = createdService()

        controller.startCommand(null)

        val notice = assertNotNull(posted(TrackingService.RESTORED_NOTIFICATION_ID))
        assertEquals("Could not restore your saved session, tap to open", notice.text())
        assertTrue(shadowOf(controller.get()).isStoppedBySelf)
        assertTrue(
            "Restoring the session after a restart failed: IllegalStateException" in fakeLogger.debugMessages,
            fakeLogger.debugMessages.toString()
        )
    }

    @Test
    fun `a restart while the session is live in the process keeps the service and its notification`() {
        startGraph()
        manager.start(Coordinates(47.0, 8.0), ActivityType.Running)
        val controller = createdService()

        controller.startCommand(null)

        val shadow = shadowOf(controller.get())
        assertFalse(shadow.isStoppedBySelf)
        assertFalse(shadow.isForegroundStopped)
        assertEquals("Tracking · 850 m", posted(NOTIFICATION_ID)?.text())
        assertNull(posted(TrackingService.RESTORED_NOTIFICATION_ID))
    }
}
