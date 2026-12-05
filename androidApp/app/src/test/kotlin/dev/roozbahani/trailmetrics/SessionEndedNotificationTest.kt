package dev.roozbahani.trailmetrics

import android.app.Application
import android.app.Notification
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ActivityInfo
import dev.roozbahani.trailmetrics.core.testing.FakeClock
import dev.roozbahani.trailmetrics.core.testing.FakeLocationRepository
import dev.roozbahani.trailmetrics.core.testing.FakeLogger
import dev.roozbahani.trailmetrics.core.testing.FakeTrackingServiceLauncher
import dev.roozbahani.trailmetrics.core.testing.FakeTrackingSessionStore
import dev.roozbahani.trailmetrics.data.tracking.SessionEndedNotifier
import dev.roozbahani.trailmetrics.data.tracking.SessionEndedPostOutcome
import dev.roozbahani.trailmetrics.data.tracking.TrackingService
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.usecase.UpdateTrackingStateUseCase
import dev.roozbahani.trailmetrics.domain.util.SpeedCalculator
import dev.roozbahani.trailmetrics.format.MetricTextsNotificationAdapter
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull

/**
 * The notification the app-lifetime [SessionEndedNotifier] posts at the route's end, with a real manager and fakes
 * (the setup of [TrackingServiceNotificationTest]); no service runs, which is the point: the notifier outlives it.
 */
@OptIn(ExperimentalCoroutinesApi::class) // the test dispatchers have no stable replacement
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = Application::class) // not TrailMetricsApplication: it would start the real Koin
class SessionEndedNotificationTest {

    private val application: Application = Robolectric.buildActivity(MainActivity::class.java).get().application
    private val scheduler = TestCoroutineScheduler()
    private val locations = FakeLocationRepository()
    private val notifierScope = CoroutineScope(SupervisorJob() + UnconfinedTestDispatcher(scheduler))
    private val logger = FakeLogger()
    private lateinit var manager: TrackingSessionManager
    private lateinit var notifier: SessionEndedNotifier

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
            locationRepository = locations,
            updateTrackingStateUseCase = UpdateTrackingStateUseCase(),
            trackingServiceLauncher = FakeTrackingServiceLauncher(),
            speedCalculator = SpeedCalculator(),
            clock = FakeClock(),
            logger = FakeLogger(),
            trackingSessionStore = FakeTrackingSessionStore(),
            scope = CoroutineScope(SupervisorJob() + UnconfinedTestDispatcher(scheduler))
        )
        notifier = SessionEndedNotifier(application, logger, MetricTextsNotificationAdapter(application), notifierScope)
        notifier.start(manager)
    }

    private val notificationManager: NotificationManager
        get() = application.getSystemService(NotificationManager::class.java)

    private fun posted(): Notification? = shadowOf(notificationManager).getNotification(NOTIFICATION_ID)

    private fun startPlanned() {
        manager.start(ROUTE.first(), ActivityType.Running, ROUTE)
    }

    private fun reachTheRouteEnd() {
        ROUTE.drop(1).forEach { point ->
            locations.emit(LocationUpdate.Success(point, speedMetersPerSecond = null, accuracyMeters = null))
        }
    }

    @Test
    fun `the route's end posts one notification on the finished-sessions channel`() {
        startPlanned()
        reachTheRouteEnd()

        assertEquals(1, shadowOf(notificationManager).size())
        val notification = assertNotNull(posted())
        assertEquals("session_end_channel", notification.channelId)
        assertEquals("Route completed", notification.extras.getString(Notification.EXTRA_TITLE))
        val channel = assertNotNull(notificationManager.getNotificationChannel("session_end_channel"))
        assertEquals("Finished sessions", channel.name.toString())
        assertEquals(NotificationManager.IMPORTANCE_DEFAULT, channel.importance)
        assertEquals(SessionEndedPostOutcome.Posted, notifier.lastPostOutcome)
    }

    @Test
    fun `its text has the distance and the time`() {
        startPlanned()
        reachTheRouteEnd()

        val text = assertNotNull(posted()).extras.getCharSequence(Notification.EXTRA_TEXT).toString()
        // e.g. "587 m in 00:00. Tap to save it." (FakeClock does not advance): both values from the event, formatted by
        // the app's adapter for the machine's locale (miles in Robolectric's default en-US).
        assertEquals(true, Regex("""^\d[\d.,]* (m|km|mi) in [\d:]+\. Tap to save it\.$""").matches(text), text)
    }

    @Test
    fun `its tap opens tracking`() {
        startPlanned()
        reachTheRouteEnd()

        val notification = assertNotNull(posted())
        val tap = shadowOf(assertNotNull(notification.contentIntent)).savedIntent
        assertEquals(TrackingService.ACTION_OPEN_TRACKING, tap.action)
        assertEquals(application.packageName, tap.component?.packageName)
        assertEquals(true, notification.flags and Notification.FLAG_AUTO_CANCEL != 0)
    }

    @Test
    fun `stop posts nothing`() {
        startPlanned()
        manager.stop()

        assertNull(posted())
        assertNull(notifier.lastPostOutcome)
    }

    @Test
    fun `discard posts nothing`() {
        startPlanned()
        runBlocking { manager.discard() }

        assertNull(posted())
        assertNull(notifier.lastPostOutcome)
    }

    @Test
    fun `finishing the session removes it`() {
        startPlanned()
        reachTheRouteEnd()
        assertNotNull(posted())

        runBlocking { manager.clearSession() }

        assertNull(posted())
    }

    @Test
    fun `a new session removes it`() {
        startPlanned()
        reachTheRouteEnd()
        assertNotNull(posted())

        startPlanned()

        assertNull(posted())
    }

    @Test
    fun `a notification from an earlier process is not removed by a start`() {
        notificationManager.notify(NOTIFICATION_ID, Notification.Builder(application, "left").build())

        startPlanned()

        assertNotNull(posted())
    }

    @Test
    fun `starting the notifier twice collects once`() {
        // The event collector and the state collector: a second start adds no coroutine.
        val job = assertNotNull(notifierScope.coroutineContext[Job])
        assertEquals(2, job.children.count())

        notifier.start(manager)

        assertEquals(2, job.children.count())
    }

    private companion object {
        const val NOTIFICATION_ID = 3
        val ROUTE = listOf(0.0, 0.001, 0.002, 0.003, 0.00400, 0.00405, 0.00410, 0.00415)
            .map { Coordinates(latitude = 52.0 + it, longitude = 13.0) }
    }
}
