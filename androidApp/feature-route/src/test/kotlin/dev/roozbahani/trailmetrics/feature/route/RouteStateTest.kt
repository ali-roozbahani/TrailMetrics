package dev.roozbahani.trailmetrics.feature.route

import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.Route
import dev.roozbahani.trailmetrics.domain.model.RoutePoint
import dev.roozbahani.trailmetrics.domain.model.UserProfile
import dev.roozbahani.trailmetrics.domain.route.StoredRouteDraft
import org.junit.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue

class RouteStateTest {

    private fun waypoints(count: Int) = List(count) { index ->
        RoutePoint(Coordinates(latitude = 52.0 + index * 0.001, longitude = 13.0), order = index)
    }

    @Test
    fun `defaults are empty, not loading and with no activity type`() {
        val state = RouteState()

        assertNull(state.startPoint)
        assertEquals(emptyList(), state.waypoints)
        assertNull(state.generatedRoute)
        assertNull(state.userProfile)
        assertNull(state.selectedActivityType)
        assertFalse(state.isLoading)
        assertFalse(state.canGenerateRoute)
    }

    @Test
    fun `Generate is enabled only with a type and a route that can be generated`() {
        val ready = RouteState(startPoint = START, waypoints = waypoints(3))

        assertFalse(ready.isGenerateEnabled, "three waypoints, no type")
        assertTrue(ready.copy(selectedActivityType = ActivityType.Walking).isGenerateEnabled, "three waypoints, a type")
        assertFalse(
            RouteState(startPoint = START, waypoints = waypoints(2), selectedActivityType = ActivityType.Walking)
                .isGenerateEnabled,
            "two waypoints, a type"
        )
    }

    @Test
    fun `with no type the hint asks for a type at no points and at three, and is absent at one or two`() {
        assertEquals(TypeHint.ChooseToStart, RouteState().typeHint, "no start point yet")
        assertEquals(TypeHint.ChooseToStart, RouteState(startPoint = START).typeHint, "no points")
        assertNull(RouteState(startPoint = START, waypoints = waypoints(1)).typeHint, "one point")
        assertNull(RouteState(startPoint = START, waypoints = waypoints(2)).typeHint, "two points")
        assertEquals(TypeHint.ChooseFirst, RouteState(startPoint = START, waypoints = waypoints(3)).typeHint)
        assertEquals(TypeHint.ChooseFirst, RouteState(startPoint = START, waypoints = waypoints(4)).typeHint)
    }

    @Test
    fun `with a type there is no type hint`() {
        listOf(0, 1, 3).forEach { count ->
            val state = RouteState(
                startPoint = START,
                waypoints = waypoints(count),
                selectedActivityType = ActivityType.Running
            )

            assertNull(state.typeHint, "$count points")
        }
    }

    @Test
    fun `Start without a route is shown with a type and no point, and enabled only with a start point`() {
        val emptyWithType = RouteState(startPoint = START, selectedActivityType = ActivityType.Running)

        assertTrue(emptyWithType.isStartWithoutRouteShown, "a type, no point")
        assertTrue(emptyWithType.isStartWithoutRouteEnabled, "a type, no point, a start point")
        val noStart = emptyWithType.copy(startPoint = null)
        assertTrue(noStart.isStartWithoutRouteShown, "no start point yet")
        assertFalse(noStart.isStartWithoutRouteEnabled, "no start point yet")
        assertFalse(RouteState(startPoint = START).isStartWithoutRouteShown, "no type")
        assertFalse(RouteState(startPoint = START).isStartWithoutRouteEnabled, "no type")
        listOf(1, 3).forEach { count ->
            val placed = emptyWithType.copy(waypoints = waypoints(count))
            assertFalse(placed.isStartWithoutRouteShown, "$count points")
            assertFalse(placed.isStartWithoutRouteEnabled, "$count points")
        }
        val route = Route(points = listOf(RoutePoint(START, 0)), distanceMeters = 1.0)
        assertFalse(emptyWithType.copy(generatedRoute = route).isStartWithoutRouteShown, "a route")
    }

    @Test
    fun `the plan phase follows the points and the route, with or without a type`() {
        val route = Route(points = listOf(RoutePoint(START, 0)), distanceMeters = 1.0)
        listOf(null, ActivityType.Cycling).forEach { type ->
            val state = RouteState(startPoint = START, selectedActivityType = type)

            assertEquals(PlanPhase.Empty, state.planPhase, "no point, type $type")
            assertEquals(PlanPhase.Placing, state.copy(waypoints = waypoints(1)).planPhase, "one point, type $type")
            assertEquals(PlanPhase.Placing, state.copy(waypoints = waypoints(2)).planPhase, "two points, type $type")
            assertEquals(PlanPhase.Ready, state.copy(waypoints = waypoints(3)).planPhase, "three points, type $type")
            assertEquals(PlanPhase.Ready, state.copy(waypoints = waypoints(4)).planPhase, "four points, type $type")
            assertEquals(
                PlanPhase.Routed,
                state.copy(waypoints = waypoints(3), generatedRoute = route).planPhase,
                "a route, type $type"
            )
        }
        assertEquals(3, RouteState().requiredWaypoints)
    }

    @Test
    fun `while the directions call runs the plan is generating and the type is locked, with or without a route`() {
        val route = Route(points = listOf(RoutePoint(START, 0)), distanceMeters = 1.0)
        val loading = RouteState(startPoint = START, waypoints = waypoints(3), isLoading = true)

        assertEquals(PlanPhase.Generating, loading.planPhase)
        assertEquals(PlanPhase.Generating, loading.copy(generatedRoute = route).planPhase)
        assertTrue(loading.isActivityTypeLocked)
        assertFalse(loading.copy(isLoading = false).isActivityTypeLocked)
    }

    @Test
    fun `a plan with no type has no stored draft`() {
        assertNull(RouteState(startPoint = START, waypoints = waypoints(2)).toStoredDraft())
    }

    @Test
    fun `canGenerateRoute is true from three waypoints with a start point`() {
        assertFalse(RouteState(startPoint = START, waypoints = waypoints(2)).canGenerateRoute, "two waypoints")
        assertTrue(RouteState(startPoint = START, waypoints = waypoints(3)).canGenerateRoute, "three waypoints")
        assertTrue(RouteState(startPoint = START, waypoints = waypoints(4)).canGenerateRoute, "four waypoints")
    }

    @Test
    fun `canGenerateRoute is false without a start point for any waypoint count`() {
        listOf(2, 3, 4).forEach { count ->
            val state = RouteState(startPoint = null, waypoints = waypoints(count))

            assertFalse(state.canGenerateRoute, "$count waypoints")
        }
    }

    @Test
    fun `canGenerateRoute is false while loading even when everything else holds`() {
        val state = RouteState(startPoint = START, waypoints = waypoints(4), isLoading = true)

        assertFalse(state.canGenerateRoute)
    }

    @Test
    fun `planPoints are the start point then the waypoints then the route points`() {
        val route = Route(points = listOf(RoutePoint(START, 0), RoutePoint(OTHER, 1)), distanceMeters = 10.0)
        val state = RouteState(startPoint = START, waypoints = waypoints(2), generatedRoute = route)

        assertEquals(listOf(START) + waypoints(2).map { it.coordinates } + listOf(START, OTHER), state.planPoints)
        assertEquals(emptyList(), RouteState().planPoints)
    }

    @Test
    fun `generatedRoutePath is the route's coordinates in order and empty without a route`() {
        val route = Route(points = listOf(RoutePoint(START, 0), RoutePoint(OTHER, 1)), distanceMeters = 10.0)

        assertEquals(listOf(START, OTHER), RouteState(generatedRoute = route).generatedRoutePath)
        assertEquals(emptyList(), RouteState().generatedRoutePath)
    }

    @Test
    fun `generatedRoutePath is built once per state, not on every read`() {
        val route = Route(points = listOf(RoutePoint(START, 0), RoutePoint(OTHER, 1)), distanceMeters = 10.0)
        val state = RouteState(generatedRoute = route)

        assertSame(state.generatedRoutePath, state.generatedRoutePath)
    }

    @Test
    fun `toStoredDraft holds the plan and not the profile or loading`() {
        val route = Route(points = emptyList(), distanceMeters = 0.0)
        val state = RouteState(
            startPoint = START,
            waypoints = waypoints(2),
            generatedRoute = route,
            userProfile = UserProfile(weightKg = 70.0),
            selectedActivityType = ActivityType.Cycling,
            isLoading = true
        )

        assertEquals(StoredRouteDraft(START, waypoints(2), route, ActivityType.Cycling), state.toStoredDraft())
    }

    @Test
    fun `the camera fits a plan whose first waypoints arrive two or more at a time and only once`() {
        assertFalse(isPlanFitNeeded(emptyList(), planAlreadySeen = false), "no waypoints")
        assertFalse(isPlanFitNeeded(waypoints(1), planAlreadySeen = false), "a tapped first waypoint")
        assertTrue(isPlanFitNeeded(waypoints(2), planAlreadySeen = false), "a restored plan")
        assertTrue(isPlanFitNeeded(waypoints(5), planAlreadySeen = false), "a restored plan")
        assertFalse(isPlanFitNeeded(waypoints(5), planAlreadySeen = true), "after the first waypoints")
    }

    @Test
    fun `the preview closes back to the start pin only with a start pin, and is empty with a route`() {
        val points = waypoints(3).map { it.coordinates }
        val ready = RouteState(startPoint = START, waypoints = waypoints(3))

        assertEquals(listOf(START) + points + START, ready.previewPath)
        assertEquals(points, RouteState(waypoints = waypoints(3)).previewPath, "no start pin: the points only")
        assertEquals(emptyList(), RouteState(waypoints = waypoints(1)).previewPath, "one point and no start pin")
        assertEquals(
            emptyList(),
            ready.copy(generatedRoute = Route(emptyList(), 0.0)).previewPath,
            "a route"
        )
    }

    private companion object {
        val OTHER = Coordinates(latitude = 48.137, longitude = 11.575)
        val START = Coordinates(latitude = 52.52, longitude = 13.405)
    }
}
