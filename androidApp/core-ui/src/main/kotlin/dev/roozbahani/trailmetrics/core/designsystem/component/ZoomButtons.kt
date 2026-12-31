package dev.roozbahani.trailmetrics.core.designsystem.component

import androidx.annotation.DrawableRes
import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailElevation
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailRadius
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing
import dev.roozbahani.trailmetrics.core.ui.R

/**
 * Zoom in over zoom out, as one group (`design/tracking/spec.md`, "Layout"), on every map that has zoom buttons.
 * [onZoomBy] gets the levels of a press: 1 or -1.
 */
@Composable
fun ZoomButtons(isEnabled: Boolean, onZoomBy: (Float) -> Unit, modifier: Modifier = Modifier) {
    Surface(
        modifier = modifier,
        shape = RoundedCornerShape(TrailRadius.radiusFull),
        color = MaterialTheme.colorScheme.surface,
        contentColor = MaterialTheme.colorScheme.onSurface,
        shadowElevation = TrailElevation.elevation1
    ) {
        Column {
            ZoomButton(R.string.cd_zoom_in, R.drawable.ic_add_rounded, isEnabled, onClick = { onZoomBy(1f) })
            // The line is on the second button, so each has its whole height.
            Box {
                ZoomButton(R.string.cd_zoom_out, R.drawable.ic_remove_rounded, isEnabled, onClick = { onZoomBy(-1f) })
                HorizontalDivider(
                    modifier = Modifier.width(TrailSpacing.touchAndroid),
                    color = MaterialTheme.colorScheme.outline
                )
            }
        }
    }
}

@Composable
private fun ZoomButton(@StringRes label: Int, @DrawableRes icon: Int, isEnabled: Boolean, onClick: () -> Unit) {
    IconButton(onClick = onClick, enabled = isEnabled, modifier = Modifier.size(TrailSpacing.touchAndroid)) {
        Icon(painter = painterResource(icon), contentDescription = stringResource(label))
    }
}
