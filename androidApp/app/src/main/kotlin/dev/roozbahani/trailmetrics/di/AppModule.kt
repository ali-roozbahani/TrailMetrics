package dev.roozbahani.trailmetrics.di

import dev.roozbahani.trailmetrics.AppThemeViewModel
import dev.roozbahani.trailmetrics.BuildConfig
import dev.roozbahani.trailmetrics.SavedSessionOfferViewModel
import dev.roozbahani.trailmetrics.data.common.AndroidSigningCertSha1
import dev.roozbahani.trailmetrics.data.tracking.NotificationMetricTexts
import dev.roozbahani.trailmetrics.format.MetricTextsNotificationAdapter
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import org.koin.android.ext.koin.androidContext
import org.koin.core.module.dsl.viewModel
import org.koin.core.module.dsl.viewModelOf
import org.koin.core.qualifier.named
import org.koin.dsl.module

val APPLICATION_SCOPE = named("applicationScope")

val appModule = module {
    // Lives as long as the process: work that must finish although the Activity that asked for it is
    // recreated or gone (the notification's Stop).
    single<CoroutineScope>(APPLICATION_SCOPE) { CoroutineScope(SupervisorJob()) }
    // The port of data's notifications (TrackingService, SessionEndedNotifier): data cannot see core-ui.
    single<NotificationMetricTexts> { MetricTextsNotificationAdapter(androidContext()) }
    // Per build type (build.gradle.kts): data has no build types of its own.
    single { AndroidSigningCertSha1(BuildConfig.ANDROID_CERT_SHA1) }
    viewModelOf(::AppThemeViewModel)
    // The lambda form for the qualifier of the application scope.
    viewModel {
        SavedSessionOfferViewModel(
            trackingSessionManager = get(),
            logger = get(),
            applicationScope = get(APPLICATION_SCOPE)
        )
    }
}
