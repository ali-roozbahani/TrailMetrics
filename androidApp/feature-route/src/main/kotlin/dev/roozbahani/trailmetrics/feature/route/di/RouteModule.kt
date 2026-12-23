package dev.roozbahani.trailmetrics.feature.route.di

import dev.roozbahani.trailmetrics.feature.route.RoutePlanSources
import dev.roozbahani.trailmetrics.feature.route.RouteViewModel
import org.koin.core.module.dsl.factoryOf
import org.koin.core.module.dsl.viewModelOf
import org.koin.dsl.module

val routeModule = module {
    factoryOf(::RoutePlanSources)
    viewModelOf(::RouteViewModel)
}
