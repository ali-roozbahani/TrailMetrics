package dev.roozbahani.trailmetrics.feature.route

import android.content.pm.ApplicationInfo
import android.os.StrictMode
import androidx.activity.ComponentActivity
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import com.google.maps.android.compose.rememberCameraPositionState
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.map.TrailGoogleMap
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
import dev.roozbahani.trailmetrics.core.testing.ShadowMapView
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import kotlin.test.assertEquals

/** A shown map ends StrictMode's reports of slow work on the main thread in a debug build, and nothing else. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], shadows = [ShadowMapView::class])
class MapThreadPolicyTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    @Before
    fun setUp() {
        FakeGoogleMap.installFactories()
        FakeGoogleMap.current = FakeGoogleMap()
    }

    @After
    fun tearDown() {
        FakeGoogleMap.current = null
        FakeGoogleMap.uninstallFactories()
        // StrictMode's policies are process-wide.
        StrictMode.setThreadPolicy(StrictMode.ThreadPolicy.LAX)
        StrictMode.setVmPolicy(StrictMode.VmPolicy.LAX)
    }

    private fun threadPolicyAfterMap(isDebuggable: Boolean): String {
        val info = composeRule.activity.applicationInfo
        val flag = ApplicationInfo.FLAG_DEBUGGABLE
        info.flags = if (isDebuggable) info.flags or flag else info.flags and flag.inv()
        composeRule.runOnUiThread {
            StrictMode.setThreadPolicy(REPORTING)
            StrictMode.setVmPolicy(LEAK_CHECKS)
        }
        composeRule.setContent {
            TrailMetricsTheme { TrailGoogleMap(cameraPositionState = rememberCameraPositionState()) {} }
        }
        composeRule.waitForIdle()
        return composeRule.runOnUiThread { StrictMode.getThreadPolicy().toString() }
    }

    @Test
    fun `in a debug build a shown map leaves only the system's own check for network calls`() {
        val systemPolicy = StrictMode.ThreadPolicy.Builder().detectNetwork().penaltyDeathOnNetwork().build()

        assertEquals(systemPolicy.toString(), threadPolicyAfterMap(isDebuggable = true))
        assertEquals(LEAK_CHECKS.toString(), StrictMode.getVmPolicy().toString(), "the leak checks stay on")
    }

    @Test
    fun `in a release build a shown map changes no policy`() {
        assertEquals(REPORTING.toString(), threadPolicyAfterMap(isDebuggable = false))
        assertEquals(LEAK_CHECKS.toString(), StrictMode.getVmPolicy().toString())
    }

    private companion object {
        val REPORTING: StrictMode.ThreadPolicy = StrictMode.ThreadPolicy.Builder().detectAll().penaltyLog().build()
        val LEAK_CHECKS: StrictMode.VmPolicy =
            StrictMode.VmPolicy.Builder().detectActivityLeaks().detectLeakedClosableObjects().penaltyLog().build()
    }
}
