package dev.roozbahani.trailmetrics

import android.app.ActivityManager
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.model.isWaitingForFirstFix
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import kotlin.test.assertEquals
import kotlin.test.assertFalse

/**
 * The notification's Pause and Resume act at once and do not open the app (`design/notification/spec.md`,
 * "Behaviour"). Not provable on the JVM: it needs the real shade drawing the custom views, and the system starting the
 * service from their `PendingIntent`s while the app has no Activity.
 */
@RunWith(AndroidJUnit4::class)
class NotificationPauseAndResumeTest {

    @get:Rule
    val session = LiveSessionRule()

    private val shade = TrackingNotificationShade(session)
    private val activityManager =
        InstrumentationRegistry.getInstrumentation().targetContext.getSystemService(ActivityManager::class.java)

    @Test
    fun pauseAndThenResumeInTheShadeActWithoutOpeningTheApp() {
        // Pause is disabled until then.
        session.eventually({ "no first fix came. ${session.screenState()}" }) {
            val state = session.manager.currentState.value
            state is TrackingState.Tracking && !state.isWaitingForFirstFix()
        }
        session.eventually({ "the app still has a task before the test" }) { activityManager.appTasks.isEmpty() }
        shade.open()

        shade.tapButton("Pause")
        session.eventually({ "the session is ${stateName()} after the notification's Pause" }) {
            session.manager.currentState.value is TrackingState.Paused
        }

        shade.tapButton("Resume")
        session.eventually({ "the session is ${stateName()} after the notification's Resume" }) {
            session.manager.currentState.value is TrackingState.Tracking
        }

        // The notification that follows the Resume is the positive signal before the absence.
        session.eventually({ "the notification does not offer Pause again. ${session.screenState()}" }) {
            session.device.hasObject(By.pkg("com.android.systemui").text("Pause"))
        }
        assertEquals(0, activityManager.appTasks.size, "the app was opened")
        assertFalse(session.device.hasObject(By.pkg(session.packageName)), "the app is on screen")
    }

    private fun stateName() = session.manager.currentState.value::class.simpleName
}
