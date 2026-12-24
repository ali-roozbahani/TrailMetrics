package dev.roozbahani.trailmetrics.data.di

import dev.roozbahani.trailmetrics.domain.repository.ActivityHistoryRepository
import dev.roozbahani.trailmetrics.domain.repository.LocationRepository
import dev.roozbahani.trailmetrics.domain.route.RepeatRouteRequests
import dev.roozbahani.trailmetrics.domain.usecase.GenerateClosedRouteUseCase
import dev.roozbahani.trailmetrics.domain.usecase.GetCurrentLocationUseCase
import dev.roozbahani.trailmetrics.domain.usecase.ObserveActivitiesUseCase
import dev.roozbahani.trailmetrics.domain.usecase.ObserveRepeatPositionUseCase
import dev.roozbahani.trailmetrics.domain.usecase.ObserveStreakUseCase
import dev.roozbahani.trailmetrics.domain.usecase.RepeatRouteUseCase
import dev.roozbahani.trailmetrics.domain.usecase.SaveActivityUseCase
import dev.roozbahani.trailmetrics.domain.usecase.TrackingMetricsUseCase
import dev.roozbahani.trailmetrics.domain.usecase.UpdateTrackingStateUseCase
import dev.roozbahani.trailmetrics.domain.util.CalorieCalculator
import dev.roozbahani.trailmetrics.domain.util.Clock
import dev.roozbahani.trailmetrics.domain.util.LocalTimeZone
import dev.roozbahani.trailmetrics.domain.util.Logger
import kotlinx.coroutines.CoroutineDispatcher
import org.koin.dsl.module

val useCaseModule = module {
    factory { GenerateClosedRouteUseCase(get()) }
    factory { GetCurrentLocationUseCase(get()) }
    factory { UpdateTrackingStateUseCase() }
    factory { CalorieCalculator() }
    factory { TrackingMetricsUseCase(calorieCalculator = get<CalorieCalculator>()) }
    factory {
        SaveActivityUseCase(
            activityHistoryRepository = get<ActivityHistoryRepository>(),
            calorieCalculator = get<CalorieCalculator>(),
            clock = get<Clock>()
        )
    }
    factory {
        RepeatRouteUseCase(
            requests = get<RepeatRouteRequests>(),
            defaultDispatcher = get<CoroutineDispatcher>(defaultDispatcherQualifier)
        )
    }
    factory {
        ObserveRepeatPositionUseCase(
            locationRepository = get<LocationRepository>(),
            logger = get<Logger>(),
            defaultDispatcher = get<CoroutineDispatcher>(defaultDispatcherQualifier)
        )
    }
    factory { ObserveActivitiesUseCase(activityHistoryRepository = get<ActivityHistoryRepository>()) }
    factory {
        ObserveStreakUseCase(
            observeActivitiesUseCase = get<ObserveActivitiesUseCase>(),
            clock = get<Clock>(),
            timeZone = get<LocalTimeZone>()
        )
    }
}
