package dev.roozbahani.trailmetrics.core.ui.permission

import android.Manifest
import android.net.Uri
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.LocalActivityResultRegistryOwner
import androidx.activity.result.ActivityResultRegistry
import androidx.activity.result.ActivityResultRegistryOwner
import androidx.activity.result.contract.ActivityResultContract
import androidx.annotation.StringRes
import androidx.compose.material3.Button
import androidx.compose.material3.Text
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.core.app.ActivityOptionsCompat
import dev.roozbahani.trailmetrics.core.ui.R
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * [rememberLocationPermissionRequest] in a tiny host under Robolectric. A recording [ActivityResultRegistry] stands in
 * for the system request: it records each launch and the test answers it. The permission state and the rationale
 * come from Robolectric's shadows, as the system would give them.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class LocationPermissionRequestTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private val registry = RecordingRegistry()
    private var grantedCalls = 0

    private fun showHost() {
        val owner = object : ActivityResultRegistryOwner {
            override val activityResultRegistry: ActivityResultRegistry = registry
        }
        composeRule.setContent {
            CompositionLocalProvider(LocalActivityResultRegistryOwner provides owner) {
                val locationRequest = rememberLocationPermissionRequest(onGranted = { grantedCalls++ })
                Button(onClick = { locationRequest.request() }) { Text(REQUEST_BUTTON) }
            }
        }
        composeRule.waitForIdle()
    }

    private fun clickRequest() {
        composeRule.onNodeWithText(REQUEST_BUTTON).performClick()
        composeRule.waitForIdle()
    }

    private fun clickText(@StringRes text: Int) {
        composeRule.onNodeWithText(string(text)).performClick()
        composeRule.waitForIdle()
    }

    private fun string(@StringRes id: Int): String = composeRule.activity.getString(id)

    private fun assertShown(@StringRes text: Int) {
        composeRule.onNodeWithText(string(text)).assertExists()
    }

    private fun assertNotShown(@StringRes text: Int) {
        composeRule.onNodeWithText(string(text)).assertDoesNotExist()
    }

    private fun assertNoDialog() {
        assertNotShown(R.string.permission_location_disclosure_title)
        assertNotShown(R.string.permission_location_denied_title)
    }

    private fun grantLocation(vararg permissions: String) =
        shadowOf(composeRule.activity.application).grantPermissions(*permissions)

    private fun denyLocation() = shadowOf(composeRule.activity.application).denyPermissions(*LOCATION_PERMISSIONS)

    private fun setRationaleDue(isDue: Boolean) {
        val packageManager = shadowOf(composeRule.activity.packageManager)
        LOCATION_PERMISSIONS.forEach { permission ->
            packageManager.setShouldShowRequestPermissionRationale(permission, isDue)
        }
    }

    /** Request, Continue, and the system's answer. */
    private fun requestAndAnswer(fine: Boolean, coarse: Boolean) {
        clickRequest()
        clickText(R.string.permission_location_continue)
        answer(fine = fine, coarse = coarse)
    }

    private fun answer(fine: Boolean, coarse: Boolean) {
        composeRule.runOnUiThread { registry.answer(fine = fine, coarse = coarse) }
        composeRule.waitForIdle()
    }

    @Test
    fun `already granted calls onGranted at once with no dialog and no system request`() {
        grantLocation(*LOCATION_PERMISSIONS)
        showHost()

        clickRequest()

        assertEquals(1, grantedCalls)
        assertNoDialog()
        assertTrue(registry.launches.isEmpty(), "no system request")
    }

    @Test
    fun `not granted shows the disclosure and launches nothing before Continue`() {
        showHost()

        clickRequest()

        assertShown(R.string.permission_location_disclosure_title)
        assertShown(R.string.permission_location_disclosure_text)
        assertNotShown(R.string.permission_location_rationale)
        assertTrue(registry.launches.isEmpty(), "no system request before Continue")
        assertEquals(0, grantedCalls)
    }

    @Test
    fun `Not now closes the disclosure and launches nothing`() {
        showHost()
        clickRequest()

        clickText(R.string.permission_location_not_now)

        assertNoDialog()
        assertTrue(registry.launches.isEmpty(), "no system request")
        assertEquals(0, grantedCalls)
    }

    @Test
    fun `Continue launches the system request for fine and coarse location together`() {
        showHost()
        clickRequest()

        clickText(R.string.permission_location_continue)

        assertNoDialog()
        assertEquals(1, registry.launches.size)
        assertContentEquals(
            arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION),
            registry.launches.single()
        )
        assertEquals(0, grantedCalls)
    }

    @Test
    fun `a result with only coarse location granted calls onGranted`() {
        showHost()

        requestAndAnswer(fine = false, coarse = true)

        assertEquals(1, grantedCalls)
        assertNoDialog()
    }

    @Test
    fun `a refusal while a rationale is due shows no settings dialog and the next request shows the rationale`() {
        showHost()
        clickRequest()
        clickText(R.string.permission_location_continue)
        // The user said no once: the system now asks for an explanation before the next request.
        setRationaleDue(true)

        answer(fine = false, coarse = false)

        assertNoDialog()
        assertEquals(0, grantedCalls)

        clickRequest()

        assertShown(R.string.permission_location_disclosure_title)
        assertShown(R.string.permission_location_rationale)
        assertShown(R.string.permission_location_disclosure_text)
        assertEquals(1, registry.launches.size, "no new system request before Continue")
    }

    @Test
    fun `a refusal with no rationale due shows the settings dialog and Open settings opens the app's details`() {
        showHost()
        setRationaleDue(false)

        requestAndAnswer(fine = false, coarse = false)

        assertShown(R.string.permission_location_denied_title)
        assertShown(R.string.permission_location_denied_text)
        assertEquals(0, grantedCalls)

        clickText(R.string.permission_location_open_settings)

        assertNoDialog()
        val started = assertNotNull(shadowOf(composeRule.activity).nextStartedActivity, "an activity started")
        assertEquals(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, started.action)
        assertEquals(Uri.fromParts("package", composeRule.activity.packageName, null), started.data)
    }

    @Test
    fun `Not now closes the settings dialog and opens nothing`() {
        showHost()

        requestAndAnswer(fine = false, coarse = false)
        clickText(R.string.permission_location_not_now)

        assertNoDialog()
        assertNull(shadowOf(composeRule.activity).nextStartedActivity)
    }

    @Test
    fun `the permission state is never cached - granted in settings after a refusal, the next request goes on`() {
        denyLocation()
        showHost()
        requestAndAnswer(fine = false, coarse = false)
        clickText(R.string.permission_location_not_now)

        // The user allows location in the app's settings and comes back.
        grantLocation(Manifest.permission.ACCESS_FINE_LOCATION)
        clickRequest()

        assertEquals(1, grantedCalls)
        assertNoDialog()
        assertEquals(1, registry.launches.size, "no new system request")
    }

    /** Records each system request instead of showing it; [answer] gives the system's result for the last one. */
    private class RecordingRegistry : ActivityResultRegistry() {
        val launches = mutableListOf<Array<String>>()
        private val requestCodes = mutableListOf<Int>()

        override fun <I, O> onLaunch(
            requestCode: Int,
            contract: ActivityResultContract<I, O>,
            input: I,
            options: ActivityOptionsCompat?
        ) {
            val permissions = assertNotNull(input as? Array<*>, "a permissions array").filterIsInstance<String>()
            launches += permissions.toTypedArray()
            requestCodes += requestCode
        }

        fun answer(fine: Boolean, coarse: Boolean) {
            val result = mapOf(
                Manifest.permission.ACCESS_FINE_LOCATION to fine,
                Manifest.permission.ACCESS_COARSE_LOCATION to coarse
            )
            assertTrue(dispatchResult(requestCodes.last(), result), "a launcher waits for the result")
        }
    }

    private companion object {
        const val REQUEST_BUTTON = "Request location"
    }
}
