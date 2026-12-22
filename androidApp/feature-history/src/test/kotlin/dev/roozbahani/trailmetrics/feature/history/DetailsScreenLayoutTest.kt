package dev.roozbahani.trailmetrics.feature.history

import androidx.activity.ComponentActivity
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.getBoundsInRoot
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.height
import androidx.compose.ui.unit.width
import com.google.android.gms.maps.model.LatLng
import com.google.android.gms.maps.model.LatLngBounds
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.testing.CameraFit
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
import dev.roozbahani.trailmetrics.core.testing.ShadowMapView
import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.feature.history.fakes.activityRecord
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.time.Instant
import java.util.Locale
import java.util.TimeZone
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/**
 * Detail's panel over the full-screen map (`design/history/spec.md`, "Detail panel" and "Large text"): what the panel
 * shows, and that the map's logo, its camera and the snackbar stay clear of it. The map is rendered over
 * [ShadowMapView]; [FakeGoogleMap] keeps its padding and camera updates.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE) // Texts have their real widths, and markers pixels, only with native graphics.
@Config(sdk = [35], qualifiers = "en-rIE-w411dp-h891dp", shadows = [ShadowMapView::class])
class DetailsScreenLayoutTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private val fakeMap = FakeGoogleMap()

    @Before
    fun setUp() {
        FakeGoogleMap.installFactories()
        FakeGoogleMap.current = fakeMap
    }

    @After
    fun tearDown() {
        FakeGoogleMap.current = null
        FakeGoogleMap.uninstallFactories()
    }

    private fun show(activity: ActivityRecord?, fontScale: Float = 1f, snackbar: String? = null) {
        val snackBarHostState = SnackbarHostState()
        composeRule.setContent {
            CompositionLocalProvider(
                LocalDensity provides Density(LocalDensity.current.density, fontScale),
                LocalInspectionMode provides false
            ) {
                TrailMetricsTheme {
                    DetailsScreen(
                        state = DetailsState(activity = activity, isLoading = false),
                        onAction = {},
                        onNavigateBack = {},
                        snackBarHostState = snackBarHostState
                    )
                }
            }
            if (snackbar != null) LaunchedEffect(Unit) { snackBarHostState.showSnackbar(snackbar) }
        }
        composeRule.waitForIdle()
    }

    private fun screen() = composeRule.onRoot().getBoundsInRoot()

    private fun panel() = composeRule.onNodeWithTag(DETAILS_PANEL_TAG).getBoundsInRoot()

    private fun string(id: Int) = composeRule.activity.getString(id)

    @Test
    fun `the panel shows the type and the date with its year`() {
        show(PLANNED_RUN)

        val date = ActivityDateTexts(
            Locale.forLanguageTag("en-IE"),
            TimeZone.getDefault(),
            composeRule.activity.resources
        ).dayWithYearAndTime(PLANNED_RUN.startedAtEpochMillis)
        val dateBounds = composeRule.onNodeWithText(date).assertIsDisplayed().getBoundsInRoot()
        val chip = composeRule.onNodeWithText(string(CoreStrings.activity_type_running)).assertIsDisplayed()
        assertTrue(date.contains("2026"), date)
        assertTrue(chip.getBoundsInRoot().right < dateBounds.left, "the date is after the type")
        assertEquals((panel().right - 16.dp).value, dateBounds.right.value, 1f, "the date ends the row")
    }

    @Test
    fun `a planned route has a legend`() {
        show(PLANNED_RUN)

        composeRule.onNodeWithText("Your path").assertIsDisplayed()
        composeRule.onNodeWithText("Planned route").assertIsDisplayed()
    }

    @Test
    fun `without a planned route there is no legend`() {
        show(PLANNED_RUN.copy(plannedRoutePoints = emptyList()))

        composeRule.onNodeWithText("Your path").assertDoesNotExist()
        composeRule.onNodeWithText("Planned route").assertDoesNotExist()
    }

    @Test
    fun `Repeat route is shown disabled`() {
        show(PLANNED_RUN)

        composeRule.onNodeWithText("Repeat route").assertIsDisplayed().assertIsNotEnabled()
    }

    @Test
    fun `the corner buttons are 48 dp at the two top corners`() {
        show(PLANNED_RUN)

        val back = composeRule.onNodeWithContentDescription(string(R.string.cd_navigate_back)).getBoundsInRoot()
        val delete = composeRule.onNodeWithContentDescription(string(R.string.cd_delete_activity)).getBoundsInRoot()
        assertEquals(48.dp to 48.dp, back.width to back.height)
        assertEquals(48.dp to 48.dp, delete.width to delete.height)
        assertTrue(back.right < screen().width / 2 && delete.left > screen().width / 2, "back: $back, delete: $delete")
    }

    @Test
    fun `the camera fits the recorded path and the planned route between the buttons and the panel`() {
        show(PLANNED_RUN)

        val fit = fakeMap.cameraFits.last()
        // The path's south-west corner and the plan's north-east one: neither route alone has these bounds.
        assertEquals(LatLngBounds(LatLng(52.50, 13.40), LatLng(52.56, 13.48)), fit.bounds)
        assertFitLeavesRoom(fit)
        assertPaddingClearsButtonsAndPanel()
    }

    @Test
    fun `an activity of one single point keeps the default zoom`() {
        show(PLANNED_RUN.copy(plannedRoutePoints = emptyList(), actualPath = listOf(Coordinates(52.5, 13.4))))

        assertEquals(LatLng(52.5, 13.4) to 15f, fakeMap.cameraPointZooms.last())
        assertEquals(emptyList(), fakeMap.cameraFits)
    }

    @Test
    fun `an activity with no point at all still shows its values`() {
        show(PLANNED_RUN.copy(plannedRoutePoints = emptyList(), actualPath = emptyList()))

        composeRule.onNodeWithText("5.23 km").assertIsDisplayed()
        assertEquals(emptyList(), fakeMap.cameraFits)
    }

    @Test
    fun `the logo sits above the panel and the SDK's zoom buttons are hidden`() {
        show(PLANNED_RUN)

        assertEquals(false, fakeMap.zoomControlsEnabled)
        assertPaddingClearsButtonsAndPanel()
    }

    /**
     * The SDK takes the map's own padding off the size a fit is given. So the size is the whole map's: a size without
     * the padding loses it twice, and when nothing is left of the height the SDK fits the width alone.
     */
    private fun assertFitLeavesRoom(fit: CameraFit) {
        val padding = assertNotNull(fakeMap.padding)
        val mapSize = with(composeRule.density) { screen().width.roundToPx() to screen().height.roundToPx() }
        assertEquals(mapSize, fit.width to fit.height, "the size of the camera fit is the map's")
        val freeWidth = fit.width - padding[LEFT] - padding[RIGHT]
        val freeHeight = fit.height - padding[TOP] - padding[BOTTOM]
        assertTrue(fit.padding * 2 < minOf(freeWidth, freeHeight), "$fit leaves room in $freeWidth x $freeHeight")
    }

    private fun assertPaddingClearsButtonsAndPanel() {
        val padding = assertNotNull(fakeMap.padding)
        val back = composeRule.onNodeWithContentDescription(string(R.string.cd_navigate_back)).getBoundsInRoot()
        with(composeRule.density) {
            assertTrue(padding[TOP].toDp() >= back.bottom, "the free area begins under the buttons")
            assertTrue(screen().bottom - padding[BOTTOM].toDp() <= panel().top, "the free area ends above the panel")
        }
    }

    @Test
    fun `the snackbar is above the panel`() {
        show(PLANNED_RUN, snackbar = "Something went wrong")

        val snackbar = composeRule.onNodeWithText("Something went wrong").assertIsDisplayed().getBoundsInRoot()
        assertTrue(snackbar.bottom <= panel().top, "the snackbar $snackbar is above the panel ${panel()}")
    }

    @Test
    fun `at font scale 2 the panel takes at most half of the screen, scrolls and cuts no text`() {
        show(PLANNED_RUN, fontScale = 2f)

        assertTrue(panel().height <= screen().height / 2 + 1.dp, "the panel is ${panel().height}")
        composeRule.assertTextsAreWhole(hasAnyAncestor(hasTestTag(DETAILS_PANEL_TAG)))
        assertPaddingClearsButtonsAndPanel()
        assertFitLeavesRoom(fakeMap.cameraFits.last())
        composeRule.onNodeWithText("Repeat route").performScrollTo().assertIsDisplayed()
    }

    @Test
    @Config(qualifiers = "en-rIE-w891dp-h411dp-land")
    fun `in landscape the camera fit leaves room inside its padding`() {
        show(PLANNED_RUN, fontScale = 2f)

        assertFitLeavesRoom(fakeMap.cameraFits.last())
    }

    @Test
    fun `an activity that is not found keeps its text and has Back but no Delete`() {
        show(activity = null)

        composeRule.onNodeWithText("Activity Not Found").assertIsDisplayed()
        composeRule.onNodeWithContentDescription(string(R.string.cd_navigate_back)).assertIsDisplayed()
        composeRule.onNodeWithContentDescription(string(R.string.cd_delete_activity)).assertDoesNotExist()
    }

    private companion object {
        const val LEFT = 0
        const val TOP = 1
        const val RIGHT = 2
        const val BOTTOM = 3
        val PLANNED_RUN = activityRecord(id = 1L).copy(
            startedAtEpochMillis = Instant.parse("2026-12-20T09:14:00Z").toEpochMilli(),
            distanceMeters = 5_230.0,
            actualPath = listOf(Coordinates(52.50, 13.40), Coordinates(52.52, 13.45)),
            plannedRoutePoints = listOf(Coordinates(52.51, 13.41), Coordinates(52.56, 13.48))
        )
    }
}
