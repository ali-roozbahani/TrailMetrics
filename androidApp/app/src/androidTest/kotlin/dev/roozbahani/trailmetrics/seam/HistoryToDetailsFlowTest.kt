package dev.roozbahani.trailmetrics.seam

import android.Manifest
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.Until
import dev.roozbahani.trailmetrics.LiveSessionRule
import dev.roozbahani.trailmetrics.MainActivity
import dev.roozbahani.trailmetrics.core.ui.format.MetricTexts
import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.text.DateFormat
import java.util.Date
import kotlin.test.assertNotNull

/**
 * A flow across two screens on the app's real graph, navigation and ViewModels, with fakes only at the edges
 * ([FakeEdgesRule]): the History tab lists the one seeded activity, and tapping its row opens the Details screen of
 * that activity. Not provable on the JVM because the feature modules' Robolectric tests build one screen each, with
 * no Koin graph and no `NavHost`; this one runs `MainActivity` with the graph `initKoin` builds.
 */
@RunWith(AndroidJUnit4::class)
class HistoryToDetailsFlowTest {

    @get:Rule
    val fakeEdges = FakeEdgesRule(seededActivities = listOf(SEEDED))

    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val device: UiDevice = UiDevice.getInstance(instrumentation)
    private val context = instrumentation.targetContext
    private val packageName: String = context.packageName

    @Before
    fun grantPermissions() {
        listOf(
            Manifest.permission.ACCESS_FINE_LOCATION,
            Manifest.permission.ACCESS_COARSE_LOCATION
        ).forEach { instrumentation.uiAutomation.grantRuntimePermission(packageName, it) }
    }

    @Test
    fun tappingTheSeededHistoryRowOpensItsDetails() {
        // The texts as the screens format them, in the device's locale (its units and date format).
        val metricTexts = MetricTexts(context.resources.configuration.locales[0], context.resources)
        val startedAt = DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT)
            .format(Date(SEEDED.startedAtEpochMillis))
        // Only Details shows the average speed; the History row does not.
        val averageSpeed = metricTexts.speed(SEEDED.averageSpeedMetersPerSecond)

        ActivityScenario.launch(MainActivity::class.java).use {
            val historyTab = assertNotNull(
                device.wait(Until.findObject(By.pkg(packageName).text(HISTORY_TAB)), WAIT_MS),
                "the bottom bar's \"$HISTORY_TAB\" tab is not shown"
            )
            historyTab.click()

            val row = assertNotNull(
                device.wait(Until.findObject(By.pkg(packageName).textContains(startedAt)), WAIT_MS),
                "the History list does not show the seeded activity's row (its start time \"$startedAt\")"
            )
            row.click()

            assertNotNull(
                device.wait(Until.findObject(By.pkg(packageName).text(averageSpeed)), WAIT_MS),
                "the Details screen of the seeded activity is not shown (no average speed \"$averageSpeed\")"
            )
        }
    }

    private companion object {
        const val WAIT_MS = LiveSessionRule.WAIT_MS
        const val HISTORY_TAB = "History"
        private val PATH = listOf(
            Coordinates(47.0, 8.0),
            Coordinates(47.001, 8.001),
            Coordinates(47.0, 8.0)
        )
        val SEEDED = ActivityRecord(
            id = 7L,
            activityType = ActivityType.Running,
            startedAtEpochMillis = 1_758_000_000_000L,
            endedAtEpochMillis = 1_758_001_800_000L,
            distanceMeters = 5_230.0,
            durationMillis = 1_800_000L,
            averageSpeedMetersPerSecond = 2.9f,
            calories = 412.0,
            plannedRoutePoints = PATH,
            actualPath = PATH,
            snapshotFilePath = null
        )
    }
}
