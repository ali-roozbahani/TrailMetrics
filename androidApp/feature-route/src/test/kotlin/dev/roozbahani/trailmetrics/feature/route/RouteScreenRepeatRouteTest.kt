package dev.roozbahani.trailmetrics.feature.route

import android.graphics.Bitmap
import android.graphics.Canvas
import androidx.activity.ComponentActivity
import androidx.compose.material3.MaterialTheme
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.lifecycle.Lifecycle
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.designsystem.theme.trailColors
import dev.roozbahani.trailmetrics.core.testing.FakeLocationRepository
import dev.roozbahani.trailmetrics.core.testing.FakeRouteDraftStore
import dev.roozbahani.trailmetrics.core.testing.FakeThemeModeRepository
import dev.roozbahani.trailmetrics.core.testing.FakeUserProfileRepository
import dev.roozbahani.trailmetrics.core.testing.noStreak
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.UserProfile
import dev.roozbahani.trailmetrics.domain.repository.ThemeModeRepository
import dev.roozbahani.trailmetrics.domain.repository.UserProfileRepository
import dev.roozbahani.trailmetrics.domain.route.RepeatRouteRequests
import dev.roozbahani.trailmetrics.domain.route.repeatedLineToTrack
import dev.roozbahani.trailmetrics.domain.usecase.GenerateClosedRouteUseCase
import dev.roozbahani.trailmetrics.domain.usecase.GetCurrentLocationUseCase
import dev.roozbahani.trailmetrics.feature.route.di.routeModule
import dev.roozbahani.trailmetrics.feature.route.fakes.FakeDirectionsRepository
import dev.roozbahani.trailmetrics.feature.route.fakes.inMemoryRouteDraftKeeper
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.koin.core.context.startKoin
import org.koin.core.context.stopKoin
import org.koin.dsl.module
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * [RouteRoot] with a repeated route: the four states of `design/repeat-route/spec.md`, the permission off and the
 * screen's visibility. The real [RouteViewModel] on fakes under Robolectric, as [RouteScreenTest].
 */
@RunWith(RobolectricTestRunner::class)
// As RouteScreenTest: under the legacy graphics the rounded segments of the type selector reject every tap.
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], qualifiers = "w411dp-h891dp")
class RouteScreenRepeatRouteTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private val testScheduler = TestCoroutineScheduler()
    private val locationRepository = FakeLocationRepository(Result.success(FAR_AWAY))
    private val directionsRepository = FakeDirectionsRepository(Result.failure(RouteError.LocationUnavailable()))
    private val requests = RepeatRouteRequests()
    private val robot = RouteScreenRobot(composeRule)
    private val started = mutableListOf<Triple<Coordinates, List<Coordinates>, ActivityType>>()

    @OptIn(ExperimentalCoroutinesApi::class) // setMain/UnconfinedTestDispatcher have no stable replacement
    @Before
    fun setUp() {
        Dispatchers.setMain(UnconfinedTestDispatcher(testScheduler))
        startKoin {
            modules(
                routeModule,
                repeatRouteModule(requests, locationRepository),
                module {
                    single<UserProfileRepository> { FakeUserProfileRepository(UserProfile(weightKg = 70.0)) }
                    single<ThemeModeRepository> { FakeThemeModeRepository() }
                    factory { GetCurrentLocationUseCase(locationRepository) }
                    factory { GenerateClosedRouteUseCase(directionsRepository) }
                    single { inMemoryRouteDraftKeeper(testScheduler, FakeRouteDraftStore()) }
                    factory { noStreak() }
                }
            )
        }
    }

    @OptIn(ExperimentalCoroutinesApi::class) // resetMain has no stable replacement
    @After
    fun tearDown() {
        stopKoin()
        Dispatchers.resetMain()
    }

    /** The screen with the line of a run repeated, no position yet. */
    private fun showRepeated() {
        robot.setContent(onStartTrackingClicked = { start, points, type -> started += Triple(start, points, type) })
        runBlocking { requests.requestLine(LINE, ActivityType.Running) }
        composeRule.waitForIdle()
    }

    private fun fix(location: Coordinates) {
        locationRepository.emit(fixAt(location))
        composeRule.waitForIdle()
    }

    private val inPanel = hasAnyAncestor(hasTestTag(ROUTE_PANEL_TAG))

    private fun start() = composeRule.onNodeWithText("Start")

    private fun panelBounds(text: String): Rect =
        composeRule.onNode(hasText(text) and inPanel).fetchSemanticsNode().boundsInWindow

    private fun assertNoNotice() {
        composeRule.onNodeWithText(TOO_FAR).assertDoesNotExist()
        composeRule.onNodeWithText(LOCATING).assertDoesNotExist()
    }

    /** The notice [text] is under the figures and above the buttons, and the type selector is above both. */
    private fun assertOrder(text: String) {
        val type = panelBounds("Running")
        val figures = panelBounds("Distance")
        val notice = panelBounds(text)
        val buttons = listOf(panelBounds("Reset"), panelBounds("Start"))
        assertTrue(type.bottom <= figures.top, "the type selector is above the figures")
        assertTrue(figures.bottom <= notice.top, "the figures are above \"$text\"")
        buttons.forEach { assertTrue(notice.bottom <= it.top, "\"$text\" is above the buttons") }
    }

    @Test
    fun `while there is no position the panel says so and Start is disabled`() {
        showRepeated()

        assertOrder(LOCATING)
        composeRule.onNodeWithText(TOO_FAR).assertDoesNotExist()
        start().assertIsNotEnabled()
        robot.assertActivityTypeSelected(ActivityType.Running).assertGenerateNotShown()
    }

    @Test
    fun `near the line Start is enabled and opens Tracking from the current location`() {
        showRepeated()
        fix(LINE[1])

        assertNoNotice()
        start().assertIsEnabled()
        robot.clickStartTracking().waitForIdle()

        val line = repeatedLineToTrack(runBlocking { repeatedLineOf(LINE) }, LINE[1])
        assertEquals(listOf(Triple(LINE[1], line, ActivityType.Running)), started)
    }

    @Test
    fun `too far from the line the announced warning is shown and Start is disabled`() {
        showRepeated()
        fix(FAR_AWAY)

        assertOrder(TOO_FAR)
        composeRule.onNodeWithText(LOCATING).assertDoesNotExist()
        start().assertIsNotEnabled()
        composeRule.onNode(
            hasTestTag(ROUTE_TOO_FAR_WARNING_TAG) and
                SemanticsMatcher.expectValue(SemanticsProperties.LiveRegion, LiveRegionMode.Assertive)
        ).assertExists()
        assertEquals(emptyList(), started)
    }

    @Test
    fun `the warning goes when the user comes near the line`() {
        showRepeated()
        fix(FAR_AWAY)

        fix(LINE.first())

        assertNoNotice()
        start().assertIsEnabled()
    }

    @Test
    fun `another type keeps the line and Start, with the new type's time and no directions call`() {
        showRepeated()
        fix(LINE.first())

        robot.selectActivityType(ActivityType.Walking).waitForIdle()

        robot.assertPanelShown().assertActivityTypeSelected(ActivityType.Walking).assertNotLoading()
        composeRule.onNode(hasText(composeRule.activity.getString(R.string.label_estimated_time_walking)) and inPanel)
            .assertExists()
        start().assertIsEnabled()
        assertEquals(0, directionsRepository.requests.size)
    }

    @Test
    fun `a tap on the map changes nothing, and Reset removes the line and keeps the type`() {
        showRepeated()
        fix(LINE.first())

        robot.tapMap(FAR_AWAY).waitForIdle().assertPanelShown()
        robot.clickResetInPanel().waitForIdle()

        robot.assertStartWithoutRouteShown(enabled = true).assertActivityTypeSelected(ActivityType.Running)
        assertNoNotice()
    }

    @Test
    fun `with the permission off the line's figures stay, with the banner and Settings instead of a notice`() {
        locationRepository.updatesUnavailableReason = RouteError.MissingLocationPermission()
        showRepeated()

        composeRule.onNodeWithTag(ROUTE_PERMISSION_BANNER_TAG).assertExists()
        composeRule.onNodeWithText("Settings").assertIsEnabled()
        composeRule.onNode(hasText("Distance") and inPanel).assertExists()
        assertNoNotice()
        start().assertIsNotEnabled()
    }

    @Test
    fun `the position is read only while the screen is visible, and Start waits for a new one after`() {
        showRepeated()
        fix(LINE.first())
        assertEquals(1, locationRepository.activeUpdateCollectors)

        composeRule.activityRule.scenario.moveToState(Lifecycle.State.CREATED)
        assertEquals(0, locationRepository.activeUpdateCollectors)

        composeRule.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
        composeRule.waitForIdle()
        assertEquals(1, locationRepository.activeUpdateCollectors)
        start().assertIsNotEnabled()
        composeRule.onNodeWithText(LOCATING).assertExists()
    }

    private companion object {
        const val TOO_FAR = "You're too far from this route. Move closer to start."
        const val LOCATING = "Finding your location…"
        val FAR_AWAY = Coordinates(latitude = 52.70, longitude = 13.40)
        val LINE = listOf(
            Coordinates(latitude = 52.52, longitude = 13.40),
            Coordinates(latitude = 52.53, longitude = 13.40),
            Coordinates(latitude = 52.53, longitude = 13.42)
        )
    }
}

/** The warning's box in both themes (`design/repeat-route/spec.md`, "Layout"). */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE) // The colors are read from the drawn window.
@Config(sdk = [35], qualifiers = "w411dp-h891dp")
class TooFarWarningTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    @Test
    fun `the box has the warning color in the light theme`() = assertContainerColor(isDarkTheme = false)

    @Test
    fun `the box has the warning color in the dark theme`() = assertContainerColor(isDarkTheme = true)

    private fun assertContainerColor(isDarkTheme: Boolean) {
        var expected = 0
        composeRule.setContent {
            TrailMetricsTheme(darkTheme = isDarkTheme) {
                expected = MaterialTheme.trailColors.warningContainer.toArgb()
                TooFarWarning()
            }
        }
        val box = composeRule.onNodeWithTag(ROUTE_TOO_FAR_WARNING_TAG).fetchSemanticsNode().boundsInWindow
        var actual = 0
        composeRule.runOnUiThread {
            val window = composeRule.activity.window.decorView
            val bitmap = Bitmap.createBitmap(window.width, window.height, Bitmap.Config.ARGB_8888)
            window.draw(Canvas(bitmap))
            // At the left edge's middle: inside the rounded corners and left of the text.
            actual = bitmap.getPixel(box.left.toInt() + EDGE_PX, box.center.y.toInt())
            bitmap.recycle()
        }
        assertEquals(expected, actual)
    }

    private companion object {
        const val EDGE_PX = 6
    }
}
