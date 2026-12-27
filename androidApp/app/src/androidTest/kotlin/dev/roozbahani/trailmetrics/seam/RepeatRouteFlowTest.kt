package dev.roozbahani.trailmetrics.seam

import android.Manifest
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.UiObject2
import androidx.test.uiautomator.Until
import dev.roozbahani.trailmetrics.LiveSessionRule
import dev.roozbahani.trailmetrics.MainActivity
import dev.roozbahani.trailmetrics.core.ui.format.MetricTexts
import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.model.UserProfile
import dev.roozbahani.trailmetrics.domain.repository.UserProfileRepository
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.koin.core.context.GlobalContext
import org.koin.core.context.loadKoinModules
import org.koin.dsl.module
import java.util.regex.Pattern
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * Repeat route across three screens on the app's real graph, with fakes only at the edges ([FakeEdgesRule]): from the
 * Details screen of a saved activity to the Route tab with its line, and from there, once a fix near the line has
 * arrived, to Tracking. Not provable on the JVM for the reason [HistoryToDetailsFlowTest] gives; here the hand-over
 * between two tabs also needs the one graph that both of their ViewModels share.
 */
@RunWith(AndroidJUnit4::class)
class RepeatRouteFlowTest {

    @get:Rule
    val fakeEdges = FakeEdgesRule(seededActivities = listOf(SEEDED))

    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val device: UiDevice = UiDevice.getInstance(instrumentation)
    private val context = instrumentation.targetContext
    private val packageName: String = context.packageName

    @Before
    fun setUp() {
        // Without a saved profile Start asks for one first. In memory, so no other test finds it on the device.
        loadKoinModules(module { single<UserProfileRepository> { SavedProfile() } })
        listOf(
            Manifest.permission.ACCESS_FINE_LOCATION,
            Manifest.permission.ACCESS_COARSE_LOCATION,
            // Tracking asks for it when it opens; the system's dialog would cover the screen.
            Manifest.permission.POST_NOTIFICATIONS
        ).forEach { instrumentation.uiAutomation.grantRuntimePermission(packageName, it) }
    }

    @Test
    fun repeatingASeededActivityOpensTrackingOnceTheUserIsNearItsLine() {
        val distance = MetricTexts(context.resources.configuration.locales[0], context.resources)
            .distance(SEEDED.distanceMeters)

        ActivityScenario.launch(MainActivity::class.java).use {
            waitFor(By.text("History"), "the bottom bar's History tab is not shown").click()
            waitFor(By.textContains(distance), "the History list does not show the seeded activity").click()
            waitFor(By.text("Repeat route"), "the Details screen has no Repeat route button").click()

            waitFor(By.text(LOCATING), "the Route tab does not show the repeated route without a position")
            waitFor(By.text("Distance"), "the Route tab does not show the line's distance")
            waitFor(By.text(ONE_DECIMAL_DISTANCE), "the Route tab does not show the line's distance")

            sendFixUntilLocated(PATH.first())
            waitFor(By.text("Start"), "the Route tab has no Start").click()

            // The Route screen has no Back button; Tracking has.
            waitFor(By.desc("Back"), "Start near the line did not open the Tracking screen")
            waitFor(By.text("Pause"), "the Tracking screen does not record")
        }
    }

    /** Tracking records as soon as it opens: its session and service must not outlive the fakes they run on. */
    @After
    fun discardTheSession() {
        runBlocking { GlobalContext.get().get<TrackingSessionManager>().discard() }
    }

    /** A fix sent before the screen listens is lost, so it is sent again until the panel has taken one (bounded). */
    private fun sendFixUntilLocated(location: Coordinates) {
        val deadline = System.currentTimeMillis() + LiveSessionRule.WAIT_MS
        var isLocated = false
        while (!isLocated && System.currentTimeMillis() < deadline) {
            fakeEdges.edges.location.send(
                LocationUpdate.Success(location, speedMetersPerSecond = null, accuracyMeters = 5f)
            )
            isLocated = device.wait(Until.gone(By.pkg(packageName).text(LOCATING)), FIX_WAIT_MS)
        }
        assertTrue(isLocated, "the panel still says \"$LOCATING\" after a fix at the line")
    }

    private fun waitFor(selector: BySelector, message: String): UiObject2 =
        assertNotNull(device.wait(Until.findObject(selector.pkg(packageName)), LiveSessionRule.WAIT_MS), message)

    private class SavedProfile : UserProfileRepository {
        private var profile = UserProfile(weightKg = 70.0)

        override suspend fun getUserProfile(): UserProfile = profile

        override suspend fun saveUserProfile(userProfile: UserProfile) {
            profile = userProfile
        }
    }

    private companion object {
        const val LOCATING = "Finding your location…"
        const val FIX_WAIT_MS = 1_000L

        /** The panel's own format ("4.2 km"); Details, with two decimals, does not match. */
        val ONE_DECIMAL_DISTANCE: Pattern = Pattern.compile("\\d+[.,]\\d[\\s\\u00a0\\u202f]?(km|mi)")
        val PATH = listOf(
            Coordinates(47.0, 8.0),
            Coordinates(47.009, 8.0),
            Coordinates(47.009, 8.0145),
            Coordinates(47.0, 8.0145),
            Coordinates(47.0, 8.0)
        )
        val SEEDED = ActivityRecord(
            id = 7L,
            activityType = ActivityType.Running,
            startedAtEpochMillis = 1_758_000_000_000L,
            endedAtEpochMillis = 1_758_001_800_000L,
            distanceMeters = 4_230.0,
            durationMillis = 1_800_000L,
            averageSpeedMetersPerSecond = 2.4f,
            calories = 312.0,
            plannedRoutePoints = PATH,
            actualPath = PATH,
            snapshotFilePath = null
        )
    }
}
