package dev.roozbahani.trailmetrics.data.di

import android.content.Context
import dev.roozbahani.trailmetrics.data.tracking.AndroidTrackingServiceLauncher
import dev.roozbahani.trailmetrics.data.tracking.OffMainLazy
import dev.roozbahani.trailmetrics.data.tracking.SessionEndedNotifier
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.tracking.TrackingServiceLauncher
import kotlinx.coroutines.CoroutineDispatcher
import org.koin.dsl.module

val androidTrackingModule = module {
    single<TrackingServiceLauncher> {
        AndroidTrackingServiceLauncher(get<Context>())
    }

    // Does not build the manager: the service takes it from here, off the main thread (its class comment).
    single<OffMainLazy<TrackingSessionManager>> {
        OffMainLazy(
            value = inject<TrackingSessionManager>(),
            ioDispatcher = get<CoroutineDispatcher>(ioDispatcherQualifier)
        )
    }

    // App lifetime, its own scope; the service starts it once it has the manager (SessionEndedNotifier's comment).
    // NotificationMetricTexts is bound by the app module (androidApp/app), over core-ui's formatter.
    single { SessionEndedNotifier(context = get<Context>(), logger = get(), metricTexts = get()) }
}
