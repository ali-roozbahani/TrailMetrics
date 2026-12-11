package dev.roozbahani.trailmetrics.data.di

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import dev.roozbahani.trailmetrics.data.common.AndroidSigningCertSha1
import dev.roozbahani.trailmetrics.data.common.platformDefaultHeaders
import io.ktor.client.HttpClient
import io.ktor.client.plugins.HttpSend
import io.ktor.client.plugins.plugin
import io.ktor.client.request.get
import io.ktor.http.Headers
import kotlinx.coroutines.test.runTest
import org.junit.After
import org.junit.Test
import org.junit.runner.RunWith
import org.koin.core.context.startKoin
import org.koin.core.context.stopKoin
import org.koin.dsl.module
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotNull
import kotlin.test.assertSame

/**
 * [networkModule]'s client resolves, once per graph, and every request it sends carries the platform's default
 * headers. The engine (OkHttp) cannot be replaced, so the request is stopped before it, in an [HttpSend] interceptor
 * that records it: nothing reaches the network.
 */
@RunWith(RobolectricTestRunner::class) // platformDefaultHeaders reads the Context from the global Koin
@Config(sdk = [35])
class NetworkModuleAndroidHostTest {

    private val context: Context = ApplicationProvider.getApplicationContext()

    private val koin = startKoin {
        modules(
            networkModule,
            module {
                single<Context> { context }
                single { AndroidSigningCertSha1("AB:CD:EF") }
            }
        )
    }.koin

    @After
    fun tearDown() {
        koin.get<HttpClient>().close()
        stopKoin()
    }

    private class StoppedBeforeTheEngine : RuntimeException("stopped before the engine")

    @Test
    fun `the client is one per graph`() {
        assertSame(koin.get<HttpClient>(), koin.get<HttpClient>())
    }

    @Test
    fun `a request carries the platform's default headers`() = runTest {
        val client = koin.get<HttpClient>()
        var sentHeaders: Headers? = null
        client.plugin(HttpSend).intercept { request ->
            sentHeaders = request.headers.build()
            throw StoppedBeforeTheEngine()
        }

        assertFailsWith<StoppedBeforeTheEngine> { client.get("https://example.invalid/route") }

        val headers = assertNotNull(sentHeaders)
        val expected = platformDefaultHeaders()
        assertEquals(context.packageName, expected["X-Android-Package"])
        assertEquals("ABCDEF", expected["X-Android-Cert"], "the bound SHA-1, without its colons")
        expected.forEach { (name, value) -> assertEquals(value, headers[name], name) }
    }
}
