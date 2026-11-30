package dev.roozbahani.trailmetrics.feature.route.di

import dev.roozbahani.trailmetrics.feature.route.RouteViewModel
import org.koin.core.module.dsl.viewModelOf
import org.koin.dsl.module

val routeModule = module {
    viewModelOf(::RouteViewModel)
}
