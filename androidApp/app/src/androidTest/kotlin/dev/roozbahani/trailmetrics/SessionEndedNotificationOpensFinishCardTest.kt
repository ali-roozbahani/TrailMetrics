package dev.roozbahani.trailmetrics

import android.app.Notification
import android.app.NotificationManager
import android.os.ParcelFileDescriptor
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.Until
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.data.tracking.SessionEndedNotifier
import org.junit.After
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.koin.core.context.GlobalContext
import kotlin.test.assertEquals
import kotlin.test.assertNotNull

/**
 * A planned session that reaches the end of its route posts the "Route completed" notification, and the notification's
 * tap opens the Tracking screen on the Finish card. Not provable on the JVM: it needs the real graph (the notifier
 * started by the real service), the system's handling of the `PendingIntent` and an Activity the system creates. The
 * fixes come from a test provider of the `gps` provider (`cmd location providers`, from the shell). (Names are
 * camelCase: backtick names do not dex at minSdk 26.)
 */
@RunWith(AndroidJUnit4::class)
class SessionEndedNotificationOpensFinishCardTest {

    @get:Rule
    val session = LiveSessionRule()

    private val device = session.device

    @After
    fun removeTestProvider() {
        PROVIDERS.forEach { shell("cmd location providers remove-test-provider $it") }
    }

    // executeShellCommandRwe returns [stdout (read), stdin (write), stderr (read)].
    // Standard output and standard error of one shell command, as the shell user runs it; read on a thread that is
    // given up after SHELL_TIMEOUT_MS, so a command that never ends fails the test instead of hanging it.
    private fun shell(command: String): String {
        val streams = InstrumentationRegistry.getInstrumentation().uiAutomation.executeShellCommandRwe(command)
        // The write side of standard input: nothing to write, and an open one can keep the command waiting.
        streams[1].close()
        var output = "<timeout: $command>"
        val reader = Thread {
            output = listOf(streams[0], streams[2]).joinToString("") { fd ->
                ParcelFileDescriptor.AutoCloseInputStream(fd).use { it.readBytes().decodeToString() }
            }.trim()
        }.apply { isDaemon = true; start() }
        reader.join(SHELL_TIMEOUT_MS)
        return output
    }

    private val shellOutputs = mutableListOf<String>()

    private fun sendFix(point: Coordinates) {
        PROVIDERS.forEach {
            shellOutputs += shell(
                "cmd location providers set-test-provider-location $it " +
                    "--location ${point.latitude},${point.longitude} --accuracy 5"
            )
        }
    }

    @Test(timeout = TEST_TIMEOUT_MS)
    fun theRoutesEndPostsTheNotificationAndItsTapOpensTheFinishCard() {
        // TrackingService reads the notifier with getOrNull(), so a missing binding would otherwise fail silently.
        assertNotNull(
            GlobalContext.get().getOrNull<SessionEndedNotifier>(),
            "SessionEndedNotifier is not resolvable from the running app's Koin graph"
        )
        // The session LiveSessionRule started has no plan: a planned start replaces it. Not a discard first: stopping
        // the service before it called startForeground() is a crash of the app.
        // The shell user (uid 2000) may not mock locations until its app op is allowed.
        shellOutputs += shell("cmd appops set --uid 2000 MOCK_LOCATION allow")
        PROVIDERS.forEach {
            shellOutputs += shell("cmd location providers add-test-provider $it")
            shellOutputs += shell("cmd location providers set-test-provider-enabled $it true")
        }
        session.manager.start(ROUTE.first(), ActivityType.Running, ROUTE)

        ROUTE.forEachIndexed { index, point ->
            // A fix at a time, each one taken in before the next: it is the last point of the recorded path.
            session.eventually({
                "fix $index never reached the session: ${session.manager.currentState.value}; " +
                    "shell ${shellOutputs.distinct()}"
            }) {
                sendFix(point)
                when (val state = session.manager.currentState.value) {
                    is TrackingState.Finished -> true
                    is TrackingState.Tracking -> state.metrics.path.lastOrNull() == point
                    else -> false
                }
            }
        }

        val notificationManager = InstrumentationRegistry.getInstrumentation().targetContext
            .getSystemService(NotificationManager::class.java)
        var posted: Notification? = null
        session.eventually({
            "the session-ended notification never appeared: state ${session.manager.currentState.value}, " +
                "progress ${session.manager.routeProgress.value}, outcome " +
                "${GlobalContext.get().get<SessionEndedNotifier>().lastPostOutcome}, active " +
                "${notificationManager.activeNotifications.map { it.id }}, shell ${shellOutputs.distinct()} "
        }) {
            posted = notificationManager.activeNotifications.firstOrNull { it.id == NOTIFICATION_ID }?.notification
            posted != null
        }
        val notification = assertNotNull(posted)
        assertEquals("Route completed", notification.extras.getString(Notification.EXTRA_TITLE))

        assertNotNull(notification.contentIntent).send()

        assertNotNull(
            device.wait(Until.findObject(By.pkg(session.packageName).text("Finish")), LiveSessionRule.WAIT_MS),
            "the Finish card is not shown after tapping the notification. ${session.screenState()}"
        )
    }

    private companion object {
        const val NOTIFICATION_ID = 3
        const val TEST_TIMEOUT_MS = 150_000L
        val PROVIDERS = listOf("gps", "fused")
        const val SHELL_TIMEOUT_MS = 5_000L

        /** Five points ~111 m apart, then three ~5.6 m apart; the last three count as the end. */
        val ROUTE = listOf(0.0, 0.001, 0.002, 0.003, 0.00400, 0.00405, 0.00410, 0.00415)
            .map { Coordinates(latitude = 52.0 + it, longitude = 13.0) }
    }
}
