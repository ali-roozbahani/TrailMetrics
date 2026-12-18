package dev.roozbahani.trailmetrics.feature.route

import androidx.annotation.StringRes
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailRadius
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing
import dev.roozbahani.trailmetrics.core.error.RouteUiError
import dev.roozbahani.trailmetrics.core.error.stringRes
import dev.roozbahani.trailmetrics.domain.model.ActivityType

/**
 * `route.error-offline`: the banner that says why the directions call failed, then Reset (one part of the row) and a
 * primary Try again (two parts), which generates the route again (`design/route/index.html`, the error phase). The
 * points and the dashed line stay on the map.
 */
@Composable
internal fun FailedContent(
    error: GenerationError,
    activityType: ActivityType?,
    isTryAgainEnabled: Boolean,
    onResetClicked: () -> Unit,
    onTryAgainClicked: () -> Unit
) {
    ErrorBanner(text = stringResource(error.textRes(activityType)))
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(TrailSpacing.space2),
        verticalAlignment = Alignment.CenterVertically
    ) {
        ResetButton(onClick = onResetClicked, modifier = Modifier.weight(1f))
        // Primary, green, as the spec's owner decision says: the main action of a recoverable error.
        Button(onClick = onTryAgainClicked, enabled = isTryAgainEnabled, modifier = Modifier.weight(2f)) {
            Text(stringResource(R.string.btn_try_again))
        }
    }
}

/**
 * The banner (`design/route/index.html`, ".err"): `error-container` with `on-error-container` text in 14 on 20,
 * `radius-lg`, 12 by 16 padding, two lines at most. A screen reader speaks it when it appears (`role="alert"`).
 */
@Composable
private fun ErrorBanner(text: String) {
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .testTag(ROUTE_ERROR_BANNER_TAG)
            .background(MaterialTheme.colorScheme.errorContainer, RoundedCornerShape(TrailRadius.radiusLg))
            .padding(horizontal = TrailSpacing.space4, vertical = TrailSpacing.space3)
            .semantics { liveRegion = LiveRegionMode.Assertive }
    ) {
        Text(
            text = text,
            color = MaterialTheme.colorScheme.onErrorContainer,
            style = MaterialTheme.typography.bodyMedium,
            maxLines = BANNER_MAX_LINES,
            overflow = TextOverflow.Ellipsis
        )
    }
}

/** Route's own text for [this] (D2); a route not found names the [activityType], the shared text without one. */
@StringRes
private fun GenerationError.textRes(activityType: ActivityType?): Int = when (this) {
    GenerationError.NoConnection -> R.string.error_no_connection_points_kept
    GenerationError.NoRoute -> when (activityType) {
        ActivityType.Running -> R.string.error_no_running_route_found
        ActivityType.Cycling -> R.string.error_no_cycling_route_found
        ActivityType.Walking -> R.string.error_no_walking_route_found
        null -> RouteUiError.General.stringRes
    }
    is GenerationError.Shared -> error.stringRes
}

/** `design/route/spec.md#route.error-offline`: "Error text is short: two lines at most." */
private const val BANNER_MAX_LINES = 2
