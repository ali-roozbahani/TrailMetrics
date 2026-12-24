package dev.roozbahani.trailmetrics.feature.route

import androidx.annotation.StringRes
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailRadius
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing
import dev.roozbahani.trailmetrics.core.designsystem.theme.trailColors

/**
 * `route.error-offline`: the banner that says why the directions call failed, then Reset (one part of the row) and a
 * primary Try again (two parts), which generates the route again (`design/route/index.html`, the error phase). The
 * points and the dashed line stay on the map.
 */
@Composable
internal fun FailedContent(
    error: GenerationError,
    isTryAgainEnabled: Boolean,
    onResetClicked: () -> Unit,
    onTryAgainClicked: () -> Unit
) {
    ErrorBanner(text = stringResource(error.textRes))
    RouteButtonRow(
        reset = { ResetButton(onClick = onResetClicked) },
        // Primary, green, as the spec's owner decision says: the main action of a recoverable error.
        primary = {
            RoutePrimaryButton(
                label = R.string.btn_try_again,
                onClick = onTryAgainClicked,
                enabled = isTryAgainEnabled
            )
        }
    )
}

/**
 * The location permission is off (`design/route/spec.md#route.error-offline`, "Edge cases"): the banner "Location
 * permission is off." and a full-width primary Settings under it, which opens the app's page in the system settings.
 * Shown above the panel's state content, as on iOS (I8).
 */
@Composable
internal fun LocationPermissionOffContent(onSettingsClicked: () -> Unit) {
    ErrorBanner(text = stringResource(R.string.error_location_permission_off), testTag = ROUTE_PERMISSION_BANNER_TAG)
    RoutePrimaryButton(
        label = R.string.btn_settings,
        onClick = onSettingsClicked,
        modifier = Modifier.fillMaxWidth()
    )
}

/** `repeat.too-far`: why Start is disabled, in the warning colors (`design/repeat-route/spec.md`, "Layout"). */
@Composable
internal fun TooFarWarning() {
    PanelBanner(
        text = stringResource(R.string.warning_repeat_too_far),
        containerColor = MaterialTheme.trailColors.warningContainer,
        contentColor = MaterialTheme.trailColors.onWarningContainer,
        testTag = ROUTE_TOO_FAR_WARNING_TAG
    )
}

/** The banner (`design/route/index.html`, ".err"): `error-container` with `on-error-container` text. */
@Composable
private fun ErrorBanner(text: String, testTag: String = ROUTE_ERROR_BANNER_TAG) {
    PanelBanner(
        text = text,
        containerColor = MaterialTheme.colorScheme.errorContainer,
        contentColor = MaterialTheme.colorScheme.onErrorContainer,
        testTag = testTag
    )
}

/**
 * A message box of the panel: text in 14 on 20, `radius-lg`, 12 by 16 padding. No line cap: the texts fit in two lines
 * at the default size (the spec's "two lines at most"), and with large text the whole text wraps, never cut with an
 * ellipsis (D21). A screen reader speaks it when it appears (`role="alert"`).
 */
@Composable
private fun PanelBanner(text: String, containerColor: Color, contentColor: Color, testTag: String) {
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .testTag(testTag)
            .background(containerColor, RoundedCornerShape(TrailRadius.radiusLg))
            .padding(horizontal = TrailSpacing.space4, vertical = TrailSpacing.space3)
            .semantics { liveRegion = LiveRegionMode.Assertive }
    ) {
        Text(text = text, color = contentColor, style = MaterialTheme.typography.bodyMedium)
    }
}

/** Route's own text for [this] (D2). */
@get:StringRes
private val GenerationError.textRes: Int
    get() = when (this) {
        GenerationError.NoConnection -> R.string.error_no_connection_points_kept
        GenerationError.NoCyclingRoute -> R.string.error_no_cycling_route
        GenerationError.NoWalkingRoute -> R.string.error_no_walking_route
        GenerationError.NotGenerated -> R.string.error_route_not_generated
    }
