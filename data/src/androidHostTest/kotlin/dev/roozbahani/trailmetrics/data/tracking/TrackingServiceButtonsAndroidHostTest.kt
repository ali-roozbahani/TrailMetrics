package dev.roozbahani.trailmetrics.data.tracking

import android.app.Service
import android.content.Intent
import android.os.Looper
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.tracking.StoredTrackingSession
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.StandardTestDispatcher
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.android.controller.ServiceController
import org.robolectric.annotation.Config
import org.robolectric.annotation.Implementation
import org.robolectric.annotation.Implements
import org.robolectric.shadows.ShadowService
import java.time.Duration
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertNotSame
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue

/** A tap on the notification's Pause or Resume, which reaches the service as a start with the button's action. */
@OptIn(ExperimentalCoroutinesApi::class) // the test dispatchers have no stable replacement
open class TrackingServiceButtonsFixture : TrackingServiceHostFixture() {

    protected val pause = Intent("dev.roozbahani.trailmetrics.action.PAUSE_TRACKING")
    protected val resume = Intent("dev.roozbahani.trailmetrics.action.RESUME_TRACKING")

    private var lastStartId = 0

    protected fun ServiceController<TrackingService>.start(intent: Intent?) {
        StopsForLatestStartShadow.latestStartId = ++lastStartId
        startCommand(intent, lastStartId)
    }

    protected fun recordingService(): ServiceController<TrackingService> {
        startGraph()
        manager.start(Coordinates(47.0, 8.0), ActivityType.Running)
        return createdService().apply {
            start(Intent())
            receiveFix()
        }
    }

    /** A process that has not built the manager yet; [buildManager] lets it finish. */
    protected fun serviceInNewProcess(): ServiceController<TrackingService> {
        startGraph(lazyManager = OffMainLazy(lazy { manager }, StandardTestDispatcher(scheduler)))
        return createdService()
    }

    protected fun buildManager() {
        scheduler.runCurrent()
        shadowOf(Looper.getMainLooper()).idle()
    }

    protected fun foregroundSubText(controller: ServiceController<TrackingService>): String? =
        shadowOf(controller.get()).lastForegroundNotification?.subText()

    protected fun assertEnded(controller: ServiceController<TrackingService>) {
        assertTrue(shadowOf(controller.get()).isStoppedBySelf, "the service stays")
        assertTrue(shadowOf(controller.get()).isForegroundStopped, "the tracking notification stays")
    }

    protected fun assertKept(controller: ServiceController<TrackingService>) {
        assertFalse(shadowOf(controller.get()).isStoppedBySelf)
        assertFalse(shadowOf(controller.get()).isForegroundStopped)
    }
}

/** The buttons over a session that is live in this process. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], shadows = [StopsForLatestStartShadow::class])
class TrackingServiceButtonsAndroidHostTest : TrackingServiceButtonsFixture() {

    @Test
    fun `Pause pauses and Resume records on, and the notification follows`() {
        val controller = recordingService()

        controller.start(pause)
        assertIs<TrackingState.Paused>(manager.currentState.value)
        assertEquals("Running · Paused", posted(NOTIFICATION_ID)?.subText())
        assertEquals(0, locationRepository.activeUpdateCollectors)

        controller.start(resume)
        assertIs<TrackingState.Tracking>(manager.currentState.value)
        assertEquals("Running", posted(NOTIFICATION_ID)?.subText())
        assertEquals(1, locationRepository.activeUpdateCollectors)
        assertKept(controller)
        assertNull(posted(TrackingService.RESTORED_NOTIFICATION_ID))
    }

    @Test
    fun `a button pressed twice does nothing the second time`() {
        val controller = recordingService()

        repeat(2) { controller.start(pause) }
        assertIs<TrackingState.Paused>(manager.currentState.value)
        assertKept(controller)

        val startsBefore = serviceLauncher.starts
        repeat(2) { controller.start(resume) }
        assertIs<TrackingState.Tracking>(manager.currentState.value)
        assertEquals(startsBefore + 1, serviceLauncher.starts)
        assertEquals(1, locationRepository.activeUpdateCollectors)
        assertKept(controller)
    }

    @Test
    fun `buttons start no second collector of the session's state`() {
        val controller = recordingService()
        controller.start(pause)
        controller.start(resume)
        // The start that the manager's own resume asks for.
        controller.start(Intent())
        metricTexts.distancesAsked.clear()

        receiveFix()
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(10))

        assertEquals(1, metricTexts.distancesAsked.size, "one state must be drawn once")
    }

    @Test
    fun `new metrics replace the notification at most every 10 s, and a button's answer at once`() {
        val controller = recordingService()
        val first = posted(NOTIFICATION_ID)

        repeat(3) {
            shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(3))
            receiveFix()
        }
        assertSame(first, posted(NOTIFICATION_ID), "replaced under the finger before 10 s")

        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(1))
        assertNotSame(first, posted(NOTIFICATION_ID), "the metrics of the last fix never came")

        controller.start(pause)
        assertEquals("Running · Paused", posted(NOTIFICATION_ID)?.subText())
    }

    @Test
    fun `Pause does nothing while the first fix is waited for`() {
        startGraph()
        manager.start(Coordinates(47.0, 8.0), ActivityType.Running)
        val controller = createdService()
        controller.start(Intent())

        controller.start(pause)

        assertIs<TrackingState.Tracking>(manager.currentState.value)
        assertEquals("Running · Finding your location…", posted(NOTIFICATION_ID)?.subText())
        assertKept(controller)
    }

    @Test
    fun `Resume does nothing while the session is being saved`() {
        val controller = recordingService()
        controller.start(pause)
        manager.sessionSave.begin()

        controller.start(resume)

        assertIs<TrackingState.Paused>(manager.currentState.value)
        assertKept(controller)
    }

    @Test
    fun `a start over a live session never shows the waiting state`() {
        val controller = recordingService()

        controller.start(pause)
        // Posted before the tap is answered: the session as it was.
        assertEquals("Running", foregroundSubText(controller))

        controller.start(resume)
        assertEquals("Running · Paused", foregroundSubText(controller))

        controller.start(Intent())
        assertEquals("Running", foregroundSubText(controller))
    }
}

/** The buttons of a notification that is older than the session's end. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], shadows = [StopsForLatestStartShadow::class])
class TrackingServiceButtonsAfterTheEndAndroidHostTest : TrackingServiceButtonsFixture() {

    @Test
    fun `Pause after the session ended changes nothing and the service goes away`() =
        assertDoesNothingAfterTheEnd(pause)

    @Test
    fun `Resume after the session ended changes nothing and the service goes away`() =
        assertDoesNothingAfterTheEnd(resume)

    @Test
    fun `a button on a session that just finished leaves no second notice of its end`() {
        val controller = recordingService()
        manager.stop()
        shadowOf(Looper.getMainLooper()).idle()

        controller.start(resume)

        assertIs<TrackingState.Finished>(manager.currentState.value)
        assertEnded(controller)
        assertNull(posted(TrackingService.RESTORED_NOTIFICATION_ID))
    }

    private fun assertDoesNothingAfterTheEnd(button: Intent) {
        val controller = recordingService()
        runBlocking { manager.discard() }
        shadowOf(Looper.getMainLooper()).idle()

        controller.start(button)

        assertEquals(TrackingState.Idle, manager.currentState.value)
        assertEnded(controller)
        assertNull(posted(TrackingService.RESTORED_NOTIFICATION_ID))
        assertEquals(0, locationRepository.activeUpdateCollectors)
    }
}

/** The buttons in a process that was started for them. */
@OptIn(ExperimentalCoroutinesApi::class) // the test dispatchers have no stable replacement
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], shadows = [StopsForLatestStartShadow::class])
class TrackingServiceButtonsInNewProcessAndroidHostTest : TrackingServiceButtonsFixture() {

    @Test
    fun `Resume in a new process restores the stored session and records on`() {
        storePausedSession()
        val controller = serviceInNewProcess()

        controller.start(resume)
        assertEquals("Finding your location…", foregroundSubText(controller))
        buildManager()

        assertIs<TrackingState.Tracking>(manager.currentState.value)
        assertEquals("Running", posted(NOTIFICATION_ID)?.subText())
        assertEquals(1, locationRepository.activeUpdateCollectors)
        assertEquals(1, serviceLauncher.starts)
        assertKept(controller)
    }

    @Test
    fun `Pause in a new process leaves the notice a restart leaves`() {
        storePausedSession()
        val controller = serviceInNewProcess()

        controller.start(pause)
        buildManager()

        assertEquals(
            "Paused - 850 m, tap to continue",
            assertNotNull(posted(TrackingService.RESTORED_NOTIFICATION_ID)).text()
        )
        assertEnded(controller)
    }

    @Test
    fun `a button in a new process with nothing stored ends the service`() {
        val controller = serviceInNewProcess()

        controller.start(resume)
        buildManager()

        assertEnded(controller)
        assertNull(posted(TrackingService.RESTORED_NOTIFICATION_ID))
    }

    @Test
    fun `Resume of a stored finished session leaves the finished notice`() {
        store.stored = StoredTrackingSession(TrackingState.Finished(metrics(850.0)), ActivityType.Running, 0L)
        val controller = serviceInNewProcess()

        controller.start(resume)
        buildManager()

        assertEquals(
            "Finished - not saved, tap to save",
            assertNotNull(posted(TrackingService.RESTORED_NOTIFICATION_ID)).text()
        )
        assertEnded(controller)
    }

    @Test
    fun `a button whose read fails leaves the restore-failed notice and ends the service`() {
        store.loadFailure = IllegalStateException("unreadable")
        val controller = serviceInNewProcess()

        listOf(pause, resume).forEach { button ->
            notificationManager.cancel(TrackingService.RESTORED_NOTIFICATION_ID)
            controller.start(button)
            buildManager()

            assertEquals(
                "Could not restore your saved session, tap to open",
                assertNotNull(posted(TrackingService.RESTORED_NOTIFICATION_ID)).text()
            )
            assertEnded(controller)
        }
    }

    @Test
    fun `a manager that cannot be built ends in the restore-failed notice too`() {
        startGraph(
            lazyManager = OffMainLazy(
                lazy<TrackingSessionManager> { error("no database") },
                StandardTestDispatcher(scheduler)
            )
        )
        val controller = createdService()

        controller.start(resume)
        buildManager()

        assertNotNull(posted(TrackingService.RESTORED_NOTIFICATION_ID))
        assertEnded(controller)
    }

    @Test
    fun `quick taps while the manager is built are answered in their order`() {
        storePausedSession()
        val controller = serviceInNewProcess()

        controller.start(resume)
        controller.start(pause)
        controller.start(resume)
        buildManager()
        assertIs<TrackingState.Tracking>(manager.currentState.value)
        assertKept(controller)
        assertEquals(1, locationRepository.activeUpdateCollectors)
    }

    @Test
    fun `a Resume tapped while a restart restores the session is not lost`() {
        storePausedSession()
        val controller = serviceInNewProcess()

        controller.start(null)
        controller.start(resume)
        buildManager()

        assertIs<TrackingState.Tracking>(manager.currentState.value)
        assertKept(controller)
        assertNull(posted(TrackingService.RESTORED_NOTIFICATION_ID))
        assertEquals("Running", posted(NOTIFICATION_ID)?.subText())
    }

    private fun storePausedSession() {
        val recorded = metrics(850.0).copy(path = listOf(Coordinates(47.0, 8.0), Coordinates(47.008, 8.0)))
        store.stored = StoredTrackingSession(TrackingState.Paused(recorded), ActivityType.Running, 0L)
    }
}

/** As the system does: a stop for a start that is not the latest one is refused. Robolectric's always stops. */
@Implements(Service::class)
class StopsForLatestStartShadow : ShadowService() {

    @Implementation
    override fun stopSelfResult(startId: Int): Boolean = startId == latestStartId && super.stopSelfResult(startId)

    companion object {
        var latestStartId = 0
    }
}
