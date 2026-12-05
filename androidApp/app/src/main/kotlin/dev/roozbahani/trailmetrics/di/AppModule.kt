package dev.roozbahani.trailmetrics.di

import dev.roozbahani.trailmetrics.SavedSessionOfferViewModel
import dev.roozbahani.trailmetrics.data.tracking.NotificationMetricTexts
import dev.roozbahani.trailmetrics.format.MetricTextsNotificationAdapter
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import org.koin.android.ext.koin.androidContext
import org.koin.core.module.dsl.viewModel
import org.koin.core.qualifier.named
import org.koin.dsl.module

val APPLICATION_SCOPE = named("applicationScope")

val appModule = module {
    // Lives as long as the process: work that must finish although the Activity that asked for it is
    // recreated or gone (the notification's Stop).
    single<CoroutineScope>(APPLICATION_SCOPE) { CoroutineScope(SupervisorJob()) }
    // The port of data's notifications (TrackingService, SessionEndedNotifier): data cannot see core-ui.
    single<NotificationMetricTexts> { MetricTextsNotificationAdapter(androidContext()) }
    // The lambda form for the qualifier of the application scope.
    viewModel {
        SavedSessionOfferViewModel(
            trackingSessionManager = get(),
            logger = get(),
            applicationScope = get(APPLICATION_SCOPE)
        )
    }
}
