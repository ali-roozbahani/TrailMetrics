package dev.roozbahani.trailmetrics

import android.Manifest
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.Until
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.RoutePoint
import dev.roozbahani.trailmetrics.domain.model.UserProfile
import dev.roozbahani.trailmetrics.domain.repository.UserProfileRepository
import dev.roozbahani.trailmetrics.domain.route.RouteDraftStore
import dev.roozbahani.trailmetrics.domain.route.StoredRouteDraft
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import kotlinx.coroutines.runBlocking
import org.koin.core.context.GlobalContext

/**
 * What the two phases of the process-death test share: the plan phase 1 seeds and phase 2 expects, the grants and
 * the launch of `MainActivity`. The state between the phases is the app's Room database, nothing else.
 */
class ProcessDeathPlan {

    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    val device: UiDevice = UiDevice.getInstance(instrumentation)
    val packageName: String = instrumentation.targetContext.packageName
    val draftStore: RouteDraftStore = GlobalContext.get().get()
    val manager: TrackingSessionManager = GlobalContext.get().get()
    private val profiles: UserProfileRepository = GlobalContext.get().get()

    fun grantPermissions() {
        listOf(
            Manifest.permission.ACCESS_FINE_LOCATION,
            Manifest.permission.ACCESS_COARSE_LOCATION,
            Manifest.permission.POST_NOTIFICATIONS
        ).forEach { instrumentation.uiAutomation.grantRuntimePermission(packageName, it) }
    }

    /** The plan and the profile (so that the routed Start does not ask for one), stored as the app stores them. */
    fun seed() {
        runBlocking {
            profiles.saveUserProfile(UserProfile(WEIGHT_KG))
            draftStore.save(PLAN)
        }
    }

    fun launchApp() {
        val result = device.executeShellCommand("am start -n $packageName/.MainActivity")
        check(!result.contains("Error")) { "am start failed: $result" }
        val cameUp = device.wait(Until.hasObject(By.pkg(packageName)), WAIT_MS)
        if (!cameUp) throw AssertionError("MainActivity never came up")
    }

    fun clearPlan() {
        runBlocking { draftStore.clear() }
    }

    companion object {
        const val WAIT_MS = LiveSessionRule.WAIT_MS
        private const val WEIGHT_KG = 70.0
        private val START = Coordinates(47.0, 8.0)
        private val WAYPOINTS = listOf(
            RoutePoint(Coordinates(47.001, 8.0), 0),
            RoutePoint(Coordinates(47.001, 8.001), 1),
            RoutePoint(Coordinates(47.0, 8.001), 2)
        )
        val ACTIVITY_TYPE = ActivityType.Cycling
        val PLAN = StoredRouteDraft(
            startPoint = START,
            waypoints = WAYPOINTS,
            generatedRoute = Route(
                points = (listOf(START) + WAYPOINTS.map { it.coordinates } + START)
                    .mapIndexed { index, coordinates -> RoutePoint(coordinates, index) },
                distanceMeters = 450.0
            ),
            activityType = ACTIVITY_TYPE
        )
    }
}
