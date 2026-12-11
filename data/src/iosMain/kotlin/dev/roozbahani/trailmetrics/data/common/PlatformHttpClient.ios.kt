package dev.roozbahani.trailmetrics.data.common

import io.ktor.client.engine.HttpClientEngineFactory
import io.ktor.client.engine.darwin.Darwin
import platform.Foundation.NSBundle

actual val httpClientEngine: HttpClientEngineFactory<*> = Darwin

actual fun platformDefaultHeaders(): Map<String, String> = bundleIdHeaders(NSBundle.mainBundle.bundleIdentifier)

// Google checks an "iOS apps" restriction on a key against this header; without it such a key refuses every request.
// Only a binary without a bundle (a Kotlin test executable) has no bundle id.
internal fun bundleIdHeaders(bundleId: String?): Map<String, String> =
    if (bundleId == null) emptyMap() else mapOf("X-Ios-Bundle-Identifier" to bundleId)
