package dev.roozbahani.trailmetrics.core.ui.format

import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalResources

/**
 * The [MetricTexts] of the composition's locale (`LocalConfiguration.current.locales[0]`; the deprecated
 * `Configuration.locale` is not read), remembered per locale: a recomposition, such as the Tracking
 * time's tick each second, builds no new formatter, and a change of locale builds a new one. Use it on the
 * composition's (main) thread only, as [MetricTexts] says.
 */
@Composable
fun rememberMetricTexts(): MetricTexts {
    val locale = LocalConfiguration.current.locales[0]
    val resources = LocalResources.current
    return remember(locale, resources) { MetricTexts(locale, resources) }
}
