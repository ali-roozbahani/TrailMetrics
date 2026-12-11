package dev.roozbahani.trailmetrics

import android.app.Application
import dev.roozbahani.trailmetrics.data.common.AndroidSigningCertSha1
import dev.roozbahani.trailmetrics.di.appModule
import org.junit.Test
import org.junit.runner.RunWith
import org.koin.android.ext.koin.androidContext
import org.koin.core.context.startKoin
import org.koin.core.context.stopKoin
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import kotlin.test.assertEquals

/**
 * The SHA-1 the directions request sends is the one of the build type the app was built as. The host tests run for the
 * debug build type only; which local.properties entry each build type reads is in build.gradle.kts.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = Application::class) // not TrailMetricsApplication: it would start the real Koin
class AndroidSigningCertSha1BindingTest {

    @Test
    fun `the app module binds the build type's own SHA-1`() {
        val koin = startKoin {
            androidContext(RuntimeEnvironment.getApplication())
            modules(appModule)
        }.koin
        try {
            assertEquals(AndroidSigningCertSha1(BuildConfig.ANDROID_CERT_SHA1), koin.get<AndroidSigningCertSha1>())
        } finally {
            stopKoin()
        }
    }
}
