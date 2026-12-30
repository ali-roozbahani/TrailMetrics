package dev.roozbahani.trailmetrics.core.error

import android.content.Context
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import kotlin.test.assertEquals

/** The words the user reads for each error. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class RouteUiErrorTextTest {

    private val context: Context = RuntimeEnvironment.getApplication()

    @Test
    fun `each error has the text of its cause`() {
        val texts = listOf(
            RouteUiError.LocationUnavailable to "Unable to retrieve your current location",
            RouteUiError.MissingLocationPermission to "Location permission is missing",
            RouteUiError.General to "Something went wrong. Please try again.",
            RouteUiError.NoConnection to "No internet connection. Check your connection and try again."
        )

        texts.forEach { (error, text) -> assertEquals(text, context.getString(error.stringRes), "$error") }
    }
}
