package dev.roozbahani.trailmetrics.feature.route

import androidx.activity.ComponentActivity
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.lifecycle.ViewModelProvider
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing
import dev.roozbahani.trailmetrics.core.error.RouteUiError
import dev.roozbahani.trailmetrics.core.error.stringRes
import dev.roozbahani.trailmetrics.core.error.toUiError
import dev.roozbahani.trailmetrics.core.testing.FakeLocationRepository
import dev.roozbahani.trailmetrics.core.testing.FakeRouteDraftStore
import dev.roozbahani.trailmetrics.core.testing.FakeThemeModeRepository
import dev.roozbahani.trailmetrics.core.testing.FakeUserProfileRepository
import dev.roozbahani.trailmetrics.core.ui.permission.LOCATION_PERMISSIONS
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.RoutePoint
import dev.roozbahani.trailmetrics.domain.model.TravelMode
import dev.roozbahani.trailmetrics.domain.model.UserProfile
import dev.roozbahani.trailmetrics.domain.repository.ThemeModeRepository
import dev.roozbahani.trailmetrics.domain.route.StoredRouteDraft
import dev.roozbahani.trailmetrics.domain.repository.UserProfileRepository
import dev.roozbahani.trailmetrics.domain.usecase.GenerateClosedRouteUseCase
import dev.roozbahani.trailmetrics.domain.usecase.GetCurrentLocationUseCase
import dev.roozbahani.trailmetrics.feature.route.di.routeModule
import dev.roozbahani.trailmetrics.feature.route.fakes.FakeDirectionsRepository
import dev.roozbahani.trailmetrics.feature.route.fakes.inMemoryRouteDraftKeeper
import kotlinx.coroutines.CompletableDeferred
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
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull

/**
 * [RouteRoot] with the real [RouteViewModel] from [routeModule], on fake repositories, under
 * Robolectric. Navigation lives in `androidApp/app`, so "started tracking" is a call of the
 * `onStartTrackingClicked` callback. The directions call is held with the fake's `gate` to see
 * what the screen shows while it is in flight and after it returns.
 */
@RunWith(RobolectricTestRunner::class)
// A tap is hit-tested against a node's clip outline: under the legacy graphics the rounded first and last
// segments of the type selector reject every tap (checked with the bare selector), under the native graphics
// they take it.
@GraphicsMode(GraphicsMode.Mode.NATIVE)
// A phone-sized screen, so the profile sheet opens fully and its Save button is on screen.
@Config(sdk = [35], qualifiers = "w411dp-h891dp")
class RouteScreenTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private val testScheduler = TestCoroutineScheduler()
    private val locationRepository = FakeLocationRepository(Result.success(START))
    private val directionsRepository = FakeDirectionsRepository(Result.success(GENERATED_ROUTE))
    private val userProfileRepository = FakeUserProfileRepository()
    private val themeModeRepository = FakeThemeModeRepository()
    private val draftStore = FakeRouteDraftStore()
    private val robot = RouteScreenRobot(composeRule)
    private val startTrackingCalls = mutableListOf<StartTrackingCall>()

    @OptIn(ExperimentalCoroutinesApi::class) // setMain/UnconfinedTestDispatcher have no stable replacement
    @Before
    fun setUp() {
        Dispatchers.setMain(UnconfinedTestDispatcher(testScheduler))
        startKoin {
            modules(
                routeModule,
                module {
                    single<UserProfileRepository> { userProfileRepository }
                    single<ThemeModeRepository> { themeModeRepository }
                    factory { GetCurrentLocationUseCase(locationRepository) }
                    factory { GenerateClosedRouteUseCase(directionsRepository) }
                    single { inMemoryRouteDraftKeeper(testScheduler, draftStore) }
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

    private fun showRoute() = robot.setContent(
        onStartTrackingClicked = { start, points, type -> startTrackingCalls += StartTrackingCall(start, points, type) }
    )

    /**
     * Shows the screen with Running chosen, [waypoints] placed and Generate tapped; a [gate], when given, holds the
     * call.
     */
    private fun showRouteGenerating(vararg waypoints: Coordinates, gate: CompletableDeferred<Unit>?) =
        showRoute()
            .selectActivityType(ActivityType.Running)
            .tapMap(*waypoints)
            .also { directionsRepository.gate = gate }
            .clickGenerate()

    // region the panel and the activity type

    @Test
    fun `a fresh start has no type, asks for one, Start disabled and no Generate, all in the panel`() {
        showRoute().waitForIdle()
            .assertNoActivityTypeSelected()
            .assertTypeHint(R.string.hint_choose_activity_type_to_start)
            .assertStartDisabled()
            .assertGenerateNotShown()
            .assertTypeSelectorAndContentInPanel(
                R.string.hint_choose_activity_type_to_start,
                R.string.btn_start
            )
    }

    @Test
    fun `with no type there is no hint at one or two points and Generate is disabled with a hint at three`() {
        showRoute()
            .tapMap(WP_A)
            .assertTypeHint(null)
            .tapMap(WP_B)
            .assertTypeHint(null)
            .assertGenerateNotShown()
            .tapMap(WP_C)
            .assertTypeHint(R.string.hint_choose_activity_type_first)
            .assertGenerateDisabled()
            .assertTypeSelectorAndContentInPanel(
                R.string.hint_choose_activity_type_first,
                R.string.btn_generate_route
            )
            .selectActivityType(ActivityType.Walking)
            .assertActivityTypeSelected(ActivityType.Walking)
            .assertTypeHint(null)
            .assertGenerateEnabled()
    }

    @Test
    fun `with a route the panel holds the type selector and the routed content`() {
        showRouteGenerating(WP_A, WP_B, WP_C, gate = null)
            .assertTypeSelectorAndContentInPanel(R.string.btn_reset, R.string.btn_start)
    }

    @Test
    fun `the panel's Reset keeps the chosen type`() {
        showRoute()
            .selectActivityType(ActivityType.Cycling)
            .tapMap(WP_A, WP_B, WP_C)
            .clickGenerate()
            .clickResetInPanel()
            .assertActivityTypeSelected(ActivityType.Cycling)
            .assertTypeHint(null)
            .assertGenerateNotShown()
            .assertStartWithoutRouteShown(enabled = true)
    }

    @Test
    fun `points placed before a type is chosen are not stored, and choosing a type stores them`() {
        showRoute()
            .tapMap(WP_A, WP_B, WP_C)
            .waitForIdle()
        assertEquals(emptyList(), draftStore.savedDrafts)

        robot.selectActivityType(ActivityType.Cycling).waitForIdle()

        val waypoints = listOf(RoutePoint(WP_A, 0), RoutePoint(WP_B, 1), RoutePoint(WP_C, 2))
        assertEquals(StoredRouteDraft(START, waypoints, null, ActivityType.Cycling), draftStore.stored)
    }

    @Test
    fun `a stored plan is shown again with its activity type`() {
        val waypoints = listOf(RoutePoint(WP_A, 0), RoutePoint(WP_B, 1), RoutePoint(WP_C, 2))
        draftStore.stored = StoredRouteDraft(START, waypoints, GENERATED_ROUTE, ActivityType.Cycling)

        showRoute().waitForIdle()
            .assertActivityTypeSelected(ActivityType.Cycling)
            .assertPanelShown()
            .assertTypeHint(null)
    }

    // endregion

    // region placing and ready (route.placing, route.ready, route.ready-no-type)

    @Test
    fun `with one or two points the panel shows the counter, the hint, the bar and Reset, with or without a type`() {
        showRoute()
            .tapMap(WP_A)
            .assertPlacingShown(count = 1)
            .assertTypeHint(null)
            .selectActivityType(ActivityType.Walking)
            .tapMap(WP_B)
            .assertPlacingShown(count = 2)
            .assertTypeHint(null)
    }

    @Test
    fun `with three points and a type the panel shows the points placed, Reset and an enabled Generate`() {
        showRoute()
            .selectActivityType(ActivityType.Running)
            .tapMap(WP_A, WP_B, WP_C)
            .assertReadyShown(count = 3)
            .assertTypeHint(null)
            .assertGenerateEnabled()
    }

    @Test
    fun `with three points and no type the panel asks for a type and Generate is disabled next to Reset`() {
        showRoute()
            .tapMap(WP_A, WP_B, WP_C)
            .assertReadyShown(count = 3)
            .assertTypeHint(R.string.hint_choose_activity_type_first)
            .assertGenerateDisabled()
    }

    @Test
    fun `Reset is tonal and only in the panel while placing, when ready and with a route`() {
        showRoute()
            .selectActivityType(ActivityType.Running)
            .tapMap(WP_A)
            .assertResetIsTonalAndOnlyInPanel()
            .tapMap(WP_B, WP_C)
            .assertResetIsTonalAndOnlyInPanel()
            .clickGenerate()
            .assertPanelShown()
            .assertResetIsTonalAndOnlyInPanel()
    }

    @Test
    fun `the panel's Reset while placing clears the points and keeps the type`() {
        showRoute()
            .selectActivityType(ActivityType.Cycling)
            .tapMap(WP_A, WP_B)
            .clickResetInPanel()
            .waitForIdle()
            .assertActivityTypeSelected(ActivityType.Cycling)
            .assertStartWithoutRouteShown(enabled = true)
        val state = ViewModelProvider(composeRule.activity)[RouteViewModel::class.java].state.value
        assertEquals(emptyList(), state.waypoints)
    }

    // endregion

    // region stale results

    @Test
    fun `Reset while Generate is in flight leaves no route on screen once the call returns`() {
        val gate = CompletableDeferred<Unit>()
        showRouteGenerating(WP_A, WP_B, WP_C, gate = gate)
            .assertGenerateLoading()
            .sendReset()

        gate.complete(Unit)

        robot.waitForIdle()
            .assertPanelNotShown()
            .assertNotLoading()
            .assertGenerateNotShown()
            .assertStartWithoutRouteShown(enabled = true)
        assertEquals(1, directionsRepository.requests.size)
    }

    @Test
    fun `a waypoint added while Generate is in flight leaves no route on screen once the call returns`() {
        val gate = CompletableDeferred<Unit>()
        showRouteGenerating(WP_A, WP_B, WP_C, gate = gate)
            .assertGenerateLoading()
            .tapMap(WP_D)

        gate.complete(Unit)

        robot.waitForIdle()
            .assertPanelNotShown()
            .assertNotLoading()
            .assertGenerateEnabled()
        assertEquals(1, directionsRepository.requests.size)
    }

    @Test
    fun `a waypoint removed while Generate is in flight leaves no route on screen once the call returns`() {
        val gate = CompletableDeferred<Unit>()
        showRouteGenerating(WP_A, WP_B, WP_C, WP_D, gate = gate)
            .assertGenerateLoading()
            .tapWaypointMarker(RoutePoint(WP_B, order = 1))

        gate.complete(Unit)

        robot.waitForIdle()
            .assertPanelNotShown()
            .assertNotLoading()
            .assertGenerateEnabled()
        assertEquals(1, directionsRepository.requests.size)
    }

    // endregion

    // region a shown route

    @Test
    fun `a map tap after a route is shown hides the route until a new one is generated`() {
        showRouteGenerating(WP_A, WP_B, WP_C, gate = null)
            .assertPanelShown()
            .assertGenerateNotShown()
            .tapMap(WP_D)
            .assertPanelNotShown()
            .assertGenerateEnabled()
            .clickGenerate()
            .assertPanelShown()
            .assertGenerateNotShown()

        assertEquals(2, directionsRepository.requests.size)
    }

    @Test
    fun `removing a waypoint after a route is shown hides the route`() {
        showRouteGenerating(WP_A, WP_B, WP_C, WP_D, gate = null)
            .assertPanelShown()
            .tapWaypointMarker(RoutePoint(WP_D, order = 3))
            .assertPanelNotShown()
            .assertGenerateEnabled()
    }

    @Test
    fun `the panel's Reset hides the route and the waypoints`() {
        showRouteGenerating(WP_A, WP_B, WP_C, gate = null)
            .assertPanelShown()
            .clickResetInPanel()
            .assertPanelNotShown()
            .assertGenerateNotShown()
            .assertStartWithoutRouteShown(enabled = true)
    }

    // endregion

    // region the route's distance, with one decimal (D15), and estimated time (route.routed, D1); the test locale is
    // en-US, so miles

    /** Generates a route of [distanceMeters] with [type] chosen; the routed panel shows [distance] and [time]. */
    private fun assertRouted(type: ActivityType, distanceMeters: Double, distance: String, time: String) {
        directionsRepository.closedRouteResult = Result.success(GENERATED_ROUTE.copy(distanceMeters = distanceMeters))
        showRoute()
            .selectActivityType(type)
            .tapMap(WP_A, WP_B, WP_C)
            .clickGenerate()
            .assertRoutedShown(distance = distance, time = time, type = type)
    }

    @Test
    fun `a short running route shows its distance and the minutes at 10 km per hour`() {
        assertRouted(ActivityType.Running, distanceMeters = 1234.0, distance = "0.8 mi", time = "≈ 7 min")
    }

    @Test
    fun `a long running route shows its distance and the hours and minutes at 10 km per hour`() {
        assertRouted(ActivityType.Running, distanceMeters = 11_700.0, distance = "7.3 mi", time = "≈ 1 h 10 min")
    }

    @Test
    fun `a short cycling route shows its distance and the minutes at 18 km per hour`() {
        assertRouted(ActivityType.Cycling, distanceMeters = 1234.0, distance = "0.8 mi", time = "≈ 4 min")
    }

    @Test
    fun `a long cycling route shows its distance and the whole hours at 18 km per hour`() {
        assertRouted(ActivityType.Cycling, distanceMeters = 36_000.0, distance = "22.4 mi", time = "≈ 2 h")
    }

    @Test
    fun `a short walking route shows its distance and the minutes at 5 km per hour`() {
        assertRouted(ActivityType.Walking, distanceMeters = 1234.0, distance = "0.8 mi", time = "≈ 15 min")
    }

    @Test
    fun `a long walking route shows its distance and the hours and minutes at 5 km per hour`() {
        assertRouted(ActivityType.Walking, distanceMeters = 10_400.0, distance = "6.5 mi", time = "≈ 2 h 5 min")
    }

    @Test
    @Config(qualifiers = "+de-rDE")
    fun `the distance is in the unit and the digits of the locale`() {
        assertRouted(ActivityType.Running, distanceMeters = 1234.0, distance = "1,2 km", time = "≈ 7 min")
    }

    @Test
    fun `a type change shows the new type's estimated time once the route is generated again`() {
        showRouteGenerating(WP_A, WP_B, WP_C, gate = null)
            .assertRoutedShown(distance = "0.8 mi", time = "≈ 7 min", type = ActivityType.Running)
            .selectActivityType(ActivityType.Walking)
            .waitForIdle()
            .assertRoutedShown(distance = "0.8 mi", time = "≈ 15 min", type = ActivityType.Walking)
    }

    // endregion

    // region Generate

    @Test
    fun `Generate is enabled only from the third waypoint on`() {
        showRoute()
            .selectActivityType(ActivityType.Running)
            .assertGenerateNotShown()
            .assertStartWithoutRouteShown(enabled = true)
            .tapMap(WP_A, WP_B)
            .assertGenerateNotShown()
            .tapMap(WP_C)
            .assertGenerateEnabled()
    }

    @Test
    fun `Generate stays disabled with three waypoints while there is no start point`() {
        locationRepository.currentLocationResult = Result.failure(RouteError.LocationUnavailable())

        showRoute()
            .tapMap(WP_A, WP_B, WP_C)
            .assertGenerateDisabled()

        assertEquals(0, directionsRepository.requests.size)
    }

    @Test
    fun `while the directions call is in flight Generate is disabled and shows the loading indicator`() {
        val gate = CompletableDeferred<Unit>()
        showRouteGenerating(WP_A, WP_B, WP_C, gate = gate)
            .assertGeneratingShown(ActivityType.Running)
            .assertPanelNotShown()

        gate.complete(Unit)

        robot.waitForIdle()
            .assertNotLoading()
            .assertPanelShown()
    }

    @Test
    fun `a type change with a route shows the generating state for the new type and then the new route`() {
        showRouteGenerating(WP_A, WP_B, WP_C, gate = null)
            .assertPanelShown()
            .also { directionsRepository.gate = CompletableDeferred() }
            .selectActivityType(ActivityType.Cycling)
            .assertGeneratingShown(ActivityType.Cycling)
            .assertPanelNotShown()
        assertEquals(2, directionsRepository.requests.size)

        directionsRepository.gate?.complete(Unit)

        robot.waitForIdle()
            .assertNotLoading()
            .assertPanelShown()
            .assertActivityTypeSelected(ActivityType.Cycling)
        assertEquals(2, directionsRepository.requests.size)
    }

    @Test
    fun `tapping Generate twice while the call is in flight sends one directions request`() {
        val gate = CompletableDeferred<Unit>()
        directionsRepository.gate = gate
        showRoute()
            .selectActivityType(ActivityType.Running)
            .tapMap(WP_A, WP_B, WP_C)
            .doubleTapGenerate()
            .waitForIdle()

        assertEquals(1, directionsRepository.requests.size)

        gate.complete(Unit)
        robot.waitForIdle().assertPanelShown()
        assertEquals(1, directionsRepository.requests.size)
    }

    @Test
    fun `a failed directions call keeps the points and shows the banner, and Try again generates the route`() {
        val error = RouteError.DirectionsApiError(IllegalStateException("quota exceeded"))
        directionsRepository.closedRouteResult = Result.failure(error)

        showRouteGenerating(WP_A, WP_B, WP_C, gate = null)
            .assertErrorBannerShown(R.string.error_route_not_generated)
            .assertMessageNotShown(error.toUiError().stringRes)
            .assertPanelNotShown()
            .assertNotLoading()
            .assertPointsAndPreviewKept(3)

        directionsRepository.closedRouteResult = Result.success(GENERATED_ROUTE)
        robot.clickTryAgain()
            .assertPanelShown()
            .assertErrorBannerNotShown()
        assertEquals(2, directionsRepository.requests.size)
    }

    @Test
    fun `a directions call with no connection shows the no-connection banner and Try again generates the route`() {
        directionsRepository.closedRouteResult =
            Result.failure(RouteError.NoConnection(IllegalStateException("offline")))

        showRouteGenerating(WP_A, WP_B, WP_C, gate = null)
            .assertErrorBannerShown(R.string.error_no_connection_points_kept)
            .assertMessageNotShown(RouteUiError.NoConnection.stringRes)
            .assertPanelNotShown()
            .assertPointsAndPreviewKept(3)

        directionsRepository.closedRouteResult = Result.success(GENERATED_ROUTE)
        val gate = CompletableDeferred<Unit>()
        directionsRepository.gate = gate
        robot.clickTryAgain()
            .assertGeneratingShown(ActivityType.Running)
            .assertErrorBannerNotShown()
        gate.complete(Unit)
        robot.waitForIdle()
            .assertPanelShown()
            .assertErrorBannerNotShown()
        assertEquals(2, directionsRepository.requests.size)
    }

    @Test
    fun `the error banner's Reset clears the points and shows Start without a route`() {
        directionsRepository.closedRouteResult =
            Result.failure(RouteError.NoConnection(IllegalStateException("offline")))

        showRouteGenerating(WP_A, WP_B, WP_C, gate = null)
            .assertErrorBannerShown(R.string.error_no_connection_points_kept)
            .clickResetInPanel()
            .assertErrorBannerNotShown()
            .assertStartWithoutRouteShown(enabled = true)
    }

    @Test
    fun `a point added while the error banner is shown brings back Generate route`() {
        directionsRepository.closedRouteResult =
            Result.failure(RouteError.DirectionsApiError(IllegalStateException("ZERO_RESULTS")))

        showRouteGenerating(WP_A, WP_B, WP_C, gate = null)
            .assertErrorBannerShown(R.string.error_route_not_generated)
            .tapMap(WP_D)
            .assertErrorBannerNotShown()
            .assertReadyShown(4)
            .assertGenerateEnabled()
    }

    @Test
    fun `no cycling route shows its banner with the points kept, and Try again asks again by bicycle`() {
        directionsRepository.closedRouteResult = Result.failure(RouteError.NoRouteFound(TravelMode.Bicycling))

        showRoute()
            .selectActivityType(ActivityType.Cycling)
            .tapMap(WP_A, WP_B, WP_C)
            .clickGenerate()
            .assertErrorBannerShown(R.string.error_no_cycling_route)
            .assertPanelNotShown()
            .assertNotLoading()
            .assertPointsAndPreviewKept(3)

        directionsRepository.closedRouteResult = Result.success(GENERATED_ROUTE)
        robot.clickTryAgain()
            .assertPanelShown()
            .assertErrorBannerNotShown()
        assertEquals(listOf(TravelMode.Bicycling, TravelMode.Bicycling), directionsRepository.travelModes)
    }

    @Test
    fun `no walking route for a run shows the walking banner, and its Reset clears the points`() {
        directionsRepository.closedRouteResult = Result.failure(RouteError.NoRouteFound(TravelMode.Walking))

        showRouteGenerating(WP_A, WP_B, WP_C, gate = null)
            .assertErrorBannerShown(R.string.error_no_walking_route)
            .assertPointsAndPreviewKept(3)
            .clickResetInPanel()
            .assertErrorBannerNotShown()
            .assertStartWithoutRouteShown(enabled = true)
        assertEquals(listOf(TravelMode.Walking), directionsRepository.travelModes)
    }

    // endregion

    // region Start Tracking and the profile sheet

    @Test
    fun `the profile button is drawn and touched at 48 dp`() {
        // design/route/spec.md, "Layout (both platforms)": profile button top left, 48 dp on Android.
        showRoute().assertProfileButtonSize(TrailSpacing.touchAndroid)
    }

    @Test
    fun `Start Tracking with a saved profile starts tracking once with the route and the activity type`() {
        userProfileRepository.userProfile = PROFILE

        showRouteGenerating(WP_A, WP_B, WP_C, gate = null)
            .assertActivityTypeSelected(ActivityType.Running)
            .clickStartTracking()
            .waitForIdle()
            .assertProfileSheetNotShown()

        assertEquals(listOf(StartTrackingCall(START, ROUTE_COORDINATES, ActivityType.Running)), startTrackingCalls)
    }

    @Test
    fun `tapping Start Tracking twice while the profile read is in flight starts tracking once`() {
        userProfileRepository.userProfile = PROFILE
        showRouteGenerating(WP_A, WP_B, WP_C, gate = null).assertPanelShown()
        val profileGate = CompletableDeferred<Unit>()
        userProfileRepository.getUserProfileGate = profileGate

        robot.doubleTapStartTracking().waitForIdle()
        assertEquals(emptyList(), startTrackingCalls)

        profileGate.complete(Unit)
        robot.waitForIdle()

        assertEquals(1, startTrackingCalls.size)
        assertEquals(listOf(StartTrackingCall(START, ROUTE_COORDINATES, ActivityType.Running)), startTrackingCalls)
    }

    @Test
    fun `Start Tracking passes the activity type selected in the panel`() {
        userProfileRepository.userProfile = PROFILE

        showRouteGenerating(WP_A, WP_B, WP_C, gate = null)
            .selectActivityType(ActivityType.Cycling)
            .assertActivityTypeSelected(ActivityType.Cycling)
            .clickStartTracking()
            .waitForIdle()

        assertEquals(listOf(StartTrackingCall(START, ROUTE_COORDINATES, ActivityType.Cycling)), startTrackingCalls)
    }

    @Test
    fun `Start Tracking without a saved profile opens the profile sheet and does not start tracking`() {
        showRouteGenerating(WP_A, WP_B, WP_C, gate = null)
            .clickStartTracking()
            .assertProfileSheetShown()

        assertEquals(emptyList(), startTrackingCalls)
    }

    @Test
    fun `the profile sheet's Save is disabled for an empty, non-numeric, zero or negative weight`() {
        showRouteGenerating(WP_A, WP_B, WP_C, gate = null)
            .clickStartTracking()
            .assertProfileSheetShown()
            .assertSaveDisabled()
            .enterWeight("abc")
            .assertSaveDisabled()
            .enterWeight("0")
            .assertSaveDisabled()
            .enterWeight("-3")
            .assertSaveDisabled()

        assertEquals(emptyList(), userProfileRepository.savedProfiles)
    }

    @Test
    fun `the profile sheet saves a valid weight once and closes`() {
        showRouteGenerating(WP_A, WP_B, WP_C, gate = null)
            .clickStartTracking()
            .enterWeight("70.5")
            .assertSaveEnabled()
            .clickSave()
            .assertProfileSheetNotShown()

        assertEquals(listOf(UserProfile(weightKg = 70.5)), userProfileRepository.savedProfiles)
        assertEquals(emptyList(), startTrackingCalls)
    }

    // endregion

    // region Start without a route (route.empty-type, D4)

    @Test
    fun `with no type and no point the hint asks for a type, Start is disabled and Generate is not shown (D11)`() {
        showRoute().waitForIdle()
            .assertNoActivityTypeSelected()
            .assertTypeSelectorAndContentInPanel(R.string.hint_choose_activity_type_to_start, R.string.btn_start)
            .assertTypeHint(R.string.hint_choose_activity_type_to_start)
            .assertMessageNotShown(R.string.hint_start_without_route)
            .assertStartDisabled()
            .assertGenerateNotShown()
            .selectActivityType(ActivityType.Running)
            .assertStartWithoutRouteShown(enabled = true)
    }

    @Test
    fun `with a type and no point the hint and Start are shown, and Start starts tracking with no planned points`() {
        userProfileRepository.userProfile = PROFILE

        showRoute()
            .assertStartDisabled()
            .selectActivityType(ActivityType.Walking)
            .assertStartWithoutRouteShown(enabled = true)
            .clickStart()
            .waitForIdle()
            .assertProfileSheetNotShown()

        assertEquals(listOf(StartTrackingCall(START, emptyList(), ActivityType.Walking)), startTrackingCalls)
    }

    @Test
    fun `Start without a route disappears with the first point and comes back when it is removed`() {
        showRoute()
            .selectActivityType(ActivityType.Running)
            .assertStartWithoutRouteShown(enabled = true)
            .tapMap(WP_A)
            .assertStartWithoutRouteNotShown()
            .tapWaypointMarker(RoutePoint(WP_A, order = 0))
            .assertStartWithoutRouteShown(enabled = true)
    }

    @Test
    fun `Start without a route and without a saved profile opens the profile sheet and does not start tracking`() {
        showRoute()
            .selectActivityType(ActivityType.Cycling)
            .clickStart()
            .assertProfileSheetShown()

        assertEquals(emptyList(), startTrackingCalls)
    }

    @Test
    fun `Start without a route is disabled while the current location is unknown`() {
        userProfileRepository.userProfile = PROFILE
        locationRepository.currentLocationResult = Result.failure(RouteError.LocationUnavailable())

        showRoute()
            .selectActivityType(ActivityType.Running)
            .assertStartWithoutRouteShown(enabled = false)

        assertEquals(emptyList(), startTrackingCalls)
    }

    @Test
    fun `the panel's Reset after a route shows Start without a route again with the kept type`() {
        userProfileRepository.userProfile = PROFILE
        showRouteGenerating(WP_A, WP_B, WP_C, gate = null)
            .assertStartWithoutRouteNotShown()
            .clickResetInPanel()
            .assertStartWithoutRouteShown(enabled = true)
            .clickStart()
            .waitForIdle()

        assertEquals(listOf(StartTrackingCall(START, emptyList(), ActivityType.Running)), startTrackingCalls)
    }

    // endregion

    // region events while an error is shown

    @Test
    fun `Start Tracking retried while the error of a failed profile read is shown starts tracking at once`() {
        userProfileRepository.userProfile = PROFILE
        showRouteGenerating(WP_A, WP_B, WP_C, gate = null).assertPanelShown()
        userProfileRepository.getUserProfileFailure = IllegalStateException("database locked")
        robot.clickStartTracking()
            .waitForIdle()
            .assertMessageShown(RouteUiError.General.stringRes)
        assertEquals(emptyList(), startTrackingCalls)

        userProfileRepository.getUserProfileFailure = null
        robot.clickStartTracking().waitForIdle()

        // The test clock has not passed the snackbar's duration: the error is still shown.
        robot.assertMessageShown(RouteUiError.General.stringRes)
        assertEquals(listOf(StartTrackingCall(START, ROUTE_COORDINATES, ActivityType.Running)), startTrackingCalls)
    }

    @Test
    fun `Start Tracking retried without a profile while the error is shown opens the profile sheet at once`() {
        showRouteGenerating(WP_A, WP_B, WP_C, gate = null).assertPanelShown()
        userProfileRepository.getUserProfileFailure = IllegalStateException("database locked")
        robot.clickStartTracking()
            .waitForIdle()
            .assertMessageShown(RouteUiError.General.stringRes)
            .assertProfileSheetNotShown()

        userProfileRepository.getUserProfileFailure = null
        robot.clickStartTracking().waitForIdle()

        robot.assertMessageShown(RouteUiError.General.stringRes)
            .assertProfileSheetShown()
        assertEquals(emptyList(), startTrackingCalls)
    }

    @Test
    fun `a missing location permission shows the disclosure and asks the system only after Continue`() {
        locationRepository.currentLocationResult = Result.failure(RouteError.MissingLocationPermission())

        showRoute().waitForIdle()
            .assertLocationDisclosureShown()
            .assertMessageNotShown(RouteError.MissingLocationPermission().toUiError().stringRes)
        assertNull(shadowOf(composeRule.activity).lastRequestedPermission, "no system request before Continue")

        robot.clickLocationContinue().waitForIdle()
            .assertLocationDisclosureNotShown()
        val request = assertNotNull(shadowOf(composeRule.activity).lastRequestedPermission, "a permission request")
        assertContentEquals(LOCATION_PERMISSIONS, request.requestedPermissions)
    }

    @Test
    fun `granting location after the disclosure loads the current location`() {
        locationRepository.currentLocationResult = Result.failure(RouteError.MissingLocationPermission())
        showRoute().waitForIdle().clickLocationContinue().waitForIdle()
        locationRepository.currentLocationResult = Result.success(START)

        robot.answerLastPermissionRequest(granted = true).waitForIdle()

        assertEquals(2, locationRepository.getCurrentLocationCalls)
        robot.assertLocationDisclosureNotShown()
        assertEquals(START, ViewModelProvider(composeRule.activity)[RouteViewModel::class.java].state.value.startPoint)
    }

    @Test
    fun `two errors in a row are shown one after the other in order`() {
        locationRepository.currentLocationResult = Result.failure(RouteError.LocationUnavailable())
        userProfileRepository.getUserProfileFailure = IllegalStateException("database locked")
        val locationError = RouteError.LocationUnavailable().toUiError().stringRes

        // The ViewModel's init reads the location first, then the profile.
        showRoute()
            .waitForIdle()
            .assertMessageShown(locationError)
            .assertMessageNotShown(RouteUiError.General.stringRes)
            .waitForSnackbarToHide()
            .assertMessageNotShown(locationError)
            .assertMessageShown(RouteUiError.General.stringRes)
            .waitForSnackbarToHide()
            .assertMessageNotShown(RouteUiError.General.stringRes)
    }

    // endregion

    private data class StartTrackingCall(
        val startPoint: Coordinates,
        val plannedRoutePoints: List<Coordinates>,
        val activityType: ActivityType
    )

    private companion object {
        val START = Coordinates(latitude = 52.52, longitude = 13.405)
        val WP_A = Coordinates(latitude = 52.521, longitude = 13.406)
        val WP_B = Coordinates(latitude = 52.522, longitude = 13.407)
        val WP_C = Coordinates(latitude = 52.523, longitude = 13.408)
        val WP_D = Coordinates(latitude = 52.524, longitude = 13.409)
        val PROFILE = UserProfile(weightKg = 70.0)
        val GENERATED_ROUTE = Route(
            points = listOf(
                RoutePoint(START, 0),
                RoutePoint(WP_A, 1),
                RoutePoint(WP_B, 2),
                RoutePoint(WP_C, 3),
                RoutePoint(START, 4)
            ),
            distanceMeters = 1234.0
        )
        val ROUTE_COORDINATES = GENERATED_ROUTE.points.map { it.coordinates }
    }
}
