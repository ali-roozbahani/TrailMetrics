package dev.roozbahani.trailmetrics.data.tracking

import android.app.Notification
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ActivityInfo
import androidx.test.core.app.ApplicationProvider
import dev.roozbahani.trailmetrics.data.R
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.repository.LocationRepository
import dev.roozbahani.trailmetrics.domain.tracking.StoredTrackingSession
import dev.roozbahani.trailmetrics.domain.tracking.TrackingServiceLauncher
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionStore
import dev.roozbahani.trailmetrics.domain.usecase.UpdateTrackingStateUseCase
import dev.roozbahani.trailmetrics.domain.util.Clock
import dev.roozbahani.trailmetrics.domain.util.Logger
import dev.roozbahani.trailmetrics.domain.util.SpeedCalculator
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.Implementation
import org.robolectric.annotation.Implements
import org.robolectric.shadows.ShadowNotificationManager
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * The session-ended notification's texts are string resources of `data`, with the wording the owner approved
 * (D2, D3).
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class SessionEndedNotifierAndroidHostTest {

    private val context: Context = ApplicationProvider.getApplicationContext()

    @Test
    fun `the title, the text and the channel name are the approved wording`() {
        assertEquals("Route completed", context.getString(R.string.session_end_notification_title))
        assertEquals(
            "5.21 km in 42:10. Tap to save it.",
            context.getString(R.string.session_end_notification_text, "5.21 km", "42:10")
        )
        assertEquals("Finished sessions", context.getString(R.string.session_end_notification_channel))
    }
}

/** The fakes and helpers the notifier tests share: a real session manager, a fake location source, no service. */
@OptIn(ExperimentalCoroutinesApi::class) // the test dispatchers have no stable replacement
open class SessionEndedNotifierHostFixture {

    protected val context: Context = ApplicationProvider.getApplicationContext()
    protected val scheduler = TestCoroutineScheduler()
    protected val locations = FakeLocations()
    protected val logger = FakeLog()
    protected val notifierScope = CoroutineScope(SupervisorJob() + UnconfinedTestDispatcher(scheduler))
    protected val metricTexts = FakeNotificationMetricTexts(distanceText = "587 m", elapsedTimeText = "00:00")
    protected val notifier = SessionEndedNotifier(context, logger, metricTexts, notifierScope)
    protected val notificationManager: NotificationManager
        get() = context.getSystemService(NotificationManager::class.java)

    protected val manager = TrackingSessionManager(
        locationRepository = locations,
        updateTrackingStateUseCase = UpdateTrackingStateUseCase(),
        trackingServiceLauncher = object : TrackingServiceLauncher {
            override fun start() = Unit
            override fun stop() = Unit
        },
        speedCalculator = SpeedCalculator(),
        clock = object : Clock {
            override fun nowMillis(): Long = 0L
            override fun elapsedRealtimeMillis(): Long = 0L
        },
        logger = logger,
        trackingSessionStore = object : TrackingSessionStore {
            override suspend fun save(session: StoredTrackingSession) = Unit
            override suspend fun load(): StoredTrackingSession? = null
            override suspend fun clear() = Unit
        },
        scope = CoroutineScope(SupervisorJob() + UnconfinedTestDispatcher(scheduler))
    )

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

    protected val posted: Notification?
        get() = shadowOf(notificationManager).getNotification(SessionEndedNotifier.NOTIFICATION_ID)

    protected fun startPlanned() {
        manager.start(ROUTE.first(), ActivityType.Running, ROUTE)
    }

    protected fun startNotifierAndFinish() {
        registerLauncherActivity()
        notifier.start(manager)
        startPlanned()
        ROUTE.drop(1).forEach {
            locations.emit(LocationUpdate.Success(it, speedMetersPerSecond = null, accuracyMeters = null))
        }
    }

    protected class FakeLocations : LocationRepository {
        private val updates = MutableSharedFlow<LocationUpdate>(extraBufferCapacity = 64)
        override suspend fun getCurrentLocation(): Result<Coordinates> = Result.failure(IllegalStateException("unused"))
        override fun observeLocationUpdates(): Flow<LocationUpdate> = updates
        fun emit(update: LocationUpdate) = check(updates.tryEmit(update)) { "buffer is full" }
    }

    /** Keeps the debug and the error messages apart, so a test can check the level a failure is logged at. */
    protected class FakeLog : Logger {
        val messages = mutableListOf<String>()
        val errors = mutableListOf<String>()
        override fun debug(tag: String, message: String) {
            messages += message
        }

        override fun error(tag: String, message: String) {
            errors += message
        }
    }

    protected companion object {
        val ROUTE = listOf(0.0, 0.001, 0.002, 0.003, 0.00400, 0.00405, 0.00410, 0.00415)
            .map { Coordinates(latitude = 52.0 + it, longitude = 13.0) }
    }
}

/** The notifier posts and removes the notification on the session's transitions, with fakes and no service. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class SessionEndedNotifierTransitionsAndroidHostTest : SessionEndedNotifierHostFixture() {

    @Test
    fun `the route's end posts the notification with the title, the text, the channel and the tap target`() {
        startNotifierAndFinish()

        val notification = assertNotNull(posted)
        assertEquals("Route completed", notification.extras.getString(Notification.EXTRA_TITLE))
        assertEquals(SessionEndedNotifier.CHANNEL_ID, notification.channelId)
        assertTrue(notification.flags and Notification.FLAG_AUTO_CANCEL != 0)
        val tap = shadowOf(assertNotNull(notification.contentIntent)).savedIntent
        assertEquals(TrackingService.ACTION_OPEN_TRACKING, tap.action)
        val channel = assertNotNull(notificationManager.getNotificationChannel(SessionEndedNotifier.CHANNEL_ID))
        assertEquals("Finished sessions", channel.name.toString())
        assertEquals(SessionEndedPostOutcome.Posted, notifier.lastPostOutcome)
        // The fake's texts ("m" or "km", as the domain's were); the values asked are the route's distance and the
        // constant clock's time.
        val text = notification.extras.getCharSequence(Notification.EXTRA_TEXT).toString()
        assertTrue(Regex("""^\d[\d.,]* (m|km) in 00:00\. Tap to save it\.$""").matches(text), text)
        val finished = manager.currentState.value as TrackingState.Finished
        assertEquals(listOf(finished.metrics.distanceMeters), metricTexts.distancesAsked)
        assertEquals(listOf(0L), metricTexts.elapsedTimesAsked)
    }

    @Test
    fun `with notifications off nothing is posted and the outcome says so`() {
        shadowOf(notificationManager).setNotificationsEnabled(false)

        startNotifierAndFinish()

        assertNull(posted)
        assertEquals(SessionEndedPostOutcome.NotificationsDisabled, notifier.lastPostOutcome)
        assertTrue(logger.messages.any { it.contains("Notifications are off") }, logger.messages.toString())
        assertTrue(logger.errors.isEmpty(), "notifications off is the user's choice, not a failure: ${logger.errors}")
    }

    @Test
    @Config(sdk = [35], shadows = [ThrowingNotificationManagerShadow::class])
    fun `a refused post is logged as Failed and does not crash`() {
        startNotifierAndFinish()

        assertNull(posted)
        assertEquals(SessionEndedPostOutcome.Failed, notifier.lastPostOutcome)
        assertTrue(
            logger.errors.any { it == "Posting the session-ended notification failed: SecurityException" },
            "a failed post is logged at error level (owner decision of 2026-12-03): ${logger.errors}"
        )
    }

    @Test
    @Config(sdk = [35], shadows = [FailingOnceNotificationManagerShadow::class])
    fun `a post that throws something else is logged as Failed, does not crash, and the next route end posts`() {
        FailingOnceNotificationManagerShadow.failuresLeft = 1

        startNotifierAndFinish()

        assertNull(posted)
        assertEquals(SessionEndedPostOutcome.Failed, notifier.lastPostOutcome)
        assertTrue(
            logger.errors.any { it == "Posting the session-ended notification failed: UnsupportedOperationException" },
            "a failed post is logged at error level (owner decision of 2026-12-03): ${logger.errors}"
        )

        startPlanned()
        ROUTE.drop(1).forEach {
            locations.emit(LocationUpdate.Success(it, speedMetersPerSecond = null, accuracyMeters = null))
        }

        assertNotNull(posted)
        assertEquals(SessionEndedPostOutcome.Posted, notifier.lastPostOutcome)
    }

    @Test
    fun `stop and discard post nothing`() {
        registerLauncherActivity()
        notifier.start(manager)
        startPlanned()
        manager.stop()
        runBlocking { manager.discard() }

        assertNull(posted)
        assertNull(notifier.lastPostOutcome)
    }

    @Test
    fun `saving the finished session, or starting a new one, removes the notification`() {
        startNotifierAndFinish()
        assertNotNull(posted)

        runBlocking { manager.clearSession() }

        assertNull(posted)
        startPlanned()
        ROUTE.drop(1).forEach {
            locations.emit(LocationUpdate.Success(it, speedMetersPerSecond = null, accuracyMeters = null))
        }
        assertNotNull(posted)
        startPlanned()

        assertNull(posted)
    }

    @Test
    fun `a notification from an earlier process is not removed by a start`() {
        notificationManager.notify(SessionEndedNotifier.NOTIFICATION_ID, Notification.Builder(context, "left").build())

        notifier.start(manager)
        startPlanned()

        assertNotNull(posted)
    }

    @Test
    fun `starting the notifier twice collects once`() {
        notifier.start(manager)
        val job = assertNotNull(notifierScope.coroutineContext[Job])
        assertEquals(2, job.children.count())

        notifier.start(manager)

        assertEquals(2, job.children.count())
    }
}

/** A failed or a normal removal of the notification is recorded as state. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class SessionEndedNotifierRemovalAndroidHostTest : SessionEndedNotifierHostFixture() {

    @Test
    fun `a normal removal is recorded as Removed`() {
        startNotifierAndFinish()
        assertNull(notifier.lastRemovalOutcome)

        runBlocking { manager.clearSession() }

        assertNull(posted)
        assertEquals(SessionEndedRemovalOutcome.Removed, notifier.lastRemovalOutcome)
    }

    @Test
    @Config(sdk = [35], shadows = [ThrowingCancelNotificationManagerShadow::class])
    fun `a removal that throws is recorded as Failed, does not crash, and a later route end still posts`() {
        startNotifierAndFinish()
        assertNotNull(posted)

        runBlocking { manager.clearSession() }

        assertEquals(SessionEndedRemovalOutcome.Failed, notifier.lastRemovalOutcome)
        assertTrue(
            "Removing the session-ended notification failed: UnsupportedOperationException" in logger.messages,
            logger.messages.toString()
        )

        startPlanned()
        ROUTE.drop(1).forEach {
            locations.emit(LocationUpdate.Success(it, speedMetersPerSecond = null, accuracyMeters = null))
        }

        assertEquals(SessionEndedPostOutcome.Posted, notifier.lastPostOutcome)
    }
}

/** A system that refuses the post, as a revoked notification permission does. */
@Implements(NotificationManager::class)
class ThrowingNotificationManagerShadow : ShadowNotificationManager() {
    @Implementation
    override fun notify(id: Int, notification: Notification) {
        throw SecurityException("refused")
    }

    @Implementation
    override fun notify(tag: String?, id: Int, notification: Notification) {
        throw SecurityException("refused")
    }
}

/** A system whose post fails with an exception that is not a [SecurityException], for the first calls only. */
@Implements(NotificationManager::class)
class FailingOnceNotificationManagerShadow : ShadowNotificationManager() {
    @Implementation
    override fun notify(id: Int, notification: Notification) {
        if (failuresLeft > 0) {
            failuresLeft--
            throw UnsupportedOperationException("broken")
        }
        super.notify(id, notification)
    }

    companion object {
        @Volatile
        var failuresLeft: Int = 0
    }
}

/** A system whose removal fails with an exception that is not a cancellation. */
@Implements(NotificationManager::class)
class ThrowingCancelNotificationManagerShadow : ShadowNotificationManager() {
    @Implementation
    override fun cancel(id: Int) {
        throw UnsupportedOperationException("broken")
    }
}

/**
 * An event the manager sent while no notifier collected (the channel keeps it for the first collector), and what
 * the notifier does with it when it starts later: the four cases of the queue entry
 * `session-ended-buffered-event-test`.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class SessionEndedNotifierBufferedEventAndroidHostTest : SessionEndedNotifierHostFixture() {

    /** A planned session walked to its route's end with no notifier collecting: its event is buffered. */
    private fun walkAPlannedSessionToItsEnd(route: List<Coordinates> = ROUTE) {
        manager.start(route.first(), ActivityType.Running, route)
        route.drop(1).forEach {
            locations.emit(LocationUpdate.Success(it, speedMetersPerSecond = null, accuracyMeters = null))
        }
        check(manager.currentState.value is TrackingState.Finished) { "the walk did not end the session" }
    }

    private fun startTheNotifier() {
        registerLauncherActivity()
        notifier.start(manager)
    }

    @Test
    fun `1 an event buffered before the notifier starts is posted once, and a second start collects nothing more`() {
        walkAPlannedSessionToItsEnd()

        startTheNotifier()
        assertNotNull(posted, "the buffered event was not posted")
        assertEquals(SessionEndedPostOutcome.Posted, notifier.lastPostOutcome)

        notificationManager.cancelAll()
        notifier.start(manager)
        assertNull(posted, "the event was delivered a second time")
    }

    @Test
    fun `2 a buffered event of a session that has left Finished posts nothing`() {
        walkAPlannedSessionToItsEnd()
        runBlocking { manager.clearSession() }

        startTheNotifier()

        assertNull(posted, "posted for a session that was already saved or discarded")
    }

    @Test
    fun `3 a buffered event posts nothing for another session's Finished`() {
        walkAPlannedSessionToItsEnd()
        runBlocking { manager.clearSession() }
        startPlanned()
        manager.stop()
        assertTrue(manager.currentState.value is TrackingState.Finished, "the second session is not Finished")

        startTheNotifier()

        assertNull(posted, "posted the first session's route end for the second session, which the user stopped")
    }

    @Test
    fun `4 a buffered event of the same session still Finished is posted`() {
        walkAPlannedSessionToItsEnd()
        val finished = manager.currentState.value as TrackingState.Finished

        startTheNotifier()

        val text = assertNotNull(posted).extras.getCharSequence(Notification.EXTRA_TEXT).toString()
        assertTrue(text.isNotEmpty() && finished.metrics.distanceMeters > 0.0, text)
        assertEquals(SessionEndedPostOutcome.Posted, notifier.lastPostOutcome)
    }

    @Test
    fun `5 a session that leaves Finished during the post, before the state is watched, leaves no notification`() {
        walkAPlannedSessionToItsEnd()
        registerLauncherActivity()
        val textsThatDiscard = object : NotificationMetricTexts by metricTexts {
            override fun elapsedTime(millis: Long): String {
                runBlocking { manager.clearSession() }
                return metricTexts.elapsedTime(millis)
            }
        }
        val discardedDuringThePost = SessionEndedNotifier(context, logger, textsThatDiscard, notifierScope)

        discardedDuringThePost.start(manager)

        assertEquals(SessionEndedPostOutcome.Posted, discardedDuringThePost.lastPostOutcome)
        assertNull(posted, "the notification of a session that was already discarded stays")
    }

    @Test
    fun `6 the late removal of a session that has left keeps the notification of the next session that ended`() {
        walkAPlannedSessionToItsEnd()
        registerLauncherActivity()
        // With the same route and the constant clock, the two Finished states would be equal.
        val anotherRoute = ROUTE.map { it.copy(longitude = it.longitude + 1.0) }
        var isFirstPost = true
        val textsThatEndTheNextSession = object : NotificationMetricTexts by metricTexts {
            override fun elapsedTime(millis: Long): String {
                if (isFirstPost) {
                    isFirstPost = false
                    runBlocking { manager.clearSession() }
                    walkAPlannedSessionToItsEnd(anotherRoute)
                }
                return metricTexts.elapsedTime(millis)
            }
        }
        // Queues what the notifier launches, so the first session's removal runs after the second session's post.
        val queued = CoroutineScope(SupervisorJob() + StandardTestDispatcher(scheduler))
        SessionEndedNotifier(context, logger, textsThatEndTheNextSession, queued).start(manager)

        scheduler.runCurrent()

        assertEquals(2, metricTexts.elapsedTimesAsked.size, "both sessions were posted")
        assertNotNull(posted, "the removal of the first session took the second session's notification")

        runBlocking { manager.clearSession() }
        scheduler.runCurrent()

        assertNull(posted)
    }
}
