package dev.roozbahani.trailmetrics.feature.route

import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing
import dev.roozbahani.trailmetrics.domain.model.ActivityType

/**
 * `route.generating`: the spinner and "Generating your <type> route…" while the directions call runs, with no Reset and
 * no Generate (`design/route/index.html`, ".spin": 52 high, 12 apart, a 28 spinner in `primary` on
 * `primary-container`). A screen reader speaks it when it appears (`role="status"` in the design). With no [type], which
 * Generate never allows, only the spinner is shown: the design has no text for it.
 */
@Composable
internal fun GeneratingContent(type: ActivityType?) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = GENERATING_ROW_HEIGHT)
            .semantics { liveRegion = LiveRegionMode.Polite },
        horizontalArrangement = Arrangement.spacedBy(TrailSpacing.space3),
        verticalAlignment = Alignment.CenterVertically
    ) {
        CircularProgressIndicator(
            modifier = Modifier.size(GENERATING_SPINNER_SIZE),
            color = MaterialTheme.colorScheme.primary,
            strokeWidth = GENERATING_SPINNER_STROKE,
            trackColor = MaterialTheme.colorScheme.primaryContainer,
            strokeCap = StrokeCap.Round
        )
        type?.let {
            Text(text = stringResource(it.generatingTextRes), style = MaterialTheme.typography.bodyLarge)
        }
    }
}

@get:StringRes
private val ActivityType.generatingTextRes: Int
    get() = when (this) {
        ActivityType.Running -> R.string.status_generating_running_route
        ActivityType.Cycling -> R.string.status_generating_cycling_route
        ActivityType.Walking -> R.string.status_generating_walking_route
    }

private val GENERATING_ROW_HEIGHT = 52.dp
private val GENERATING_SPINNER_SIZE = 28.dp
private val GENERATING_SPINNER_STROKE = 4.dp
