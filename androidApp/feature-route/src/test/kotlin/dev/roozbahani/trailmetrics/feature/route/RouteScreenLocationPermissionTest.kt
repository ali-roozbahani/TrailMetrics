package dev.roozbahani.trailmetrics.feature.route

import android.net.Uri
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.annotation.StringRes
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ViewModelProvider
import dev.roozbahani.trailmetrics.core.error.stringRes
import dev.roozbahani.trailmetrics.core.error.toUiError
import dev.roozbahani.trailmetrics.core.testing.FakeLocationRepository
import dev.roozbahani.trailmetrics.core.testing.FakeRouteDraftStore
import dev.roozbahani.trailmetrics.core.testing.FakeThemeModeRepository
import dev.roozbahani.trailmetrics.core.testing.FakeUserProfileRepository
import dev.roozbahani.trailmetrics.core.testing.noStreak
import dev.roozbahani.trailmetrics.core.ui.permission.LOCATION_PERMISSIONS
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.repository.ThemeModeRepository
import dev.roozbahani.trailmetrics.domain.repository.UserProfileRepository
import dev.roozbahani.trailmetrics.domain.usecase.GenerateClosedRouteUseCase
import dev.roozbahani.trailmetrics.domain.usecase.GetCurrentLocationUseCase
import dev.roozbahani.trailmetrics.feature.route.di.routeModule
import dev.roozbahani.trailmetrics.feature.route.fakes.FakeDirectionsRepository
import dev.roozbahani.trailmetrics.feature.route.fakes.inMemoryRouteDraftKeeper
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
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
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * [RouteRoot] with the location permission refused by the system after the disclosure
 * (`design/route/spec.md#route.error-offline`, "Edge cases", O4): the panel's banner "Location permission is off."
 * with Settings, which opens the app's details page, Start without a route disabled with a line that says why, no
 * settings dialog, and the banner gone once the screen resumes with the permission allowed. The real
 * [RouteViewModel] on fakes under Robolectric, as [RouteScreenTest], kept apart so that class does not outgrow
 * Detekt's LargeClass limit.
 */
@RunWith(RobolectricTestRunner::class)
// As RouteScreenTest: under the legacy graphics the rounded segments of the type selector reject every tap.
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], qualifiers = "w411dp-h891dp")
class RouteScreenLocationPermissionTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private val testScheduler = TestCoroutineScheduler()
    private val locationRepository = FakeLocationRepository(Result.failure(RouteError.MissingLocationPermission()))
    private val robot = RouteScreenRobot(composeRule)

    @OptIn(ExperimentalCoroutinesApi::class) // setMain/UnconfinedTestDispatcher have no stable replacement
    @Before
    fun setUp() {
        Dispatchers.setMain(UnconfinedTestDispatcher(testScheduler))
        startKoin {
            modules(
                routeModule,
                repeatRouteModule(),
                module {
                    single<UserProfileRepository> { FakeUserProfileRepository() }
                    single<ThemeModeRepository> { FakeThemeModeRepository() }
                    factory { GetCurrentLocationUseCase(locationRepository) }
                    factory { GenerateClosedRouteUseCase(FakeDirectionsRepository(Result.failure(NO_ROUTE))) }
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

    /** The screen after the disclosure's Continue and the system's answer, a refusal; then Running chosen. */
    private fun showRefused() {
        robot.setContent()
            .waitForIdle()
            .clickLocationContinue()
            .waitForIdle()
            .answerLastPermissionRequest(granted = false)
            .waitForIdle()
            .selectActivityType(ActivityType.Running)
            .waitForIdle()
    }

    private val viewModelState: RouteState
        get() = ViewModelProvider(composeRule.activity)[RouteViewModel::class.java].state.value

    private fun string(@StringRes id: Int): String = composeRule.activity.getString(id)

    private val inPanel = hasAnyAncestor(hasTestTag(ROUTE_PANEL_TAG))

    private fun assertBannerShown() {
        composeRule.onNode(
            hasText(string(R.string.error_location_permission_off)) and
                hasAnyAncestor(hasTestTag(ROUTE_PERMISSION_BANNER_TAG)) and
                inPanel
        ).assertExists()
        composeRule.onNode(hasText(string(R.string.btn_settings)) and hasClickAction() and inPanel).assertIsEnabled()
    }

    private fun assertBannerNotShown() {
        composeRule.onNodeWithText(string(R.string.error_location_permission_off)).assertDoesNotExist()
        composeRule.onNodeWithText(string(R.string.btn_settings)).assertDoesNotExist()
        composeRule.onNodeWithText(string(R.string.hint_start_needs_location)).assertDoesNotExist()
    }

    /** No dialog of core-ui's permission request: neither the disclosure nor the settings dialog. */
    private fun assertNoPermissionDialog() {
        composeRule.onNodeWithText(string(PermissionStrings.permission_location_disclosure_title)).assertDoesNotExist()
        composeRule.onNodeWithText(string(PermissionStrings.permission_location_denied_title)).assertDoesNotExist()
    }

    @Test
    fun `before the system's answer there is no banner, and the disclosure comes before the system request`() {
        robot.setContent().waitForIdle().assertLocationDisclosureShown()
        assertBannerNotShown()
        assertNull(shadowOf(composeRule.activity).lastRequestedPermission, "no system request before Continue")

        robot.clickLocationContinue().waitForIdle()

        assertNotNull(shadowOf(composeRule.activity).lastRequestedPermission, "the system request after Continue")
        assertBannerNotShown()
    }

    @Test
    fun `a refusal shows the banner with Settings, Start disabled with why, and no dialog or snackbar`() {
        showRefused()

        assertBannerShown()
        assertNoPermissionDialog()
        robot.assertMessageNotShown(RouteError.MissingLocationPermission().toUiError().stringRes)
        composeRule.onNode(hasText(string(R.string.btn_start)) and inPanel).assertIsNotEnabled()
        val start = composeRule.onNode(hasText(string(R.string.btn_start)) and hasClickAction() and inPanel)
            .fetchSemanticsNode()
            .boundsInWindow
        val explanation = composeRule.onNode(hasText(string(R.string.hint_start_needs_location)) and inPanel)
            .assertExists()
            .fetchSemanticsNode()
            .boundsInWindow
        assertTrue(start.bottom <= explanation.top, "the explanation is under Start")
        assertNull(viewModelState.startPointOnMap, "no start pin")
    }

    /** The banner is A7's ErrorBanner (its color is checked by RouteScreenTest's error banner cases). */
    @Test
    fun `the banner is above a full-width Settings`() {
        showRefused()

        val banner = composeRule.onNode(hasTestTag(ROUTE_PERMISSION_BANNER_TAG)).fetchSemanticsNode().boundsInWindow
        val settings = composeRule.onNode(hasText(string(R.string.btn_settings)) and hasClickAction() and inPanel)
            .fetchSemanticsNode()
            .boundsInWindow
        assertTrue(banner.bottom <= settings.top, "the banner is above Settings")
        assertEquals(banner.width, settings.width, "Settings is as wide as the banner")
    }

    @Test
    fun `Settings opens the app's details page in the system settings`() {
        showRefused()

        composeRule.onNode(hasText(string(R.string.btn_settings)) and hasClickAction() and inPanel).performClick()
        composeRule.waitForIdle()

        val started = assertNotNull(shadowOf(composeRule.activity).nextStartedActivity, "an activity started")
        assertEquals(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, started.action)
        assertEquals(Uri.fromParts("package", composeRule.activity.packageName, null), started.data)
    }

    @Test
    fun `back in the app with the permission allowed, the banner clears and the location loads`() {
        showRefused()
        assertBannerShown()

        // The user allows location in the app's settings and comes back to the app.
        shadowOf(composeRule.activity.application).grantPermissions(*LOCATION_PERMISSIONS)
        locationRepository.currentLocationResult = Result.success(START)
        composeRule.activityRule.scenario.moveToState(Lifecycle.State.STARTED)
        composeRule.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
        composeRule.waitForIdle()

        assertBannerNotShown()
        assertNoPermissionDialog()
        assertEquals(START, viewModelState.startPoint)
        assertEquals(START, viewModelState.startPointOnMap)
        robot.assertStartWithoutRouteShown(enabled = true)
    }

    @Test
    fun `back in the app with the permission still off, the banner stays and no disclosure shows`() {
        showRefused()

        composeRule.activityRule.scenario.moveToState(Lifecycle.State.STARTED)
        composeRule.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
        composeRule.waitForIdle()

        assertBannerShown()
        assertNoPermissionDialog()
    }

    private companion object {
        val START = Coordinates(latitude = 52.52, longitude = 13.405)
        val NO_ROUTE = RouteError.DirectionsApiError(IllegalStateException("no route"))
    }
}

private typealias PermissionStrings = dev.roozbahani.trailmetrics.core.ui.R.string
