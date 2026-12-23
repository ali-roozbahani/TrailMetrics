package dev.roozbahani.trailmetrics.feature.route

import dev.roozbahani.trailmetrics.core.testing.FakeLocationRepository
import dev.roozbahani.trailmetrics.core.testing.repeatPositionFrom
import dev.roozbahani.trailmetrics.core.testing.repeatRouteInto
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.LocationUpdate
import dev.roozbahani.trailmetrics.domain.repository.LocationRepository
import dev.roozbahani.trailmetrics.domain.route.RepeatRouteRequests
import dev.roozbahani.trailmetrics.domain.route.RouteDraftKeeper
import dev.roozbahani.trailmetrics.feature.route.fakes.NOON_MILLIS
import dev.roozbahani.trailmetrics.feature.route.fakes.activityStartedAt
import org.koin.core.module.Module
import org.koin.dsl.module
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/** The plan's sources over [draftKeeper]; a test that is not about Repeat route leaves the rest out. */
fun planSourcesOf(
    draftKeeper: RouteDraftKeeper,
    requests: RepeatRouteRequests = RepeatRouteRequests(),
    locationRepository: LocationRepository = FakeLocationRepository()
) = RoutePlanSources(
    draftKeeper = draftKeeper,
    repeatRouteRequests = requests,
    observeRepeatPosition = repeatPositionFrom(locationRepository)
)

/** What `routeModule` needs for Repeat route from the app's other modules; the same defaults as [planSourcesOf]. */
fun repeatRouteModule(
    requests: RepeatRouteRequests = RepeatRouteRequests(),
    locationRepository: LocationRepository = FakeLocationRepository()
): Module = module {
    single { requests }
    factory { repeatPositionFrom(locationRepository) }
}

/** What Repeat route in Detail does for an activity of [type] planned along [line]. */
suspend fun RepeatRouteRequests.requestLine(line: List<Coordinates>, type: ActivityType) {
    val activity = activityStartedAt(NOON_MILLIS).copy(activityType = type, plannedRoutePoints = line)
    assertTrue(repeatRouteInto(this)(activity), "the activity can be repeated")
}

/** The line the Route screen gets for an activity planned along [line]: the use case adds points between far ones. */
suspend fun repeatedLineOf(line: List<Coordinates>): List<Coordinates> {
    val requests = RepeatRouteRequests()
    requests.requestLine(line, ActivityType.Running)
    return assertNotNull(requests.pending.value).route.points.map { it.coordinates }
}

/** An accurate fix at [location]. */
fun fixAt(location: Coordinates): LocationUpdate =
    LocationUpdate.Success(location, speedMetersPerSecond = null, accuracyMeters = 5f)
