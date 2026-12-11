package dev.roozbahani.trailmetrics.data.common

import android.content.Context
import io.ktor.client.engine.HttpClientEngineFactory
import io.ktor.client.engine.okhttp.OkHttp
import org.koin.mp.KoinPlatform.getKoin

actual val httpClientEngine: HttpClientEngineFactory<*> = OkHttp

actual fun platformDefaultHeaders(): Map<String, String> {
    val koin = getKoin()
    return mapOf(
        "X-Android-Package" to koin.get<Context>().packageName,
        "X-Android-Cert" to koin.get<AndroidSigningCertSha1>().value.replace(":", "")
    )
}
