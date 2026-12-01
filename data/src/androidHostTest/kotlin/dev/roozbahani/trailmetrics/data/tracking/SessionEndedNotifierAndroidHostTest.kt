package dev.roozbahani.trailmetrics.data.tracking

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import dev.roozbahani.trailmetrics.data.R
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import kotlin.test.assertEquals

/** The session-ended notification's texts are string resources of `data`, with the wording the owner approved (D2, D3). */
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
