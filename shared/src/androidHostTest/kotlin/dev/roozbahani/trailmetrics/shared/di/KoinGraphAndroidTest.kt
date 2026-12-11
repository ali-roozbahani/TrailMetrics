package dev.roozbahani.trailmetrics.shared.di

import android.content.SharedPreferences
import dev.roozbahani.trailmetrics.domain.util.Logger
import org.koin.dsl.module
import kotlin.test.Test

class KoinGraphAndroidTest {

    // The Play Services location client needs a Context and a device, and its type is not on this
    // module's compile classpath (data keeps it as an implementation dependency), so it is named by
    // string. LocationRepository, its only consumer, is overridden.
    // The session-ended notifier needs the application Context, so it is resolved by the device test
    // (SessionEndedNotificationOpensFinishCardTest). Nothing in the graph consumes it: TrackingService
    // reads it with getOrNull. It also needs NotificationMetricTexts, which the app module binds (not part
    // of this graph); NotificationMetricTextsAdapterTest in androidApp/app asserts that binding. The HttpClient's
    // headers need AndroidSigningCertSha1, also bound by the app module, only when a request is sent;
    // AndroidSigningCertSha1BindingTest in androidApp/app asserts that binding.
    @Test
    fun `every definition of the Android graph resolves`() {
        checkKoinGraph(
            overrides = listOf(commonFakesModule, androidFakesModule),
            notResolved = setOf(
                "com.google.android.gms.location.FusedLocationProviderClient",
                "dev.roozbahani.trailmetrics.data.tracking.SessionEndedNotifier"
            )
        )
    }

    // KeyValueStorage stays real; only the SharedPreferences it wraps, which comes from a Context, is faked. The
    // Logger reads whether the app is debuggable from the Context (AndroidLogger), so it is faked too.
    private val androidFakesModule = module {
        single<SharedPreferences> { FakeSharedPreferences() }
        single<Logger> { SilentLogger }
    }

    private object SilentLogger : Logger {
        override fun debug(tag: String, message: String) = Unit
        override fun error(tag: String, message: String) = Unit
    }
}
