package dev.roozbahani.trailmetrics

import android.Manifest
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.Until
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.RoutePoint
import dev.roozbahani.trailmetrics.domain.route.RouteDraftStore
import dev.roozbahani.trailmetrics.domain.route.StoredRouteDraft
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.koin.core.context.GlobalContext
import kotlin.test.assertNotNull

/**
 * The Route screen's waypoint marker has a node in the accessibility tree, the one TalkBack reads. The marker is
 * drawn by the Maps SDK, not by Compose: maps-compose renders the marker's composable content to a bitmap, and the
 * SDK makes a virtual node of the map view per marker whose description is the marker's title and snippet
 * ("<title>. <snippet>", as the Start / Finish marker's "Start / Finish. "). Not provable on the JVM because
 * Robolectric does not run the Maps SDK that creates that node.
 */
@RunWith(AndroidJUnit4::class)
class WaypointMarkerContentDescriptionTest {

    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val device: UiDevice = UiDevice.getInstance(instrumentation)
    private val packageName: String = instrumentation.targetContext.packageName
    private val draftStore: RouteDraftStore = GlobalContext.get().get()

    @Before
    fun seedPlan() {
        listOf(
            Manifest.permission.ACCESS_FINE_LOCATION,
            Manifest.permission.ACCESS_COARSE_LOCATION
        ).forEach { instrumentation.uiAutomation.grantRuntimePermission(packageName, it) }
        runBlocking { draftStore.save(PLAN) }
    }

    @After
    fun clearPlan() {
        runBlocking { draftStore.clear() }
        device.pressHome()
    }

    @Test
    fun waypointMarkerHasItsContentDescription() {
        val result = device.executeShellCommand("am start -n $packageName/.MainActivity")
        check(!result.contains("Error")) { "am start failed: $result" }
        assertNotNull(
            device.wait(Until.findObject(By.pkg(packageName).text("Reset route")), WAIT_MS),
            "the Route screen is not shown (no Reset route button in the panel)"
        )

        assertNotNull(
            device.wait(Until.findObject(By.pkg(packageName).descStartsWith(WAYPOINT_DESCRIPTION)), WAIT_MS),
            "no node on the map has the waypoint marker's description \"$WAYPOINT_DESCRIPTION\""
        )
    }

    private companion object {
        const val WAIT_MS = LiveSessionRule.WAIT_MS
        const val WAYPOINT_DESCRIPTION = "Waypoint, tap to remove"
        val START = Coordinates(47.0, 8.0)
        val PLAN = StoredRouteDraft(
            startPoint = START,
            waypoints = listOf(RoutePoint(Coordinates(47.001, 8.0), 0)),
            generatedRoute = null,
            activityType = ActivityType.Running
        )
    }
}
