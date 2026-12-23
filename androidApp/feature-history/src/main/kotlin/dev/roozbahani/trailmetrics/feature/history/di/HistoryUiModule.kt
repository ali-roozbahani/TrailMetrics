package dev.roozbahani.trailmetrics.feature.history.di

import dev.roozbahani.trailmetrics.domain.repository.ActivityHistoryRepository
import dev.roozbahani.trailmetrics.domain.usecase.RepeatRouteUseCase
import dev.roozbahani.trailmetrics.domain.util.SnapshotFileDeleter
import dev.roozbahani.trailmetrics.feature.history.DetailsViewModel
import dev.roozbahani.trailmetrics.feature.history.HistoryViewModel
import org.koin.core.module.dsl.viewModel
import org.koin.core.module.dsl.viewModelOf
import org.koin.dsl.module

val historyUiModule = module {
    viewModelOf(::HistoryViewModel)
    viewModel { params ->
        DetailsViewModel(
            activityId = params.get(),
            activityHistoryRepository = get<ActivityHistoryRepository>(),
            snapshotFileDeleter = get<SnapshotFileDeleter>(),
            repeatRouteUseCase = get<RepeatRouteUseCase>()
        )
    }
}
