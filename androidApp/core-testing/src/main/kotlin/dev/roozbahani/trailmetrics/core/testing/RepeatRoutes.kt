package dev.roozbahani.trailmetrics.core.testing

import dev.roozbahani.trailmetrics.domain.repository.LocationRepository
import dev.roozbahani.trailmetrics.domain.route.RepeatRouteRequests
import dev.roozbahani.trailmetrics.domain.usecase.ObserveRepeatPositionUseCase
import dev.roozbahani.trailmetrics.domain.usecase.RepeatRouteUseCase
import kotlinx.coroutines.Dispatchers

/** The real use case on the main dispatcher, which the test sets; with no [locationRepository] no fix ever comes. */
fun repeatPositionFrom(
    locationRepository: LocationRepository = FakeLocationRepository()
): ObserveRepeatPositionUseCase = ObserveRepeatPositionUseCase(
    locationRepository = locationRepository,
    logger = FakeLogger(),
    defaultDispatcher = Dispatchers.Main
)

/** The real use case on the main dispatcher, which the test sets; it hands the route over through [requests]. */
fun repeatRouteInto(requests: RepeatRouteRequests = RepeatRouteRequests()): RepeatRouteUseCase =
    RepeatRouteUseCase(requests = requests, defaultDispatcher = Dispatchers.Main)
