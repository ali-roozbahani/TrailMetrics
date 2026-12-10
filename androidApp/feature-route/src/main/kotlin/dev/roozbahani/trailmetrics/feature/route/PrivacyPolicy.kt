package dev.roozbahani.trailmetrics.feature.route

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri

/** The published privacy policy (`docs/privacy-policy.html` on GitHub Pages), linked from the Route profile sheet. */
internal object PrivacyPolicy {
    const val URL = "https://ali-roozbahani.github.io/TrailMetrics/privacy-policy.html"

    /**
     * Opens the policy in the browser. Returns false when no app can open a web link (no browser installed or
     * enabled), so the sheet can show the address instead.
     */
    fun open(context: Context): Boolean = try {
        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(URL)))
        true
    } catch (_: ActivityNotFoundException) {
        false
    }
}
